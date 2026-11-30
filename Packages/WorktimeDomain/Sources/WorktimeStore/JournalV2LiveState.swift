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
