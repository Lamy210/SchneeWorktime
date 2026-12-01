import Foundation

/// UI-only 24-hour clock entry. It never changes the persisted work record.
package struct WorktimeClockInput: Equatable, Sendable {
    package let hour: Int
    package let minute: Int

    package init?(_ text: String) {
        let value = text.trimmingCharacters(in: .whitespacesAndNewlines)
        let digits = value.replacingOccurrences(of: ":", with: "")
        guard value.count == 4 || (value.count == 5 && value[value.index(value.startIndex, offsetBy: 2)] == ":"),
              digits.count == 4, digits.utf8.allSatisfy({ (48 ... 57).contains($0) }),
              let hour = Int(digits.prefix(2)), let minute = Int(digits.suffix(2)),
              (0 ... 23).contains(hour), (0 ... 59).contains(minute)
        else { return nil }
        self.hour = hour
        self.minute = minute
    }

    package var formatted: String {
        String(format: "%02d:%02d", hour, minute)
    }

    /// Never silently normalize nonexistent or repeated local wall times.
    package func resolve(on day: Date, calendar: Calendar) -> Date? {
        let start = calendar.startOfDay(for: day)
        guard let anchor = calendar.date(byAdding: .second, value: -1, to: start) else { return nil }
        let components = DateComponents(hour: hour, minute: minute, second: 0)
        let first = calendar.nextDate(
            after: anchor, matching: components, matchingPolicy: .strict, repeatedTimePolicy: .first
        )
        let last = calendar.nextDate(
            after: anchor, matching: components, matchingPolicy: .strict, repeatedTimePolicy: .last
        )
        guard let first, first == last, calendar.isDate(first, inSameDayAs: day) else { return nil }
        return first
    }

    /// Boundary corrections preserve the original second and existing ±24h validation.
    package static func offsetMinutes(from original: Int64, to selected: Date) -> Int64? {
        guard let minute = Int64(exactly: (selected.timeIntervalSince1970 / 60).rounded(.down)),
              let from = Int64(exactly: (Double(original) / 60).rounded(.down))
        else { return nil }
        let (difference, overflow) = minute.subtractingReportingOverflow(from)
        guard !overflow, (-1440 ... 1440).contains(difference) else { return nil }
        return difference
    }
}
