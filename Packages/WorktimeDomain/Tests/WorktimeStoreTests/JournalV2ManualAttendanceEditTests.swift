import Foundation
import Testing
import WorktimeDomain
@testable import WorktimeStore

struct JournalV2ManualAttendanceEditTests {
    @Test func `manual correction preserves identity original declaration and replay`() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(
            at: root, withIntermediateDirectories: false, attributes: [.posixPermissions: 0o700]
        )
        defer { try? FileManager.default.removeItem(at: root) }
        let url = root.appendingPathComponent("worktime.sqlite")
        let repository = try JournalV2Repository(url: url, createIfMissing: true)
        let id = UUID()
        let profile = try WorkdayProfile()
        let original = CompletedAttendanceDraft(startedAt: 60, endedAt: 600, nonworking: [], profile: profile)
        let proposal = try repository.previewCompletedAttendance(
            id: id, draft: original, now: 1000, matching: repository.load(now: 1000)
        )
        let registered = try repository.commitCompletedAttendance(proposal, now: 1000)
        let amended = CompletedAttendanceDraft(
            startedAt: 60, endedAt: 660, nonworking: [.init(start: 120, end: 180, kind: .rest)], profile: profile
        )
        let edit = try repository.previewCompletedAttendance(
            id: id, draft: amended, now: 1001, matching: registered, replacing: true
        )
        let updated = try repository.commitCompletedAttendance(edit, now: 1002)
        #expect(updated.catalog.days.map(\.id) == [id])
        #expect(updated.catalog.manualAttendanceAudit.count == 2)
        let previous = updated.catalog.manualAttendanceAudit.last?.previousIntervals
        #expect(previous == registered.catalog.days.first?.intervals)
        #expect(edit.preview.snapshot.recordedRest == 60)
        #expect(updated.version.revision == registered.version.revision + 1)
        #expect(try repository.load(now: 1002).catalog == updated.catalog)
        #expect(throws: SnapshotStoreError.staleVersion) {
            try repository.commitCompletedAttendance(edit, now: 1003)
        }
    }
}
