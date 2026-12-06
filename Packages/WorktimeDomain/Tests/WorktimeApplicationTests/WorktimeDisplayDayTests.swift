import Foundation
import Testing
@testable import WorktimeApplication
import WorktimeDomain

struct WorktimeDisplayDayTests {
    @Test func `previous ended shift is distinguished but an overnight active shift remains active`() throws {
        let zone = try #require(TimeZone(identifier: "UTC"))
        var catalog = WorkdayCatalog()
        let id = UUID()
        try catalog.apply(
            .clockIn(id: id, profile: WorkdayProfile()), at: 100, now: 100, expectedRevision: 0
        )
        let next = Date(timeIntervalSince1970: 86500)
        let active = try #require(catalog.days.last)
        #expect(!WorktimeDisplayDay.isPreviousEndedDay(active, now: next, fallbackZone: zone))
        try catalog.apply(.clockOut(confirmBreak: false), at: 200, now: 200, expectedRevision: 1)
        let ended = try #require(catalog.days.last)
        #expect(WorktimeDisplayDay.isPreviousEndedDay(ended, now: next, fallbackZone: zone))
        #expect(!WorktimeDisplayDay.isPreviousEndedDay(
            ended, now: Date(timeIntervalSince1970: 300), fallbackZone: zone
        ))
    }
}
