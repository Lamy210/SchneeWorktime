#if os(macOS)
    import SwiftUI
    import WorktimeApplication

    @MainActor
    struct SchemaTwoManagedErasureView: View {
        @ObservedObject var model: DesktopModel
        @State private var confirmation: JournalV2ConfirmedManagedErasure?
        @State private var consent = ""
        @State private var notice: String?

        var body: some View {
            DisclosureGroup("DBと登録済み管理ファイルを全履歴消去") {
                Text("勤務履歴・訂正・観測情報・メモと登録済みバックアップ・診断ファイルを消去します。")
                    .font(.caption)
                Text("外部JSON/CSV、設定、別コピー、旧復旧候補は対象外です。物理消去ではありません。")
                    .font(.caption)
                Button("全履歴消去の対象を確定") { prepare() }
                    .disabled(!model.canPreviewSchemaTwoReset)
                if let confirmation {
                    details(confirmation)
                }
                if let notice {
                    Text(notice).font(.caption).foregroundStyle(.orange)
                }
            }
            .onChange(of: model.schemaTwoActionContext) { _, _ in
                if confirmation != nil {
                    clear()
                    notice = "勤務記録が更新されました。対象を再確認してください。"
                }
            }
        }

        private func details(_ value: JournalV2ConfirmedManagedErasure) -> some View {
            let scope = value.scope
            return VStack(alignment: .leading, spacing: 5) {
                Text("勤務日：\(scope.workdays)件／訂正：\(scope.corrections)件")
                Text("現在の勤務メモ：\(scope.currentNotes)件（過去のメモ変更履歴もDB内に含む）")
                Text("バックアップ：\(scope.registeredBackups)件／診断：\(scope.registeredDiagnostics)件")
                Text("照合済み：\(scope.verifiedFiles)件／revision：\(scope.version.revision)")
                if scope.hasActiveWorkday {
                    Text("未終了勤務も消去します。観測更新で確認が失効する場合があります。")
                        .foregroundStyle(.orange)
                }
                Text("元に戻せません。旧世代の限定復元はできなくなります。").foregroundStyle(.orange)
                TextField("確認のため「全履歴削除」と入力", text: $consent)
                Button("全履歴消去を実行", role: .destructive) {
                    model.confirmManagedErasure(value, consent: consent)
                    clear()
                }
                .disabled(consent != "全履歴削除" || !model.canConfirmManagedErasure(value))
                Button("キャンセル") { clear() }
            }
            .font(.caption)
        }

        private func prepare() {
            clear()
            notice = nil
            do {
                confirmation = try model.previewManagedErasure()
            } catch {
                notice = "消去計画を確認できません。管理台帳と記録状態を再確認してください。"
            }
        }

        private func clear() {
            confirmation = nil
            consent = ""
        }
    }
#endif
