import Foundation
import Testing
@testable import WorktimeApplication

struct PlannedClockInSettingsTests {
    @Test func `fixed override wins and uses captured planning timezone`() throws {
        var plan = WorktimePlan(timeZoneID: "Asia/Tokyo")
        let date = try #require(ISO8601DateFormatter().date(from: "2026-12-06T16:00:00Z"))
        let instant = Int64(date.timeIntervalSince1970)
        try plan.setWeekday(2, entry: .fixed("1|10:00|18:00|0|60|unset"))
        let initial = try PlannedClockInSettings.resolve(encoded: plan.encoded(), at: instant)
        let normal = try #require(initial)
        #expect(normal.profile.target == 25200)
        #expect(normal.timeZoneID == "Asia/Tokyo")
        try plan.setOverride(on: date, entry: .fixed("1|22:00|06:00|1|45|unset"))
        let resolved = try PlannedClockInSettings.resolve(encoded: plan.encoded(), at: instant)
        let alternate = try #require(resolved)
        #expect(alternate.profile.target == 26100)
        #expect(alternate.wallTime?.dayOffset == 1)
        try plan.setOverride(on: date, entry: .leave)
        #expect(try PlannedClockInSettings.resolve(encoded: plan.encoded(), at: instant) == nil)
    }

    @Test func `invalid saved plan fails closed and empty plan falls back`() throws {
        #expect(try PlannedClockInSettings.resolve(encoded: "", at: 0) == nil)
        #expect(throws: WorktimePlanError.self) {
            try PlannedClockInSettings.resolve(encoded: "invalid", at: 0)
        }
    }
}
