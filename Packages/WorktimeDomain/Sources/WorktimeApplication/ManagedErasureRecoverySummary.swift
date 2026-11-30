import Foundation
import WorktimeStore

package enum ManagedErasureRecoverySummary {
    package static func read(databaseURL: URL, now: Int64) throws -> String {
        try describe(ManagedErasureRecoveryInspection.inspect(databaseURL: databaseURL, now: now))
    }

    package static func describe(_ snapshot: ManagedErasureRecoverySnapshot) -> String {
        switch snapshot {
        case .none:
            "未完了消去のマーカーは見つかりません。"
        case .needsNewConfirmation:
            "旧保存世代を確認しました。未確定消去の取消を検討してください。"
        case let .awaitingProgress(total):
            "新しい空の保存世代を確認しました。管理ファイル\(total)件の進捗初期化は未確認です。"
        case let .progress(completed, total, armed):
            "永続進捗：\(completed)/\(total)件。処理中の対象：\(armed ? "あり" : "なし")。"
        case .completionReceiptPresent:
            "完了処理のマーカーがあります。消去完了は未確認です。"
        case .blocked:
            "消去状態に不一致があります。原本を変更せず保全してください。"
        }
    }
}
