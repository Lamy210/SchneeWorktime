import Foundation
import Testing
@testable import WorktimeApplication
import WorktimeDomain
@testable import WorktimeStore

struct WorktimeMonthlyPlanComparisonTests {
    private func instant(_ text: String) throws -> Int64 {
        let date = try #require(ISO8601DateFormatter().date(from: text))
        return try #require(Int64(exactly: date.timeIntervalSince1970))
    }

    @Test func `comparison does not turn missing or future records into zero work`() throws {
        let now = try instant("2026-12-07T16:00:00Z")
        var plan = WorktimePlan(timeZoneID: "UTC")
        try plan.setWeekday(2, entry: .fixed("1|10:00|18:00|0|60|unset"))
        try plan.setOverride(on: Date(timeIntervalSince1970: Double(now)), entry: .holiday)
        let first = try instant("2026-12-01T10:00:00Z")
        try plan.setOverride(
            on: Date(timeIntervalSince1970: Double(first)),
            entry: .fixed("1|10:00|18:00|0|60|unset")
        )
        var catalog = WorkdayCatalog()
        let id = UUID()
        try catalog.apply(.clockIn(id: id, profile: WorkdayProfile()), at: first, now: first, expectedRevision: 0)
        try catalog.recordObservation(
            dayID: id, gap: .init(start: first + 100, end: first + 200),
            now: first + 200, expected: catalog.reviewVersion
        )
        try catalog.apply(
            .clockOut(confirmBreak: false), at: first + 21600, now: first + 21600,
            expectedRevision: catalog.revision
        )
        let period = try WorktimeSummaryPeriod(containing: now, unit: .month, timeZoneID: "UTC")
        let value = try WorktimeSummary(
            catalog: catalog, version: StoreVersion(epoch: UUID(), revision: 3), period: period, now: now
        )
        let result = try WorktimeMonthlyPlanComparison(summary: value, plan: plan)
        #expect(result.plannedDays == 4)
        #expect(result.plannedSeconds == 100_800)
        #expect(result.matchedDays == 1)
        #expect(result.matchedDifference == -3700 ... -3600)
        #expect(result.futurePlannedDays == 3)
        #expect(result.pastPlannedWithoutRecord == 0)
        #expect(!result.todayPlannedWithoutRecord)
    }

    @Test func `missing completed record and mismatched timezone remain distinct`() throws {
        let now = try instant("2026-12-07T16:00:00Z")
        var plan = WorktimePlan(timeZoneID: "UTC")
        try plan.setWeekday(2, entry: .fixed("1|10:00|18:00|0|60|unset"))
        try plan.setWeekday(3, entry: .fixed("1|10:00|18:00|0|60|unset"))
        let period = try WorktimeSummaryPeriod(containing: now, unit: .month, timeZoneID: "UTC")
        let value = try WorktimeSummary(
            catalog: WorkdayCatalog(), version: StoreVersion(epoch: UUID(), revision: 0), period: period, now: now
        )
        let result = try WorktimeMonthlyPlanComparison(summary: value, plan: plan)
        #expect(result.matchedDifference == nil)
        #expect(result.pastPlannedWithoutRecord == 1)
        #expect(result.todayPlannedWithoutRecord)
        #expect(result.futurePlannedDays == 7)
        #expect(throws: WorktimeSummaryError.invalidTimeZone) {
            try WorktimeMonthlyPlanComparison(summary: value, plan: WorktimePlan(timeZoneID: "Asia/Tokyo"))
        }
    }
}
