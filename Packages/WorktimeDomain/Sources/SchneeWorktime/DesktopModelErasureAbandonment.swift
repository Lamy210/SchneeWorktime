#if os(macOS)
    import WorktimeApplication
    import WorktimeStore

    extension DesktopModel {
        var canPreviewErasureAbandonment: Bool {
            canPreserveUnavailableDatabase && schemaTwoInspection == nil
        }

        var canConfirmErasureAbandonment: Bool {
            canPreviewErasureAbandonment && reminderCoordinator != nil &&
                !reminderRunning && !requestingReminderPermission
        }

        func previewErasureAbandonment() throws -> ManagedErasureAbandonmentPlan {
            guard canPreviewErasureAbandonment else {
                throw ManagedErasureAbandonmentError.notAbandonable
            }
            return try ManagedErasureAbandonment.preview(databaseURL: databaseURL(), now: Self.sample().wall)
        }

        func confirmErasureAbandonment(_ plan: ManagedErasureAbandonmentPlan, consent: String) {
            guard consent == "未確定の消去を取り消す", canConfirmErasureAbandonment,
                  let coordinator = reminderCoordinator
            else {
                schemaTwoResetNotice = "取消条件が変わりました。消去状態を再確認してください。"
                return
            }
            maintenanceInProgress = true
            reminderStateUntrusted = true
            clearBackupInspection()
            backupNotice = nil
            schemaTwoResetNotice = "所有通知の取消を確認中"
            Task {
                await finishErasureAbandonment(plan, consent: consent, coordinator: coordinator)
            }
        }

        private func finishErasureAbandonment(
            _ plan: ManagedErasureAbandonmentPlan, consent: String, coordinator: DesktopReminderCoordinator
        ) async {
            let outcome = await ManagedErasureMaintenance.execute(
                cancelNotifications: {
                    try await coordinator.reconcile(latest: { nil }, now: { try Self.sample().wall })
                }, commit: {
                    try abandonAfterNotificationStop(plan, consent: consent)
                }, reload: {
                    maintenanceInProgress = false
                    open(create: false)
                }
            )
            switch outcome {
            case .committed:
                schemaTwoResetNotice = schemaTwoInspection != nil
                    ? "未確定の消去計画を取り消しました。勤務記録と管理ファイルは保持されています。"
                    : "取消処理は終了しましたが再読込を確認できません。既存DBを確認してください。"
            case .notificationNotSettled, .notificationFailed:
                schemaTwoResetNotice = "通知の取消を確認できないため、消去計画は変更していません。"
            case .commitUncertain:
                schemaTwoResetNotice = "取消結果は未確認です。再操作せず消去状態と既存DBを確認してください。"
            }
        }

        private func abandonAfterNotificationStop(_ plan: ManagedErasureAbandonmentPlan, consent: String) throws {
            guard maintenanceInProgress, sessionLock != nil, !ready, controller == nil,
                  schemaTwoInspection == nil, schemaTwoWorkSession == nil, !schemaTwoWorkBusy,
                  !choosingBackupDestination, !reminderRunning, !requestingReminderPermission
            else { throw ManagedErasureAbandonmentError.staleConfirmation }
            try ManagedErasureAbandonment.abandon(
                plan, consent: consent, notificationsSettled: true, now: Self.sample().wall
            )
        }
    }
#endif
