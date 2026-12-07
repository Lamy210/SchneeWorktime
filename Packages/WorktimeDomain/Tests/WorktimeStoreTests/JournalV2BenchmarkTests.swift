import Foundation
import Testing
import WorktimeDomain
@testable import WorktimeStore

struct JournalV2BenchmarkTests {
    private struct Archive: Encodable {
        let format = "schneeworktime-journal"
        let schemaVersion = 2
        let sourceEpoch = UUID()
        let revision: Int64
        let payloads: [Data]
    }

    private func withFixture(
        days: Int, paddedActive: Bool = false, gapHeadroom: Bool = false,
        _ body: (URL, JournalV2Repository, JournalV2Session, Int64) throws -> Void
    ) throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(
            at: root, withIntermediateDirectories: false, attributes: [.posixPermissions: 0o700]
        )
        defer { try? FileManager.default.removeItem(at: root) }
        let live = root.appendingPathComponent("live")
        let output = root.appendingPathComponent("output")
        for folder in [live, output] {
            try FileManager.default.createDirectory(
                at: folder, withIntermediateDirectories: false, attributes: [.posixPermissions: 0o700]
            )
        }
        let archive = root.appendingPathComponent("benchmark.json")
        let now = Int64(days) * 86400 + 36000
        let bytes = try makeArchive(days, paddedActive: paddedActive, gapHeadroom: gapHeadroom)
        try BackupFile.publish(bytes, to: archive, maxBytes: JournalV2Backup.maxBytes)
        let candidate = try JournalV2IsolatedRecovery.create(
            archive: archive, liveDatabase: live.appendingPathComponent("worktime.sqlite"), in: output, now: now
        )
        let repository = try JournalV2Repository(url: candidate.databaseURL)
        let session = try repository.load(now: now)
        try body(candidate.databaseURL, repository, session, now)
    }

    private func makeArchive(_ days: Int, paddedActive: Bool, gapHeadroom: Bool) throws -> Data {
        var events: [Data] = []
        let encoder = JSONEncoder()
        for index in 0 ..< days {
            let start = Int64(index) * 86400 + 36000
            let end = start + 25200
            let command = JournalCommand.clockIn(id: UUID(), target: 25200, expectedRest: 3600)
            try events.append(encoder.encode(JournalEvent(action: .command(command, at: start), now: start)))
            try events.append(encoder.encode(
                JournalEvent(action: .command(.clockOut(confirmBreak: false), at: end), now: end)
            ))
        }
        if paddedActive {
            let now = Int64(days) * 86400 + 36000
            let id = UUID()
            let start = JournalCommand.clockIn(id: id, target: 25200, expectedRest: 3600)
            try events.append(encoder.encode(JournalEvent(action: .command(start, at: now), now: now)))
            let gap = JournalEvent(action: .observation(dayID: id, start: now, end: now + 10), now: now + 10)
            let gapRow = try JournalRowCodec.encode(gap, sequence: Int64(events.count + 1))
            let extra = gapHeadroom ? gapRow.payload.count : 0
            // JSON permits trailing whitespace. Use exact real payload sizes, not a fake capacity value.
            events = events.enumerated().map { index, bytes in
                var padded = bytes
                let capacity = JournalRowCodec.maxRowBytes - (index == 0 ? extra : 0)
                padded.append(Data(repeating: 0x20, count: capacity - bytes.count))
                return padded
            }
        }
        return try encoder.encode(Archive(revision: Int64(events.count), payloads: events))
    }

    @Test func `schema two benchmark fixture replays exact history and checkpoint`() throws {
        try withFixture(days: 10) { url, repository, session, now in
            #expect(session.catalog.days.count == 10)
            #expect(session.version.revision == 20)
            let started = try repository.apply(
                .clockIn(id: UUID(), profile: WorkdayProfile()), at: now, now: now,
                matching: session, observedAt: now
            )
            let id = try #require(started.catalog.activeID)
            let updated = try repository.saveObservationCheckpoint(
                dayID: id, observedAt: now + 10, now: now + 10, matching: started
            )
            let actual = try JournalV2Repository.inspectReadOnly(url: url, now: now + 10)
            #expect(JournalV2Repository.sameCommittedState(updated, actual))
            #expect(updated.version == started.version)
            #expect(updated.checkpoint?.observedAt == now + 10)
        }
    }

    @Test(.enabled(if: ProcessInfo.processInfo.environment["WORKTIME_CAPACITY_STRESS"] == "1"))
    func `actual near byte limit rejects observation without mutation and reserves exit`() throws {
        try withFixture(days: 511, paddedActive: true) { _, repository, session, now in
            #expect(session.version.revision == 1023)
            #expect(session.journalCapacity.remainingBytes == JournalRowCodec.maxRowBytes)
            let id = try #require(session.catalog.activeID)
            #expect(throws: CatalogPersistenceError.reservedExitCapacity) {
                try repository.recordObservation(
                    dayID: id, gap: .init(start: now, end: now + 10), now: now + 10, matching: session
                )
            }
            let preserved = try repository.load(now: now + 10)
            #expect(JournalV2Repository.sameCommittedState(session, preserved))
            // A checkpoint-only update must invalidate an older confirmation.
            let checked = try repository.saveObservationCheckpoint(
                dayID: id, observedAt: now + 1, now: now + 1, matching: session
            )
            #expect(throws: JournalMigrationError.verificationFailed) {
                try repository.closeUnobservedWorkday(at: now + 10, now: now + 10, matching: session)
            }
            #expect(try JournalV2Repository.sameCommittedState(checked, repository.load(now: now + 10)))
            try verifyReservedExit(repository, session: checked, dayID: id, now: now)
        }
    }

    @Test(.enabled(if: ProcessInfo.processInfo.environment["WORKTIME_CAPACITY_STRESS"] == "1"))
    func `consecutive gaps cannot consume the final byte reserve`() throws {
        try withFixture(days: 511, paddedActive: true, gapHeadroom: true) { url, repository, session, now in
            let id = try #require(session.catalog.activeID)
            let first = try repository.recordObservation(
                dayID: id, gap: .init(start: now, end: now + 10), now: now + 10,
                matching: session, observedAt: now + 10
            )
            #expect(first.journalCapacity.remainingBytes == JournalRowCodec.maxRowBytes)
            #expect(first.checkpoint?.observedAt == now + 10)
            let bytes = try Data(contentsOf: url)
            #expect(throws: CatalogPersistenceError.reservedExitCapacity) {
                try repository.recordObservation(
                    dayID: id, gap: .init(start: now + 10, end: now + 20),
                    now: now + 20, matching: first, observedAt: now + 20
                )
            }
            #expect(try Data(contentsOf: url) == bytes)
            let saved = try repository.load(now: now + 20)
            #expect(JournalV2Repository.sameCommittedState(first, saved))
            let ended = try repository.closeUnobservedWorkday(at: now + 20, now: now + 20, matching: saved)
            #expect(ended.catalog.activeID == nil)
            #expect(ended.checkpoint == nil)
            let snapshot = try ended.catalog.snapshot(dayID: id, now: now + 20)
            #expect(snapshot.bounds.lower == 0)
            #expect(snapshot.bounds.upper == 20)
            let backup = try repository.makeBackup(now: now + 20, matching: ended)
            #expect(try JournalV2Backup.inspect(backup, now: now + 20).catalog == ended.catalog)
        }
    }

    private func verifyReservedExit(
        _ repository: JournalV2Repository, session: JournalV2Session, dayID: UUID, now: Int64
    ) throws {
        // The only reserved row must preserve the unknown interval AND the clock-out.
        let ended = try repository.closeUnobservedWorkday(at: now + 10, now: now + 10, matching: session)
        #expect(ended.catalog.activeID == nil)
        #expect(ended.version.revision == 1024)
        #expect(ended.checkpoint == nil)
        #expect(ended.catalog.observations[dayID] == [ObservationGap(start: now + 1, end: now + 10)])
        let snapshot = try ended.catalog.snapshot(dayID: dayID, now: now + 10)
        #expect(snapshot.bounds.lower == 1)
        #expect(snapshot.bounds.upper == 10)
        let backup = try repository.makeBackup(now: now + 10, matching: ended)
        #expect(try JournalV2Backup.inspect(backup, now: now + 10).catalog == ended.catalog)
        #expect(throws: CatalogPersistenceError.reservedExitCapacity) {
            try repository.closeUnobservedWorkday(at: now + 11, now: now + 11, matching: ended)
        }
        let remaining = try #require(ended.journalCapacity.remainingBytes)
        #expect(remaining < JournalRowCodec.maxRowBytes)
    }

    @Test(.enabled(if: ProcessInfo.processInfo.environment["WORKTIME_BENCHMARK"] == "1"))
    func `measure schema two replay and checkpoint on synthetic history`() throws {
        for days in [10, 100, 500] {
            try withFixture(days: days) { url, repository, session, now in
                let clock = ContinuousClock()
                var reads: [Duration] = []
                var writes: [Duration] = []
                var current = try repository.apply(
                    .clockIn(id: UUID(), profile: WorkdayProfile()), at: now, now: now,
                    matching: session, observedAt: now
                )
                let id = try #require(current.catalog.activeID)
                for index in 1 ... 10 {
                    let time = now + Int64(index) * 10
                    let begin = clock.now
                    let read = try JournalV2Repository.inspectReadOnly(url: url, now: time)
                    reads.append(begin.duration(to: clock.now))
                    #expect(JournalV2Repository.sameCommittedState(current, read))
                    let write = clock.now
                    current = try repository.saveObservationCheckpoint(
                        dayID: id, observedAt: time, now: time, matching: current
                    )
                    writes.append(write.duration(to: clock.now))
                    #expect(current.checkpoint?.observedAt == time)
                }
                print("SCHEMA_TWO_BENCHMARK days=\(days) read=\(reads.sorted()) checkpoint=\(writes.sorted())")
            }
        }
    }
}
