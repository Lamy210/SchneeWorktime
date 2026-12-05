import Foundation

/// The period's actual civil days, including days without completed records.
/// Calendar arithmetic (not fixed 86400-second increments) handles DST.
public struct WorktimeCalendarDay: Identifiable, Equatable, Sendable {
    public let id: Int64
    public let dayNumber: Int
    public let weekday: Int
    public let summary: WorktimeDailySummary?
    public let isFuture: Bool

    public static func month(_ value: WorktimeSummary) throws -> [Self] {
        guard value.period.unit == .month, let zone = TimeZone(identifier: value.period.timeZoneID) else {
            throw WorktimeSummaryError.invalidPeriod
        }
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = zone
        let records = Dictionary(uniqueKeysWithValues: value.daily.map { ($0.id, $0) })
        var cursor = value.period.start
        var result: [Self] = []
        while cursor < value.period.end {
            let date = Date(timeIntervalSince1970: Double(cursor))
            result.append(Self(
                id: cursor, dayNumber: calendar.component(.day, from: date),
                weekday: calendar.component(.weekday, from: date),
                summary: records[cursor], isFuture: cursor > value.loadedAt
            ))
            guard result.count <= 31, let next = calendar.date(byAdding: .day, value: 1, to: date),
                  let instant = Int64(exactly: calendar.startOfDay(for: next).timeIntervalSince1970),
                  instant > cursor
            else { throw WorktimeSummaryError.invalidPeriod }
            cursor = instant
        }
        return result
    }
}
