/// The desktop caller establishes maintenance and the exclusive owner lock
/// before entering. The commit callback revalidates them after cancellation.
/// Reload always discards the writable session, including uncertain outcomes.
package enum ManagedErasureMaintenance {
    package enum Outcome: Equatable {
        case committed, notificationNotSettled, notificationFailed, commitUncertain
    }

    @MainActor
    package static func execute(
        cancelNotifications: () async throws -> ReminderSyncResult,
        commit: () throws -> Void,
        reload: () -> Void
    ) async -> Outcome {
        defer { reload() }
        do {
            guard try await cancelNotifications() == .settled else {
                return .notificationNotSettled
            }
        } catch {
            return .notificationFailed
        }
        do {
            try commit()
            return .committed
        } catch {
            return .commitUncertain
        }
    }
}
