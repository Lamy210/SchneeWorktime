#if os(macOS)
    import SwiftUI
    import WorktimeApplication

    struct WorktimePlanComparisonView: View {
        let summary: WorktimeSummary
        @AppStorage("worktimePlanV1") private var stored = ""

        var body: some View {
            if !stored.isEmpty {
                VStack(alignment: .leading, spacing: 5) {
                    Text("月間予定との比較").font(.headline)
                    Text("現在の予定設定を過去・未来にも適用した参考値です。確定勤務条件とは別です。")
                        .font(.caption)
                    if let plan = WorktimePlan(encoded: stored) {
                        if let result = try? WorktimeMonthlyPlanComparison(summary: summary, plan: plan) {
                            comparison(result)
                        } else {
                            Text("集計と予定のタイムゾーンが一致するか確認してください。").font(.caption)
                        }
                    } else {
                        Text("保存された勤務予定を読み込めません。").font(.caption)
                    }
                }
            }
        }

        private func comparison(_ result: WorktimeMonthlyPlanComparison) -> some View {
            VStack(alignment: .leading, spacing: 4) {
                Text("月間予定：\(DepartureCountdown.duration(result.plannedSeconds))／\(result.plannedDays)日")
                Text("予定と終了済み記録がある日：\(result.matchedDays)日")
                if let difference = result.matchedDifference {
                    Text("比較対象の予定：\(DepartureCountdown.duration(result.matchedTarget))")
                    Text("比較対象の実働：\(duration(result.matchedWork))")
                    Text("実働 − 予定：\(signedRange(difference))").font(.headline)
                }
                Text("過去の予定あり・終了済み記録なし：\(result.pastPlannedWithoutRecord)日")
                if result.todayPlannedWithoutRecord {
                    Text("本日はまだ終了済み記録なし")
                }
                Text("未来の予定：\(result.futurePlannedDays)日")
                Text("休日・休暇に記録あり：\(result.holidayOrLeaveWorkedDays)日")
                Text("予定なし・記録あり：\(result.unplannedWorkedDays)日")
                Text("記録のない日を欠勤や実働0時間とは扱いません。").font(.caption)
            }
            .font(.subheadline)
        }

        private func duration(_ value: ClosedRange<Int64>) -> String {
            let lower = DepartureCountdown.duration(value.lowerBound)
            let upper = DepartureCountdown.duration(value.upperBound)
            return lower == upper ? lower : lower + "〜" + upper
        }

        private func signedRange(_ value: ClosedRange<Int64>) -> String {
            let lower = signed(value.lowerBound)
            let upper = signed(value.upperBound)
            return lower == upper ? lower : lower + "〜" + upper
        }

        private func signed(_ value: Int64) -> String {
            let prefix = value < 0 ? "−" : "+"
            return prefix + DepartureCountdown.duration(abs(value))
        }
    }
#endif
