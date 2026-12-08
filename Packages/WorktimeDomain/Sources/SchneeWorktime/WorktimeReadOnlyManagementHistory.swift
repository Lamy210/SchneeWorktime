#if os(macOS)
    import SwiftUI
    import WorktimeApplication

    @MainActor
    struct WorktimeReadOnlyManagementHistory: View {
        @ObservedObject var model: DesktopModel
        @State private var page: JournalV2ReadOnlyInspection?
        @State private var invalidated = false
        @State private var filterByDate = false
        @State private var selectedDate = Date()
        @State private var searchUnit: WorktimeSummaryUnit = .day
        @State private var notice: String?

        private var displayed: JournalV2ReadOnlyInspection? {
            guard !invalidated, let initial = model.schemaTwoInspection else { return nil }
            if let page, page.matchesCommittedState(initial), page.history.period == (try? searchPeriod()) {
                return page
            }
            return filterByDate ? nil : initial
        }

        var body: some View {
            ScrollView {
                VStack(alignment: .leading, spacing: 8) {
                    Label("勤務履歴（読み取り専用）", systemImage: "lock.shield").font(.title2)
                    Text("勤務記録モードを開始せずに閲覧できます。観測・打刻・訂正は実行しません。").font(.caption)
                    Toggle("始業日の期間で絞り込む", isOn: $filterByDate)
                        .onChange(of: filterByDate) { _, _ in refresh() }
                    if filterByDate {
                        Picker("検索単位", selection: $searchUnit) {
                            Text("日").tag(WorktimeSummaryUnit.day)
                            Text("週").tag(WorktimeSummaryUnit.week)
                            Text("月").tag(WorktimeSummaryUnit.month)
                        }
                        .pickerStyle(.segmented)
                        .onChange(of: searchUnit) { _, _ in refresh() }
                        DatePicker("対象日", selection: $selectedDate, in: ...Date(), displayedComponents: .date)
                            .onChange(of: selectedDate) { _, _ in refresh() }
                    }
                    Button("履歴を読み込む") { refresh() }
                        .disabled(!model.schemaTwoReadOnlyHistoryAvailable)
                    if let snapshot = displayed {
                        pageContent(snapshot)
                    }
                    if let notice {
                        Text(notice).font(.caption).foregroundStyle(.orange)
                    }
                }
                .padding(20)
            }
        }

        private func pageContent(_ snapshot: JournalV2ReadOnlyInspection) -> some View {
            VStack(alignment: .leading, spacing: 6) {
                let history = snapshot.history
                HStack {
                    if let previous = history.previousOffset {
                        Button("新しい履歴") { load(previous, from: snapshot) }
                    }
                    Text("\(history.offset + history.rows.count) / \(history.totalEndedDays)")
                    if let next = history.nextOffset {
                        Button("古い履歴") { load(next, from: snapshot) }
                    }
                }
                .disabled(!model.schemaTwoReadOnlyHistoryAvailable)
                if history.rows.isEmpty {
                    Text("退勤済みの記録はありません。").font(.caption)
                }
                ForEach(history.rows) { row in
                    WorktimeHistoryCard(row: row)
                }
            }
        }

        private func searchPeriod() throws -> WorktimeSummaryPeriod? {
            guard filterByDate else { return nil }
            return try WorktimeSummaryPeriod(
                containing: Int64(selectedDate.timeIntervalSince1970.rounded(.down)),
                unit: searchUnit, timeZoneID: TimeZone.current.identifier
            )
        }

        private func refresh() {
            do {
                page = try model.refreshSchemaTwoReadOnlyHistory(period: searchPeriod())
                invalidated = false
                notice = nil
            } catch {
                fail()
            }
        }

        private func load(_ offset: Int, from snapshot: JournalV2ReadOnlyInspection) {
            do {
                page = try model.schemaTwoHistoryPage(offset: offset, previous: snapshot)
                notice = nil
            } catch {
                fail()
            }
        }

        private func fail() {
            page = nil
            invalidated = true
            notice = "履歴を検証できません。保存データの状態を確認してから最新履歴を読み込んでください。"
        }
    }
#endif
