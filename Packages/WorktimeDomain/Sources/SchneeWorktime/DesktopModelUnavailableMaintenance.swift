#if os(macOS)
    import Foundation

    extension DesktopModel {
        /// Called only after the synchronous destination picker and gate recheck.
        /// Keep the owner lock and maintenance gate for the entire I/O operation.
        func runUnavailableMaintenance(
            failure: String, operation: @escaping @Sendable () throws -> String
        ) {
            guard sessionLock != nil, !ready, controller == nil, schemaTwoWorkSession == nil,
                  schemaTwoInspection == nil, !schemaTwoWorkBusy, !maintenanceInProgress,
                  choosingBackupDestination
            else { return }
            maintenanceInProgress = true
            backupNotice = nil
            Task {
                defer {
                    maintenanceInProgress = false
                    queueReminders(force: true)
                }
                do {
                    let result = try await Task.detached(priority: .userInitiated) {
                        try operation()
                    }.value
                    backupNotice = result
                } catch {
                    backupNotice = failure
                }
            }
        }
    }
#endif
