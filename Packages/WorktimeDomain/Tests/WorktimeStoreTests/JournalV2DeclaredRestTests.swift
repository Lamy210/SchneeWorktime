import Foundation
import Testing
import WorktimeDomain
@testable import WorktimeStore

struct JournalV2DeclaredRestTests {
    @Test func `declared rest survives replay and clearance without changing interval timestamps`() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(
            at: root, withIntermediateDirectories: false, attributes: [.posixPermissions: 0o700]
        )
        defer { try? FileManager.default.removeItem(at: root) }
        let repo = try JournalV2Repository(url: root.appendingPathComponent("worktime.sqlite"), createIfMissing: true)
        let id = UUID()
        let draft = try CompletedAttendanceDraft(
            startedAt: 0, endedAt: 28800, nonworking: [.init(start: 7200, end: 9900, kind: .rest)],
            profile: WorkdayProfile()
        )
        let initial = try repo.previewCompletedAttendance(
            id: id, draft: draft, now: 30000, matching: repo.load(now: 30000)
        )
        let saved = try repo.commitCompletedAttendance(initial, now: 30000)
        let proposal = try repo.previewDeclaredRest(dayID: id, total: 3600, now: 30001, matching: saved)
        let updated = try repo.commitDeclaredRest(proposal, now: 30001)
        #expect(updated.catalog.days.first?.intervals == saved.catalog.days.first?.intervals)
        #expect(try updated.catalog.snapshot(dayID: id, now: 30001).bounds.lower == 25200)
        #expect(try repo.load(now: 30001).catalog == updated.catalog)
        let backup = try repo.makeBackup(now: 30001, matching: updated)
        #expect(try JournalV2Backup.inspect(backup, now: 30001).catalog == updated.catalog)
        let csv = try #require(String(bytes: repo.makeCSV(now: 30001, matching: updated), encoding: .utf8))
        #expect(csv.contains("declared_rest_total_seconds"))
        #expect(csv.contains("declared_rest_total,"))
        #expect(throws: WorkdayError.notLatestEndedDay) {
            try repo.apply(.resume(id: id), at: 30002, now: 30002, matching: updated)
        }
        let clear = try repo.previewDeclaredRest(dayID: id, total: nil, now: 30002, matching: updated)
        let restored = try repo.commitDeclaredRest(clear, now: 30002)
        #expect(try restored.catalog.snapshot(dayID: id, now: 30002).recordedRest == 2700)
        #expect(restored.catalog.declaredRestAudit.count == 2)
        #expect(throws: SnapshotStoreError.staleVersion) {
            try repo.commitDeclaredRest(proposal, now: 30003)
        }
    }
}
