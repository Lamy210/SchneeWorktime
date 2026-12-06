import WorktimeStore

public extension JournalV2WorktimeController {
    /// Filter the complete validated catalog before paging, not just the most recent 30 rows.
    func searchHistory(
        period: WorktimeSummaryPeriod, now: Int64, offset: Int = 0, previous: WorktimeHistory? = nil
    ) throws -> WorktimeHistory {
        let stored = try repository.revalidate(session, now: now)
        if let previous {
            guard previous.version == stored.version, previous.period == period else {
                throw WorktimeHistoryError.stalePage
            }
        } else if offset != 0 {
            throw WorktimeHistoryError.stalePage
        }
        return try WorktimeHistory(
            catalog: stored.catalog, version: stored.version, now: now, offset: offset, period: period
        )
    }
}
