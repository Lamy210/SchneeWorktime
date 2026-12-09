#if os(macOS)
    import AppKit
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
                Button("既存の隔離候補と元バックアップを再検証") { model.chooseIsolatedRecoveryInspection() }
                    .disabled(!model.canPreserveUnavailableDatabase || model.schemaTwoInspection != nil)
                Text("一致しても復元を許可するものではありません。").font(.caption)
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

        func chooseIsolatedRecoveryInspection() {
            guard canPreserveUnavailableDatabase, schemaTwoInspection == nil else { return }
            choosingBackupDestination = true
            defer { choosingBackupDestination = false }
            backupNotice = nil
            guard let archive = BackupInspectionPanel.choose(initialDirectory: nil),
                  let directory = chooseExistingCandidateDirectory()
            else { return }
            guard sessionLock != nil, !ready, controller == nil, schemaTwoWorkSession == nil,
                  schemaTwoInspection == nil, !schemaTwoWorkBusy, !maintenanceInProgress
            else { return }
            do {
                let source = try databaseURL()
                let now = try Self.sample().wall
                runUnavailableMaintenance(failure: "候補の一致を確認できません。原本・候補を変更しないでください。") {
                    let result = try JournalV2IsolatedRecovery.reinspect(
                        archive: archive, liveDatabase: source, in: directory, now: now
                    )
                    return "候補の全行が一致しました（revision \(result.candidateVersion.revision)）。採用はしていません。"
                }
            } catch {
                backupNotice = "候補の再検証を開始できません。原本と候補を変更しないでください。"
            }
        }

        private func chooseExistingCandidateDirectory() -> URL? {
            let panel = NSOpenPanel()
            panel.title = "検査する隔離候補フォルダ"
            panel.prompt = "この候補を検査"
            panel.message = "candidate.sqlite と完了マーカーがある所有者専用フォルダを選択してください。"
            panel.canChooseFiles = false
            panel.canChooseDirectories = true
            panel.allowsMultipleSelection = false
            panel.canCreateDirectories = false
            panel.resolvesAliases = false
            guard panel.runModal() == .OK else { return nil }
            return panel.url
        }
    }
#endif
