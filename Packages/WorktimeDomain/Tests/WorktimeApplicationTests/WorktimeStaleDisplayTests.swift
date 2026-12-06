import Foundation
import Testing
@testable import WorktimeApplication
import WorktimeDomain
@testable import WorktimeStore

struct WorktimeStaleDisplayTests {
    @Test func `changed displayed day and missing displayed day refuse a new preview`() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(
            at: root, withIntermediateDirectories: false, attributes: [.posixPermissions: 0o700]
        )
        defer { try? FileManager.default.removeItem(at: root) }
        let url = root.appendingPathComponent("worktime.sqlite")
        var controller = try JournalV2WorktimeController(
            url: url, createIfMissing: true, sample: ClockSample(wall: 1000, uptime: 1000)
        )
        let id = UUID()
        let draft = try CompletedAttendanceDraft(
            startedAt: 100, endedAt: 500, nonworking: [], profile: WorkdayProfile()
        )
        let original = try controller.previewCompletedAttendance(
            id: id, draft: draft, matching: controller.workActionContext,
            sample: ClockSample(wall: 1000, uptime: 1000)
        )
        _ = try controller.commitCompletedAttendance(
            original, matching: draft, sample: ClockSample(wall: 1000, uptime: 1000)
        )
        let day = try #require(controller.workActionContext.day)
        let change = try controller.previewDeclaredRest(
            dayID: id, total: 60, sample: ClockSample(wall: 1001, uptime: 1001), displayedDay: day
        )
        _ = try controller.commitDeclaredRest(change, sample: ClockSample(wall: 1001, uptime: 1001))
        let before = controller.workActionContext
        #expect(throws: JournalV2WorkActionError.staleContext) {
            try controller.previewDeclaredRest(
                dayID: id, total: nil, sample: ClockSample(wall: 1002, uptime: 1002), displayedDay: day
            )
        }
        #expect(throws: JournalV2WorkActionError.staleContext) {
            try controller.previewCompletedAttendance(
                id: id, draft: draft, matching: before, sample: ClockSample(wall: 1002, uptime: 1002),
                replacing: true, displayedDay: day
            )
        }
        #expect(throws: JournalV2WorkActionError.staleContext) {
            try controller.previewDeclaredRest(dayID: id, total: nil, sample: ClockSample(wall: 1002, uptime: 1002))
        }
        #expect(controller.workActionContext == before)
    }
}
