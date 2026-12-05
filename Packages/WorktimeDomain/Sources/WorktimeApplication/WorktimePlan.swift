import Foundation

/// A planning-only calendar. No schedule entry can create or alter recorded attendance.
package struct WorktimePlan: Codable, Equatable, Sendable {
    package enum Entry: Codable, Equatable, Sendable {
        case fixed(String)
        case holiday
        case leave
    }

    private var version = 1
    package private(set) var timeZoneID: String
    package private(set) var weekdays: [Int: Entry] = [:]
    package private(set) var overrides: [String: Entry] = [:]

    package init(timeZoneID: String) {
        self.timeZoneID = timeZoneID
    }

    package init?(encoded: String) {
        guard encoded.utf8.count <= 262_144,
              let decoded = try? JSONDecoder().decode(Self.self, from: Data(encoded.utf8)),
              decoded.version == 1, TimeZone(identifier: decoded.timeZoneID) != nil,
              decoded.weekdays.keys.allSatisfy({ (1 ... 7).contains($0) }),
              decoded.overrides.count <= 3660,
              decoded.overrides.keys.allSatisfy({ decoded.validDateKey($0) }),
              (Array(decoded.weekdays.values) + Array(decoded.overrides.values)).allSatisfy(Self.valid)
        else { return nil }
        self = decoded
    }

    package func encoded() throws -> String {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        let data = try encoder.encode(self)
        guard data.count <= 262_144, let result = String(bytes: data, encoding: .utf8) else {
            throw WorktimePlanError.invalidEntry
        }
        return result
    }

    package mutating func setWeekday(_ weekday: Int, entry: Entry?) throws {
        guard (1 ... 7).contains(weekday), entry.map(Self.valid) ?? true else {
            throw WorktimePlanError.invalidEntry
        }
        weekdays[weekday] = entry
    }

    package mutating func setOverride(on date: Date, entry: Entry?) throws {
        guard let key = dateKey(date), entry.map(Self.valid) ?? true,
              overrides[key] != nil || entry == nil || overrides.count < 3660
        else { throw WorktimePlanError.invalidEntry }
        overrides[key] = entry
    }

    package func entry(on date: Date) -> Entry? {
        guard let key = dateKey(date), let zone = TimeZone(identifier: timeZoneID) else { return nil }
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = zone
        return overrides[key] ?? weekdays[calendar.component(.weekday, from: date)]
    }

    private func dateKey(_ date: Date) -> String? {
        guard let zone = TimeZone(identifier: timeZoneID) else { return nil }
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = zone
        let components = calendar.dateComponents([.year, .month, .day], from: date)
        guard let year = components.year, let month = components.month, let day = components.day,
              (1900 ... 9999).contains(year)
        else { return nil }
        return String(format: "%04d-%02d-%02d", year, month, day)
    }

    private func validDateKey(_ key: String) -> Bool {
        let parts = key.split(separator: "-")
        guard parts.count == 3, let year = Int(parts[0]), let month = Int(parts[1]), let day = Int(parts[2]),
              let zone = TimeZone(identifier: timeZoneID)
        else { return false }
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = zone
        guard let date = calendar.date(from: DateComponents(year: year, month: month, day: day)) else {
            return false
        }
        return dateKey(date) == key
    }

    private static func valid(_ entry: Entry) -> Bool {
        if case let .fixed(encoded) = entry {
            return FixedWorktimeSchedulePreference(encoded: encoded) != nil
        }
        return true
    }
}

package enum WorktimePlanError: Error {
    case invalidEntry
}
