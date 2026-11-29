#if os(macOS)
    import SwiftUI
    import WorktimeApplication

    @MainActor
    struct ManagedErasureRecoveryView: View {
        @ObservedObject var model: DesktopModel
        @State private var notice: String?

        var body: some View {
            DisclosureGroup("未完了の全履歴消去を確認") {
                Text("読み取り専用です。消去の再開・マーカーの解除・復元は行いません。").font(.caption)
                Button("消去の状態を確認") { inspect() }
                    .disabled(!canInspect)
                if let notice {
                    Text(notice).font(.caption).textSelection(.enabled)
                }
            }
        }

        private var canInspect: Bool {
            model.sessionLock != nil && !model.ready && model.controller == nil &&
                model.schemaTwoWorkSession == nil && model.schemaTwoInspection == nil &&
                !model.schemaTwoWorkBusy && !model.maintenanceInProgress && !model.choosingBackupDestination
        }

        private func inspect() {
            notice = nil
            guard canInspect else { return }
            do {
                notice = try ManagedErasureRecoverySummary.read(
                    databaseURL: model.databaseURL(), now: DesktopModel.sample().wall
                )
            } catch {
                notice = "消去状態を検証できません。原本とマーカーを変更せず保全してください。"
            }
        }
    }
#endif
