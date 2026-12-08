import Foundation
import WorktimeDomain
import WorktimeStore

public enum WorktimeCalendarExportError: Error, Equatable {
    case invalidDate, emptyPeriod, tooManyEvents, stalePreview, invalidDestination
}

/// Explicit local calendar export, not payroll or a calendar synchronization service.
/// Only completed workday spans are exported; breaks, notes and uncertainty are not reclassified.
public struct WorktimeCalendarExport {
    public let period: WorktimeSummaryPeriod
    public let eventCount: Int
    public let loadedAt: Int64
    private let source: JournalV2Session
    private let bytes: Data

    public init(url: URL, now: Int64, period: WorktimeSummaryPeriod) throws {
        try Self.requireNoPendingErasure(url)
        let current = try JournalV2Repository.inspectReadOnly(url: url, now: now)
        try Self.requireNoPendingErasure(url)
        let selected = try Self.encode(catalog: current.catalog, period: period, now: now)
        self.period = period
        eventCount = selected.count
        loadedAt = now
        source = current
        bytes = selected.data
    }

    /// Caller holds the app owner lock. Never creates or updates the live database.
    public func write(from url: URL, to destination: URL, now: Int64) throws {
        let root = url.resolvingSymlinksInPath().deletingLastPathComponent().pathComponents
        let parent = destination.deletingLastPathComponent().resolvingSymlinksInPath().pathComponents
        guard url.isFileURL, destination.isFileURL, destination.pathExtension == "ics",
              !parent.starts(with: root)
        else { throw WorktimeCalendarExportError.invalidDestination }
        guard now >= loadedAt else { throw WorktimeCalendarExportError.stalePreview }
        try Self.requireNoPendingErasure(url)
        _ = try JournalV2Repository.revalidateReadOnly(url: url, now: now, matching: source)
        try Self.requireNoPendingErasure(url)
        try BackupFile.publishVerified(bytes, to: destination)
    }

    private static func requireNoPendingErasure(_ url: URL) throws {
        guard try !ManagedHistoryStartupFence.hasPending(in: url.deletingLastPathComponent()) else {
            throw WorktimeCalendarExportError.stalePreview
        }
    }

    private static func encode(
        catalog: WorkdayCatalog, period: WorktimeSummaryPeriod, now: Int64
    ) throws -> (count: Int, data: Data) {
        let formatter = DateFormatter()
        formatter.calendar = Calendar(identifier: .gregorian)
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = TimeZone(secondsFromGMT: 0)
        formatter.dateFormat = "yyyyMMdd'T'HHmmss'Z'"
        let stamp = try date(now, formatter: formatter)
        var lines = ["BEGIN:VCALENDAR", "VERSION:2.0", "PRODID:-//SchneeWorktime//Attendance Span//EN",
                     "CALSCALE:GREGORIAN"]
        var count = 0
        for day in catalog.days where day.state == .ended {
            guard let start = day.intervals.first?.start, let end = day.intervals.last?.end else {
                throw WorktimeCalendarExportError.invalidDate
            }
            guard period.start <= start, start < period.end else { continue }
            guard start < end, end <= now else { throw WorktimeCalendarExportError.invalidDate }
            count += 1
            guard count <= 10000 else { throw WorktimeCalendarExportError.tooManyEvents }
            let startedAt = try date(start, formatter: formatter)
            let endedAt = try date(end, formatter: formatter)
            lines += [
                "BEGIN:VEVENT",
                "UID:\(day.id.uuidString.lowercased())@schneeworktime.local",
                "DTSTAMP:\(stamp)",
                "DTSTART:\(startedAt)",
                "DTEND:\(endedAt)",
                "SUMMARY:勤務記録（始業〜退勤）",
                "DESCRIPTION:Clock-in to clock-out span. Not net work time.",
                "CLASS:PRIVATE",
                "TRANSP:TRANSPARENT",
                "END:VEVENT"
            ]
        }
        guard count > 0 else { throw WorktimeCalendarExportError.emptyPeriod }
        lines.append("END:VCALENDAR")
        return (count, Data((lines.joined(separator: "\r\n") + "\r\n").utf8))
    }

    private static func date(_ instant: Int64, formatter: DateFormatter) throws -> String {
        guard (-2_208_988_800 ... 253_402_300_799).contains(instant) else {
            throw WorktimeCalendarExportError.invalidDate
        }
        return formatter.string(from: Date(timeIntervalSince1970: Double(instant)))
    }
}
