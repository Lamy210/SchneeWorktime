#if os(macOS)
    import Foundation
    import SwiftUI
    import WorktimeApplication

    @MainActor
    struct WorktimeManagementWindow: View {
        @ObservedObject var model: DesktopModel
        @State private var history: WorktimeHistory?
        @State private var filterByDate = false
        @State private var selectedDate = Date()
        @State private var searchUnit: WorktimeSummaryUnit = .day
        @State private var notice: String?

        var body: some View {
            TabView {
                overview
                    .tabItem { Label("勤務状況・集計", systemImage: "chart.bar") }
                historyTab
                    .tabItem { Label("履歴", systemImage: "calendar") }
                ScrollView {
                    WorktimePlanningView().padding(20)
                }
                .tabItem { Label("勤務予定", systemImage: "calendar.badge.clock") }
            }
            .frame(minWidth: 520, minHeight: 460)
        }

        private var overview: some View {
            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    Text("勤務状況").font(.title2)
                    SchemaTwoDashboardHeader(glance: model.schemaTwoWorkGlance ?? model.glance, compact: false)
                    Text("打刻と実績の編集はメニューバーから行います。").font(.caption)
                    WorktimeSummaryView(model: model, initiallyExpanded: true)
                    WorktimeCalendarExportView(model: model)
                }
                .padding(20)
            }
        }

        @ViewBuilder
        private var historyTab: some View {
            if model.schemaTwoInspection != nil, model.schemaTwoWorkSession == nil {
                WorktimeReadOnlyManagementHistory(model: model)
            } else {
                historyContent
            }
        }

        private var historyContent: some View {
            ScrollView {
                VStack(alignment: .leading, spacing: 8) {
                    Text("勤務履歴").font(.title2)
                    Toggle("始業日の期間で絞り込む", isOn: $filterByDate)
                        .onChange(of: filterByDate) { _, _ in load() }
                    if filterByDate {
                        Picker("検索単位", selection: $searchUnit) {
                            Text("日").tag(WorktimeSummaryUnit.day)
                            Text("週").tag(WorktimeSummaryUnit.week)
                            Text("月").tag(WorktimeSummaryUnit.month)
                        }
                        .pickerStyle(.segmented)
                        .onChange(of: searchUnit) { _, _ in load() }
                        DatePicker("対象日", selection: $selectedDate, in: ...Date(), displayedComponents: .date)
                            .onChange(of: selectedDate) { _, _ in load() }
                    }
                    Button("履歴を読み込む") { load() }
                        .disabled(!model.schemaTwoReviewEnabled)
                    if let history, model.schemaTwoWorkSession?.isCurrent(history) == true {
                        pageContent(history)
                    } else if history != nil {
                        Text("履歴が更新されました。最新履歴を読み込んでください。").font(.caption)
                    }
                    if let notice {
                        Text(notice).font(.caption).foregroundStyle(.secondary)
                    }
                }
                .padding(20)
            }
            .onAppear {
                if history == nil, model.schemaTwoReviewEnabled {
                    load()
                }
            }
        }

        private func pageContent(_ history: WorktimeHistory) -> some View {
            VStack(alignment: .leading, spacing: 6) {
                HStack {
                    if let previous = history.previousOffset {
                        Button("新しい履歴") { load(offset: previous, previous: history) }
                    }
                    Text("\(history.offset + history.rows.count) / \(history.totalEndedDays)")
                    if let next = history.nextOffset {
                        Button("古い履歴") { load(offset: next, previous: history) }
                    }
                }
                if history.rows.isEmpty {
                    Text("対象期間に退勤済み記録がありません。").font(.caption)
                }
                ForEach(history.rows) { row in
                    WorktimeHistoryCard(row: row)
                }
            }
        }

        private func load(offset: Int = 0, previous: WorktimeHistory? = nil) {
            notice = nil
            do {
                if filterByDate {
                    let period = try WorktimeSummaryPeriod(
                        containing: Int64(selectedDate.timeIntervalSince1970.rounded(.down)),
                        unit: searchUnit, timeZoneID: TimeZone.current.identifier
                    )
                    history = try model.searchSchemaTwoHistory(period: period, offset: offset, previous: previous)
                } else {
                    history = try model.schemaTwoHistory(offset: offset, previous: previous)
                }
            } catch {
                history = nil
                notice = "履歴を読み込めません。メニューバーの勤務記録状態を確認してください。"
            }
        }
    }
#endif
