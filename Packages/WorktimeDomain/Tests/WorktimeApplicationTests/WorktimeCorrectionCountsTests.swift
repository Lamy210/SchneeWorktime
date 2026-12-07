import Foundation
import Testing
@testable import WorktimeApplication
import WorktimeDomain
@testable import WorktimeStore

struct WorktimeCorrectionCountsTests {
    @Test func `history includes full edits and declared rest but excludes initial registrations`() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(
            at: root, withIntermediateDirectories: false, attributes: [.posixPermissions: 0o700]
        )
        defer { try? FileManager.default.removeItem(at: root) }
        let url = root.appendingPathComponent("worktime.sqlite")
        let repo = try JournalV2Repository(url: url, createIfMissing: true)
        let id = UUID()
        let profile = try WorkdayProfile()
        let draft = CompletedAttendanceDraft(startedAt: 60, endedAt: 600, nonworking: [], profile: profile)
        let first = try repo.previewCompletedAttendance(
            id: id, draft: draft, now: 1000, matching: repo.load(now: 1000)
        )
        let saved = try repo.commitCompletedAttendance(first, now: 1000)
        #expect(WorktimeCorrectionCounts(catalog: saved.catalog).total == 0)
        let amended = CompletedAttendanceDraft(startedAt: 60, endedAt: 660, nonworking: [], profile: profile)
        let edit = try repo.previewCompletedAttendance(
            id: id, draft: amended, now: 1001, matching: saved, replacing: true
        )
        let edited = try repo.commitCompletedAttendance(edit, now: 1001)
        let declaration = try repo.previewDeclaredRest(dayID: id, total: 60, now: 1002, matching: edited)
        let declared = try repo.commitDeclaredRest(declaration, now: 1002)
        let clear = try repo.previewDeclaredRest(dayID: id, total: nil, now: 1003, matching: declared)
        let cleared = try repo.commitDeclaredRest(clear, now: 1003)
        let counts = WorktimeCorrectionCounts(catalog: cleared.catalog)
        #expect(counts.byDay[id] == 3)
        #expect(counts.total == 3)
        #expect(try repo.previewReset(now: 1004, matching: cleared).corrections == 3)
        #expect(try repo.previewManagedHistory(now: 1004, matching: cleared).corrections == 3)
        let inspection = try JournalV2ReadOnlyInspection(url: url, now: 1004)
        #expect(inspection.corrections == 3)
        #expect(inspection.history.rows.first?.corrections == 3)
    }
}
