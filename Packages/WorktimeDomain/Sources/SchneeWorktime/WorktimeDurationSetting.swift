#if os(macOS)
    import SwiftUI

    struct WorktimeDurationSetting: View {
        let title: String
        @Binding var value: Int
        let range: ClosedRange<Int>
        @State private var typed = ""

        var body: some View {
            VStack(alignment: .leading, spacing: 4) {
                HStack {
                    Text(title)
                    Spacer()
                    Text("\(value / 60)時間\(value % 60)分").monospacedDigit()
                }
                HStack {
                    TextField(title + "（分）", text: $typed)
                        .textFieldStyle(.roundedBorder)
                        .accessibilityLabel(title + "の分数")
                        .onSubmit { apply() }
                    Button("設定") { apply() }
                        .disabled(parsed == nil)
                    if range.contains(value) {
                        Stepper(title, value: $value, in: range, step: 5).labelsHidden()
                    }
                }
                Text("設定を押した値を次回勤務に使用。\(range.lowerBound)〜\(range.upperBound)分").font(.caption)
                if !typed.isEmpty, parsed == nil {
                    Text("設定範囲内の整数を入力してください。").font(.caption).foregroundStyle(.orange)
                }
            }
            .onChange(of: value) { _, _ in typed = "" }
        }

        private var parsed: Int? {
            guard let number = Int(typed), range.contains(number) else { return nil }
            return number
        }

        private func apply() {
            guard let parsed else { return }
            value = parsed
            typed = ""
        }
    }
#endif
