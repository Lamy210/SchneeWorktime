import Testing
@testable import WorktimeApplication

struct WorktimePlanDraftTests {
    @Test func `direct editor normalizes fullwidth time and preserves overnight occurrence`() throws {
        let value = try #require(WorktimePlanDraft.preference(
            start: "２２００", end: "６００", rest: "45", nextDay: true, occurrence: "later"
        ))
        #expect(value.encoded == "1|22:00|06:00|1|45|later")
        #expect(value.schedule.targetMinutes == 435)
    }

    @Test func `invalid rest time and occurrence are rejected`() {
        #expect(WorktimePlanDraft.preference(
            start: "24:00", end: "18:00", rest: "60", nextDay: false, occurrence: "unset"
        ) == nil)
        #expect(WorktimePlanDraft.preference(
            start: "10:00", end: "18:00", rest: "480", nextDay: false, occurrence: "unset"
        ) == nil)
        #expect(WorktimePlanDraft.preference(
            start: "10:00", end: "18:00", rest: "60", nextDay: false, occurrence: "invalid"
        ) == nil)
    }
}
