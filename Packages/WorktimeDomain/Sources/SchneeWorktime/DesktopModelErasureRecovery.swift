#if os(macOS)
    import WorktimeApplication
    import WorktimeStore

    extension DesktopModel {
        var canPreviewErasureRecovery: Bool {
            canPreserveUnavailableDatabase && schemaTwoInspection == nil
        }

        var canConfirmErasureRecovery: Bool {
            canPreviewErasureRecovery && reminderCoordinator != nil &&
                !reminderRunning && !requestingReminderPermission
        }

        func previewErasureRecovery() throws -> ManagedErasureRecoveryPlan {
            guard canPreviewErasureRecovery else { throw ManagedErasureRecoveryError.notResumable }
            return try ManagedErasureRecovery.preview(databaseURL: databaseURL(), now: Self.sample().wall)
        }

        func confirmErasureRecovery(_ plan: ManagedErasureRecoveryPlan, consent: String) {
            guard consent == "全履歴削除を再開", canConfirmErasureRecovery,
                  let coordinator = reminderCoordinator
            else {
                schemaTwoResetNotice = "再開条件が変わりました。消去状態を再確認してください。"
                return
            }
            maintenanceInProgress = true
            reminderStateUntrusted = true
            clearBackupInspection()
            backupNotice = nil
            schemaTwoResetNotice = "所有通知の取消を確認中"
            Task {
                await finishErasureRecovery(plan, consent: consent, coordinator: coordinator)
            }
        }

        private func finishErasureRecovery(
            _ plan: ManagedErasureRecoveryPlan, consent: String, coordinator: DesktopReminderCoordinator
        ) async {
            let outcome = await ManagedErasureMaintenance.execute(
                cancelNotifications: {
                    try await coordinator.reconcile(latest: { nil }, now: { try Self.sample().wall })
                }, commit: {
                    try resumeAfterNotificationStop(plan, consent: consent)
                }, reload: {
                    maintenanceInProgress = false
                    open(create: false)
                }
            )
            switch outcome {
            case .committed:
                schemaTwoResetNotice = schemaTwoInspection != nil
                    ? "登録済み管理ファイルの消去と完了処理を確認しました。外部コピーは残ります。"
                    : "完了処理後の再読込を確認できません。新規作成せず既存DBを確認してください。"
            case .notificationNotSettled, .notificationFailed:
                schemaTwoResetNotice = "通知の取消を確認できないため、消去を再開していません。"
            case .commitUncertain:
                schemaTwoResetNotice = "再開結果は未確認です。再操作せず消去状態と既存DBを確認してください。"
            }
        }

        private func resumeAfterNotificationStop(_ plan: ManagedErasureRecoveryPlan, consent: String) throws {
            guard maintenanceInProgress, sessionLock != nil, !ready, controller == nil,
                  schemaTwoInspection == nil, schemaTwoWorkSession == nil, !schemaTwoWorkBusy,
                  !choosingBackupDestination, !reminderRunning, !requestingReminderPermission
            else { throw ManagedErasureRecoveryError.staleConfirmation }
            try ManagedErasureRecovery.resume(
                plan, consent: consent, notificationsSettled: true, now: Self.sample().wall
            )
        }
    }
#endif
