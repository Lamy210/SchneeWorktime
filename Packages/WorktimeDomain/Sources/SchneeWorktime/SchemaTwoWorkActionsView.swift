#if os(macOS)
    import Foundation
    import SwiftUI
    import WorktimeApplication
    import WorktimeDomain

    @MainActor
    struct SchemaTwoWorkActionsView: View {
        @ObservedObject var model: DesktopModel
        var compact = false
        @AppStorage("nextDayTargetMinutes") private var targetMinutes = 420
        @AppStorage("nextDayRestMinutes") private var restMinutes = 60
        @AppStorage("fixedWorktimeScheduleV1") private var fixedSchedule = ""
        @AppStorage("applyWorktimePlanAtClockIn") private var applyPlan = false
        @AppStorage("worktimePlanV1") private var storedPlan = ""
        @State private var editingFixedSchedule = false
        @State private var targetDraft = ""
        @State private var restDraft = ""
        @State private var referenceDraft = ""
        @State private var pending: Action?
        @State private var context: JournalV2WorkActionContext?
        @State private var confirmationNotice: String?

        private enum Action {
            case clockOut, resume
        }

        private var exitReserve: Bool {
            model.schemaTwoWorkSession?.journalCapacity.isExitReserve == true
        }

        private var hasUnappliedSettings: Bool {
            editingFixedSchedule || !targetDraft.isEmpty || !restDraft.isEmpty || !referenceDraft.isEmpty
        }

        private var validProfile: Bool {
            !hasUnappliedSettings && effectiveProfile != nil
        }

        var body: some View {
            VStack(alignment: .leading, spacing: 8) {
                SchemaTwoDashboardHeader(glance: model.schemaTwoWorkGlance, compact: compact)
                capacityWarning
                if let expected = model.schemaTwoActionContext {
                    actions(expected)
                }
                if let pending, let context {
                    confirmation(pending, expected: context)
                }
                actionNotices
                if let glance = model.schemaTwoWorkGlance, !glance.reviewableGaps.isEmpty {
                    SchemaTwoReviewableGapsView(model: model, glance: glance)
                }
                if compact {
                    DisclosureGroup("履歴・設定・保守") { detailSections }
                } else {
                    detailSections
                }
            }
            .disabled(model.maintenanceInProgress)
        }

        @ViewBuilder
        private var actionNotices: some View {
            if let confirmationNotice {
                Text(confirmationNotice).font(.caption).foregroundStyle(.orange)
            }
            if let notice = model.schemaTwoWorkNotice {
                Text(notice).font(.caption).foregroundStyle(.orange)
            }
            if let backupNotice = model.backupNotice {
                Text(backupNotice).font(.caption).textSelection(.enabled)
            }
        }

        @ViewBuilder
        private var detailSections: some View {
            DisclosureGroup("勤務の詳細・予定") {
                if let glance = model.schemaTwoWorkGlance {
                    ReferenceStatusView(glance: glance)
                    DesiredDepartureStatusView(glance: glance)
                    BreakRecordAdvisoryView(glance: glance)
                    if glance.day.state != .ended {
                        SchemaTwoFutureRestView(model: model, day: glance.day)
                        DepartureScenarioView(glance: glance)
                    }
                }
                SchemaTwoDesiredDepartureView(model: model)
                SchemaTwoReminderSettingsView(model: model)
                if let glance = model.schemaTwoWorkGlance, glance.day.state != .ended {
                    nextDaySettings
                }
            }
            DisclosureGroup("履歴・訂正・エクスポート") {
                WorktimeSummaryView(model: model)
                if let glance = model.schemaTwoWorkGlance {
                    WorktimeRecordTimeline(glance: glance)
                }
                restBoundaryControls
                clockBoundaryControls
                SchemaTwoHistoricalReviewView(model: model)
                backupControls
            }
            DisclosureGroup("データ管理・復旧") {
                maintenanceControls
            }
        }

        @ViewBuilder
        private var backupControls: some View {
            Button("全勤務履歴をバックアップ（JSON）") {
                model.chooseSchemaTwoBackupDestination()
            }
            .disabled(model.choosingBackupDestination || model.schemaTwoWorkBusy)
            Button("勤務履歴をCSVで出力") { model.chooseSchemaTwoCSVDestination() }
                .disabled(model.choosingBackupDestination || model.schemaTwoWorkBusy)
        }

        @ViewBuilder
        private var maintenanceControls: some View {
            SchemaTwoRollbackView(model: model)
            SchemaTwoDatabaseResetView(model: model)
            SchemaTwoManagedHistoryPreviewView(model: model)
            SchemaTwoManagedErasureView(model: model)
            Button("観測を停止して履歴の読み取り専用表示に戻る") {
                model.stopSchemaTwoObservation()
            }
            .disabled(model.schemaTwoWorkBusy)
            Text("観測停止は退勤打刻ではありません。再開時の未観測時間は要確認になります。")
                .font(.caption)
                .foregroundStyle(.secondary)
        }

        @ViewBuilder
        private var restBoundaryControls: some View {
            if let day = model.schemaTwoWorkGlance?.day {
                SchemaTwoRestBoundaryView(model: model, day: day, boundary: .start)
                SchemaTwoRestBoundaryView(model: model, day: day, boundary: .end)
            }
        }

        @ViewBuilder
        private var clockBoundaryControls: some View {
            if let day = model.schemaTwoWorkGlance?.day, day.state == .ended {
                SchemaTwoAttendanceNoteView(model: model, day: day)
                SchemaTwoDeclaredRestView(model: model, day: day)
                SchemaTwoClockBoundaryView(model: model, day: day)
                SchemaTwoCompletedAttendanceView(
                    model: model, targetMinutes: Int(day.profile.target / 60),
                    restMinutes: Int(day.profile.expectedRest / 60), editingDay: day
                )
                .id("\(day.id)-\(day.revision)")
            }
        }

        private func clearSettingsDrafts() {
            targetDraft = ""
            restDraft = ""
            referenceDraft = ""
            editingFixedSchedule = false
        }

        @ViewBuilder
        private var capacityWarning: some View {
            if let capacity = model.schemaTwoWorkSession?.journalCapacity, capacity.shouldWarn {
                Text("保存できる記録の件数が残り少なくなっています。")
                    .font(.caption).foregroundStyle(.orange)
                Text("履歴を保全してください。退勤用の予約枠では一部操作を制限します。").font(.caption)
            }
        }

        private func confirmation(_ action: Action, expected: JournalV2WorkActionContext) -> some View {
            VStack(alignment: .leading, spacing: 5) {
                Text("確認：\(actionLabel(action))").font(.headline)
                if case .resume = action {
                    Text(resumeLabel(expected)).font(.caption)
                    Text("直前の退勤から再開までの時間は実働に含めません。").font(.caption)
                }
                Text("確定時の時刻を記録します。休憩中の退勤は休憩終了も伴います。")
                    .font(.caption)
                if model.schemaTwoActionContext?.permitsRoutineObservation(since: expected) != true {
                    Text("観測または記録が更新されました。まだ保存していません。")
                        .font(.caption).foregroundStyle(.orange)
                    Button("最新状態で操作を再選択") {
                        clearPending()
                        confirmationNotice = "最新の勤務状態から操作を選び直してください。"
                    }
                } else {
                    Button("この操作を保存") { commit() }
                        .buttonStyle(.borderedProminent)
                        .disabled(model.schemaTwoWorkBusy || model.maintenanceInProgress ||
                            model.choosingBackupDestination)
                }
                Button("キャンセル") { clearPending() }
            }
        }

        private func actionLabel(_ action: Action) -> String {
            switch action {
            case .resume: "直前の勤務を再開"
            case .clockOut: "退勤"
            }
        }

        private func prepare(_ action: Action, context: JournalV2WorkActionContext) {
            clearPending()
            pending = action
            self.context = context
        }

        private func clearPending() {
            pending = nil
            context = nil
            confirmationNotice = nil
        }

        private func commit() {
            guard let pending, let expected = context,
                  model.schemaTwoActionContext?.permitsRoutineObservation(since: expected) == true
            else {
                confirmationNotice = "記録が更新されました。保存せず再確認してください。"
                return
            }
            defer { clearPending() }
            let command: WorkdayCommand
            switch pending {
            case .resume:
                guard let day = expected.day, day.state == .ended, expected.canOpenWorkday else {
                    model.schemaTwoWorkNotice = "再開できる勤務記録がありません。"
                    return
                }
                command = .resume(id: day.id)
            case .clockOut:
                command = .clockOut(confirmBreak: expected.day?.state == .onBreak)
            }
            model.performSchemaTwoWork(command, matching: expected)
        }
    }

    private extension SchemaTwoWorkActionsView {
        var fixedPreference: FixedWorktimeSchedulePreference? {
            FixedWorktimeSchedulePreference(encoded: fixedSchedule)
        }

        var effectiveTargetMinutes: Int {
            fixedSchedule.isEmpty ? targetMinutes : fixedPreference?.schedule.targetMinutes ?? 0
        }

        var effectiveRestMinutes: Int {
            fixedSchedule.isEmpty ? restMinutes : fixedPreference?.schedule.restMinutes ?? 0
        }

        var effectiveProfile: WorkdayProfile? {
            if !fixedSchedule.isEmpty, fixedPreference == nil {
                return nil
            }
            return try? NextDaySettings(
                targetMinutes: effectiveTargetMinutes, restMinutes: effectiveRestMinutes
            ).profile
        }

        var nextDaySettings: some View {
            DisclosureGroup("次回の勤務設定") {
                Text("現在・過去の勤務実績には影響しません。").font(.caption)
                FixedWorktimeSettingsView(stored: $fixedSchedule, editing: $editingFixedSchedule)
                    .disabled(!targetDraft.isEmpty || !restDraft.isEmpty || !referenceDraft.isEmpty)
                if fixedSchedule.isEmpty, !editingFixedSchedule {
                    Text("フレックス：実働目標・標準休憩を指定").font(.caption)
                    WorktimeDurationSetting(
                        title: "実働目標", value: $targetMinutes,
                        range: NextDaySettings.targetRange, typed: $targetDraft
                    )
                    WorktimeDurationSetting(
                        title: "標準休憩", value: $restMinutes,
                        range: NextDaySettings.restRange, typed: $restDraft
                    )
                    ReferenceSettingsView(typedTime: $referenceDraft)
                    Button("実働・休憩を既定値に戻す") {
                        targetMinutes = 420
                        restMinutes = 60
                        clearSettingsDrafts()
                    }
                }
                if hasUnappliedSettings {
                    Button("未反映の入力を取り消す") { clearSettingsDrafts() }
                } else if !validProfile {
                    Text("勤務設定を確認してください。").font(.caption).foregroundStyle(.orange)
                }
            }
        }

        func clockInNow(matching expected: JournalV2WorkActionContext) {
            guard pending == nil, validProfile, expected.canOpenWorkday else { return }
            do {
                let settings = try model.normalClockInSettings(at: DesktopModel.sample().wall)
                confirmationNotice = nil
                model.performSchemaTwoWork(.clockIn(id: UUID(), profile: settings.profile), matching: expected,
                                           clockInSettings: settings)
            } catch {
                confirmationNotice = "勤務開始設定を確認してください。"
            }
        }

        @ViewBuilder
        func actions(_ expected: JournalV2WorkActionContext) -> some View {
            if let day = expected.day, day.state != .ended {
                switch day.state {
                case .working:
                    Button("休憩開始") { performBreak(.startBreak, matching: expected) }
                        .buttonStyle(.borderedProminent)
                        .disabled(!expected.canAppend || exitReserve || pending != nil)
                    Button("退勤") { prepare(.clockOut, context: expected) }
                        .disabled(!expected.canAppend || pending != nil)
                case .onBreak:
                    Button("休憩終了") { performBreak(.endBreak, matching: expected) }
                        .buttonStyle(.borderedProminent)
                        .disabled(!expected.canAppend || exitReserve || pending != nil)
                    Button("休憩を終了して退勤") { prepare(.clockOut, context: expected) }
                        .disabled(!expected.canAppend || pending != nil)
                case .ended:
                    EmptyView()
                }
            } else {
                if applyPlan {
                    WorktimeTodayPlanLabel(encoded: storedPlan)
                }
                Button("勤務開始") { clockInNow(matching: expected) }
                    .buttonStyle(.borderedProminent)
                    .disabled(!expected.canOpenWorkday || !validProfile || pending != nil)
                if let day = expected.day, canOfferResume(day) {
                    Button("直前の勤務を再開") { prepare(.resume, context: expected) }
                        .disabled(!expected.canOpenWorkday || pending != nil || day.declaredRestTotal != nil)
                }
                if hasUnappliedSettings {
                    Text("勤務設定を反映するか、入力を取り消してください。")
                        .font(.caption).foregroundStyle(.orange)
                }
                nextDaySettings
                    .disabled(pending != nil)
                Text("定時の設定は次回の勤務開始時に適用されます。")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                SchemaTwoRetrospectiveStartView(
                    model: model, targetMinutes: effectiveTargetMinutes, restMinutes: effectiveRestMinutes
                )
                .disabled(!validProfile || pending != nil)
                SchemaTwoCompletedAttendanceView(
                    model: model, targetMinutes: effectiveTargetMinutes, restMinutes: effectiveRestMinutes
                )
                .disabled(!validProfile || pending != nil)
            }
        }

        func performBreak(_ command: WorkdayCommand, matching expected: JournalV2WorkActionContext) {
            guard pending == nil, !exitReserve, expected.canAppend else { return }
            model.performSchemaTwoWork(command, matching: expected)
        }

        func canOfferResume(_ day: Workday) -> Bool {
            day.state == .ended && !WorktimeDisplayDay.isPreviousEndedDay(day, now: Date())
        }

        func resumeLabel(_ expected: JournalV2WorkActionContext) -> String {
            guard let start = expected.day?.intervals.first?.start else { return "対象の勤務日を確認してください。" }
            let date = Date(timeIntervalSince1970: Double(start))
            return "対象：\(date.formatted(.dateTime.year().month().day().hour().minute()))"
        }
    }
#endif
