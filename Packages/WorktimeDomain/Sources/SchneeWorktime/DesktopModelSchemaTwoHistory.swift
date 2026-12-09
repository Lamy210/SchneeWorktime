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
            do {
                let url = try databaseURL()
                let now = try Self.sample().wall
                let initial = try JournalV2ReadOnlyInspection(url: url, now: now)
                if let period {
                    let filtered = try JournalV2ReadOnlyInspection(url: url, now: now, period: period)
                    guard initial.matchesCommittedState(filtered) else { throw WorktimeHistoryError.stalePage }
                    schemaTwoInspection = initial
                    return filtered
                }
                schemaTwoInspection = initial
                return initial
            } catch {
                schemaTwoInspection = nil
                throw error
            }
        }

        /// A failed export can be a destination error rather than a stale source.
        /// Recheck the shared read-only source before retaining its display.
        func invalidateUnverifiedSchemaTwoInspection() {
            guard let inspection = schemaTwoInspection, schemaTwoWorkSession == nil else { return }
            do {
                try inspection.validateCurrent(url: databaseURL(), now: Self.sample().wall)
            } catch {
                schemaTwoInspection = nil
            }
        }

        /// Every page performs a strict SQLite read-only Journal replay.
        /// An external checkpoint-only change also invalidates the displayed page.
        func schemaTwoHistoryPage(
            offset: Int, previous: JournalV2ReadOnlyInspection
        ) throws -> JournalV2ReadOnlyInspection {
            guard schemaTwoReadOnlyHistoryAvailable,
                  let displayed = schemaTwoInspection,
                  displayed.matchesCommittedState(previous)
            else { throw WorktimeHistoryError.stalePage }
            do {
                return try JournalV2ReadOnlyInspection(
                    url: databaseURL(), now: Self.sample().wall, offset: offset, previous: previous,
                    period: previous.history.period
                )
            } catch {
                schemaTwoInspection = nil
                throw error
            }
        }
    }
#endif
