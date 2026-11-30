#if os(macOS)
    import SwiftUI
    import WorktimeStore

    @MainActor
    struct SchemaTwoIsolatedRecoveryView: View {
        @ObservedObject var model: DesktopModel

        var body: some View {
            DisclosureGroup("外部バックアップから隔離復旧候補を作成") {
                Text("先に原本を保全してください。候補は検査専用で、現在のDBへ復元しません。").font(.caption)
                Text("旧履歴の外部コピーを明示的に選択します。観測Checkpointは移植しません。").font(.caption)
                Button("バックアップと保存先を選択") { model.chooseIsolatedRecoveryDestination() }
                    .disabled(!model.canPreserveUnavailableDatabase || model.schemaTwoInspection != nil)
            }
        }
    }

    extension DesktopModel {
        func chooseIsolatedRecoveryDestination() {
            guard canPreserveUnavailableDatabase, schemaTwoInspection == nil else { return }
            choosingBackupDestination = true
            defer { choosingBackupDestination = false }
            backupNotice = nil
            guard let archive = BackupInspectionPanel.choose(initialDirectory: nil),
                  let directory = WorktimeExportFormat.backup.chooseDirectory(initialDirectory: nil)
            else { return }
            guard sessionLock != nil, !ready, controller == nil, schemaTwoWorkSession == nil,
                  schemaTwoInspection == nil, !schemaTwoWorkBusy, !maintenanceInProgress
            else { return }
            do {
                let source = try databaseURL()
                let now = try Self.sample().wall
                runUnavailableMaintenance(failure: "候補生成を確認できません。部分候補と原本を保全してください。") {
                    let result = try JournalV2IsolatedRecovery.create(
                        archive: archive, liveDatabase: source, in: directory, now: now
                    )
                    return "隔離候補：\(result.databaseURL.path)。現在DBは未変更です。自動採用しません。"
                }
            } catch {
                backupNotice = "候補生成を確認できません。原本を変更せず、部分候補・保存先・空き容量を確認してください。"
            }
        }
    }
#endif
