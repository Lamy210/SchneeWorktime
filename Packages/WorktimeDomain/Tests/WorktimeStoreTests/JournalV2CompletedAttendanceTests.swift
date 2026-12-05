import Foundation
import Testing
import WorktimeDomain
@testable import WorktimeStore

struct JournalV2CompletedAttendanceTests {
    private func fixture(_ body: (URL, JournalV2Repository) throws -> Void) throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(
            at: root, withIntermediateDirectories: false, attributes: [.posixPermissions: 0o700]
        )
        defer { try? FileManager.default.removeItem(at: root) }
        let url = root.appendingPathComponent("worktime.sqlite")
        try body(url, JournalV2Repository(url: url, createIfMissing: true))
    }

    private func draft() throws -> CompletedAttendanceDraft {
        try CompletedAttendanceDraft(
            startedAt: 100, endedAt: 500, nonworking: [
                .init(start: 150, end: 200, kind: .rest),
                .init(start: 250, end: 300, kind: .gap)
            ], profile: WorkdayProfile()
        )
    }

    @Test func `historical registration commits one event and survives backup replay`() throws {
        try fixture { url, repository in
            let empty = try repository.load(now: 1000)
            let newer = UUID()
            let started = try repository.apply(
                .clockIn(id: newer, profile: WorkdayProfile()), at: 1000, now: 1000,
                matching: empty, observedAt: 1000
            )
            let finished = try repository.apply(
                .clockOut(confirmBreak: false), at: 1200, now: 1200, matching: started
            )
            let id = UUID()
            let proposal = try repository.previewCompletedAttendance(
                id: id, draft: draft(), now: 1300, matching: finished
            )
            #expect(proposal.preview.snapshot.bounds.lower == 300)
            #expect(proposal.preview.snapshot.recordedRest == 50)
            #expect(try repository.load(now: 1300).catalog == finished.catalog)
            let saved = try repository.commitCompletedAttendance(proposal, now: 1301)
            #expect(saved.version.revision == finished.version.revision + 1)
            #expect(saved.catalog.days.map(\.id) == [id, newer])
            #expect(saved.catalog.manualAttendanceAudit.first?.registeredAt == 1301)
            #expect(saved.catalog.days.last == finished.catalog.days.last)
            #expect(saved.checkpoint == nil)
            let reopened = try JournalV2Repository(url: url).load(now: 1302)
            #expect(reopened.catalog == saved.catalog)
            let backup = try repository.makeBackup(now: 1302, matching: reopened)
            let inspection = try JournalV2Backup.inspect(backup, now: 1302)
            #expect(inspection.catalog == reopened.catalog)
            let csv = try CatalogCSV.encode(catalog: reopened.catalog, version: reopened.version)
            #expect(try #require(String(bytes: csv, encoding: .utf8)).contains("manual_attendance"))
        }
    }

    @Test func `stale proposal and active work cannot be registered`() throws {
        try fixture { _, repository in
            let empty = try repository.load(now: 1000)
            let proposal = try repository.previewCompletedAttendance(
                id: UUID(), draft: draft(), now: 1000, matching: empty
            )
            let started = try repository.apply(
                .clockIn(id: UUID(), profile: WorkdayProfile()), at: 1001, now: 1001,
                matching: empty, observedAt: 1001
            )
            #expect(throws: SnapshotStoreError.staleVersion) {
                try repository.commitCompletedAttendance(proposal, now: 1002)
            }
            #expect(throws: WorkdayError.activeDayExists) {
                try repository.previewCompletedAttendance(
                    id: UUID(), draft: draft(), now: 1002, matching: started
                )
            }
            let unchanged = try repository.load(now: 1002)
            #expect(unchanged.catalog == started.catalog)
            #expect(unchanged.checkpoint == started.checkpoint)
        }
    }
}
