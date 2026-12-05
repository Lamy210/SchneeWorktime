#if os(macOS)
    import Foundation
    import SwiftUI
    import WorktimeApplication

    struct WorktimeMonthCalendar: View {
        let summary: WorktimeSummary
        private let columns = Array(repeating: GridItem(.flexible(minimum: 0), spacing: 2), count: 7)

        var body: some View {
            if let days = try? WorktimeCalendarDay.month(summary), let first = days.first {
                VStack(alignment: .leading, spacing: 4) {
                    Text("月間カレンダー").font(.headline)
                    LazyVGrid(columns: columns, spacing: 4) {
                        ForEach(["月", "火", "水", "木", "金", "土", "日"], id: \.self) { label in
                            Text(label).font(.caption)
                        }
                        ForEach(0 ..< (first.weekday + 5) % 7, id: \.self) { _ in
                            Color.clear.frame(height: 34)
                        }
                        ForEach(days) { day in
                            cell(day)
                        }
                    }
                    Text("空欄は記録なし、または未退勤。休日や欠勤を意味しません。")
                        .font(.caption).foregroundStyle(.secondary)
                }
            }
        }

        private func cell(_ day: WorktimeCalendarDay) -> some View {
            VStack(spacing: 2) {
                Text("\(day.dayNumber)").font(.caption)
                if let record = day.summary {
                    Text(hours(record.worked.lowerBound))
                        .font(.caption2.monospacedDigit())
                        .foregroundStyle(record.worked.lowerBound == record.worked.upperBound ? Color.primary : .orange)
                } else {
                    Text("—").font(.caption2).foregroundStyle(.secondary)
                }
            }
            .frame(maxWidth: .infinity, minHeight: 34)
            .background(
                day.summary == nil ? Color.clear : Color.blue.opacity(0.12),
                in: RoundedRectangle(cornerRadius: 4)
            )
            .opacity(day.isFuture ? 0.45 : 1)
            .accessibilityElement(children: .combine)
            .accessibilityLabel(accessibilityDescription(day))
        }

        private func hours(_ seconds: Int64) -> String {
            "\(seconds / 3600):" + String(format: "%02lld", seconds / 60 % 60)
        }

        private func accessibilityDescription(_ day: WorktimeCalendarDay) -> String {
            guard let record = day.summary else { return "\(day.dayNumber)日、退勤済み記録なし" }
            let lower = DepartureCountdown.duration(record.worked.lowerBound)
            let upper = DepartureCountdown.duration(record.worked.upperBound)
            let duration = lower == upper ? lower : lower + "から" + upper
            return "\(day.dayNumber)日、実働\(duration)"
        }
    }
#endif
