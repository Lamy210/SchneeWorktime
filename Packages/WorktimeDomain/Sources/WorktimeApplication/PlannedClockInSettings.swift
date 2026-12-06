import Foundation
import WorktimeDomain

package enum PlannedClockInSettings {
    /// Resolve using the plan's calendar, not the device's current calendar.
    /// A holiday or leave is a plan, never evidence of absence or a prohibition on working.
    package static func resolve(encoded: String, at instant: Int64) throws -> JournalV2ClockInSettings? {
        guard !encoded.isEmpty else { return nil }
        guard let plan = WorktimePlan(encoded: encoded) else { throw WorktimePlanError.invalidEntry }
        let date = Date(timeIntervalSince1970: Double(instant))
        guard case let .fixed(raw) = plan.entry(on: date) else { return nil }
        guard let fixed = FixedWorktimeSchedulePreference(encoded: raw) else {
            throw WorktimePlanError.invalidEntry
        }
        return try JournalV2ClockInSettings(
            profile: fixed.schedule.profile(), timeZoneID: plan.timeZoneID, wallTime: fixed.referenceWallTime()
        )
    }
}
