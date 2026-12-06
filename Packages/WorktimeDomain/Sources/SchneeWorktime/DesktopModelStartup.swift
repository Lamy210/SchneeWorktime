#if os(macOS)
    import Foundation
    import WorktimeApplication

    extension DesktopModel {
        /// A fail-closed release guard until all UI actions, notifications, history
        /// corrections and reset/rollback operate exclusively on the schema-2 Journal.
        /// DEBUG retains the existing schema-1 developer workflow without migration.
        func schemaTwoStartupBlockReason(url: URL, create: Bool) throws -> String? {
            #if DEBUG
                let allowLegacyDevelopment = true
            #else
                let allowLegacyDevelopment = false
            #endif
            let decision = try DesktopStorageLaunchGuard.decide(
                url: url, createIfMissing: create,
                allowLegacyDevelopment: allowLegacyDevelopment
            )
            switch decision {
            case .legacyDevelopmentOnly:
                return nil
            case .missingDatabase:
                return "勤務データがありません。初めて利用する場合は、新しい勤務記録を作成してください。"
            case .schemaTwoAwaitingUI:
                return "保存済みの勤務記録を読み取り専用で開きました。記録モードを開始すると打刻できます。"
            case .legacyRequiresPreservation:
                return "既存の開発用schema-1データです。自動変換・上書きはしません。保存フォルダ全体を保全してください。"
            case .unknownRequiresPreservation:
                return "未対応の保存形式です。初期化せず、保存フォルダ全体を保全して検証してください。"
            case .newInstallRequiresSchemaTwoUI:
                return "新しい勤務記録は専用の作成操作から開始してください。既存データは上書きしません。"
            }
        }
    }
#endif
