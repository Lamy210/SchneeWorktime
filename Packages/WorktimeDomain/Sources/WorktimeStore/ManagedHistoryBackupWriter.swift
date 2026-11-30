import Foundation

#if canImport(Darwin)
    import Darwin
#else
    import Glibc
#endif

/// App-owned backup production, never adoption of a user-selected file.
/// Caller owns the private root and exclusive session lock. No UI connection.
/// A failure after publication deliberately leaves the file unregistered.
enum ManagedHistoryBackupWriter {
    /// Explicit bootstrap only. Existing directories or metadata, including
    /// crash remnants, are never silently adopted or replaced.
    static func initializeEmpty(in root: URL) throws {
        guard root.isFileURL, try !ManagedHistoryStartupFence.hasPending(in: root),
              try !ManagedHistoryRegistration.pending(in: root)
        else {
            throw ManagedHistoryPersistenceError.pendingIntent
        }
        let parent = open(root.path, O_RDONLY | O_DIRECTORY | O_NOFOLLOW | O_CLOEXEC)
        guard parent >= 0 else { throw ManagedHistoryInventoryError.system(errno) }
        defer { close(parent) }
        var info = stat()
        guard fstat(parent, &info) == 0 else { throw ManagedHistoryInventoryError.system(errno) }
        guard info.st_uid == geteuid(), info.st_mode & 0o077 == 0 else {
            throw ManagedHistoryInventoryError.unsafeDirectory
        }
        var existing = stat()
        let registryName = ManagedHistoryRegistryFile.filename
        if fstatat(parent, registryName, &existing, AT_SYMLINK_NOFOLLOW) == 0 {
            throw ManagedHistoryPersistenceError.incompleteInventory
        }
        guard errno == ENOENT else { throw ManagedHistoryInventoryError.system(errno) }
        guard mkdirat(parent, ManagedHistoryInventory.directoryName, 0o700) == 0 else {
            throw ManagedHistoryInventoryError.system(errno)
        }
        guard fsync(parent) == 0 else { throw ManagedHistoryInventoryError.system(errno) }
        let registry = try ManagedHistoryRegistry(entries: [])
        let inventory = try ManagedHistoryInventoryReader.inspect(applicationDirectory: root, registry: registry)
        guard inventory.isComplete, inventory.directoryIdentity != nil else {
            throw ManagedHistoryPersistenceError.incompleteInventory
        }
        try ManagedHistoryRegistryFile.publishInitial(registry, in: root)
    }

    /// Complete only an interrupted empty bootstrap, never adopt orphan files.
    /// The caller holds the same exclusive owner lock as initialization.
    static func completeEmptySetup(in root: URL) throws {
        guard try !ManagedHistoryStartupFence.hasPending(in: root) else {
            throw ManagedHistoryPersistenceError.pendingIntent
        }
        guard try !ManagedHistoryRegistration.pending(in: root) else {
            throw ManagedHistoryPersistenceError.incompleteInventory
        }
        let registryURL = root.appendingPathComponent(ManagedHistoryRegistryFile.filename)
        var info = stat()
        guard lstat(registryURL.path, &info) != 0, errno == ENOENT else {
            throw ManagedHistoryPersistenceError.incompleteInventory
        }
        let empty = try ManagedHistoryRegistry(entries: [])
        let first = try ManagedHistoryInventoryReader.inspect(applicationDirectory: root, registry: empty)
        guard first.directoryIdentity != nil, first.items.isEmpty else {
            throw ManagedHistoryPersistenceError.incompleteInventory
        }
        let current = try ManagedHistoryInventoryReader.inspect(applicationDirectory: root, registry: empty)
        guard current == first, try !ManagedHistoryStartupFence.hasPending(in: root) else {
            throw ManagedHistoryPersistenceError.incompleteInventory
        }
        // Exclusive publication refuses existing files, including dangling links.
        try ManagedHistoryRegistryFile.publishInitial(empty, in: root)
        guard try ManagedHistoryRegistryFile.load(in: root) == empty,
              try ManagedHistoryInventoryReader.inspect(applicationDirectory: root, registry: empty) == first,
              try !ManagedHistoryStartupFence.hasPending(in: root)
        else { throw ManagedHistoryPersistenceError.verificationFailed }
    }

