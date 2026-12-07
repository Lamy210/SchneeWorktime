#if os(macOS)
    import Foundation
    import WorktimeApplication

    extension DesktopModel {
        var schemaTwoReadOnlyHistoryAvailable: Bool {
            !ready && controller == nil && schemaTwoWorkSession == nil && sessionLock != nil &&
                schemaTwoInspection != nil && !maintenanceInProgress && !schemaTwoWorkBusy &&
                !choosingBackupDestination
        }

        /// Refresh the read-only snapshot without activating observations or changing notifications.
        func refreshSchemaTwoReadOnlyHistory(
            period: WorktimeSummaryPeriod? = nil
        ) throws -> JournalV2ReadOnlyInspection {
            guard schemaTwoReadOnlyHistoryAvailable else { throw WorktimeHistoryError.stalePage }
            let snapshot = try JournalV2ReadOnlyInspection(
                url: databaseURL(), now: Self.sample().wall, period: period
            )
            schemaTwoInspection = snapshot
            return snapshot
        }

        /// Every page performs a strict SQLite read-only Journal replay.
        /// An external checkpoint-only change also invalidates the displayed page.
        func schemaTwoHistoryPage(
            offset: Int, previous: JournalV2ReadOnlyInspection
        ) throws -> JournalV2ReadOnlyInspection {
            guard schemaTwoReadOnlyHistoryAvailable,
                  let displayed = schemaTwoInspection,
                  displayed.version == previous.version,
                  displayed.lastObservedAt == previous.lastObservedAt
            else { throw WorktimeHistoryError.stalePage }
            return try JournalV2ReadOnlyInspection(
                url: databaseURL(), now: Self.sample().wall, offset: offset, previous: previous,
                period: previous.history.period
            )
        }
    }
#endif
