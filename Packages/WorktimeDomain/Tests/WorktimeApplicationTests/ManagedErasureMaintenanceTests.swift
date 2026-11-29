import Testing
@testable import WorktimeApplication

@MainActor
struct ManagedErasureMaintenanceTests {
    private enum Failure: Error {
        case injected
    }

    @Test(arguments: [ReminderSyncResult.busy, .superseded, .cancellationPending, .permissionUnavailable])
    func `unsettled notifications never call commit and reload once`(result: ReminderSyncResult) async {
        var events: [String] = []
        let outcome = await ManagedErasureMaintenance.execute(
            cancelNotifications: {
                events.append("cancel")
                return result
            }, commit: {
                events.append("commit")
            }, reload: {
                events.append("reload")
            }
        )
        #expect(outcome == .notificationNotSettled)
        #expect(events == ["cancel", "reload"])
    }

    @Test func `notification error reloads without touching the journal`() async {
        var events: [String] = []
        let outcome = await ManagedErasureMaintenance.execute(
            cancelNotifications: {
                events.append("cancel")
                throw Failure.injected
            }, commit: {
                events.append("commit")
            }, reload: {
                events.append("reload")
            }
        )
        #expect(outcome == .notificationFailed)
        #expect(events == ["cancel", "reload"])
    }

    @Test(arguments: [false, true])
    func `settled cancellation commits once then reloads even on uncertain failure`(fail: Bool) async {
        var events: [String] = []
        let outcome = await ManagedErasureMaintenance.execute(
            cancelNotifications: {
                events.append("cancel")
                return .settled
            }, commit: {
                events.append("commit")
                if fail {
                    throw Failure.injected
                }
            }, reload: {
                events.append("reload")
            }
        )
        #expect(outcome == (fail ? .commitUncertain : .committed))
        #expect(events == ["cancel", "commit", "reload"])
    }
}
