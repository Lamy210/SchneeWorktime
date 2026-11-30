import Foundation
import Testing
import WorktimeDomain
@testable import WorktimeStore

struct ManagedHistoryBackupWriterTests {
    private func fixture(_ body: (URL, JournalV2Repository) throws -> Void) throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(
            at: root, withIntermediateDirectories: false, attributes: [.posixPermissions: 0o700]
        )
        defer { try? FileManager.default.removeItem(at: root) }
        let repository = try JournalV2Repository(
            url: root.appendingPathComponent("worktime.sqlite"), createIfMissing: true
        )
        try body(root, repository)
    }

    @Test func `managed backup registration survives reopen without changing live history`() throws {
        try fixture { root, repository in
            try ManagedHistoryBackupWriter.initializeEmpty(in: root)
            let initial = try repository.load(now: 100)
            let session = try repository.apply(
                .clockIn(id: UUID(), profile: WorkdayProfile()), at: 100, now: 100,
                matching: initial, observedAt: 100
            )
            let first = try repository.writeManagedBackup(now: 101, matching: session)
            let second = try repository.writeManagedBackup(now: 102, matching: session)
            let registry = try ManagedHistoryRegistryFile.load(in: root)
            #expect(registry.entries == [first, second])
            #expect(first.epoch == session.version.epoch)
            #expect(first.id != second.id)
            let inventory = try ManagedHistoryInventoryReader.inspect(applicationDirectory: root, registry: registry)
            #expect(inventory.isComplete)
            #expect(inventory.items.count == 2)
            let directory = root.appendingPathComponent(ManagedHistoryInventory.directoryName)
            let bytes = try BackupFile.load(directory.appendingPathComponent(first.name))
            let expected = try repository.makeBackup(now: 101, matching: session)
            #expect(bytes == expected)
            let saved = try repository.load(now: 103)
            #expect(JournalV2Repository.sameCommittedState(saved, session))
        }
    }

    @Test func `unregistered file and existing root are never silently adopted`() throws {
        try fixture { root, repository in
            let directory = root.appendingPathComponent(ManagedHistoryInventory.directoryName, isDirectory: true)
            try FileManager.default.createDirectory(
                at: directory, withIntermediateDirectories: false, attributes: [.posixPermissions: 0o700]
            )
            let unknown = directory.appendingPathComponent("unknown.json")
            let data = Data("external".utf8)
            try data.write(to: unknown)
            #expect(throws: ManagedHistoryInventoryError.self) {
                try ManagedHistoryBackupWriter.initializeEmpty(in: root)
            }
            #expect(try Data(contentsOf: unknown) == data)
            try ManagedHistoryRegistryFile.publishInitial(ManagedHistoryRegistry(entries: []), in: root)
            let session = try repository.load(now: 100)
            #expect(throws: ManagedHistoryPersistenceError.incompleteInventory) {
                try repository.writeManagedBackup(now: 101, matching: session)
            }
            #expect(try FileManager.default.contentsOfDirectory(atPath: directory.path) == ["unknown.json"])
            #expect(try Data(contentsOf: unknown) == data)
        }
    }

    @Test func `interrupted empty initialization can explicitly complete without touching journal`() throws {
        try fixture { root, repository in
            let directory = root.appendingPathComponent(ManagedHistoryInventory.directoryName)
            try FileManager.default.createDirectory(
                at: directory, withIntermediateDirectories: false, attributes: [.posixPermissions: 0o700]
            )
            let session = try repository.load(now: 100)
            #expect(try repository.previewManagedHistory(now: 100, matching: session).state == .incompleteSetup)
            try repository.completeEmptyManagedHistorySetup(now: 101, matching: session)
            #expect(try repository.previewManagedHistory(now: 102, matching: session).state == .inventoried)
            #expect(try ManagedHistoryRegistryFile.load(in: root).entries.isEmpty)
            #expect(try FileManager.default.contentsOfDirectory(atPath: directory.path).isEmpty)
            let current = try repository.load(now: 103)
            #expect(JournalV2Repository.sameCommittedState(current, session))
        }
    }

    @Test func `interrupted setup with unknown files cannot complete or adopt them`() throws {
        try fixture { root, repository in
            let directory = root.appendingPathComponent(ManagedHistoryInventory.directoryName)
            try FileManager.default.createDirectory(
                at: directory, withIntermediateDirectories: false, attributes: [.posixPermissions: 0o700]
            )
            let unknown = directory.appendingPathComponent("unknown.json")
            let bytes = Data("unregistered".utf8)
            try BackupFile.publish(bytes, to: unknown)
            let session = try repository.load(now: 100)
            #expect(throws: ManagedHistoryPersistenceError.incompleteInventory) {
                try repository.completeEmptyManagedHistorySetup(now: 101, matching: session)
            }
            #expect(try BackupFile.load(unknown) == bytes)
            #expect(!FileManager.default.fileExists(
                atPath: root.appendingPathComponent(ManagedHistoryRegistryFile.filename).path
            ))
        }
    }

    @Test func `pending erasure refuses backup and bootstrap`() throws {
        try fixture { root, repository in
            try ManagedHistoryBackupWriter.initializeEmpty(in: root)
            let registry = try ManagedHistoryRegistryFile.load(in: root)
            let inventory = try ManagedHistoryInventoryReader.inspect(applicationDirectory: root, registry: registry)
            let session = try repository.load(now: 100)
            let intent = try ManagedHistoryErasureIntent(
                source: session.version, registry: registry, inventory: inventory
            )
            try ManagedHistoryErasureIntentFile.publish(intent, in: root)
            #expect(throws: ManagedHistoryPersistenceError.pendingIntent) {
                try repository.writeManagedBackup(now: 101, matching: session)
            }
            #expect(throws: ManagedHistoryPersistenceError.pendingIntent) {
                try ManagedHistoryBackupWriter.initializeEmpty(in: root)
            }
            #expect(try ManagedHistoryRegistryFile.load(in: root) == registry)
        }
    }

    @Test func `metadata byte CAS rejects stale original and preserves current bytes`() throws {
        try fixture { root, _ in
            let file = root.appendingPathComponent("metadata.json")
            let original = Data("original".utf8)
            let next = Data("next".utf8)
            try BackupFile.publish(original, to: file)
            try BackupFile.replaceMetadata(next, at: file, matching: original, maxBytes: 1024)
            #expect(throws: BackupFileError.unsafeFile) {
                try BackupFile.replaceMetadata(original, at: file, matching: original, maxBytes: 1024)
            }
            #expect(try BackupFile.load(file) == next)
        }
    }

    @Test func `interrupted producer registration completes after live history advances`() throws {
        try fixture { root, repository in
            try ManagedHistoryBackupWriter.initializeEmpty(in: root)
            let session = try repository.load(now: 100)
            let bytes = try repository.makeBackup(now: 100, matching: session)
            #expect(throws: ManagedHistoryPersistenceError.verificationFailed) {
                try ManagedHistoryBackupWriter.publish(bytes, epoch: session.version.epoch, in: root) {
                    throw ManagedHistoryPersistenceError.verificationFailed
                }
            }
            #expect(try ManagedHistoryRegistration.pending(in: root))
            #expect(throws: ManagedHistoryPersistenceError.pendingIntent) {
                try repository.commitReset(repository.previewReset(now: 101, matching: session), now: 101)
            }
            let started = try repository.apply(
                .clockIn(id: UUID(), profile: WorkdayProfile()), at: 102, now: 102,
                matching: session, observedAt: 102
            )
            try repository.completeManagedHistoryRegistration(now: 103, matching: started)
            #expect(try !ManagedHistoryRegistration.pending(in: root))
            let registry = try ManagedHistoryRegistryFile.load(in: root)
            #expect(registry.entries.count == 1)
            let entry = try #require(registry.entries.first)
            let file = root.appendingPathComponent(ManagedHistoryInventory.directoryName)
                .appendingPathComponent(entry.name)
            #expect(try BackupFile.load(file) == bytes)
            let actual = try repository.load(now: 104)
            #expect(JournalV2Repository.sameCommittedState(started, actual))
        }
    }

    @Test func `unmarked orphan is not registered`() throws {
        try fixture { root, repository in
            try ManagedHistoryBackupWriter.initializeEmpty(in: root)
            let session = try repository.load(now: 100)
            let directory = root.appendingPathComponent(ManagedHistoryInventory.directoryName)
            let unknown = directory.appendingPathComponent("unknown.json")
            let data = Data("unknown".utf8)
            try BackupFile.publish(data, to: unknown)
            #expect(throws: BackupFileError.self) {
                try repository.completeManagedHistoryRegistration(now: 101, matching: session)
            }
            #expect(try BackupFile.load(unknown) == data)
            #expect(try ManagedHistoryRegistryFile.load(in: root).entries.isEmpty)
        }
    }

    @Test func `registration marker without published backup clears without creating a file`() throws {
        try fixture { root, repository in
            try ManagedHistoryBackupWriter.initializeEmpty(in: root)
            let current = try repository.load(now: 100)
            let registryURL = root.appendingPathComponent(ManagedHistoryRegistryFile.filename)
            let original = try BackupFile.load(registryURL)
            let registry = try ManagedHistoryRegistryFile.load(in: root)
            let inventory = try ManagedHistoryInventoryReader.inspect(applicationDirectory: root, registry: registry)
            let identity = try #require(inventory.directoryIdentity)
            let intent = ManagedHistoryRegistration(
                id: UUID(), epoch: current.version.epoch, revision: current.version.revision,
                originalRegistry: original, directory: identity
            )
            _ = try intent.publish(in: root)
            #expect(try repository.previewManagedHistory(now: 101, matching: current).state == .inconsistent)
            try repository.completeManagedHistoryRegistration(now: 102, matching: current)
            #expect(try !ManagedHistoryRegistration.pending(in: root))
            #expect(try BackupFile.load(registryURL) == original)
            #expect(try ManagedHistoryInventoryReader.inspect(applicationDirectory: root, registry: registry)
                == inventory)
        }
    }

    @Test func `registered file with remaining producer marker is verified without duplicate entry`() throws {
        try fixture { root, repository in
            try ManagedHistoryBackupWriter.initializeEmpty(in: root)
            let current = try repository.load(now: 100)
            let registryURL = root.appendingPathComponent(ManagedHistoryRegistryFile.filename)
            let original = try BackupFile.load(registryURL)
            let registry = try ManagedHistoryRegistryFile.load(in: root)
            let inventory = try ManagedHistoryInventoryReader.inspect(applicationDirectory: root, registry: registry)
            let identity = try #require(inventory.directoryIdentity)
            let entry = try repository.writeManagedBackup(now: 101, matching: current)
            let intent = ManagedHistoryRegistration(
                id: entry.id, epoch: current.version.epoch, revision: current.version.revision,
                originalRegistry: original, directory: identity
            )
            _ = try intent.publish(in: root)
            let registered = try BackupFile.load(registryURL)
            try repository.completeManagedHistoryRegistration(now: 102, matching: current)
            #expect(try BackupFile.load(registryURL) == registered)
            #expect(try !ManagedHistoryRegistration.pending(in: root))
        }
    }

    @Test func `marked backup with changed bytes refuses registration and retains marker`() throws {
        try fixture { root, repository in
            try ManagedHistoryBackupWriter.initializeEmpty(in: root)
            let session = try repository.load(now: 100)
            let bytes = try repository.makeBackup(now: 100, matching: session)
            #expect(throws: ManagedHistoryPersistenceError.verificationFailed) {
                try ManagedHistoryBackupWriter.publish(bytes, epoch: session.version.epoch, in: root) {
                    throw ManagedHistoryPersistenceError.verificationFailed
                }
            }
            let marker = root.appendingPathComponent(ManagedHistoryRegistration.filename)
            let markerBytes = try BackupFile.load(marker)
            let registry = try ManagedHistoryRegistryFile.load(in: root)
            let inventory = try ManagedHistoryInventoryReader.inspect(applicationDirectory: root, registry: registry)
            let item = try #require(inventory.items.first)
            let file = root.appendingPathComponent(ManagedHistoryInventory.directoryName)
                .appendingPathComponent(item.name)
            var corrupt = bytes
            corrupt.append(0x20)
            #expect(try JournalV2Backup.inspect(corrupt, now: 101).version == session.version)
            try BackupFile.replaceMetadata(corrupt, at: file, matching: bytes, maxBytes: JournalV2Backup.maxBytes)
            #expect(throws: ManagedHistoryPersistenceError.verificationFailed) {
                try repository.completeManagedHistoryRegistration(now: 101, matching: session)
            }
            #expect(try BackupFile.load(marker) == markerBytes)
            #expect(try BackupFile.load(file) == corrupt)
            #expect(try ManagedHistoryRegistryFile.load(in: root) == registry)
        }
    }

    @Test func `interrupted registration preserves unregistered backup and stops further publication`() throws {
        try fixture { root, repository in
            try ManagedHistoryBackupWriter.initializeEmpty(in: root)
            let session = try repository.load(now: 100)
            let bytes = try repository.makeBackup(now: 100, matching: session)
            #expect(throws: ManagedHistoryPersistenceError.verificationFailed) {
                try ManagedHistoryBackupWriter.publish(bytes, epoch: session.version.epoch, in: root) {
                    throw ManagedHistoryPersistenceError.verificationFailed
                }
            }
            let registry = try ManagedHistoryRegistryFile.load(in: root)
            #expect(registry.entries.isEmpty)
            let inventory = try ManagedHistoryInventoryReader.inspect(applicationDirectory: root, registry: registry)
            #expect(!inventory.isComplete)
            let item = try #require(inventory.items.first)
            #expect(item.status == .unregistered)
            let directory = root.appendingPathComponent(ManagedHistoryInventory.directoryName)
            #expect(try BackupFile.load(directory.appendingPathComponent(item.name)) == bytes)
            #expect(throws: ManagedHistoryPersistenceError.incompleteInventory) {
                try repository.writeManagedBackup(now: 101, matching: session)
            }
            let remaining = try ManagedHistoryInventoryReader.inspect(applicationDirectory: root, registry: registry)
            #expect(remaining == inventory)
            let saved = try repository.load(now: 102)
            #expect(JournalV2Repository.sameCommittedState(saved, session))
        }
    }
}
