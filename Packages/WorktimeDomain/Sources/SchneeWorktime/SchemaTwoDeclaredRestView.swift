#if os(macOS)
    import SwiftUI
    import WorktimeApplication
    import WorktimeDomain

    @MainActor
    struct SchemaTwoDeclaredRestView: View {
        @ObservedObject var model: DesktopModel
        let day: Workday
        var onSaved: (() -> Void)?
        @State private var minutes = ""
        @State private var intent: DeclaredRestIntent?
        @State private var notice: String?

        var body: some View {
            DisclosureGroup("休憩合計を申告") {
                Text("実際の休憩時刻が不明な場合に、記録済みの休憩を含む合計分数を申告します。")
                    .font(.caption)
                TextField("合計（分）", text: $minutes)
                    .accessibilityLabel("記録済みを含む休憩合計（分）")
                Button("合計の変更を確認") {
                    if let value = Int64(minutes), (0 ... 1440).contains(value) {
                        prepare(value * 60)
                    }
                }
                .disabled(Int64(minutes).map { !(0 ... 1440).contains($0) } ?? true)
                if day.declaredRestTotal != nil {
                    Button("合計の申告を解除") { prepare(nil) }
                }
                if let intent {
                    confirmation(intent)
                }
                if let notice {
                    Text(notice).font(.caption)
                }
            }
            .disabled(!model.schemaTwoCompletedAttendanceEnabled)
            .onChange(of: minutes) { _, _ in intent = nil }
            .onChange(of: day.revision) { _, _ in intent = nil }
        }

        private func confirmation(_ value: DeclaredRestIntent) -> some View {
            VStack(alignment: .leading, spacing: 4) {
                let result = value.proposal.after
                Text("訂正後の実働：\(DepartureCountdown.duration(result.bounds.lower))")
                Text("訂正後の休憩：\(DepartureCountdown.duration(result.recordedRest))")
                Text("位置不明の休憩を含む間は勤務の再開や区間訂正ができません。")
                    .font(.caption)
                Button("申告内容を保存") { save(value) }
                    .buttonStyle(.borderedProminent)
                Button("取消") { intent = nil }
            }
        }

        private func prepare(_ total: Int64?) {
            intent = nil
            do {
                intent = try model.previewDeclaredRest(dayID: day.id, total: total)
                notice = nil
            } catch {
                notice = "未確認時間、既知休憩、勤務状態と入力値を確認してください。"
            }
        }

        private func save(_ value: DeclaredRestIntent) {
            intent = nil
            do {
                try model.commitDeclaredRest(value)
                notice = "休憩合計を更新しました。"
                onSaved?()
            } catch {
                notice = "保存を確認できません。履歴を再確認してください。"
            }
        }
    }
#endif
