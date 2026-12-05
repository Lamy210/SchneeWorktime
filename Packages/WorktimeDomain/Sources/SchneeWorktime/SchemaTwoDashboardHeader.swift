#if os(macOS)
    import Foundation
    import SwiftUI
    import WorktimeApplication
    import WorktimeDomain

    struct SchemaTwoDashboardHeader: View {
        let glance: WorktimeGlance?
        let compact: Bool

        var body: some View {
            if let glance {
                let summary = WorktimeDashboardSummary(glance)
                VStack(alignment: .leading, spacing: 6) {
                    if WorktimeDisplayDay.isPreviousEndedDay(glance.day, now: Date()) {
                        Text("前回の勤務記録").font(.caption).foregroundStyle(.secondary)
                    }
                    Label(stateLabel(summary.state), systemImage: stateIcon(summary.state))
                        .font(.headline)
                    goalContent(summary)
                    Text("実働：\(rangeLabel(summary.worked)) / \(DepartureCountdown.duration(summary.target))")
                        .font(.subheadline.monospacedDigit())
                    Text("目標まで：\(rangeLabel(summary.remaining))")
                        .font(.caption.monospacedDigit())
                    if !compact {
                        ProgressView(value: Double(min(summary.worked.lowerBound, summary.target)),
                                     total: Double(summary.target))
                            .accessibilityLabel("確認済み実働の目標達成率")
                            .accessibilityValue(rangeLabel(summary.worked) + " / " +
                                DepartureCountdown.duration(summary.target))
                    }
                    if !compact {
                        restContent(summary)
                        if let start = glance.day.intervals.first?.start {
                            Text("始業実績：\(timeLabel(start))").font(.caption)
                        }
                    }
                    if summary.needsReview {
                        Label("要確認区間あり・実働は範囲で表示", systemImage: "exclamationmark.triangle")
                            .font(.caption)
                            .foregroundStyle(.orange)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            } else {
                Label("勤務開始前", systemImage: "clock").font(.headline)
                Text("勤務開始を選択して今日の記録を作成します。").font(.caption)
            }
        }

        @ViewBuilder
        private func goalContent(_ summary: WorktimeDashboardSummary) -> some View {
            switch summary.goal {
            case let .projected(earliest, departure):
                Text("休憩込み退勤見込み").font(.caption)
                Text(timeLabel(departure)).font(.title2.monospacedDigit())
                    .accessibilityLabel("休憩込み退勤見込み")
                    .accessibilityValue(timeLabel(departure))
                if !compact {
                    Text("最短目標達成：\(timeLabel(earliest))").font(.caption)
                }
                Text("予測値・退勤実績ではありません。").font(.caption).foregroundStyle(.secondary)
            case .reached:
                Text("確認済み実働が目標に到達").font(.title3)
            case .uncertain:
                Text("退勤見込み未確定・要確認").font(.title3)
            case .onBreak:
                Text("休憩終了後に退勤見込みを再計算").font(.subheadline)
            case .ended:
                if let endedAt = summary.endedAt {
                    Text("退勤実績").font(.caption)
                    Text(timeLabel(endedAt)).font(.title2.monospacedDigit())
                } else {
                    Text("退勤済み・終了時刻を確認してください").font(.subheadline)
                }
            }
        }

        @ViewBuilder
        private func restContent(_ summary: WorktimeDashboardSummary) -> some View {
            Text("取得済み休憩：\(DepartureCountdown.duration(summary.recordedRest))").font(.caption)
            Text("残り予定休憩：\(DepartureCountdown.duration(summary.remainingRest))").font(.caption)
        }

        private func stateLabel(_ state: WorkdayState) -> String {
            switch state {
            case .working: "勤務中"
            case .onBreak: "休憩中"
            case .ended: "退勤済み"
            }
        }

        private func stateIcon(_ state: WorkdayState) -> String {
            switch state {
            case .working: "clock"
            case .onBreak: "cup.and.saucer"
            case .ended: "checkmark.circle"
            }
        }

        private func timeLabel(_ instant: Int64) -> String {
            Date(timeIntervalSince1970: Double(instant)).formatted(.dateTime.month().day().hour().minute())
        }

        private func rangeLabel(_ value: ClosedRange<Int64>) -> String {
            let lower = DepartureCountdown.duration(value.lowerBound)
            let upper = DepartureCountdown.duration(value.upperBound)
            return lower == upper ? lower : "\(lower)〜\(upper)"
        }
    }
#endif
