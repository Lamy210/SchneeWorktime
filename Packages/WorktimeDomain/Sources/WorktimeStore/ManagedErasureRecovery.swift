import Foundation

package enum ManagedErasureRecoveryError: Error, Equatable {
    case notResumable, staleConfirmation, missingConsent, notificationsNotSettled
}

/// A recovery confirmation is bound to the exact durable metadata observed.
/// It is not a permission to reset the old database generation.
package struct ManagedErasureRecoveryPlan: Equatable {
    package let snapshot: ManagedErasureRecoverySnapshot
    fileprivate let databaseURL: URL
    fileprivate let identity: DatabaseFileGuard.Identity
    fileprivate let markers: RecoveryMarkers
    fileprivate let intent: ManagedHistoryErasureIntent
}

private struct RecoveryMarkers: Equatable {
    let intent: Data?
    let progress: Data?
    let receipt: Data?
    let registry: Data?

    static func read(in root: URL) throws -> Self {
        func read(_ name: String, maxBytes: Int) throws -> Data? {
            try ManagedErasureRecoveryInspection.readMarker(name, in: root, maxBytes: maxBytes)
        }

        return try Self(
            intent: read(ManagedHistoryErasureIntentFile.filename, maxBytes: ManagedHistoryErasureIntent.maxBytes),
            progress: read(
                ManagedHistoryErasureProgressFile.filename, maxBytes: ManagedHistoryErasureProgressFile.maxBytes
            ),
            receipt: read(ManagedHistoryErasureCompletion.filename, maxBytes: ManagedHistoryErasureIntent.maxBytes),
            registry: read(ManagedHistoryRegistryFile.filename, maxBytes: ManagedHistoryRegistry.maxBytes)
        )
    }
}

/// Only called by explicit maintenance under an exclusive owner lock and
/// without writable sessions. Never invoked by startup or automatic retries.
package enum ManagedErasureRecovery {
    package static func preview(databaseURL: URL, now: Int64) throws -> ManagedErasureRecoveryPlan {
        let url = try DatabaseFileGuard.canonicalURL(databaseURL)
        let identity = try DatabaseFileGuard.preservationIdentity(url)
        let root = url.deletingLastPathComponent()
        let before = try RecoveryMarkers.read(in: root)
        let snapshot = try ManagedErasureRecoveryInspection.inspect(databaseURL: url, now: now)
        let intent = try recoveryIntent(snapshot: snapshot, markers: before, databaseURL: url, now: now)
        guard try RecoveryMarkers.read(in: root) == before,
              try DatabaseFileGuard.preservationIdentity(url) == identity
        else {
            throw ManagedErasureRecoveryError.staleConfirmation
        }
        return ManagedErasureRecoveryPlan(
            snapshot: snapshot, databaseURL: url, identity: identity, markers: before, intent: intent
        )
    }

    private static func recoveryIntent(
        snapshot: ManagedErasureRecoverySnapshot, markers: RecoveryMarkers, databaseURL: URL, now: Int64
    ) throws -> ManagedHistoryErasureIntent {
        switch snapshot {
        case .awaitingProgress, .progress:
            guard markers.receipt == nil, let bytes = markers.intent else {
                throw ManagedErasureRecoveryError.notResumable
            }
            return try ManagedHistoryErasureIntent.decode(bytes)
        case .completionReceiptPresent:
            guard let bytes = markers.receipt else { throw ManagedErasureRecoveryError.notResumable }
            let intent = try ManagedHistoryErasureIntent.decode(bytes)
            try ManagedHistoryErasureCompletion.verifyRecovery(databaseURL: databaseURL, intent: intent, now: now)
            return intent
        case .none, .needsNewConfirmation, .blocked:
            throw ManagedErasureRecoveryError.notResumable
        }
    }

    /// The caller independently settles owned notifications, stops writers,
    /// and holds the owner lock throughout. Never retry after uncertainty.
    package static func resume(
        _ plan: ManagedErasureRecoveryPlan, consent: String, notificationsSettled: Bool, now: Int64
    ) throws {
        guard consent == "全履歴削除を再開" else { throw ManagedErasureRecoveryError.missingConsent }
        guard notificationsSettled else { throw ManagedErasureRecoveryError.notificationsNotSettled }
        guard try preview(databaseURL: plan.databaseURL, now: now) == plan else {
            throw ManagedErasureRecoveryError.staleConfirmation
        }
        let url = plan.databaseURL
        let intent = plan.intent
        switch plan.snapshot {
        case .awaitingProgress:
            try ManagedHistoryFileErasure.initialize(databaseURL: url, intent: intent, now: now)
            try advance(plan, startingAt: 0, now: now)
        case let .progress(completed, _, _):
            try advance(plan, startingAt: completed, now: now)
        case .completionReceiptPresent:
            break
        case .none, .needsNewConfirmation, .blocked:
            throw ManagedErasureRecoveryError.notResumable
        }
        try ManagedHistoryErasureCompletion.finish(databaseURL: url, intent: intent, now: now)
    }

    private static func advance(_ plan: ManagedErasureRecoveryPlan, startingAt: Int, now: Int64) throws {
        let total = plan.intent.registry.entries.count
        for index in startingAt ..< total {
            let step = try ManagedHistoryFileErasure.advance(
                databaseURL: plan.databaseURL, intent: plan.intent, now: now
            )
            guard step == .advanced(completed: index + 1, total: total) else {
                throw ManagedHistoryPersistenceError.verificationFailed
            }
        }
    }
}
