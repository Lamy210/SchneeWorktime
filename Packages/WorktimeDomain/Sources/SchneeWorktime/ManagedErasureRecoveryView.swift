#if os(macOS)
    import SwiftUI
    import WorktimeApplication
    import WorktimeStore

    @MainActor
    struct ManagedErasureRecoveryView: View {
        @ObservedObject var model: DesktopModel
        @State private var notice: String?
        @State private var plan: ManagedErasureRecoveryPlan?
        @State private var consent = ""

        var body: some View {
            DisclosureGroup("未完了の全履歴消去を確認・再開") {
                Text("状態確認と再開対象の確認は読み取り専用です。自動的には消去を再開しません。").font(.caption)
                Button("消去の状態を確認") { inspect() }
                    .disabled(!model.canPreviewErasureRecovery)
                if let notice {
                    Text(notice).font(.caption).textSelection(.enabled)
                }
                Button("消去の再開対象を確認") { prepare() }
                    .disabled(!model.canPreviewErasureRecovery)
                if let plan {
                    details(plan)
                }
            }
            .onChange(of: model.canPreviewErasureRecovery) { _, allowed in
                if !allowed {
                    clear()
                }
            }
        }

        private func details(_ value: ManagedErasureRecoveryPlan) -> some View {
            VStack(alignment: .leading, spacing: 5) {
                Text(ManagedErasureRecoverySummary.describe(value.snapshot))
                Text("確定済みの空DBと残存管理ファイルを照合しました。旧勤務履歴は復元しません。")
                Text("登録済み対象のみを処理します。外部コピーは対象外で、物理消去ではありません。")
                Text("再開後は元に戻せません。").foregroundStyle(.orange)
                TextField("「全履歴削除を再開」と入力", text: $consent)
                Button("全履歴消去を再開", role: .destructive) {
                    model.confirmErasureRecovery(value, consent: consent)
                    clear()
                }
                .disabled(consent != "全履歴削除を再開" || !model.canConfirmErasureRecovery)
                Button("確認をキャンセル") { clear() }
            }
            .font(.caption)
        }

        private func inspect() {
            clear()
            notice = nil
            guard model.canPreviewErasureRecovery else { return }
            do {
                notice = try ManagedErasureRecoverySummary.read(
                    databaseURL: model.databaseURL(), now: DesktopModel.sample().wall
                )
            } catch {
                notice = "消去状態を検証できません。原本とマーカーを変更せず保全してください。"
            }
        }

        private func prepare() {
            clear()
            notice = nil
            do {
                plan = try model.previewErasureRecovery()
            } catch {
                notice = "再開可能と確認できません。原本を変更せず消去状態を再確認してください。"
            }
        }

        private func clear() {
            plan = nil
            consent = ""
        }
    }
#endif
