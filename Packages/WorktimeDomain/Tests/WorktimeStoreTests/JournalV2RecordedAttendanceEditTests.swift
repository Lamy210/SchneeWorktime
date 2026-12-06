import Foundation
import Testing
import WorktimeDomain
@testable import WorktimeStore

struct JournalV2RecordedAttendanceEditTests {
    @Test func `ordinary completed clock record can be corrected while retaining original seconds`() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(
            at: root, withIntermediateDirectories: false, attributes: [.posixPermissions: 0o700]
        )
        defer { try? FileManager.default.removeItem(at: root) }
        let repo = try JournalV2Repository(url: root.appendingPathComponent("worktime.sqlite"), createIfMissing: true)
        let profile = try WorkdayProfile()
        let id = UUID()
        let first = try repo.apply(
            .clockIn(id: id, profile: profile), at: 101, now: 101, matching: repo.load(now: 101)
        )
        let ended = try repo.apply(.clockOut(confirmBreak: false), at: 601, now: 601, matching: first)
        let draft = CompletedAttendanceDraft(
            startedAt: 101, endedAt: 660, nonworking: [.init(start: 200, end: 260, kind: .rest)], profile: profile
        )
        let preview = try repo.previewCompletedAttendance(
            id: id, draft: draft, now: 800, matching: ended, replacing: true
        )
        let corrected = try repo.commitCompletedAttendance(preview, now: 801)
        #expect(corrected.catalog.days.first?.id == id)
        #expect(corrected.catalog.days.first?.intervals.first?.start == 101)
        let original = corrected.catalog.manualAttendanceAudit.first?.previousIntervals
        #expect(original == ended.catalog.days.first?.intervals)
        #expect(try repo.load(now: 801).catalog == corrected.catalog)
    }
}
