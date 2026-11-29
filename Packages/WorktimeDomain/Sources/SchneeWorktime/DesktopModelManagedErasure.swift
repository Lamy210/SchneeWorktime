#if os(macOS)
    import WorktimeApplication

    extension DesktopModel {
        func previewManagedErasure() throws -> JournalV2ConfirmedManagedErasure {
            guard canPreviewSchemaTwoReset, let current = schemaTwoWorkSession else {
                throw JournalV2ConfirmedManagedErasureError.staleConfirmation
            }
            return try current.previewConfirmedManagedErasure(
                matching: current.workActionContext, sample: Self.sample()
            )
        }

        func canConfirmManagedErasure(_ confirmation: JournalV2ConfirmedManagedErasure) -> Bool {
            canPreviewSchemaTwoReset && schemaTwoActionContext == confirmation.context &&
                reminderCoordinator != nil && !reminderRunning && !requestingReminderPermission
        }

        func confirmManagedErasure(_ confirmation: JournalV2ConfirmedManagedErasure, consent: String) {
            guard consent == "全履歴削除", canConfirmManagedErasure(confirmation),
                  let coordinator = reminderCoordinator
            else {
                schemaTwoResetNotice = "確認または勤務記録が変わりました。削除せず再確認してください。"
                return
            }
            maintenanceInProgress = true
            reminderStateUntrusted = true
            clearBackupInspection()
            backupNotice = nil
            schemaTwoResetNotice = "所有通知の取消を確認中"
            Task {
                await finishManagedErasure(confirmation, consent: consent, coordinator: coordinator)
            }
        }

        private func finishManagedErasure(
            _ confirmation: JournalV2ConfirmedManagedErasure, consent: String,
            coordinator: DesktopReminderCoordinator
        ) async {
            let outcome = await ManagedErasureMaintenance.execute(
                cancelNotifications: {
                    try await coordinator.reconcile(latest: { nil }, now: { try Self.sample().wall })
                }, commit: {
                    try commitManagedErasureAfterNotificationStop(confirmation, consent: consent)
                }, reload: {
                    maintenanceInProgress = false
                    open(create: false)
                }
            )
            switch outcome {
            case .committed:
                schemaTwoResetNotice = schemaTwoInspection != nil
                    ? "登録済み管理ファイルとDBの論理消去が完了しました。外部ファイルは残ります。"
                    : "消去処理は終了しましたが再読込を確認できません。新規作成せず既存DBを確認してください。"
            case .notificationNotSettled, .notificationFailed:
                schemaTwoResetNotice = "通知の取消を確認できないため、全履歴消去を中止しました。"
            case .commitUncertain:
                schemaTwoResetNotice = "消去結果は未確認です。再操作せず、既存DBと消去状態を確認してください。"
            }
        }

        private func commitManagedErasureAfterNotificationStop(
            _ confirmation: JournalV2ConfirmedManagedErasure, consent: String
        ) throws {
            guard maintenanceInProgress, sessionLock != nil, !ready, controller == nil,
                  !schemaTwoWorkBusy, !choosingBackupDestination, !reminderRunning,
                  !requestingReminderPermission, schemaTwoInspection == nil,
                  var current = schemaTwoWorkSession, current.workActionContext == confirmation.context
            else { throw JournalV2ConfirmedManagedErasureError.staleConfirmation }
            try current.commitConfirmedManagedErasure(
                confirmation, consent: consent, notificationsSettled: true, sample: Self.sample()
            )
        }
    }
#endif
