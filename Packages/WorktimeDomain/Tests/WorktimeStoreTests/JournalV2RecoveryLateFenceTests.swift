import Foundation
import Testing
import WorktimeDomain
@testable import WorktimeStore

struct JournalV2RecoveryLateFenceTests {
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

    @Test func `archive change before commit never publishes a verified candidate`() throws {
        try fixture { live, archive, output, started in
            let original = try Data(contentsOf: live)
            let source = try BackupFile.load(archive)
            // Valid JSON with different bytes must not be silently adopted.
            var changed = source
            changed.append(0x20)
            #expect(throws: RecoveryCandidateError.verificationFailed) {
                try JournalV2IsolatedRecovery.create(
                    archive: archive, liveDatabase: live, in: output, now: 110
                ) {
                    try BackupFile.replaceMetadata(
                        changed, at: archive, matching: source, maxBytes: JournalV2Backup.maxBytes
                    )
                }
            }
            try assertUnpublished(output, started: started)
            #expect(try Data(contentsOf: live) == original)
            #expect(try BackupFile.load(archive) == changed)
        }
    }

    @Test(arguments: [ManagedHistoryRegistration.filename, ManagedHistoryErasureIntentFile.filename])
    func `late management intent prevents candidate verification`(filename: String) throws {
        try fixture { live, archive, output, started in
            let original = try Data(contentsOf: live)
            let source = try BackupFile.load(archive)
            let marker = live.deletingLastPathComponent().appendingPathComponent(filename)
            let bytes = Data("pending operation".utf8)
            #expect(throws: RecoveryCandidateError.verificationFailed) {
                try JournalV2IsolatedRecovery.create(
                    archive: archive, liveDatabase: live, in: output, now: 110
                ) {
                    try BackupFile.publish(bytes, to: marker)
                }
            }
            try assertUnpublished(output, started: started)
            #expect(try Data(contentsOf: live) == original)
            #expect(try BackupFile.load(archive) == source)
            #expect(try BackupFile.load(marker) == bytes)
        }
    }

    @Test(arguments: [
        ManagedHistoryRegistration.filename, ManagedHistoryErasureIntentFile.filename,
        ManagedHistoryErasureProgressFile.filename, ManagedHistoryErasureCompletion.filename
    ])
    func `late management marker inside candidate prevents verification`(filename: String) throws {
        try fixture { live, archive, output, started in
            let original = try Data(contentsOf: live)
            let source = try BackupFile.load(archive)
            let bytes = Data("pending candidate operation".utf8)
            #expect(throws: RecoveryCandidateError.verificationFailed) {
                try JournalV2IsolatedRecovery.create(
                    archive: archive, liveDatabase: live, in: output, now: 110
                ) {
                    let folders = try FileManager.default.contentsOfDirectory(atPath: output.path)
                    let name = try #require(folders.first)
                    let marker = output.appendingPathComponent(name).appendingPathComponent(filename)
                    try BackupFile.publish(bytes, to: marker)
                }
            }
            try assertUnpublished(output, started: started)
            let folders = try FileManager.default.contentsOfDirectory(atPath: output.path)
            let name = try #require(folders.first)
            let marker = output.appendingPathComponent(name).appendingPathComponent(filename)
            #expect(try BackupFile.load(marker) == bytes)
            #expect(try Data(contentsOf: live) == original)
            #expect(try BackupFile.load(archive) == source)
        }
    }

    @Test func `same event rows from a different source epoch do not match the marker`() throws {
        try fixture { live, archive, output, _ in
            let created = try JournalV2IsolatedRecovery.create(
                archive: archive, liveDatabase: live, in: output, now: 110
            )
            let source = try BackupFile.load(archive)
            let object = try JSONSerialization.jsonObject(with: source)
            var fields = try #require(object as? [String: Any])
            fields["sourceEpoch"] = UUID().uuidString
            let alternate = archive.deletingLastPathComponent().appendingPathComponent("alternate.json")
            try BackupFile.publish(JSONSerialization.data(withJSONObject: fields), to: alternate)
            let original = try Data(contentsOf: live)
            let candidate = try Data(contentsOf: created.databaseURL)
            let directory = created.databaseURL.deletingLastPathComponent()
            #expect(throws: RecoveryCandidateError.verificationFailed) {
                try JournalV2IsolatedRecovery.reinspect(archive: alternate, liveDatabase: live, in: directory, now: 111)
            }
            #expect(try Data(contentsOf: live) == original)
            #expect(try Data(contentsOf: created.databaseURL) == candidate)
            #expect(try BackupFile.load(archive) == source)
        }
    }

    private func assertUnpublished(_ output: URL, started: JournalV2Session) throws {
        let folders = try FileManager.default.contentsOfDirectory(atPath: output.path)
        #expect(folders.count == 1)
        let name = try #require(folders.first)
        let staging = output.appendingPathComponent(name)
        #expect(!FileManager.default.fileExists(
            atPath: staging.appendingPathComponent(JournalV2IsolatedRecovery.markerName).path
        ))
        let candidate = try JournalV2Repository.inspectReadOnly(
            url: staging.appendingPathComponent("candidate.sqlite"), now: 111
        )
        #expect(candidate.catalog == started.catalog)
        #expect(candidate.version.epoch != started.version.epoch)
        #expect(candidate.checkpoint == nil)
    }
}
