import Testing
@testable import WorktimeApplication
import WorktimeDomain

struct FixedWorktimeScheduleTests {
    @Test func `day schedule computes target and independent reference`() throws {
        let schedule = try #require(FixedWorktimeSchedule(
            start: "１０：００", end: "1800", endsNextDay: false, restMinutes: 60
        ))
        #expect(schedule.grossMinutes == 480)
        #expect(schedule.targetMinutes == 420)
        let profile = try schedule.profile()
        #expect(profile.target == 25200)
        #expect(profile.expectedRest == 3600)
        #expect(profile.reference == nil)
        let reference = try schedule.referenceWallTime()
        #expect(reference.hour == 18)
        #expect(reference.minute == 0)
        #expect(reference.dayOffset == 0)
    }

    @Test func `overnight schedule requires explicit day boundary`() throws {
        let schedule = try #require(FixedWorktimeSchedule(
            start: "22:00", end: "06:00", endsNextDay: true, restMinutes: 60
        ))
        #expect(schedule.targetMinutes == 420)
        #expect(try schedule.referenceWallTime().dayOffset == 1)
        #expect(FixedWorktimeSchedule(start: "22:00", end: "06:00", endsNextDay: false, restMinutes: 60) == nil)
    }

    @Test func `invalid time span and break cannot create a profile`() {
        #expect(FixedWorktimeSchedule(start: "10:00", end: "10:00", endsNextDay: false, restMinutes: 0) == nil)
        #expect(FixedWorktimeSchedule(start: "10:00", end: "18:00", endsNextDay: true, restMinutes: 0) == nil)
        #expect(FixedWorktimeSchedule(start: "10:00", end: "18:00", endsNextDay: false, restMinutes: 480) == nil)
        #expect(FixedWorktimeSchedule(start: "10:00", end: "18:00", endsNextDay: false, restMinutes: -1) == nil)
        #expect(FixedWorktimeSchedule(start: "24:00", end: "18:00", endsNextDay: false, restMinutes: 0) == nil)
    }

    @Test func `explicit full day and zero rest are distinct from empty shift`() throws {
        let fullDay = try #require(FixedWorktimeSchedule(
            start: "00:00", end: "00:00", endsNextDay: true, restMinutes: 0
        ))
        #expect(fullDay.targetMinutes == 1440)
        let halfDay = try #require(FixedWorktimeSchedule(
            start: "10", end: "14", endsNextDay: false, restMinutes: 0
        ))
        #expect(halfDay.targetMinutes == 240)
    }
}
