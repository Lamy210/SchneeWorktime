#if os(macOS)
    import SwiftUI

    struct WorktimeDurationSetting: View {
        let title: String
        @Binding var value: Int
        let range: ClosedRange<Int>

        var body: some View {
            VStack(alignment: .leading, spacing: 4) {
                HStack {
                    Text(title)
                    Spacer()
                    Text("\(value / 60)時間\(value % 60)分").monospacedDigit()
                }
                HStack {
                    TextField(title + "（分）", value: $value, format: .number)
                        .textFieldStyle(.roundedBorder)
                        .accessibilityLabel(title + "の分数")
                    Stepper(title, value: $value, in: range, step: 5).labelsHidden()
                }
                Text("分単位・\(range.lowerBound)〜\(range.upperBound)分").font(.caption)
            }
        }
    }
#endif
