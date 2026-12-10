#if os(macOS)
    import AppKit
    import Foundation
    import SwiftUI
    import WorktimeApplication

    @MainActor
    struct WorktimeCalendarExportView: View {
        @ObservedObject var model: DesktopModel
        @State private var date = Date()
        @State private var unit: WorktimeSummaryUnit = .month
        @State private var preview: WorktimeCalendarExport?
        @State private var notice: String?

        private var available: Bool {
            model.sessionLock != nil && !model.maintenanceInProgress && !model.schemaTwoWorkBusy &&
                !model.choosingBackupDestination && model.reviewProposal == nil &&
                (model.schemaTwoInspection != nil || model.schemaTwoWorkSession != nil)
        }

        private var sourceAvailable: Bool {
            model.schemaTwoInspection != nil || model.schemaTwoWorkSession != nil
        }

        var body: some View {
            DisclosureGroup("カレンダーへ勤務記録を出力（ICS）") {
                Text("退勤済みの始業〜退勤の区間を出力します。休憩を除いた実働時間や勤務確定ではありません。")
                    .font(.caption)
                Text("メモ・訂正内容・未終了勤務は出力しません。外部カレンダーへの自動同期はありません。")
                    .font(.caption)
                Picker("期間", selection: $unit) {
                    Text("日").tag(WorktimeSummaryUnit.day)
                    Text("週").tag(WorktimeSummaryUnit.week)
                    Text("月").tag(WorktimeSummaryUnit.month)
                }
                .pickerStyle(.segmented)
                DatePicker("対象日", selection: $date, in: ...Date(), displayedComponents: .date)
                Button("出力対象を確認") { prepare() }
                    .disabled(!available)
                if let preview, sourceAvailable {
                    Text("退勤済み \(preview.eventCount)件／\(preview.period.timeZoneID)").font(.caption)
                    Button("ICSの保存先を選択") { save(preview) }
                        .disabled(!available)
                }
                if let notice {
                    Text(notice).font(.caption)
                }
                Text("出力先のカレンダーや共有・クラウド同期の設定はご自身で確認してください。").font(.caption)
            }
            .onChange(of: unit) { _, _ in clear() }
            .onChange(of: date) { _, _ in clear() }
            .onChange(of: sourceAvailable) { _, enabled in
                if !enabled {
                    preview = nil
                }
            }
        }

        private func clear() {
            preview = nil
            notice = nil
        }

        private func prepare() {
            clear()
            guard available else { return }
            do {
                let now = try DesktopModel.sample().wall
                let period = try WorktimeSummaryPeriod(
                    containing: min(now, Int64(date.timeIntervalSince1970.rounded(.down))),
                    unit: unit, timeZoneID: TimeZone.current.identifier
                )
                preview = try WorktimeCalendarExport(url: model.databaseURL(), now: now, period: period)
            } catch WorktimeCalendarExportError.emptyPeriod {
                notice = "対象期間に退勤済み勤務がありません。"
            } catch {
                model.invalidateUnverifiedSchemaTwoInspection()
                notice = "勤務記録を確認できません。期間と保存状態を確認してください。"
            }
        }

        private func save(_ value: WorktimeCalendarExport) {
            guard available else { return }
            model.choosingBackupDestination = true
            defer { model.choosingBackupDestination = false }
            let panel = NSOpenPanel()
            panel.title = "勤務記録ICSの保存先"
            panel.prompt = "このフォルダに保存"
            panel.message = "所有者専用のローカルフォルダを選択してください。平文の勤務時刻を保存します。"
            panel.canChooseFiles = false
            panel.canChooseDirectories = true
            panel.allowsMultipleSelection = false
            panel.canCreateDirectories = false
            panel.resolvesAliases = false
            guard panel.runModal() == .OK, let directory = panel.url else { return }
            preview = nil
            guard model.sessionLock != nil, !model.maintenanceInProgress, !model.schemaTwoWorkBusy,
                  model.reviewProposal == nil,
                  model.schemaTwoInspection != nil || model.schemaTwoWorkSession != nil,
                  value.period.unit == unit, value.period.timeZoneID == TimeZone.current.identifier,
                  value.period.start <= Int64(date.timeIntervalSince1970.rounded(.down)),
                  Int64(date.timeIntervalSince1970.rounded(.down)) < value.period.end
            else {
                notice = "勤務記録または期間が変わりました。再確認してください。"
                return
            }
            let name = "SchneeWorktime-calendar-\(UUID().uuidString).ics"
            do {
                try value.write(
                    from: model.databaseURL(), to: directory.appendingPathComponent(name),
                    now: DesktopModel.sample().wall
                )
                notice = "保存しました：\(name)"
            } catch {
                model.invalidateUnverifiedSchemaTwoInspection()
                notice = "保存を確認できません。保存先と勤務記録を再確認し、自動再試行しないでください。"
            }
        }
    }
#endif
