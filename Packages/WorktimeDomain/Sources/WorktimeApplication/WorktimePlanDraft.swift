import WorktimeDomain

/// Shared validation for direct schedule edits. Never modifies the default schedule.
package enum WorktimePlanDraft {
    package static func preference(
        start: String, end: String, rest: String, nextDay: Bool, occurrence: String
    ) -> FixedWorktimeSchedulePreference? {
        guard let minutes = Int(rest),
              let schedule = FixedWorktimeSchedule(
                  start: start, end: end, endsNextDay: nextDay, restMinutes: minutes
              ),
              NextDaySettings.targetRange.contains(schedule.targetMinutes),
              NextDaySettings.restRange.contains(schedule.restMinutes)
        else { return nil }
        let repeated: RepeatedWallTime?
        switch occurrence {
        case "unset": repeated = nil
        case "earlier": repeated = .earlier
        case "later": repeated = .later
        default: return nil
        }
        return FixedWorktimeSchedulePreference(schedule: schedule, repeatedTime: repeated)
    }
}
