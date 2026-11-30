#if os(macOS)
    import SwiftUI
    import WorktimeApplication
    import WorktimeDomain

    @MainActor
    struct SchemaTwoFutureRestView: View {
        @ObservedObject var model: DesktopModel
        let day: Workday
        @State private var minutes = 30

        var body: some View {
            DisclosureGroup("当日の残り休憩予定") {
                Text("保存時点からの残り予定です。実績は変更しません。").font(.caption)
                Stepper("残り予定：\(minutes)分", value: $minutes, in: NextDaySettings.restRange)
                Button("残り休憩予定を保存") { save(minutes) }
                Button("標準休憩予定に戻す") { save(nil) }
                    .disabled(day.futureRestPlan == nil)
            }
            .disabled(model.maintenanceInProgress || model.choosingBackupDestination || model.schemaTwoWorkBusy)
            .onChange(of: day) { _, _ in minutes = 30 }
        }

        private func save(_ value: Int?) {
            model.setSchemaTwoFutureRest(minutes: value, expectedDay: day)
        }
    }

    extension DesktopModel {
        func setSchemaTwoFutureRest(minutes: Int?, expectedDay: Workday) {
            guard sessionLock != nil, !ready, controller == nil, !schemaTwoWorkBusy,
                  !maintenanceInProgress, !choosingBackupDestination, var current = schemaTwoWorkSession
            else { return }
            do {
                let updated = try current.setFutureRest(
                    minutes: minutes, expectedDay: expectedDay, sample: Self.sample()
                )
                schemaTwoWorkSession = current
                schemaTwoWorkGlance = updated
                schemaTwoWorkNotice = "休憩予定を更新しました。"
                queueReminders(force: true)
            } catch is FutureRestChangeError {
                schemaTwoWorkNotice = "勤務状態または予定値が変わりました。再確認してください。"
            } catch {
                schemaTwoSessionFailed(error)
            }
        }
    }
#endif
