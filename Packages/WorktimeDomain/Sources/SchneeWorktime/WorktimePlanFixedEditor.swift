#if os(macOS)
    import SwiftUI
    import WorktimeApplication
    import WorktimeDomain

    struct WorktimePlanFixedEditor: View {
        let seed: String
        let onSave: (String) -> Void
        @State private var expanded = false
        @State private var start = "10:00"
        @State private var end = "18:00"
        @State private var rest = "60"
        @State private var nextDay = false
        @State private var occurrence = "unset"

        private var candidate: FixedWorktimeSchedulePreference? {
            WorktimePlanDraft.preference(
                start: start, end: end, rest: rest, nextDay: nextDay, occurrence: occurrence
            )
        }

        var body: some View {
            DisclosureGroup("固定勤務予定を直接編集", isExpanded: $expanded) {
                TextField("所定始業（HH:mm）", text: $start)
                    .accessibilityLabel("予定の始業時刻")
                TextField("所定終業（HH:mm）", text: $end)
                    .accessibilityLabel("予定の終業時刻")
                Toggle("翌日終業", isOn: $nextDay)
                TextField("標準休憩（分）", text: $rest)
                    .accessibilityLabel("予定の休憩分数")
                Picker("夏時間の重複時刻", selection: $occurrence) {
                    Text("未選択（要確認）").tag("unset")
                    Text("早い方").tag("earlier")
                    Text("遅い方").tag("later")
                }
                if let candidate {
                    Text("実働目標：\(candidate.schedule.targetMinutes)分")
                        .font(.headline)
                } else {
                    Text("時刻・休憩・目標の範囲を確認してください。").foregroundStyle(.orange)
                }
                HStack {
                    Button("この予定を保存") {
                        if let candidate {
                            onSave(candidate.encoded)
                            expanded = false
                        }
                    }
                    .buttonStyle(.borderedProminent)
                    .disabled(candidate == nil)
                    Button("取消") { expanded = false }
                }
            }
            .onChange(of: expanded) { _, open in
                if open {
                    load()
                }
            }
        }

        private func load() {
            let value = FixedWorktimeSchedulePreference(encoded: seed)
            start = value?.schedule.start.formatted ?? "10:00"
            end = value?.schedule.end.formatted ?? "18:00"
            rest = String(value?.schedule.restMinutes ?? 60)
            nextDay = value?.schedule.endsNextDay ?? false
            occurrence = switch value?.repeatedTime {
            case .earlier: "earlier"
            case .later: "later"
            case nil: "unset"
            }
        }
    }
#endif
