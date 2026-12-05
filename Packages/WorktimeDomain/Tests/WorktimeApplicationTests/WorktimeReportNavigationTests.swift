import Foundation
import Testing
@testable import WorktimeApplication
import WorktimeDomain
@testable import WorktimeStore

struct WorktimeReportNavigationTests {
    private func instant(_ text: String) throws -> Int64 {
        let date = try #require(ISO8601DateFormatter().date(from: text))
        return try #require(Int64(exactly: date.timeIntervalSince1970))
    }

    @Test func `month calendar covers DST and missing dates without inventing attendance`() throws {
        let now = try instant("2026-03-08T17:00:00Z")
        let period = try WorktimeSummaryPeriod(containing: now, unit: .month, timeZoneID: "America/New_York")
        let value = try WorktimeSummary(
            catalog: WorkdayCatalog(), version: StoreVersion(epoch: UUID(), revision: 0), period: period, now: now
        )
        let days = try WorktimeCalendarDay.month(value)
        #expect(days.count == 31)
        #expect(days.map(\.dayNumber) == Array(1 ... 31))
        #expect(days[8].id - days[7].id == 23 * 3600)
        #expect(days.allSatisfy { $0.summary == nil })
        #expect(!days[7].isFuture)
        #expect(days[8].isFuture)
    }

    @Test func `report preserves uncertain bounds and rejects a changed generation`() throws {
        var catalog = WorkdayCatalog()
        let id = UUID()
        try catalog.apply(.clockIn(id: id, profile: WorkdayProfile()), at: 100, now: 100, expectedRevision: 0)
        try catalog.recordObservation(dayID: id, gap: .init(start: 200, end: 300),
                                      now: 300, expected: catalog.reviewVersion)
        try catalog.apply(.clockOut(confirmBreak: false), at: 3700, now: 3700, expectedRevision: catalog.revision)
        let period = try WorktimeSummaryPeriod(containing: 3700, unit: .day, timeZoneID: "UTC")
        let version = StoreVersion(epoch: UUID(), revision: 3)
        let summary = try WorktimeSummary(catalog: catalog, version: version, period: period, now: 3700)
        let report = try WorktimeReportText.encode(summary, matching: summary)
        #expect(report.contains("0:58:20〜1:00:00"))
        #expect(report.contains("要確認：1件"))
        let changed = try WorktimeSummary(
            catalog: catalog, version: StoreVersion(epoch: version.epoch, revision: 4), period: period, now: 3700
        )
        #expect(throws: WorktimeSummaryError.staleSummary) {
            try WorktimeReportText.encode(changed, matching: summary)
        }
    }
}
