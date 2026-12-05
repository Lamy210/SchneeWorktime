#if os(macOS)
    import Foundation
    import SwiftUI
    import WorktimeApplication
    import WorktimeDomain

    struct WorktimeHistoryCard: View {
        let row: WorktimeHistoryRow

        var body: some View {
            VStack(alignment: .leading, spacing: 4) {
                Text(time(row.startedAt)).font(.headline)
                Text("退勤：\(time(row.endedAt))").font(.caption)
                Text("実働：\(duration(row.worked)) / \(DepartureCountdown.duration(row.target))")
                    .font(.subheadline.monospacedDigit())
                Text("休憩：\(DepartureCountdown.duration(row.rest)) · 訂正：\(row.corrections)件").font(.caption)
                if row.worked.lowerBound != row.worked.upperBound {
                    Label("要確認区間あり", systemImage: "exclamationmark.triangle").font(.caption)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(8)
            .background(.quaternary, in: RoundedRectangle(cornerRadius: 8))
            .accessibilityElement(children: .combine)
        }

        private func time(_ instant: Int64) -> String {
            Date(timeIntervalSince1970: Double(instant)).formatted(.dateTime.year().month().day().hour().minute())
        }

        private func duration(_ range: ClosedRange<Int64>) -> String {
            let lower = DepartureCountdown.duration(range.lowerBound)
            let upper = DepartureCountdown.duration(range.upperBound)
            return lower == upper ? lower : "\(lower)〜\(upper)"
        }
    }

    struct WorktimeRecordTimeline: View {
        let glance: WorktimeGlance

        var body: some View {
            DisclosureGroup("勤務・休憩のタイムライン") {
                if let total = glance.day.declaredRestTotal {
                    Text("休憩合計の申告：\(DepartureCountdown.duration(total))。区間には位置不明の休憩を含みます。")
                        .font(.caption).foregroundStyle(.orange)
                }
                ForEach(Array(glance.day.intervals.enumerated()), id: \.offset) { _, interval in
                    VStack(alignment: .leading, spacing: 3) {
                        Label(kindLabel(interval.kind), systemImage: kindIcon(interval.kind))
                        Text("\(time(interval.start)) 〜 \(interval.end.map(time) ?? "継続中")").monospacedDigit()
                        if containsUnconfirmedWork(interval) {
                            Text("要確認時間を含む勤務区間").foregroundStyle(.orange)
                        }
                    }
                    .font(.caption)
                    .accessibilityElement(children: .combine)
                }
                ForEach(Array(glance.reviewableGaps.enumerated()), id: \.offset) { _, gap in
                    Label("要確認：\(time(gap.start)) 〜 \(time(gap.end))", systemImage: "exclamationmark.triangle")
                        .font(.caption).foregroundStyle(.orange)
                }
            }
        }

        private func containsUnconfirmedWork(_ interval: RecordedInterval) -> Bool {
            guard interval.kind == .work else { return false }
            return glance.reviewableGaps.contains {
                $0.start < (interval.end ?? glance.observedAt) && $0.end > interval.start
            }
        }

        private func kindLabel(_ kind: IntervalKind) -> String {
            switch kind {
            case .work: "勤務記録"
            case .rest: "休憩記録"
            case .gap: "非勤務"
            }
        }

        private func kindIcon(_ kind: IntervalKind) -> String {
            switch kind {
            case .work: "briefcase"
            case .rest: "cup.and.saucer"
            case .gap: "minus.circle"
            }
        }

        private func time(_ instant: Int64) -> String {
            Date(timeIntervalSince1970: Double(instant)).formatted(.dateTime.month().day().hour().minute().second())
        }
    }
#endif
