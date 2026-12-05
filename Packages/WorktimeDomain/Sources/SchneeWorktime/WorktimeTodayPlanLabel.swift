#if os(macOS)
    import Foundation
    import SwiftUI
    import WorktimeApplication

    struct WorktimeTodayPlanLabel: View {
        let encoded: String

        var body: some View {
            if let plan = WorktimePlan(encoded: encoded) {
                switch plan.entry(on: Date()) {
                case let .fixed(raw):
                    if let fixed = FixedWorktimeSchedulePreference(encoded: raw) {
                        Text("本日の予定：実働\(fixed.schedule.targetMinutes)分・休憩\(fixed.schedule.restMinutes)分")
                            .font(.caption)
                        Text("予定を通常始業に適用（\(plan.timeZoneID)）").font(.caption)
                    }
                case .holiday, .leave:
                    Text("休日・休暇予定です。勤務する場合は通常設定で開始します。").font(.caption)
                case nil:
                    Text("本日の勤務予定なし。通常設定で開始します。").font(.caption)
                }
            } else if !encoded.isEmpty {
                Text("勤務予定が無効です。予定設定を確認してください。")
                    .font(.caption).foregroundStyle(.orange)
            }
        }
    }
#endif
