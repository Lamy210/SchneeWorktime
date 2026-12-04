import Testing
@testable import WorktimeApplication
import WorktimeDomain

struct FixedWorktimeSchedulePreferenceTests {
    @Test func `fixed settings persist as one normalized value`() throws {
        let schedule = try #require(FixedWorktimeSchedule(
            start: "２２：００", end: "600", endsNextDay: true, restMinutes: 60
        ))
        let saved = FixedWorktimeSchedulePreference(schedule: schedule, repeatedTime: .later)
        let decoded = try #require(FixedWorktimeSchedulePreference(encoded: saved.encoded))
        #expect(decoded == saved)
        #expect(decoded.schedule.targetMinutes == 420)
        let reference = try decoded.referenceWallTime()
        #expect(reference.dayOffset == 1)
        #expect(reference.repeatedTime == .later)
    }

    @Test func `malformed preferences never silently become manual settings`() {
        for value in ["", "2|10:00|18:00|0|60|unset", "1|10:00|18:00|2|60|unset",
                      "1|10:00|18:00|0|480|unset", "1|10:00|18:00|0|60|unknown"] {
            #expect(FixedWorktimeSchedulePreference(encoded: value) == nil)
        }
    }
}
