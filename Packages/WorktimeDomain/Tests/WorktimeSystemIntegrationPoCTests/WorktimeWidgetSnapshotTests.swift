import Testing
@testable import WorktimeSystemIntegrationPoC

struct WorktimeWidgetSnapshotTests {
    @Test func `snapshot does not extrapolate and expires at exact boundary`() throws {
        let snapshot = try #require(WorktimeWidgetSnapshot(
            completedSeconds: 3600, capturedAt: 100, expiresAt: 1000
        ))
        #expect(snapshot.visibleSeconds(at: 99) == nil)
        #expect(snapshot.visibleSeconds(at: 100) == 3600)
        #expect(snapshot.visibleSeconds(at: 999) == 3600)
        #expect(snapshot.visibleSeconds(at: 1000) == nil)
    }

    @Test func `invalid and overly long snapshots are rejected`() {
        #expect(WorktimeWidgetSnapshot(completedSeconds: -1, capturedAt: 100, expiresAt: 200) == nil)
        #expect(WorktimeWidgetSnapshot(completedSeconds: 0, capturedAt: -1, expiresAt: 200) == nil)
        #expect(WorktimeWidgetSnapshot(completedSeconds: 0, capturedAt: 100, expiresAt: 100) == nil)
        #expect(WorktimeWidgetSnapshot(completedSeconds: 0, capturedAt: 100, expiresAt: 1001) == nil)
    }
}