    static func publish(
        _ data: Data, epoch: UUID, in root: URL,
        beforeRegistryUpdate: () throws -> Void = {}
    ) throws -> ManagedHistoryEntry {
        guard try !ManagedHistoryStartupFence.hasPending(in: root) else {
            throw ManagedHistoryPersistenceError.pendingIntent
        }
        guard try !ManagedHistoryRegistration.pending(in: root) else {
            throw ManagedHistoryPersistenceError.incompleteInventory
        }
        let registryURL = root.appendingPathComponent(ManagedHistoryRegistryFile.filename)
        let original = try BackupFile.load(registryURL, maxBytes: ManagedHistoryRegistry.maxBytes)
        let registry = try ManagedHistoryRegistry.decode(original)
        let inventory = try ManagedHistoryInventoryReader.inspect(applicationDirectory: root, registry: registry)
        guard inventory.isComplete, inventory.directoryIdentity != nil,
              registry.entries.count < ManagedHistoryRegistry.maxEntries
        else { throw ManagedHistoryPersistenceError.incompleteInventory }

        let backup = try JournalV2Backup.decodeValidated(data, now: Int64.max)
        guard backup.version.epoch == epoch, let identity = inventory.directoryIdentity else {
            throw ManagedHistoryPersistenceError.verificationFailed
        }
        let id = UUID()
        let intent = ManagedHistoryRegistration(
            id: id, epoch: epoch, revision: backup.version.revision,
            originalRegistry: original, directory: identity
        )
        let marker = try intent.publish(in: root)
        let directory = root.appendingPathComponent(ManagedHistoryInventory.directoryName, isDirectory: true)
        let file = directory.appendingPathComponent(intent.name)
        try BackupFile.publish(data, to: file, maxBytes: JournalV2Backup.maxBytes)
        let entry = try verifiedEntry(file: file, id: id, epoch: epoch, data: data)
        let next = try ManagedHistoryRegistry(entries: registry.entries + [entry])
        let after = try ManagedHistoryInventoryReader.inspect(applicationDirectory: root, registry: next)
        guard after.isComplete, sameDirectory(inventory, after),
              try !ManagedHistoryStartupFence.hasPending(in: root)
        else { throw ManagedHistoryPersistenceError.incompleteInventory }
        // Test seam: interruption after file publication but before registration.
        try beforeRegistryUpdate()
        let encoded = try JSONEncoder().encode(next)
        try BackupFile.replaceMetadata(
            encoded, at: registryURL, matching: original, maxBytes: ManagedHistoryRegistry.maxBytes
        )
        guard try ManagedHistoryRegistryFile.load(in: root) == next,
              try ManagedHistoryInventoryReader.inspect(applicationDirectory: root, registry: next) == after
        else { throw ManagedHistoryPersistenceError.verificationFailed }
        try BackupFile.removeMetadata(
            at: root.appendingPathComponent(ManagedHistoryRegistration.filename),
            matching: marker, maxBytes: ManagedHistoryRegistration.maxBytes
        )
        return entry
    }

    static func verifiedEntry(
        file: URL, id: UUID, epoch: UUID, data: Data
    ) throws -> ManagedHistoryEntry {
        let identity = try fileIdentity(file)
        guard try BackupFile.load(file, maxBytes: JournalV2Backup.maxBytes) == data,
              try fileIdentity(file) == identity
        else { throw ManagedHistoryPersistenceError.verificationFailed }
        return ManagedHistoryEntry(id: id, kind: .backup, epoch: epoch, identity: identity)
    }

    private static func fileIdentity(_ url: URL) throws -> ManagedHistoryFileIdentity {
        var info = stat()
        guard lstat(url.path, &info) == 0 else { throw ManagedHistoryInventoryError.system(errno) }
        guard info.st_mode & mode_t(S_IFMT) == mode_t(S_IFREG), info.st_uid == geteuid(),
              info.st_nlink == 1, info.st_mode & 0o077 == 0
        else { throw BackupFileError.unsafeFile }
        return ManagedHistoryFileIdentity(info)
    }

    private static func sameDirectory(_ before: ManagedHistoryInventory, _ after: ManagedHistoryInventory) -> Bool {
        guard let old = before.directoryIdentity, let new = after.directoryIdentity else { return false }
        return old.device == new.device && old.inode == new.inode
    }
}
