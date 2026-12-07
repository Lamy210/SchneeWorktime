import Foundation
import WorktimeDomain
import WorktimeStore

public enum JournalV2ReadOnlyActivationError: Error, Equatable {
    case staleSnapshot
}

/// Validated, immutable snapshot for the limited schema-2 desktop history screen.
/// It does not start a work interval, recover gaps, save a checkpoint or schedule notifications.
public struct JournalV2ReadOnlyInspection {
    public let version: StoreVersion
    public let loadedAt: Int64
    public let workdays: Int
    public let endedDays: Int
    public let corrections: Int
    public let activeDay: Workday?
    public let lastObservedAt: Int64?
    public let history: WorktimeHistory

    private let source: JournalV2Session

    public init(
        url: URL, now: Int64, offset: Int = 0, previous: JournalV2ReadOnlyInspection? = nil,
        period: WorktimeSummaryPeriod? = nil
    ) throws {
        let current = try JournalV2Repository.inspectReadOnly(url: url, now: now)
        if let previous {
            guard previous.history.period == period,
                  JournalV2Repository.sameCommittedState(previous.source, current)
            else {
                throw WorktimeHistoryError.stalePage
            }
        } else if offset != 0 {
            throw WorktimeHistoryError.stalePage
        }
        source = current
        version = current.version
        loadedAt = now
        workdays = current.catalog.days.count
        endedDays = current.catalog.days.filter { $0.state == .ended }.count
        corrections = WorktimeCorrectionCounts(catalog: current.catalog).total
        activeDay = current.catalog.days.last.flatMap { $0.state == .ended ? nil : $0 }
        lastObservedAt = current.checkpoint?.observedAt
        history = try WorktimeHistory(
            catalog: current.catalog, version: current.version, now: now, offset: offset, period: period
        )
    }

    public func matchesCommittedState(_ other: Self) -> Bool {
        JournalV2Repository.sameCommittedState(source, other.source)
    }

    /// Fixed end time from the displayed read-only snapshot. No automatic clock-out.
    package var reservedExitStart: Int64? {
        guard let start = source.reservedExitStart, start < loadedAt else { return nil }
        return start
    }

    package func commitReservedExit(url: URL, now: Int64, consent: Bool, notificationsSettled: Bool) throws {
        guard consent, notificationsSettled, reservedExitStart != nil, now >= loadedAt,
              try !ManagedHistoryStartupFence.hasPending(in: url.deletingLastPathComponent())
        else { throw JournalV2ReadOnlyActivationError.staleSnapshot }
        try validateCurrent(url: url, now: now)
        let repository = try JournalV2Repository(url: url)
        _ = try repository.closeUnobservedWorkday(at: loadedAt, now: now, matching: source)
    }

    /// Validate every persisted event and the checkpoint before enabling a
    /// new writable controller. No recovery or DB mutation occurs here.
    public func validateCurrent(url: URL, now: Int64) throws {
        _ = try JournalV2Repository.revalidateReadOnly(url: url, now: now, matching: source)
    }

    /// A backup from a read-only preview cannot advance the clock, append
    /// attendance or silently restore an unobserved interval.
    public func writeBackup(from url: URL, to destination: URL, now: Int64) throws {
        try JournalV2Repository.writeReadOnlyBackup(
            from: url, to: destination, now: now, matching: source
        )
    }

    /// The initial writable session compares the complete saved Journal and
    /// checkpoint before performing any crash-gap recovery or observation write.
    public func openWorkSession(url: URL, sample: ClockSample) throws -> JournalV2WorktimeController {
        try JournalV2WorktimeController(
            url: url, expectedReadOnly: source, sample: sample
        )
    }
}
