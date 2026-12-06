import Foundation

/// A displayed summary is usable only for its selected civil period and timezone.
package enum WorktimeSummarySelection {
    package static func matches(
        period: WorktimeSummaryPeriod, date: Date, unit: WorktimeSummaryUnit, timeZoneID: String
    ) -> Bool {
        guard let instant = Int64(exactly: date.timeIntervalSince1970.rounded(.down)),
              let selected = try? WorktimeSummaryPeriod(containing: instant, unit: unit, timeZoneID: timeZoneID)
        else { return false }
        return selected == period
    }
}
