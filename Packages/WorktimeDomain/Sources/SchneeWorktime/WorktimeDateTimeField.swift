#if os(macOS)
    import Foundation
    import SwiftUI
    import WorktimeApplication

    struct WorktimeDateTimeField: View {
        let title: String
        @Binding var date: Date
        @Binding var pendingInput: Bool
        @State private var typedTime = ""
        @State private var invalid = false

        var body: some View {
            VStack(alignment: .leading, spacing: 5) {
                DatePicker(title, selection: $date, displayedComponents: [.date, .hourAndMinute])
                HStack {
                    TextField("HH:mm（例 09:30）", text: timeBinding)
                        .textFieldStyle(.roundedBorder)
                        .accessibilityLabel("24時間表記の時刻")
                        .onSubmit { apply() }
                    Button("反映") { apply() }
                        .disabled(typedTime.isEmpty)
                }
                if pendingInput {
                    Text("反映するまで確認・保存できません。").font(.caption)
                    Button("時刻入力を取り消す") { clear() }
                }
                if invalid {
                    Text("時刻が無効、または夏時間で一意に決まりません。日時を確認してください。")
                        .font(.caption).foregroundStyle(.orange)
                }
            }
            .onChange(of: date) { _, _ in invalid = false }
            .onDisappear { clear() }
        }

        private var timeBinding: Binding<String> {
            Binding {
                typedTime
            } set: { value in
                typedTime = value
                pendingInput = !value.isEmpty
                invalid = false
            }
        }

        private func clear() {
            typedTime = ""
            pendingInput = false
            invalid = false
        }

        private func apply() {
            guard let clock = WorktimeClockInput(typedTime),
                  let resolved = clock.resolve(on: date, calendar: .current)
            else {
                invalid = true
                return
            }
            date = resolved
            clear()
        }
    }

    struct WorktimeBoundaryTimeField: View {
        let original: Int64
        @Binding var minutes: String
        @Binding var pendingInput: Bool

        private var chosen: Binding<Date> {
            Binding {
                let offset = Int64(minutes).flatMap { (-1440 ... 1440).contains($0) ? $0 : nil } ?? 0
                return Date(timeIntervalSince1970: Double(original) + Double(offset) * 60)
            } set: { date in
                minutes = WorktimeClockInput.offsetMinutes(from: original, to: date).map(String.init) ?? ""
            }
        }

        var body: some View {
            VStack(alignment: .leading, spacing: 5) {
                WorktimeDateTimeField(title: "変更後の日時", date: chosen, pendingInput: $pendingInput)
                    .id(original)
                DisclosureGroup("分単位で微調整") {
                    TextField("変更分（分、前倒しは負数）", text: $minutes)
                }
                Text("元の秒は維持します。変更は保存前に確認できます。").font(.caption)
            }
        }
    }
#endif
