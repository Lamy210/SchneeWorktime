import Foundation
import Testing
@testable import WorktimeApplication

struct WorktimePlanTests {
    @Test func `day override takes priority and removal restores weekday plan`() throws {
        var plan = WorktimePlan(timeZoneID: "Asia/Tokyo")
        let date = try #require(ISO8601DateFormatter().date(from: "2026-12-06T16:00:00Z"))
        let fixed = WorktimePlan.Entry.fixed("1|10:00|18:00|0|60|unset")
        try plan.setWeekday(2, entry: fixed)
        #expect(plan.entry(on: date) == fixed)
        try plan.setOverride(on: date, entry: .leave)
        #expect(plan.entry(on: date) == .leave)
        let restored = try #require(WorktimePlan(encoded: plan.encoded()))
        #expect(restored == plan)
        try plan.setOverride(on: date, entry: nil)
        #expect(plan.entry(on: date) == fixed)
    }

    @Test func `invalid weekdays and invalid schedule cannot overwrite plan`() throws {
        var plan = WorktimePlan(timeZoneID: "Asia/Tokyo")
        let before = plan
        #expect(throws: WorktimePlanError.self) {
            try plan.setWeekday(0, entry: .holiday)
        }
        #expect(throws: WorktimePlanError.self) {
            try plan.setWeekday(2, entry: .fixed("broken"))
        }
        #expect(plan == before)
        #expect(WorktimePlan(encoded: "{}") == nil)
    }
}
