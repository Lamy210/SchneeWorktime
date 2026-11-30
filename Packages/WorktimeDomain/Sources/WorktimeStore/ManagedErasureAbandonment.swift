import Foundation

#if canImport(Darwin)
    import Darwin
#else
    import Glibc
#endif

package enum ManagedErasureAbandonmentError: Error, Equatable {
    case notAbandonable, staleConfirmation, missingConsent, notificationsNotSettled
}

/// Only a verified source generation with no progress or receipt can be
/// abandoned. This plan never authorizes deleting work records or backups.
package struct ManagedErasureAbandonmentPlan {
    package var registeredFiles: Int {
        intent.registry.entries.count
    }

    fileprivate let databaseURL: URL
    fileprivate let session: JournalV2Session
    fileprivate let identity: DatabaseFileGuard.Identity
    fileprivate let intent: ManagedHistoryErasureIntent
    fileprivate let intentBytes: Data
    fileprivate let registryBytes: Data
}

package enum ManagedErasureAbandonment {
    /// Caller holds the exclusive owner lock with no writable session.
    package static func preview(databaseURL: URL, now: Int64) throws -> ManagedErasureAbandonmentPlan {
        let url = try DatabaseFileGuard.canonicalURL(databaseURL)
        let root = url.deletingLastPathComponent()
        try requireNoProgress(in: root)
        let marker = root.appendingPathComponent(ManagedHistoryErasureIntentFile.filename)
        let registryURL = root.appendingPathComponent(ManagedHistoryRegistryFile.filename)
        let bytes = try BackupFile.load(marker, maxBytes: ManagedHistoryErasureIntent.maxBytes)
        let registryBytes = try BackupFile.load(registryURL, maxBytes: ManagedHistoryRegistry.maxBytes)
        let intent = try ManagedHistoryErasureIntent.decode(bytes)
        let registry = try ManagedHistoryRegistry.decode(registryBytes)
        let identity = try DatabaseFileGuard.preservationIdentity(url)
        let session = try JournalV2Repository.inspectReadOnly(url: url, now: now)
        let inventory = try ManagedHistoryInventoryReader.inspect(applicationDirectory: root, registry: registry)
        guard intent.assess(session: session, registry: registry, inventory: inventory) == .needsNewConfirmation else {
            throw ManagedErasureAbandonmentError.notAbandonable
        }
        guard try BackupFile.load(marker, maxBytes: ManagedHistoryErasureIntent.maxBytes) == bytes,
              try BackupFile.load(registryURL, maxBytes: ManagedHistoryRegistry.maxBytes) == registryBytes,
              try DatabaseFileGuard.preservationIdentity(url) == identity
        else { throw ManagedErasureAbandonmentError.staleConfirmation }
        try requireNoProgress(in: root)
        return ManagedErasureAbandonmentPlan(
            databaseURL: url, session: session, identity: identity, intent: intent,
            intentBytes: bytes, registryBytes: registryBytes
        )
    }

    /// Only removes the fixed, byte-matched intent. Never retries a reset or
    /// restores any data. Caller must settle notifications and stop writers.
    package static func abandon(
        _ plan: ManagedErasureAbandonmentPlan, consent: String, notificationsSettled: Bool, now: Int64
    ) throws {
        guard consent == "未確定の消去を取り消す" else { throw ManagedErasureAbandonmentError.missingConsent }
        guard notificationsSettled else { throw ManagedErasureAbandonmentError.notificationsNotSettled }
        let current = try preview(databaseURL: plan.databaseURL, now: now)
        guard current.identity == plan.identity, current.intentBytes == plan.intentBytes,
              current.registryBytes == plan.registryBytes,
              JournalV2Repository.sameCommittedState(plan.session, current.session)
        else { throw ManagedErasureAbandonmentError.staleConfirmation }
        let root = plan.databaseURL.deletingLastPathComponent()
        try requireNoProgress(in: root)
        try BackupFile.removeMetadata(
            at: root.appendingPathComponent(ManagedHistoryErasureIntentFile.filename),
            matching: plan.intentBytes, maxBytes: ManagedHistoryErasureIntent.maxBytes
        )
        guard try !ManagedHistoryStartupFence.hasPending(in: root) else {
            throw ManagedErasureAbandonmentError.notAbandonable
        }
    }

    private static func requireNoProgress(in root: URL) throws {
        for name in [ManagedHistoryErasureProgressFile.filename, ManagedHistoryErasureCompletion.filename] {
            var info = stat()
            let path = root.appendingPathComponent(name).path
            guard lstat(path, &info) != 0 else { throw ManagedErasureAbandonmentError.notAbandonable }
            let code = errno
            guard code == ENOENT else { throw BackupFileError.system(code) }
        }
    }
}
