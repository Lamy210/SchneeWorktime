import CSQLite
import Foundation
import Testing
import WorktimeDomain
@testable import WorktimeStore

struct JournalV2IsolatedRecoveryTests {
    private func fixture(_ body: (URL, URL, URL, JournalV2Session) throws -> Void) throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(
            at: root, withIntermediateDirectories: false, attributes: [.posixPermissions: 0o700]
        )
        defer { try? FileManager.default.removeItem(at: root) }
        let liveRoot = root.appendingPathComponent("live")
        let output = root.appendingPathComponent("output")
        for directory in [liveRoot, output] {
            try FileManager.default.createDirectory(
                at: directory, withIntermediateDirectories: false, attributes: [.posixPermissions: 0o700]
            )
        }
        let live = liveRoot.appendingPathComponent("worktime.sqlite")
        let repo = try JournalV2Repository(url: live, createIfMissing: true)
        let started = try repo.apply(
            .clockIn(id: UUID(), profile: WorkdayProfile()), at: 100, now: 100,
            matching: repo.load(now: 100), observedAt: 100
        )
        let archive = root.appendingPathComponent("backup.json")
        try repo.writeBackup(to: archive, now: 101, matching: started)
        try body(live, archive, output, started)
    }

    @Test func `isolated candidate preserves corrupt original with fresh epoch and no checkpoint`() throws {
        try fixture { live, archive, output, started in
            let bytes = Data("corrupt original".utf8)
            try bytes.write(to: live)
            let backup = try BackupFile.load(archive)
            let result = try JournalV2IsolatedRecovery.create(
                archive: archive, liveDatabase: live, in: output, now: 110
            )
            #expect(result.sourceVersion == started.version)
            #expect(result.candidateVersion.epoch != started.version.epoch)
            let recovered = try JournalV2Repository.inspectReadOnly(url: result.databaseURL, now: 111)
            #expect(recovered.version == result.candidateVersion)
            #expect(recovered.catalog == started.catalog)
            #expect(recovered.version.revision == started.version.revision)
            #expect(recovered.checkpoint == nil)
            #expect(try Data(contentsOf: live) == bytes)
            #expect(try BackupFile.load(archive) == backup)
            #expect(result.databaseURL.lastPathComponent == "candidate.sqlite")
            let marker = result.databaseURL.deletingLastPathComponent().appendingPathComponent("CANDIDATE_VERIFIED.txt")
            #expect(FileManager.default.fileExists(atPath: marker.path))
        }
    }

    @Test func `malformed archive and destination inside live root produce no candidate`() throws {
        try fixture { live, archive, output, _ in
            let original = try Data(contentsOf: live)
            let root = live.deletingLastPathComponent()
            #expect(throws: BackupFileError.invalidDestination) {
                try JournalV2IsolatedRecovery.create(archive: archive, liveDatabase: live, in: root, now: 110)
            }
            try Data("invalid-json".utf8).write(to: archive)
            #expect(throws: JournalV2BackupError.invalidArchive) {
                try JournalV2IsolatedRecovery.create(archive: archive, liveDatabase: live, in: output, now: 110)
            }
            #expect(try FileManager.default.contentsOfDirectory(atPath: output.path).isEmpty)
            #expect(try Data(contentsOf: live) == original)
        }
    }

    @Test func `failure before candidate commit rolls back rows and never publishes verification marker`() throws {
        try fixture { live, archive, output, _ in
            let original = try Data(contentsOf: live)
            let source = try BackupFile.load(archive)
            #expect(throws: RecoveryCandidateError.verificationFailed) {
                try JournalV2IsolatedRecovery.create(
                    archive: archive, liveDatabase: live, in: output, now: 110
                ) {
                    throw RecoveryCandidateError.verificationFailed
                }
            }
            let folders = try FileManager.default.contentsOfDirectory(atPath: output.path)
            #expect(folders.count == 1)
            let name = try #require(folders.first)
            let staging = output.appendingPathComponent(name)
            let candidate = staging.appendingPathComponent("candidate.sqlite")
            let state = try JournalV2Repository.inspectReadOnly(url: candidate, now: 111)
            #expect(state.version.revision == 0)
            #expect(state.catalog.days.isEmpty)
            #expect(state.checkpoint == nil)
            #expect(!FileManager.default.fileExists(
                atPath: staging.appendingPathComponent("CANDIDATE_VERIFIED.txt").path
            ))
            #expect(try Data(contentsOf: live) == original)
            #expect(try BackupFile.load(archive) == source)
        }
    }

    @Test func `SQLite full during candidate seed leaves original and empty candidate intact`() throws {
        try fixture { live, archive, output, _ in
            let original = try Data(contentsOf: live)
            let initial = try BackupFile.load(archive)
            let object = try JSONSerialization.jsonObject(with: initial)
            var fields = try #require(object as? [String: Any])
            let payloads = try #require(fields["payloads"] as? [String])
            let payload = try #require(payloads.first.flatMap { Data(base64Encoded: $0) })
            // A legal JSON row with trailing whitespace requires overflow pages.
            var padded = payload
            padded.append(Data(repeating: 0x20, count: JournalRowCodec.maxRowBytes - padded.count))
            fields["payloads"] = [padded.base64EncodedString()]
            let source = try JSONSerialization.data(withJSONObject: fields)
            try BackupFile.replaceMetadata(source, at: archive, matching: initial, maxBytes: JournalV2Backup.maxBytes)
            #expect(throws: SnapshotStoreError.sqlite(SQLITE_FULL)) {
                try JournalV2IsolatedRecovery.createCandidate(
                    archive: archive, liveDatabase: live, in: output, now: 110, restrictGrowthForTesting: true
                )
            }
            let folders = try FileManager.default.contentsOfDirectory(atPath: output.path)
            #expect(folders.count == 1)
            let name = try #require(folders.first)
            let staging = output.appendingPathComponent(name)
            let candidate = try JournalV2Repository.inspectReadOnly(
                url: staging.appendingPathComponent("candidate.sqlite"), now: 111
            )
            #expect(candidate.version.revision == 0)
            #expect(candidate.catalog.days.isEmpty)
            #expect(candidate.checkpoint == nil)
            #expect(!FileManager.default.fileExists(
                atPath: staging.appendingPathComponent("CANDIDATE_VERIFIED.txt").path
            ))
            #expect(try Data(contentsOf: live) == original)
            #expect(try BackupFile.load(archive) == source)
        }
    }

    @Test func `pending registration prevents isolated reconstruction without modifying files`() throws {
        try fixture { live, archive, output, _ in
            let root = live.deletingLastPathComponent()
            let marker = root.appendingPathComponent(ManagedHistoryRegistration.filename)
            let bytes = Data("registration pending".utf8)
            try BackupFile.publish(bytes, to: marker)
            let original = try Data(contentsOf: live)
            #expect(throws: ManagedHistoryPersistenceError.pendingIntent) {
                try JournalV2IsolatedRecovery.create(archive: archive, liveDatabase: live, in: output, now: 110)
            }
            #expect(try FileManager.default.contentsOfDirectory(atPath: output.path).isEmpty)
            #expect(try BackupFile.load(marker) == bytes)
            #expect(try Data(contentsOf: live) == original)
        }
    }

    @Test func `pending erasure prevents isolated reconstruction even with a valid external archive`() throws {
        try fixture { live, archive, output, _ in
            let root = live.deletingLastPathComponent()
            let marker = root.appendingPathComponent(ManagedHistoryErasureIntentFile.filename)
            let bytes = Data("invalid intent".utf8)
            try BackupFile.publish(bytes, to: marker)
            #expect(throws: ManagedHistoryPersistenceError.pendingIntent) {
                try JournalV2IsolatedRecovery.create(archive: archive, liveDatabase: live, in: output, now: 110)
            }
            #expect(try FileManager.default.contentsOfDirectory(atPath: output.path).isEmpty)
            #expect(try BackupFile.load(marker) == bytes)
        }
    }

    @Test func `isolated reinspection proves exact rows without writing original or candidate`() throws {
        try fixture { live, archive, output, _ in
            let created = try JournalV2IsolatedRecovery.create(
                archive: archive, liveDatabase: live, in: output, now: 110
            )
            let original = try Data(contentsOf: live)
            let candidate = try Data(contentsOf: created.databaseURL)
            let backup = try BackupFile.load(archive)
            let directory = created.databaseURL.deletingLastPathComponent()
            let marker = directory.appendingPathComponent(JournalV2IsolatedRecovery.markerName)
            let markerBytes = try BackupFile.load(marker)
            let checked = try JournalV2IsolatedRecovery.reinspect(
                archive: archive, liveDatabase: live, in: directory, now: 111
            )
            #expect(checked.candidateVersion == created.candidateVersion)
            #expect(checked.sourceVersion == created.sourceVersion)
            #expect(try Data(contentsOf: live) == original)
            #expect(try Data(contentsOf: created.databaseURL) == candidate)
            #expect(try BackupFile.load(archive) == backup)
            #expect(try BackupFile.load(marker) == markerBytes)
        }
    }

    @Test func `isolated reinspection rejects checkpoint only change at same revision`() throws {
        try fixture { live, archive, output, _ in
            let created = try JournalV2IsolatedRecovery.create(
                archive: archive, liveDatabase: live, in: output, now: 110
            )
            let repo = try JournalV2Repository(url: created.databaseURL)
            let current = try repo.load(now: 110)
            let id = try #require(current.catalog.activeID)
            let updated = try repo.saveObservationCheckpoint(
                dayID: id, observedAt: 110, now: 110, matching: current
            )
            #expect(updated.version == created.candidateVersion)
            let original = try Data(contentsOf: live)
            let candidate = try Data(contentsOf: created.databaseURL)
            #expect(throws: RecoveryCandidateError.verificationFailed) {
                try JournalV2IsolatedRecovery.reinspect(
                    archive: archive, liveDatabase: live,
                    in: created.databaseURL.deletingLastPathComponent(), now: 111
                )
            }
            #expect(try Data(contentsOf: live) == original)
            #expect(try Data(contentsOf: created.databaseURL) == candidate)
        }
    }

    @Test func `isolated reinspection rejects different valid archive and missing marker`() throws {
        try fixture { live, archive, output, started in
            let created = try JournalV2IsolatedRecovery.create(
                archive: archive, liveDatabase: live, in: output, now: 110
            )
            let repo = try JournalV2Repository(url: live)
            let ended = try repo.apply(
                .clockOut(confirmBreak: false), at: 105, now: 105, matching: started
            )
            let other = archive.deletingLastPathComponent().appendingPathComponent("other.json")
            try repo.writeBackup(to: other, now: 110, matching: ended)
            let directory = created.databaseURL.deletingLastPathComponent()
            #expect(throws: RecoveryCandidateError.verificationFailed) {
                try JournalV2IsolatedRecovery.reinspect(archive: other, liveDatabase: live, in: directory, now: 111)
            }
            let marker = directory.appendingPathComponent(JournalV2IsolatedRecovery.markerName)
            try FileManager.default.removeItem(at: marker)
            #expect(throws: BackupFileError.self) {
                try JournalV2IsolatedRecovery.reinspect(archive: archive, liveDatabase: live, in: directory, now: 111)
            }
            #expect(!FileManager.default.fileExists(atPath: marker.path))
        }
    }

    @Test func `isolated reinspection rejects equivalent replay with different encoded row bytes`() throws {
        try fixture { live, archive, output, _ in
            let created = try JournalV2IsolatedRecovery.create(
                archive: archive, liveDatabase: live, in: output, now: 110
            )
            let original = try BackupFile.load(archive)
            let object = try JSONSerialization.jsonObject(with: original)
            var fields = try #require(object as? [String: Any])
            let payloads = try #require(fields["payloads"] as? [String])
            var row = try #require(payloads.first.flatMap { Data(base64Encoded: $0) })
            row.append(0x20)
            fields["payloads"] = [row.base64EncodedString()]
            let changed = try JSONSerialization.data(withJSONObject: fields)
            let expected = try JournalV2Backup.inspect(original, now: 110)
            let equivalent = try JournalV2Backup.inspect(changed, now: 110)
            #expect(expected.version == equivalent.version)
            #expect(expected.catalog == equivalent.catalog)
            let alternate = archive.deletingLastPathComponent().appendingPathComponent("alternate.json")
            try BackupFile.publish(changed, to: alternate)
            let candidate = try Data(contentsOf: created.databaseURL)
            #expect(throws: RecoveryCandidateError.verificationFailed) {
                try JournalV2IsolatedRecovery.reinspect(
                    archive: alternate, liveDatabase: live,
                    in: created.databaseURL.deletingLastPathComponent(), now: 111
                )
            }
            #expect(try Data(contentsOf: created.databaseURL) == candidate)
        }
    }
}
