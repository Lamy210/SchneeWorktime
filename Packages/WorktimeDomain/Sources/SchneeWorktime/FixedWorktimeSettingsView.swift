#if os(macOS)
    import Foundation
    import SwiftUI
    import WorktimeApplication
    import WorktimeDomain

    struct FixedWorktimeSettingsView: View {
        @Binding var stored: String
        @Binding var editing: Bool
        @State private var start = "10:00"
        @State private var end = "18:00"
        @State private var rest = "60"
        @State private var nextDay = false
        @State private var occurrence = "unset"

        private var saved: FixedWorktimeSchedulePreference? {
            FixedWorktimeSchedulePreference(encoded: stored)
        }

        private var candidate: FixedWorktimeSchedule? {
            guard let number = Int(rest), let value = FixedWorktimeSchedule(
                start: start, end: end, endsNextDay: nextDay, restMinutes: number
            ) else { return nil }
            guard NextDaySettings.targetRange.contains(value.targetMinutes),
                  NextDaySettings.restRange.contains(value.restMinutes)
            else { return nil }
            return value
        }

        var body: some View {
            VStack(alignment: .leading, spacing: 6) {
                if let saved {
                    scheduleLabel(saved.schedule)
                    Button("フレックスに切り替える") {
                        stored = ""
                        editing = false
                    }
                    .disabled(editing)
                } else if !stored.isEmpty {
                    Text("固定勤務の保存設定が無効です。再設定してください。")
                        .font(.caption).foregroundStyle(.orange)
                    Button("フレックスに切り替える") {
                        stored = ""
                        editing = false
                    }
                    .disabled(editing)
                }
                if editing {
                    editor
                } else {
                    Button(stored.isEmpty ? "固定勤務を設定" : "固定勤務を編集") { begin() }
                }
            }
        }

        private var editor: some View {
            VStack(alignment: .leading, spacing: 6) {
                HStack {
                    Text("所定始業")
                    TextField("10:00", text: $start).accessibilityLabel("所定始業時刻")
                }
                HStack {
                    Text("所定終業")
                    TextField("18:00", text: $end).accessibilityLabel("所定終業時刻")
                }
                Toggle("始業日の翌日に終業", isOn: $nextDay)
                HStack {
                    Text("標準休憩（分）")
                    TextField("60", text: $rest).accessibilityLabel("標準休憩の分数")
                }
                Picker("夏時間の重複時刻", selection: $occurrence) {
                    Text("未選択（要確認）").tag("unset")
                    Text("早い方").tag("earlier")
                    Text("遅い方").tag("later")
                }
                if let candidate {
                    scheduleLabel(candidate)
                } else {
                    Text("時刻・休憩・実働目標の範囲を確認してください。")
                        .font(.caption).foregroundStyle(.orange)
                }
                Text("所定時刻は予定です。実績は打刻で記録します。").font(.caption)
                Text("翌日終業は実際の始業日を基準にします。").font(.caption)
                HStack {
                    Button("固定勤務を保存") { apply() }
                        .buttonStyle(.borderedProminent)
                        .disabled(candidate == nil)
                    Button("取消") { editing = false }
                }
            }
        }

        private func scheduleLabel(_ schedule: FixedWorktimeSchedule) -> some View {
            VStack(alignment: .leading, spacing: 3) {
                let day = schedule.endsNextDay ? "翌日 " : ""
                Text("固定勤務：\(schedule.start.formatted)〜\(day)\(schedule.end.formatted)")
                Text("実働 \(schedule.targetMinutes / 60)時間\(schedule.targetMinutes % 60)分")
                    .font(.headline.monospacedDigit())
                Text("標準休憩：\(schedule.restMinutes)分").font(.caption)
            }
        }

        private func begin() {
            if let saved {
                start = saved.schedule.start.formatted
                end = saved.schedule.end.formatted
                rest = String(saved.schedule.restMinutes)
                nextDay = saved.schedule.endsNextDay
                occurrence = switch saved.repeatedTime {
                case .earlier: "earlier"
                case .later: "later"
                case nil: "unset"
                }
            }
            editing = true
        }

        private func apply() {
            guard let candidate else { return }
            let repeated: RepeatedWallTime? = switch occurrence {
            case "earlier": .earlier
            case "later": .later
            default: nil
            }
            stored = FixedWorktimeSchedulePreference(schedule: candidate, repeatedTime: repeated).encoded
            editing = false
        }
    }
#endif
