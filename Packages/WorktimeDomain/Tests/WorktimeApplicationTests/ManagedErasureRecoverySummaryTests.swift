import Testing
@testable import WorktimeApplication
import WorktimeStore

struct ManagedErasureRecoverySummaryTests {
    @Test func `progress distinguishes unfinished armed and completion receipt states`() {
        let awaiting = ManagedErasureRecoverySummary.describe(.awaitingProgress(total: 3))
        let armed = ManagedErasureRecoverySummary.describe(.progress(completed: 1, total: 3, armed: true))
        let settled = ManagedErasureRecoverySummary.describe(.progress(completed: 1, total: 3, armed: false))
        let receipt = ManagedErasureRecoverySummary.describe(.completionReceiptPresent)
        #expect(awaiting.contains("3件"))
        #expect(armed.contains("1/3件"))
        #expect(armed.contains("あり"))
        #expect(settled.contains("なし"))
        #expect(receipt.contains("消去完了は未確認"))
    }

    @Test func `source and blocked states do not claim completion`() {
        let source = ManagedErasureRecoverySummary.describe(.needsNewConfirmation)
        let blocked = ManagedErasureRecoverySummary.describe(.blocked)
        #expect(source.contains("未確定消去の取消"))
        #expect(blocked.contains("原本を変更せず"))
    }
}
