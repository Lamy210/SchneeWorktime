import Foundation
import Testing
import WorktimeApplication
import WorktimeDomain
@testable import WorktimeStore

struct WorktimeHistorySearchTests {
    @Test func `search filters complete catalog and refuses mismatched pagination`() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(
            at: root, withIntermediateDirectories: false, attributes: [.posixPermissions: 0o700]
        )
        defer { try? FileManager.default.removeItem(at: root) }
        let url = root.appendingPathComponent("worktime.sqlite")
        let repo = try JournalV2Repository(url: url, createIfMissing: true)
        let id = UUID()
        var session = try repo.load(now: 100)
        for index in 0 ... 30 {
            let start = Int64(100 + index * 86400)
            let dayID = index == 0 ? id : UUID()
            session = try repo.apply(
                .clockIn(id: dayID, profile: WorkdayProfile()), at: start, now: start, matching: session
            )
            session = try repo.apply(
                .clockOut(confirmBreak: false), at: start + 60, now: start + 60, matching: session
            )
        }
        let now: Int64 = 3_000_000
        let controller = try JournalV2WorktimeController(url: url, sample: ClockSample(wall: now, uptime: 1))
        let bytes = try Data(contentsOf: url)
        let ordinary = try controller.recentHistory(now: now)
        #expect(!ordinary.rows.contains { $0.id == id })
        let period = try WorktimeSummaryPeriod(containing: 100, unit: .day, timeZoneID: "UTC")
        let found = try controller.searchHistory(period: period, now: now)
        #expect(found.rows.map(\.id) == [id])
        #expect(found.totalEndedDays == 1)
        #expect(throws: WorktimeHistoryError.stalePage) {
            try controller.recentHistory(now: now, previous: found)
        }
        #expect(throws: WorktimeHistoryError.stalePage) {
            try controller.searchHistory(period: period, now: now, previous: ordinary)
        }
        let month = try WorktimeSummaryPeriod(containing: 100, unit: .month, timeZoneID: "UTC")
        let monthPage = try controller.searchHistory(period: month, now: now)
        #expect(monthPage.totalEndedDays == 31)
        #expect(monthPage.nextOffset == 30)
        let oldest = try controller.searchHistory(period: month, now: now, offset: 30, previous: monthPage)
        #expect(oldest.rows.map(\.id) == [id])
        #expect(throws: WorktimeHistoryError.stalePage) {
            try controller.searchHistory(period: month, now: now, previous: found)
        }
        let initial = try JournalV2ReadOnlyInspection(url: url, now: now)
        let filtered = try JournalV2ReadOnlyInspection(url: url, now: now, period: period)
        #expect(filtered.history.rows.map(\.id) == [id])
        #expect(throws: WorktimeHistoryError.stalePage) {
            try JournalV2ReadOnlyInspection(url: url, now: now, previous: initial, period: period)
        }
        #expect(throws: WorktimeHistoryError.stalePage) {
            try JournalV2ReadOnlyInspection(url: url, now: now, previous: filtered)
        }
        #expect(try Data(contentsOf: url) == bytes)
        #expect(try repo.load(now: now).version == session.version)
    }
}
