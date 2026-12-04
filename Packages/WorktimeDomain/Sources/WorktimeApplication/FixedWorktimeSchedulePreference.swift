import WorktimeDomain

/// One versioned preference value; empty storage means manual/flexible settings.
package struct FixedWorktimeSchedulePreference: Equatable, Sendable {
    package let schedule: FixedWorktimeSchedule
    package let repeatedTime: RepeatedWallTime?

    package init(schedule: FixedWorktimeSchedule, repeatedTime: RepeatedWallTime? = nil) {
        self.schedule = schedule
        self.repeatedTime = repeatedTime
    }

    package init?(encoded: String) {
        let fields = encoded.split(separator: "|", omittingEmptySubsequences: false)
        guard fields.count == 6, fields[0] == "1", fields[3] == "0" || fields[3] == "1",
              let rest = Int(fields[4]), let schedule = FixedWorktimeSchedule(
                  start: String(fields[1]), end: String(fields[2]),
                  endsNextDay: fields[3] == "1", restMinutes: rest
              )
        else { return nil }
        let repeated: RepeatedWallTime?
        switch fields[5] {
        case "unset": repeated = nil
        case "earlier": repeated = .earlier
        case "later": repeated = .later
        default: return nil
        }
        self.init(schedule: schedule, repeatedTime: repeated)
    }

    package var encoded: String {
        let occurrence = switch repeatedTime {
        case .earlier: "earlier"
        case .later: "later"
        case nil: "unset"
        }
        return ["1", schedule.start.formatted, schedule.end.formatted,
                schedule.endsNextDay ? "1" : "0", String(schedule.restMinutes), occurrence].joined(separator: "|")
    }

    package func referenceWallTime() throws -> ReferenceWallTime {
        try schedule.referenceWallTime(repeatedTime: repeatedTime)
    }
}
