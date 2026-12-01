import Foundation
import Testing
@testable import WorktimeApplication

struct WorktimeClockInputTests {
    @Test func `clock input accepts canonical 24 hour forms only`() throws {
        #expect(WorktimeClockInput("09:30")?.formatted == "09:30")
        #expect(WorktimeClockInput("1800")?.formatted == "18:00")
        #expect(WorktimeClockInput(" 00:00 ")?.formatted == "00:00")
        for invalid in ["9:30", "24:00", "12:60", "12:3", "1:23:4", "abcd", "１８００", "1e03"] {
            #expect(WorktimeClockInput(invalid) == nil)
        }
    }

    @Test func `direct entry resolves on selected local day not current day`() throws {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = try #require(TimeZone(identifier: "Asia/Tokyo"))
        let day = try #require(calendar.date(from: DateComponents(year: 2026, month: 12, day: 1)))
        let clock = try #require(WorktimeClockInput("09:30"))
        let result = try #require(clock.resolve(on: day, calendar: calendar))
        #expect(calendar.isDate(result, inSameDayAs: day))
        #expect(calendar.component(.hour, from: result) == 9)
        #expect(calendar.component(.minute, from: result) == 30)
    }

    @Test func `direct entry rejects missing and repeated daylight saving times`() throws {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = try #require(TimeZone(identifier: "America/New_York"))
        let spring = try #require(calendar.date(from: DateComponents(year: 2026, month: 3, day: 8)))
        let fall = try #require(calendar.date(from: DateComponents(year: 2026, month: 11, day: 1)))
        #expect(WorktimeClockInput("02:30")?.resolve(on: spring, calendar: calendar) == nil)
        #expect(WorktimeClockInput("01:30")?.resolve(on: fall, calendar: calendar) == nil)
        #expect(WorktimeClockInput("03:30")?.resolve(on: spring, calendar: calendar) != nil)
    }

    @Test func `boundary selection preserves original seconds and rejects over 24 hours`() {
        let original: Int64 = 3637
        #expect(WorktimeClockInput.offsetMinutes(from: original, to: Date(timeIntervalSince1970: 7200)) == 60)
        #expect(WorktimeClockInput.offsetMinutes(from: original, to: Date(timeIntervalSince1970: 0)) == -60)
        #expect(WorktimeClockInput.offsetMinutes(from: original, to: Date(timeIntervalSince1970: 90000)) == 1440)
        #expect(WorktimeClockInput.offsetMinutes(from: original, to: Date(timeIntervalSince1970: 90060)) == nil)
    }
}
