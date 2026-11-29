#if os(macOS)
    import SwiftUI

    @MainActor
    struct PreservationBackupView: View {
        @ObservedObject var model: DesktopModel

        var body: some View {
            DisclosureGroup("起動できない記録の保全") {
                Text("保存済み履歴のみの平文JSONです。観測情報の追記・退勤・復元は行いません。").font(.caption)
                Text("保存フォルダ外の所有者専用ローカルフォルダを選択してください。").font(.caption)
                Button("読取専用で履歴を保全") { model.choosePreservationDestination() }
                    .disabled(!model.canPreserveUnavailableDatabase)
                if let notice = model.backupNotice {
                    Text(notice).font(.caption).textSelection(.enabled)
                }
                Text("論理履歴が読めない場合はDB本体とSQLite補助ファイルのバイト保全を試せます。")
                    .font(.caption)
                Button("破損DBと補助ファイルを別フォルダへ保全") {
                    model.chooseRawPreservationDestination()
                }
                .disabled(!model.canPreserveUnavailableDatabase || model.schemaTwoInspection != nil)
                Text("復元は行いません。未完了消去中は拒否します。保存フォルダ全体の保全を優先してください。")
                    .font(.caption)
            }
        }
    }
#endif
