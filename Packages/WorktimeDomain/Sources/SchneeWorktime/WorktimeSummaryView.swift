#if os(macOS)
    import AppKit
    import Foundation
    import SwiftUI
    import WorktimeApplication

    @MainActor
    struct WorktimeSummaryView: View {
        @ObservedObject var model: DesktopModel
        @State private var expanded: Bool
        @State private var unit: WorktimeSummaryUnit = .week
        @State private var selectedDate = Date()
        @State private var summary: WorktimeSummary?
        @State private var readOnlyAnchor: JournalV2ReadOnlyInspection?
        @State private var notice: String?

        init(model: DesktopModel, initiallyExpanded: Bool = false) {
            self.model = model
            _expanded = State(initialValue: initiallyExpanded)
        }

        var body: some View {
            DisclosureGroup("勤務の振り返り", isExpanded: $expanded) {
                Text("退勤済み記録のみ。始業日の期間で集計し、正式な勤怠・給与・清算とは別です。")
                    .font(.caption)
                if model.schemaTwoReadOnlyHistoryAvailable {
                    Label("読み取り専用：打刻・観測は開始しません", systemImage: "lock.shield").font(.caption)
                }
                Picker("集計単位", selection: $unit) {
                    Text("日").tag(WorktimeSummaryUnit.day)
                    Text("週").tag(WorktimeSummaryUnit.week)
                    Text("月").tag(WorktimeSummaryUnit.month)
                }
                .pickerStyle(.segmented)
                .onChange(of: unit) { _, _ in
                    reload()
                }
                DatePicker("対象日", selection: $selectedDate, in: ...Date(), displayedComponents: .date)
                    .onChange(of: selectedDate) { _, _ in
                        if let summary, selectionMatches(summary.period) {
                            return
                        }
                        reload()
                    }
                Button("指定した期間を読み込む") { reload() }
                Button("今日に戻る") {
                    selectedDate = Date()
                    reload()
                }
                if let notice {
                    Text(notice).font(.caption)
                }
                if let summary, readOnlyAnchor == nil || isCurrent(summary) {
                    result(summary)
                } else if summary != nil {
                    Text("保存データを再確認してから集計を読み込んでください。")
                        .font(.caption)
                        .foregroundStyle(.orange)
                }
            }
            .disabled(!available)
            .onAppear {
                if expanded, available, summary == nil {
                    reload()
                }
            }
            .onChange(of: available) { _, enabled in
                if enabled, expanded, summary == nil {
                    reload()
                }
            }
            .onChange(of: expanded) { _, open in
                if open, available {
                    reload()
                }
            }
        }

        private func result(_ value: WorktimeSummary) -> some View {
            let current = isCurrent(value) && selectionMatches(value.period)
            return VStack(alignment: .leading, spacing: 6) {
                Text(periodLabel(value.period)).font(.headline)
                Text("タイムゾーン：\(value.period.timeZoneID)")
                    .font(.caption)
                Text("読込：\(dateLabel(value.loadedAt, zone: value.period.timeZoneID, includeTime: true))")
                    .font(.caption)
                HStack {
                    Button("前の期間") { move(from: value, previous: true) }
                    Button("次の期間") { move(from: value, previous: false) }
                        .disabled(value.period.end > value.loadedAt)
                }
                .disabled(!current)
                if !current {
                    Text("履歴が更新されました。再読込してください。表示は以前の保存版です。")
                        .font(.caption)
                        .foregroundStyle(.orange)
                }
                Text("終了済み：\(value.endedDays)件／要確認：\(value.uncertainDays)件")
                    .font(.caption)
                Text("実働：\(duration(value.worked))").font(.headline)
                Text("実績休憩：\(DepartureCountdown.duration(value.recordedRest))")
                Text("目標合計：\(DepartureCountdown.duration(value.target))")
                Text("日次不足合計：\(duration(value.dailyShortfall))")
                Text("日次超過合計：\(duration(value.dailySurplus))")
                Text("日次不足と超過は相殺しません。").font(.caption)
                if value.period.unit == .month {
                    WorktimeMonthCalendar(summary: value)
                    WorktimePlanComparisonView(summary: value)
                }
                WorktimeDailyChart(summary: value)
                Button("勤務報告をコピー") { copyReport(value) }
                    .disabled(!current || model.reviewProposal != nil)
                Button("この集計をCSVで保存") { export(value) }
                    .disabled(!current || model.reviewProposal != nil)
            }
        }

        private func copyReport(_ value: WorktimeSummary) {
            guard available, model.reviewProposal == nil, isCurrent(value), selectionMatches(value.period)
            else { return }
            do {
                let current = try read(value.period, sample: DesktopModel.sample(), previous: value)
                let report = try WorktimeReportText.encode(current, matching: value)
                let pasteboard = NSPasteboard.general
                pasteboard.clearContents()
                notice = pasteboard.setString(report, forType: .string) ? "勤務報告をコピーしました。" : "コピーできません。"
            } catch {
                notice = "勤務記録が変わりました。集計を更新してください。"
            }
        }

        private func export(_ value: WorktimeSummary) {
            guard available, model.reviewProposal == nil, isCurrent(value), selectionMatches(value.period)
            else { return }
            model.choosingBackupDestination = true
            defer { model.choosingBackupDestination = false }
            guard let directory = WorktimeExportFormat.csv.chooseDirectory(initialDirectory: nil) else { return }
            guard model.sessionLock != nil, !model.maintenanceInProgress, !model.schemaTwoWorkBusy,
                  model.reviewProposal == nil, isCurrent(value), selectionMatches(value.period)
            else {
                notice = "勤務記録が変わりました。CSVは保存していません。"
                return
            }
            let name = "SchneeWorktime-summary-\(UUID().uuidString).csv"
            do {
                let root = try model.databaseURL().deletingLastPathComponent().resolvingSymlinksInPath()
                guard !directory.resolvingSymlinksInPath().pathComponents.starts(with: root.pathComponents) else {
                    throw WorktimeSummaryError.staleSummary
                }
                let destination = directory.appendingPathComponent(name)
                let sample = try DesktopModel.sample()
                if let current = model.schemaTwoWorkSession, !model.ready, model.controller == nil {
                    try current.writeSummaryCSV(value, to: destination, sample: sample)
                } else if let current = model.controller, model.ready, model.schemaTwoWorkSession == nil {
                    try current.writeSummaryCSV(value, to: destination, sample: sample)
                } else if let anchor = readOnlyAnchor, isCurrent(value) {
                    try anchor.writeSummaryCSV(value, from: model.databaseURL(), to: destination, now: sample.wall)
                } else {
                    throw WorktimeSummaryError.staleSummary
                }
                notice = "保存しました：\(name)"
            } catch {
                model.invalidateUnverifiedSchemaTwoInspection()
                notice = "保存を確認できません。保存先を確認し、自動再試行しないでください。"
            }
        }

        private func reload() {
            summary = nil
            readOnlyAnchor = nil
            notice = nil
            do {
                let sample = try DesktopModel.sample()
                let period = try WorktimeSummaryPeriod(
                    containing: min(sample.wall, Int64(selectedDate.timeIntervalSince1970.rounded(.down))),
                    unit: unit, timeZoneID: TimeZone.current.identifier
                )
                summary = try read(period, sample: sample)
            } catch {
                notice = "集計を読み込めません。時計と勤務記録を確認してください。"
            }
        }

        private func move(from value: WorktimeSummary, previous: Bool) {
            guard available, isCurrent(value), selectionMatches(value.period) else { return }
            notice = nil
            do {
                let sample = try DesktopModel.sample()
                let period = try value.period.adjacent(previous: previous)
                guard period.start <= sample.wall else { return }
                summary = try read(period, sample: sample, previous: value)
                selectedDate = Date(timeIntervalSince1970: Double(period.start))
            } catch {
                summary = nil
                notice = "期間を移動できません。現在の期間から再読込してください。"
            }
        }

        private func read(
            _ period: WorktimeSummaryPeriod, sample: ClockSample, previous: WorktimeSummary? = nil
        ) throws -> WorktimeSummary {
            guard available else { throw WorktimeSummaryError.staleSummary }
            if model.schemaTwoReadOnlyHistoryAvailable {
                let anchor: JournalV2ReadOnlyInspection
                if let previous {
                    guard let saved = readOnlyAnchor, isCurrent(previous) else {
                        throw WorktimeSummaryError.staleSummary
                    }
                    anchor = saved
                } else {
                    anchor = try model.refreshSchemaTwoReadOnlyHistory()
                }
                let now = try DesktopModel.sample().wall
                guard now >= sample.wall else { throw WorktimeSummaryError.staleSummary }
                do {
                    let value = try anchor.summary(from: model.databaseURL(), period: period, now: now)
                    readOnlyAnchor = anchor
                    return value
                } catch {
                    model.invalidateUnverifiedSchemaTwoInspection()
                    throw error
                }
            }
            guard readOnlyAnchor == nil else { throw WorktimeSummaryError.staleSummary }
            if let current = model.schemaTwoWorkSession, !model.ready, model.controller == nil {
                return try current.summary(period: period, sample: sample, previous: previous)
            }
            if let current = model.controller, model.ready, model.schemaTwoWorkSession == nil {
                return try current.summary(period: period, sample: sample, previous: previous)
            }
            throw WorktimeSummaryError.staleSummary
        }

        private var available: Bool {
            model.sessionLock != nil && !model.maintenanceInProgress && !model.schemaTwoWorkBusy &&
                !model.choosingBackupDestination &&
                (model.ready || model.schemaTwoWorkSession != nil || model.schemaTwoReadOnlyHistoryAvailable)
        }

        private func selectionMatches(_ period: WorktimeSummaryPeriod) -> Bool {
            WorktimeSummarySelection.matches(
                period: period, date: selectedDate, unit: unit, timeZoneID: TimeZone.current.identifier
            )
        }

        private func isCurrent(_ value: WorktimeSummary) -> Bool {
            if let anchor = readOnlyAnchor {
                guard !model.ready, model.controller == nil, model.schemaTwoWorkSession == nil,
                      let displayed = model.schemaTwoInspection
                else { return false }
                return anchor.version == value.version && anchor.matchesCommittedState(displayed)
            }
            if let current = model.schemaTwoWorkSession, !model.ready, model.controller == nil {
                return current.isCurrent(value)
            }
            return model.ready && model.controller?.isCurrent(value) == true
        }

        private func duration(_ range: ClosedRange<Int64>) -> String {
            let lower = DepartureCountdown.duration(range.lowerBound)
            let upper = DepartureCountdown.duration(range.upperBound)
            return lower == upper ? lower : "\(lower)〜\(upper)"
        }

        private func periodLabel(_ period: WorktimeSummaryPeriod) -> String {
            let first = dateLabel(period.start, zone: period.timeZoneID)
            let last = dateLabel(period.end - 1, zone: period.timeZoneID)
            return first == last ? first : "\(first)〜\(last)"
        }

        private func dateLabel(_ instant: Int64, zone: String, includeTime: Bool = false) -> String {
            let formatter = DateFormatter()
            formatter.calendar = Calendar(identifier: .gregorian)
            formatter.timeZone = TimeZone(identifier: zone)
            formatter.dateStyle = .medium
            formatter.timeStyle = includeTime ? .short : .none
            return formatter.string(from: Date(timeIntervalSince1970: Double(instant)))
        }
    }
#endif
