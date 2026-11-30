import WorktimeDomain

/// Fresh-install schema-2 state. This is not an adapter for existing schema-1 files.
struct JournalV2LiveState {
    let version: StoreVersion
    let rows: [JournalEventRow]
    let catalog: WorkdayCatalog
    /// Absence of a marker is unknown observation status, never proof of worked time.
    let checkpoint: ObservationCheckpoint?
}

enum JournalV2LiveWriteError: Error, Equatable {
    case committedButUnverified(StoreVersion)
}

extension JournalV2LiveState {
    var reservedExitStart: Int64? {
        guard let day = catalog.days.last, day.state == .working,
              let interval = day.intervals.last
        else { return nil }
        return max(interval.start, checkpoint?.observedAt ?? interval.start)
    }

    func validateReservedExit(_ event: JournalEvent, observedAt: Int64?, capacity: JournalCapacity) throws {
        guard case let .unobservedClockOut(dayID, start, _) = event.action else { return }
        guard capacity.isExitReserve, catalog.activeID == dayID,
              reservedExitStart == start, observedAt == nil
        else { throw CatalogPersistenceError.reservedExitCapacity }
    }
}
