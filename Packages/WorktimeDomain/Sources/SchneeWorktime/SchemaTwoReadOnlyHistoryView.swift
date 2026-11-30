#if os(macOS)
    import Foundation
    import SwiftUI
    import WorktimeApplication
    import WorktimeDomain

    /// Non-mutating desktop entry point for a validated schema-2 Journal.
    /// A saved "working" state does not imply continuously observed attendance.
    @MainActor
    struct SchemaTwoReadOnlyHistoryView: View {
        @ObservedObject var model: DesktopModel
        @State private var page: JournalV2ReadOnlyInspection?
        @State private var notice: String?
        @State private var confirmWriteMode = false

        private var displayed: JournalV2ReadOnlyInspection? {
            page ?? model.schemaTwoInspection
        }

        var body: some View {
            VStack(alignment: .leading, spacing: 10) {
                Label("schema-2 · 履歴の読み取り専用確認", systemImage: "lock.shield")
                    .font(.headline)
                Text("保存済みの記録を表示します。通常の打刻・訂正には記録モードを開始してください。")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                if let reason = model.message {
                    Text(reason).font(.caption).foregroundStyle(.orange)
                }
                if let snapshot = displayed {
                    historyContent(snapshot)
                }
                if let notice {
                    Text(notice).font(.caption).foregroundStyle(.orange)
                }
                SchemaTwoReservedExitView(model: model)
                Button("通知停止を確認して勤務記録モードで開く") {
                    confirmWriteMode = true
                }
                .disabled(model.schemaTwoWorkBusy || model.choosingBackupDestination || model.maintenanceInProgress)
                if let status = model.schemaTwoWorkNotice {
                    Text(status).font(.caption).foregroundStyle(.orange)
                }
                backupControls
                Button("schema-2履歴を再検証") {
                    page = nil
                    notice = nil
                    model.open(create: false)
                }
                .disabled(model.choosingBackupDestination || model.maintenanceInProgress)
                Text("閲覧そのものでは観測・保存を行いません。容量不足時の退勤は明示確認が必要です。")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            .confirmationDialog("schema-2の勤務記録モードを開始しますか？", isPresented: $confirmWriteMode) {
                Button("通知停止を確認して記録モードへ") {
                    model.activateSchemaTwoWorkSession(createNew: false)
                }
                Button("キャンセル", role: .cancel) {}
            } message: {
                Text("既存の稼働中区間がある場合、最後の観測以降は不確実区間として記録します。閲覧専用から書込みセッションに切り替わります。")
            }
            .onChange(of: model.schemaTwoInspection?.version) { _, _ in
                page = nil
                notice = nil
            }
        }

        @ViewBuilder
        private var backupControls: some View {
            Button("schema-2全履歴をJSONでバックアップ") {
                model.chooseSchemaTwoBackupDestination()
            }
            .disabled(model.choosingBackupDestination || model.schemaTwoWorkBusy || model.maintenanceInProgress)
            Text("履歴・訂正の平文JSONです。外部の所有者専用フォルダへ保存してください。")
                .font(.caption)
                .foregroundStyle(.secondary)
            if let backupNotice = model.backupNotice {
                Text(backupNotice).font(.caption).textSelection(.enabled)
            }
        }

        @ViewBuilder
        private func historyContent(_ snapshot: JournalV2ReadOnlyInspection) -> some View {
            summary(snapshot)
            Divider()
            Text("退勤済みの勤務履歴").font(.headline)
            let history = snapshot.history
            Text("revision \(history.version.revision) · \(history.totalEndedDays)件")
                .font(.caption)
            pageControls(snapshot)
            if history.rows.isEmpty {
                Text("退勤済みの履歴はありません。").font(.caption)
            }
            ForEach(history.rows) { row in
                Divider()
                VStack(alignment: .leading, spacing: 3) {
                    Text("\(time(row.startedAt)) 〜 \(time(row.endedAt))")
                        .font(.caption)
                    Text("実働：\(duration(row.worked))").font(.caption)
                    Text("休憩：\(DepartureCountdown.duration(row.rest))")
                        .font(.caption)
                    Text("訂正：\(row.corrections)件").font(.caption)
                }
            }
        }

        private func summary(_ snapshot: JournalV2ReadOnlyInspection) -> some View {
            VStack(alignment: .leading, spacing: 3) {
                Text("記録済み勤務日：\(snapshot.workdays)件／終了済み：\(snapshot.endedDays)件")
                Text("訂正監査：\(snapshot.corrections)件")
                if let active = snapshot.activeDay {
                    Text("保存時の勤務状態：\(stateLabel(active.state))")
                    if let start = active.intervals.first?.start {
                        Text("勤務開始記録：\(time(start))")
                    }
                    if let observed = snapshot.lastObservedAt {
                        Text("最後の観測記録：\(time(observed))")
                    } else {
                        Text("稼働中の観測Checkpointはありません。")
                    }
                    Text("現在も勤務していることを証明する情報ではありません。")
                        .foregroundStyle(.orange)
                }
            }
            .font(.caption)
        }

        private func pageControls(_ snapshot: JournalV2ReadOnlyInspection) -> some View {
            let history = snapshot.history
            let start = history.rows.isEmpty ? 0 : history.offset + 1
            let end = history.offset + history.rows.count
            return HStack {
                if let previous = history.previousOffset {
                    Button("新しい履歴") { load(offset: previous, from: snapshot) }
                }
                Text("\(start)〜\(end) / \(history.totalEndedDays)")
                    .font(.caption)
                if let next = history.nextOffset {
                    Button("古い履歴") { load(offset: next, from: snapshot) }
                }
            }
        }

        private func load(offset: Int, from snapshot: JournalV2ReadOnlyInspection) {
            notice = nil
            do {
                page = try model.schemaTwoHistoryPage(offset: offset, previous: snapshot)
            } catch {
                page = nil
                notice = "保存版またはCheckpointが変化したため、履歴を再検証してください。"
            }
        }

        private func stateLabel(_ state: WorkdayState) -> String {
            switch state {
            case .working: "勤務中と記録"
            case .onBreak: "休憩中と記録"
            case .ended: "終了済み"
            }
        }

        private func duration(_ range: ClosedRange<Int64>) -> String {
            let lower = DepartureCountdown.duration(range.lowerBound)
            let upper = DepartureCountdown.duration(range.upperBound)
            return lower == upper ? lower : "\(lower)〜\(upper)"
        }

        private func time(_ instant: Int64) -> String {
            Date(timeIntervalSince1970: Double(instant))
                .formatted(.dateTime.year().month().day().hour().minute())
        }
    }
#endif
