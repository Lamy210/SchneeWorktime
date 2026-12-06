import Foundation
import Testing
@testable import WorktimeApplication

struct WorktimeSummarySelectionTests {
    @Test func `same civil week matches but another day unit or timezone does not`() throws {
        let formatter = ISO8601DateFormatter()
        let start = try #require(formatter.date(from: "2026-12-07T00:00:00Z"))
        let next = try #require(formatter.date(from: "2026-12-08T00:00:00Z"))
        let later = try #require(formatter.date(from: "2026-12-14T00:00:00Z"))
        let period = try WorktimeSummaryPeriod(
            containing: Int64(start.timeIntervalSince1970), unit: .week, timeZoneID: "Asia/Tokyo"
        )
        #expect(WorktimeSummarySelection.matches(period: period, date: next, unit: .week, timeZoneID: "Asia/Tokyo"))
        #expect(!WorktimeSummarySelection.matches(period: period, date: later, unit: .week, timeZoneID: "Asia/Tokyo"))
        #expect(!WorktimeSummarySelection.matches(period: period, date: next, unit: .day, timeZoneID: "Asia/Tokyo"))
        #expect(!WorktimeSummarySelection.matches(period: period, date: next, unit: .week, timeZoneID: "UTC"))
    }
}
