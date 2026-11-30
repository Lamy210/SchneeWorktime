import Foundation
import WorktimeDomain

#if canImport(Darwin)
    import Darwin
#else
    import Glibc
#endif

/// A producer record published before creating an app-owned backup. It contains
/// metadata only, not an additional copy of attendance payloads.
struct ManagedHistoryRegistration: Codable, Equatable {
    static let filename = "managed-history-registration-v1.json"
    static let maxBytes = 8 * 1024 * 1024
    let id: UUID
    let epoch: UUID
    let revision: Int64
    let originalRegistry: Data
    let directory: ManagedHistoryFileIdentity

    var name: String {
        "backup-\(id.uuidString).json"
    }

    static func pending(in root: URL) throws -> Bool {
        var info = stat()
        if lstat(root.appendingPathComponent(filename).path, &info) == 0 {
            return true
        }
        guard errno == ENOENT else { throw ManagedHistoryInventoryError.system(errno) }
        return false
    }

    func publish(in root: URL) throws -> Data {
        let bytes = try JSONEncoder().encode(self)
        try BackupFile.publish(bytes, to: root.appendingPathComponent(Self.filename), maxBytes: Self.maxBytes)
        return bytes
    }

    static func finish(in root: URL, current: JournalV2LiveState, now: Int64) throws {
        guard try !ManagedHistoryStartupFence.hasPending(in: root) else {
            throw ManagedHistoryPersistenceError.pendingIntent
        }
        let marker = root.appendingPathComponent(filename)
        let bytes = try BackupFile.load(marker, maxBytes: maxBytes)
        let intent = try JSONDecoder().decode(Self.self, from: bytes)
        let registryURL = root.appendingPathComponent(ManagedHistoryRegistryFile.filename)
        let original = try ManagedHistoryRegistry.decode(intent.originalRegistry)
        let actualBytes = try BackupFile.load(registryURL, maxBytes: ManagedHistoryRegistry.maxBytes)
        let actual = try ManagedHistoryRegistry.decode(actualBytes)
        let inventory = try ManagedHistoryInventoryReader.inspect(applicationDirectory: root, registry: actual)
        guard let identity = inventory.directoryIdentity,
              identity.device == intent.directory.device, identity.inode == intent.directory.inode,
              current.version.epoch == intent.epoch, intent.revision >= 0,
              intent.revision <= current.version.revision,
              !original.entries.contains(where: { $0.name == intent.name })
        else { throw ManagedHistoryPersistenceError.incompleteInventory }
        if let item = inventory.items.first(where: { $0.name == intent.name }) {
            try finishFile(
                intent, item: item, current: current, now: now, root: root,
                registry: RegistryState(original: original, actual: actual, bytes: actualBytes, marker: bytes)
            )
        } else {
            // Publication never occurred. No file is created or adopted here.
            guard actualBytes == intent.originalRegistry, inventory.isComplete else {
                throw ManagedHistoryPersistenceError.incompleteInventory
            }
        }
        guard try !ManagedHistoryStartupFence.hasPending(in: root),
              try BackupFile.load(marker, maxBytes: maxBytes) == bytes
        else { throw ManagedHistoryPersistenceError.verificationFailed }
        try BackupFile.removeMetadata(at: marker, matching: bytes, maxBytes: maxBytes)
        guard try !pending(in: root) else { throw ManagedHistoryPersistenceError.verificationFailed }
    }

    private struct RegistryState {
        let original: ManagedHistoryRegistry
        let actual: ManagedHistoryRegistry
        let bytes: Data
        let marker: Data
    }

    private static func finishFile(
        _ intent: Self, item: ManagedHistoryInventoryItem, current: JournalV2LiveState,
        now: Int64, root: URL, registry: RegistryState
    ) throws {
        let file = root.appendingPathComponent(ManagedHistoryInventory.directoryName)
            .appendingPathComponent(intent.name)
        let payload = try BackupFile.load(file, maxBytes: JournalV2Backup.maxBytes)
        let backup = try JournalV2Backup.decodeValidated(payload, now: now)
        guard backup.version.epoch == intent.epoch, backup.version.revision == intent.revision,
              current.rows.prefix(backup.rows.count).elementsEqual(backup.rows)
        else { throw ManagedHistoryPersistenceError.verificationFailed }
        let canonical = try JournalV2Backup.encode(
            JournalV2LiveState(version: backup.version, rows: backup.rows, catalog: backup.catalog, checkpoint: nil),
            now: now
        )
        guard canonical == payload else { throw ManagedHistoryPersistenceError.verificationFailed }
        let entry = try ManagedHistoryBackupWriter.verifiedEntry(
            file: file, id: intent.id, epoch: intent.epoch, data: payload
        )
        let next = try ManagedHistoryRegistry(entries: registry.original.entries + [entry])
        let verified = try ManagedHistoryInventoryReader.inspect(applicationDirectory: root, registry: next)
        guard verified.isComplete, let identity = verified.directoryIdentity,
              identity.device == intent.directory.device, identity.inode == intent.directory.inode
        else { throw ManagedHistoryPersistenceError.incompleteInventory }
        guard try !ManagedHistoryStartupFence.hasPending(in: root),
              try BackupFile.load(root.appendingPathComponent(filename), maxBytes: maxBytes) == registry.marker
        else { throw ManagedHistoryPersistenceError.verificationFailed }
        if registry.bytes == intent.originalRegistry, item.status == .unregistered {
            let encoded = try JSONEncoder().encode(next)
            try BackupFile.replaceMetadata(
                encoded, at: root.appendingPathComponent(ManagedHistoryRegistryFile.filename),
                matching: registry.bytes, maxBytes: ManagedHistoryRegistry.maxBytes
            )
        } else {
            guard registry.actual == next, item.status == .verified else {
                throw ManagedHistoryPersistenceError.incompleteInventory
            }
        }
        guard try ManagedHistoryRegistryFile.load(in: root) == next,
              try ManagedHistoryInventoryReader.inspect(applicationDirectory: root, registry: next) == verified
        else { throw ManagedHistoryPersistenceError.verificationFailed }
    }
}
