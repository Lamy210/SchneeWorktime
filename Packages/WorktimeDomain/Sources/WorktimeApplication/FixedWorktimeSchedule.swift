import WorktimeDomain

/// Nominal scheduled wall-clock minutes, not actual elapsed attendance.
/// A DST transition changes elapsed time, never the configured nominal target.
package struct FixedWorktimeSchedule: Equatable, Sendable {
    package let start: WorktimeClockInput
    package let end: WorktimeClockInput
    package let endsNextDay: Bool
    package let restMinutes: Int
    package let grossMinutes: Int
    package let targetMinutes: Int

    package init?(start: String, end: String, endsNextDay: Bool, restMinutes: Int) {
        guard let startClock = WorktimeClockInput(start), let endClock = WorktimeClockInput(end) else { return nil }
        let first = startClock.hour * 60 + startClock.minute
        let last = endClock.hour * 60 + endClock.minute + (endsNextDay ? 1440 : 0)
        let gross = last - first
        guard (1 ... 1440).contains(gross), restMinutes >= 0, restMinutes < gross else { return nil }
        self.start = startClock
        self.end = endClock
        self.endsNextDay = endsNextDay
        self.restMinutes = restMinutes
        grossMinutes = gross
        targetMinutes = gross - restMinutes
    }

    /// Capture the profile only at explicit clock-in using existing reference resolution.
    package func profile() throws -> WorkdayProfile {
        try WorkdayProfile(target: Int64(targetMinutes) * 60, expectedRest: Int64(restMinutes) * 60)
    }

    package func referenceWallTime(repeatedTime: RepeatedWallTime? = nil) throws -> ReferenceWallTime {
        try ReferenceWallTime(hour: end.hour, minute: end.minute,
                              dayOffset: endsNextDay ? 1 : 0, repeatedTime: repeatedTime)
    }
}
