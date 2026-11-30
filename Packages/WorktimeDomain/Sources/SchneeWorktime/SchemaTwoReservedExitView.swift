#if os(macOS)
    import Foundation
    import SwiftUI
    import WorktimeApplication

    @MainActor
    struct SchemaTwoReservedExitView: View {
        @ObservedObject var model: DesktopModel
        @State private var pending: JournalV2ReadOnlyInspection?

        var body: some View {
            if let snapshot = model.schemaTwoInspection, let start = snapshot.reservedExitStart {
                DisclosureGroup("容量不足時の明示退勤") {
                    Text("最後の観測以降を未確認区間として保存し、表示時刻で退勤します。").font(.caption)
                    Text("未確認区間：\(label(start)) 〜 \(label(snapshot.loadedAt))").font(.caption)
                    if let pending, let from = pending.reservedExitStart {
                        Text("確定対象：\(label(from)) 〜 \(label(pending.loadedAt))").font(.caption)
                        Button("未確認区間と退勤を確定") {
                            model.confirmReservedExit(pending)
                            self.pending = nil
                        }
                        Button("キャンセル") { self.pending = nil }
                    } else {
                        Button("退勤内容を確認") { pending = snapshot }
                    }
                }
                .disabled(!model.canConfirmReservedExit)
                .onChange(of: snapshot.loadedAt) { _, _ in pending = nil }
                .onChange(of: snapshot.version) { _, _ in pending = nil }
            }
        }

        private func label(_ instant: Int64) -> String {
            Date(timeIntervalSince1970: Double(instant))
                .formatted(.dateTime.year().month().day().hour().minute().second())
        }
    }

    extension DesktopModel {
        var canConfirmReservedExit: Bool {
            sessionLock != nil && !ready && controller == nil && schemaTwoWorkSession == nil &&
                schemaTwoInspection?.reservedExitStart != nil && !maintenanceInProgress &&
                !schemaTwoWorkBusy && !choosingBackupDestination && !reminderRunning &&
                !requestingReminderPermission && reminderCoordinator != nil
        }

        func confirmReservedExit(_ snapshot: JournalV2ReadOnlyInspection) {
            guard canConfirmReservedExit, let coordinator = reminderCoordinator else { return }
            maintenanceInProgress = true
            reminderStateUntrusted = true
            Task {
                await finishReservedExit(snapshot, coordinator: coordinator)
            }
        }

        private func finishReservedExit(
            _ snapshot: JournalV2ReadOnlyInspection, coordinator: DesktopReminderCoordinator
        ) async {
            let outcome = await ManagedErasureMaintenance.execute(
                cancelNotifications: {
                    try await coordinator.reconcile(latest: { nil }, now: { try Self.sample().wall })
                }, commit: {
                    guard maintenanceInProgress, sessionLock != nil, !ready, controller == nil,
                          schemaTwoWorkSession == nil, !schemaTwoWorkBusy, !choosingBackupDestination,
                          !reminderRunning, !requestingReminderPermission,
                          schemaTwoInspection?.version == snapshot.version
                    else { throw JournalV2ReadOnlyActivationError.staleSnapshot }
                    try snapshot.commitReservedExit(
                        url: databaseURL(), now: Self.sample().wall, consent: true, notificationsSettled: true
                    )
                }, reload: {
                    maintenanceInProgress = false
                    open(create: false)
                }
            )
            switch outcome {
            case .committed:
                schemaTwoWorkNotice = schemaTwoInspection?.activeDay == nil && schemaTwoInspection != nil
                    ? "未確認区間と退勤を保存しました。未確認時間は実働として確定していません。"
                    : "保存後の確認ができません。再操作せず再読込してください。"
            case .notificationNotSettled, .notificationFailed:
                schemaTwoWorkNotice = "通知停止を確認できないため、退勤を保存していません。"
            case .commitUncertain:
                schemaTwoWorkNotice = "保存結果を確認できません。再操作せず再読込してください。"
            }
        }
    }
#endif
