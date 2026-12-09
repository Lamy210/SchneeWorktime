import Foundation

/// Synthetic, display-only PoC. No journal dependency, persistent storage or data sharing.
package struct WorktimeWidgetSnapshot: Sendable, Equatable {
    package let completedSeconds: Int64
    package let capturedAt: Int64
    package let expiresAt: Int64

    package init?(completedSeconds: Int64, capturedAt: Int64, expiresAt: Int64) {
        guard completedSeconds >= 0, capturedAt >= 0, expiresAt > capturedAt,
              expiresAt - capturedAt <= 900
        else { return nil }
        self.completedSeconds = completedSeconds
        self.capturedAt = capturedAt
        self.expiresAt = expiresAt
    }

    package func visibleSeconds(at now: Int64) -> Int64? {
        guard capturedAt <= now, now < expiresAt else { return nil }
        return completedSeconds
    }
}
