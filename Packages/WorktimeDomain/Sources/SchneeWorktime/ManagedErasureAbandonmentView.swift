#if os(macOS)
    import SwiftUI
    import WorktimeStore

    @MainActor
    struct ManagedErasureAbandonmentView: View {
        @ObservedObject var model: DesktopModel
        @State private var plan: ManagedErasureAbandonmentPlan?
        @State private var consent = ""
        @State private var notice: String?

        var body: some View {
            DisclosureGroup("未確定の全履歴消去を取り消す") {
                Text("DB消去が未確定で全管理ファイルが一致する場合だけ、消去計画を解除できます。")
                    .font(.caption)
                Button("取消可能な状態か確認") { prepare() }
                    .disabled(!model.canPreviewErasureAbandonment)
                if let plan {
                    details(plan)
                }
                if let notice {
                    Text(notice).font(.caption)
                }
            }
            .onChange(of: model.canPreviewErasureAbandonment) { _, allowed in
                if !allowed {
                    clear()
                }
            }
        }

        private func details(_ value: ManagedErasureAbandonmentPlan) -> some View {
            VStack(alignment: .leading, spacing: 5) {
                Text("登録済み管理ファイル：\(value.registeredFiles)件")
                Text("勤務記録、観測情報、管理バックアップは削除しません。消去の実行には別の確認が必要です。")
                TextField("「未確定の消去を取り消す」と入力", text: $consent)
                Button("消去計画のみ取り消す") {
                    model.confirmErasureAbandonment(value, consent: consent)
                    clear()
                }
                .disabled(consent != "未確定の消去を取り消す" || !model.canConfirmErasureAbandonment)
                Button("確認をキャンセル") { clear() }
            }
            .font(.caption)
        }

        private func prepare() {
            clear()
            notice = nil
            do {
                plan = try model.previewErasureAbandonment()
            } catch {
                notice = "取消可能と確認できません。原本やマーカーを変更せず、消去状態を確認してください。"
            }
        }

        private func clear() {
            plan = nil
            consent = ""
        }
    }
#endif
