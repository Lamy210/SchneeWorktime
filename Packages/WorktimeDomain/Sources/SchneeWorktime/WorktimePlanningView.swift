#if os(macOS)
    import Foundation
    import SwiftUI
    import WorktimeApplication

    struct WorktimePlanningView: View {
        @AppStorage("worktimePlanV1") private var stored = ""
        @AppStorage("fixedWorktimeScheduleV1") private var fixed = ""
        @AppStorage("applyWorktimePlanAtClockIn") private var applyPlan = false
        @State private var date = Date()
        @State private var weekday = 2
        @State private var notice: String?

        private var plan: WorktimePlan? {
            stored.isEmpty ? WorktimePlan(timeZoneID: TimeZone.current.identifier) : WorktimePlan(encoded: stored)
        }

        var body: some View {
            VStack(alignment: .leading, spacing: 12) {
                Text("勤務予定").font(.title2)
                Text("曜日別の予定と個別日の休日・休暇を管理します。勤務実績は変更しません。")
                    .font(.caption)
                if let plan {
                    Text("予定のタイムゾーン：\(plan.timeZoneID)").font(.caption)
                    Toggle("通常始業時に固定勤務予定を適用", isOn: $applyPlan)
                    Text("個別日を優先します。休日・休暇や予定なしの日は通常設定で勤務開始できます。")
                        .font(.caption)
                    weekdayEditor(plan)
                    Divider()
                    dateEditor(plan)
                } else {
                    Text("保存された予定を読み込めません。上書きせず設定を保全してください。")
                        .foregroundStyle(.orange)
                }
                if let notice {
                    Text(notice).font(.caption)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }

        private func weekdayEditor(_ plan: WorktimePlan) -> some View {
            VStack(alignment: .leading, spacing: 5) {
                Text("曜日別テンプレート").font(.headline)
                Picker("曜日", selection: $weekday) {
                    ForEach(1 ... 7, id: \.self) { index in
                        Text(["日", "月", "火", "水", "木", "金", "土"][index - 1]).tag(index)
                    }
                }
                Text("設定：\(label(plan.weekdays[weekday]))")
                WorktimePlanFixedEditor(seed: fixedSeed(plan.weekdays[weekday])) { value in
                    updateWeekday(.fixed(value))
                }
                .id("weekday-\(weekday)-\(fixedSeed(plan.weekdays[weekday]))-\(stored)")
                Button("現在の固定勤務設定をテンプレートに登録") {
                    updateWeekday(.fixed(fixed))
                }
                .disabled(FixedWorktimeSchedulePreference(encoded: fixed) == nil)
                HStack {
                    Button("休日") { updateWeekday(.holiday) }
                    Button("予定なし") { updateWeekday(nil) }
                }
            }
        }

        private func dateEditor(_ plan: WorktimePlan) -> some View {
            VStack(alignment: .leading, spacing: 5) {
                Text("個別の日付").font(.headline)
                DatePicker("対象日", selection: $date, displayedComponents: .date)
                    .environment(\.timeZone, TimeZone(identifier: plan.timeZoneID) ?? .current)
                Text("有効な予定：\(label(plan.entry(on: date)))")
                WorktimePlanFixedEditor(seed: fixedSeed(plan.entry(on: date))) { value in
                    updateDate(.fixed(value))
                }
                .id("date-\(date.timeIntervalSince1970)-\(fixedSeed(plan.entry(on: date)))-\(stored)")
                Button("現在の固定勤務設定をこの日に登録") {
                    updateDate(.fixed(fixed))
                }
                .disabled(FixedWorktimeSchedulePreference(encoded: fixed) == nil)
                HStack {
                    Button("休日") { updateDate(.holiday) }
                    Button("休暇") { updateDate(.leave) }
                    Button("曜日別予定に戻す") { updateDate(nil) }
                }
            }
        }

        private func fixedSeed(_ entry: WorktimePlan.Entry?) -> String {
            if case let .fixed(encoded) = entry {
                return encoded
            }
            return fixed
        }

        private func label(_ entry: WorktimePlan.Entry?) -> String {
            switch entry {
            case let .fixed(encoded):
                guard let value = FixedWorktimeSchedulePreference(encoded: encoded)?.schedule else {
                    return "無効な勤務設定"
                }
                let suffix = value.endsNextDay ? "翌日 " : ""
                return "\(value.start.formatted)〜\(suffix)\(value.end.formatted)・休憩\(value.restMinutes)分"
            case .holiday: return "休日"
            case .leave: return "休暇"
            case nil: return "未設定"
            }
        }

        @discardableResult
        private func updateWeekday(_ entry: WorktimePlan.Entry?) -> Bool {
            guard var plan else { return false }
            do {
                try plan.setWeekday(weekday, entry: entry)
                stored = try plan.encoded()
                notice = "曜日別予定を保存しました。"
                return true
            } catch {
                notice = "予定を保存できません。設定を確認してください。"
                return false
            }
        }

        @discardableResult
        private func updateDate(_ entry: WorktimePlan.Entry?) -> Bool {
            guard var plan else { return false }
            do {
                try plan.setOverride(on: date, entry: entry)
                stored = try plan.encoded()
                notice = "個別日の予定を保存しました。"
                return true
            } catch {
                notice = "予定を保存できません。設定を確認してください。"
                return false
            }
        }
    }
#endif
