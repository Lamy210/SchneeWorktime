import Foundation

#if canImport(Darwin)
    import Darwin
#else
    import Glibc
#endif

/// A read-only snapshot for support and explicit recovery planning.
/// No state authorizes deletion, marker removal or automatic restart.
package enum ManagedErasureRecoverySnapshot: Equatable {
    case none
    case needsNewConfirmation
    case awaitingProgress(total: Int)
    case progress(completed: Int, total: Int, armed: Bool)
    case completionReceiptPresent
    case blocked
}

package enum ManagedErasureRecoveryInspection {
    /// Caller holds the exclusive application lock with no writable session.
    package static func inspect(databaseURL: URL, now: Int64) throws -> ManagedErasureRecoverySnapshot {
        let root = databaseURL.deletingLastPathComponent()
        guard try ManagedHistoryStartupFence.hasPending(in: root) else { return .none }
        if let receipt = try readMarker(
            ManagedHistoryErasureCompletion.filename, in: root, maxBytes: ManagedHistoryErasureIntent.maxBytes
        ) {
            _ = try ManagedHistoryErasureIntent.decode(receipt)
            // The receipt alone is not proof of completed erasure.
            return .completionReceiptPresent
        }
        guard let bytes = try readMarker(
            ManagedHistoryErasureIntentFile.filename, in: root, maxBytes: ManagedHistoryErasureIntent.maxBytes
        ) else { return .blocked }
        let intent = try ManagedHistoryErasureIntent.decode(bytes)
        let registry = try ManagedHistoryRegistryFile.load(in: root)
        let inventory = try ManagedHistoryInventoryReader.inspect(applicationDirectory: root, registry: registry)
        let session = try JournalV2Repository.inspectReadOnly(url: databaseURL, now: now)
        return try classify(
            intent: intent, assessment: intent.assess(session: session, registry: registry, inventory: inventory),
            inventory: inventory, root: root
        )
    }

    private static func classify(
        intent: ManagedHistoryErasureIntent, assessment: ManagedHistoryRecoveryAssessment,
        inventory: ManagedHistoryInventory, root: URL
    ) throws -> ManagedErasureRecoverySnapshot {
        let bytes = try readMarker(
            ManagedHistoryErasureProgressFile.filename, in: root, maxBytes: ManagedHistoryErasureProgressFile.maxBytes
        )
        switch assessment {
        case .blocked:
            return .blocked
        case .needsNewConfirmation:
            return bytes == nil ? .needsNewConfirmation : .blocked
        case .pendingFiles, .needsCompletionVerification:
            let total = intent.registry.entries.count
            guard let bytes else {
                let initial = ManagedHistoryErasureProgress(intent: intent)
                return initial.permits(inventory, intent: intent) ? .awaitingProgress(total: total) : .blocked
            }
            let progress = try JSONDecoder().decode(ManagedHistoryErasureProgress.self, from: bytes)
            guard progress.permits(inventory, intent: intent) else { return .blocked }
            return .progress(completed: progress.completedCount, total: total, armed: progress.armed)
        }
    }

    private static func readMarker(_ name: String, in root: URL, maxBytes: Int) throws -> Data? {
        do {
            return try BackupFile.load(root.appendingPathComponent(name), maxBytes: maxBytes)
        } catch let BackupFileError.system(code) {
            guard code == ENOENT else { throw BackupFileError.system(code) }
            return nil
        }
    }
}
