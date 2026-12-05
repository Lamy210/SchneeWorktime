import Foundation
import WorktimeDomain

/// Display only. Never modifies catalog state or implicitly closes a previous-day active shift.
package enum WorktimeDisplayDay {
    package static func isPreviousEndedDay(_ day: Workday, now: Date, fallbackZone: TimeZone = .current) -> Bool {
        guard day.state == .ended, let end = day.intervals.last?.end else { return false }
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = day.profile.reference.flatMap { TimeZone(identifier: $0.timeZoneID) } ?? fallbackZone
        let ended = Date(timeIntervalSince1970: Double(end))
        return calendar.startOfDay(for: ended) < calendar.startOfDay(for: now)
    }
}
