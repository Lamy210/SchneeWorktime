import Foundation
import Testing
import WorktimeDomain
@testable import WorktimeStore

struct ManagedHistoryFileErasureTests {
    private func fixture(_ body: (URL, JournalV2Repository, ManagedHistoryErasureIntent) throws -> Void) throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(
            at: root, withIntermediateDirectories: false, attributes: [.posixPermissions: 0o700]
        )
        defer { try? FileManager.default.removeItem(at: root) }
        let url = root.appendingPathComponent("worktime.sqlite")
        let repository = try JournalV2Repository(url: url, createIfMissing: true)
        try ManagedHistoryBackupWriter.initializeEmpty(in: root)
        let session = try repository.apply(
            .clockIn(id: UUID(), profile: WorkdayProfile()), at: 100, now: 100,
            matching: repository.load(now: 100), observedAt: 100
        )
        _ = try repository.writeManagedBackup(now: 101, matching: session)
        _ = try repository.writeManagedBackup(now: 102, matching: session)
        let registry = try ManagedHistoryRegistryFile.load(in: root)
        let inventory = try ManagedHistoryInventoryReader.inspect(applicationDirectory: root, registry: registry)
        let intent = try ManagedHistoryErasureIntent(
            source: session.version, registry: registry, inventory: inventory
        )
        try body(url, repository, intent)
    }

    private func reset(
        _ repository: JournalV2Repository, intent: ManagedHistoryErasureIntent
    ) throws {
        let session = try repository.load(now: 103)
        let preview = try repository.previewReset(now: 103, matching: session)
        _ = try repository.commitManagedReset(preview, intent: intent, now: 104)
    }

    @Test func `one file per step and armed interruption resumes without touching external copies`() throws {
        try fixture { url, repository, intent in
            let root = url.deletingLastPathComponent()
            let directory = root.appendingPathComponent(ManagedHistoryInventory.directoryName)
            let entries = intent.registry.entries.sorted { $0.name < $1.name }
            let first = directory.appendingPathComponent(entries[0].name)
            let second = directory.appendingPathComponent(entries[1].name)
            let external = root.appendingPathComponent(entries[0].name)
            let bytes = try Data(contentsOf: first)
            try bytes.write(to: external)
            try reset(repository, intent: intent)
            try ManagedHistoryFileErasure.initialize(databaseURL: url, intent: intent, now: 105)
            #expect(throws: ManagedHistoryPersistenceError.verificationFailed) {
                try ManagedHistoryFileErasure.advance(databaseURL: url, intent: intent, now: 106) {
                    throw ManagedHistoryPersistenceError.verificationFailed
                }
            }
            let interrupted = try ManagedHistoryErasureProgressFile.load(in: root, intent: intent).progress
            #expect(interrupted.armed)
            #expect(interrupted.completedCount == 0)
            #expect(!FileManager.default.fileExists(atPath: first.path))
            #expect(FileManager.default.fileExists(atPath: second.path))
            #expect(try ManagedHistoryFileErasure.advance(
                databaseURL: url, intent: intent, now: 107
            ) == .advanced(completed: 1, total: 2))
            #expect(FileManager.default.fileExists(atPath: second.path))
            #expect(try ManagedHistoryFileErasure.advance(
                databaseURL: url, intent: intent, now: 108
            ) == .advanced(completed: 2, total: 2))
            #expect(try ManagedHistoryFileErasure.advance(
                databaseURL: url, intent: intent, now: 109
            ) == .needsCompletionVerification)
            #expect(try Data(contentsOf: external) == bytes)
            #expect(try ManagedHistoryStartupFence.hasPending(in: root))
            let saved = try JournalV2Repository.inspectReadOnly(url: url, now: 110)
            #expect(saved.version.epoch == intent.targetEpoch)
            #expect(saved.catalog == WorkdayCatalog())
        }
    }

    @Test func `explicit recovery initializes progress only on the empty target epoch`() throws {
        try fixture { url, repository, intent in
            try reset(repository, intent: intent)
            let root = url.deletingLastPathComponent()
            let plan = try ManagedErasureRecovery.preview(databaseURL: url, now: 105)
            #expect(plan.snapshot == .awaitingProgress(total: 2))
            #expect(throws: ManagedErasureRecoveryError.missingConsent) {
                try ManagedErasureRecovery.resume(plan, consent: "全履歴削除", notificationsSettled: true, now: 106)
            }
            #expect(throws: ManagedErasureRecoveryError.notificationsNotSettled) {
                try ManagedErasureRecovery.resume(plan, consent: "全履歴削除を再開", notificationsSettled: false, now: 106)
            }
            #expect(try ManagedErasureRecovery.preview(databaseURL: url, now: 106) == plan)
            try ManagedErasureRecovery.resume(plan, consent: "全履歴削除を再開", notificationsSettled: true, now: 107)
            #expect(try !ManagedHistoryStartupFence.hasPending(in: root))
            #expect(try ManagedHistoryRegistryFile.load(in: root).entries.isEmpty)
            let saved = try JournalV2Repository.inspectReadOnly(url: url, now: 108)
            #expect(saved.version.epoch == intent.targetEpoch)
            #expect(saved.catalog == WorkdayCatalog())
        }
    }

    @Test func `progress changes invalidate recovery confirmation and armed unlink can resume`() throws {
        try fixture { url, repository, intent in
            try reset(repository, intent: intent)
            let root = url.deletingLastPathComponent()
            try ManagedHistoryFileErasure.initialize(databaseURL: url, intent: intent, now: 105)
            let plan = try ManagedErasureRecovery.preview(databaseURL: url, now: 106)
            #expect(throws: ManagedHistoryPersistenceError.verificationFailed) {
                try ManagedHistoryFileErasure.advance(databaseURL: url, intent: intent, now: 107) {
                    throw ManagedHistoryPersistenceError.verificationFailed
                }
            }
            #expect(throws: ManagedErasureRecoveryError.staleConfirmation) {
                try ManagedErasureRecovery.resume(plan, consent: "全履歴削除を再開", notificationsSettled: true, now: 108)
            }
            let armed = try ManagedErasureRecovery.preview(databaseURL: url, now: 109)
            #expect(armed.snapshot == .progress(completed: 0, total: 2, armed: true))
            #expect(try ManagedHistoryStartupFence.hasPending(in: root))
            try ManagedErasureRecovery.resume(armed, consent: "全履歴削除を再開", notificationsSettled: true, now: 110)
            #expect(try !ManagedHistoryStartupFence.hasPending(in: root))
            #expect(try ManagedHistoryRegistryFile.load(in: root).entries.isEmpty)
        }
    }

    @Test func `semantically identical metadata with different bytes invalidates the confirmation`() throws {
        try fixture { url, repository, intent in
            try reset(repository, intent: intent)
            let root = url.deletingLastPathComponent()
            try ManagedHistoryFileErasure.initialize(databaseURL: url, intent: intent, now: 105)
            let plan = try ManagedErasureRecovery.preview(databaseURL: url, now: 106)
            let progress = try ManagedHistoryErasureProgressFile.load(in: root, intent: intent)
            let marker = root.appendingPathComponent(ManagedHistoryErasureProgressFile.filename)
            var modified = progress.bytes
            modified.append(10)
            try BackupFile.replaceMetadata(
                modified, at: marker, matching: progress.bytes, maxBytes: ManagedHistoryErasureProgressFile.maxBytes
            )
            let current = try ManagedErasureRecovery.preview(databaseURL: url, now: 107)
            #expect(current.snapshot == plan.snapshot)
            #expect(current != plan)
            #expect(throws: ManagedErasureRecoveryError.staleConfirmation) {
                try ManagedErasureRecovery.resume(plan, consent: "全履歴削除を再開", notificationsSettled: true, now: 108)
            }
            #expect(try ManagedHistoryErasureProgressFile.load(in: root, intent: intent).bytes == modified)
            let inventory = try ManagedHistoryInventoryReader.inspect(
                applicationDirectory: root, registry: intent.registry
            )
            #expect(inventory.isComplete)
            #expect(try ManagedHistoryStartupFence.hasPending(in: root))
        }
    }

    @Test func `replacement of empty target database invalidates recovery confirmation`() throws {
        try fixture { url, repository, intent in
            try reset(repository, intent: intent)
            let root = url.deletingLastPathComponent()
            let plan = try ManagedErasureRecovery.preview(databaseURL: url, now: 105)
            let original = root.appendingPathComponent("original.sqlite")
            try FileManager.default.moveItem(at: url, to: original)
            try FileManager.default.copyItem(at: original, to: url)
            let current = try ManagedErasureRecovery.preview(databaseURL: url, now: 106)
            #expect(current.snapshot == plan.snapshot)
            #expect(current != plan)
            #expect(throws: ManagedErasureRecoveryError.staleConfirmation) {
                try ManagedErasureRecovery.resume(plan, consent: "全履歴削除を再開", notificationsSettled: true, now: 107)
            }
            let inventory = try ManagedHistoryInventoryReader.inspect(
                applicationDirectory: root, registry: intent.registry
            )
            #expect(inventory.isComplete)
            #expect(try ManagedHistoryStartupFence.hasPending(in: root))
        }
    }

    @Test func `published intent on source generation cannot authorize resume`() throws {
        try fixture { url, repository, intent in
            let root = url.deletingLastPathComponent()
            try ManagedHistoryErasureIntentFile.publish(intent, in: root)
            #expect(throws: ManagedErasureRecoveryError.notResumable) {
                try ManagedErasureRecovery.preview(databaseURL: url, now: 103)
            }
            #expect(try ManagedHistoryStartupFence.hasPending(in: root))
            #expect(try ManagedHistoryRegistryFile.load(in: root) == intent.registry)
            #expect(try repository.load(now: 104).version.epoch == intent.sourceEpoch)
        }
    }

    @Test func `unarmed missing file blocks rather than being counted as erased`() throws {
        try fixture { url, repository, intent in
            let root = url.deletingLastPathComponent()
            let directory = root.appendingPathComponent(ManagedHistoryInventory.directoryName)
            let entries = intent.registry.entries.sorted { $0.name < $1.name }
            try reset(repository, intent: intent)
            try ManagedHistoryFileErasure.initialize(databaseURL: url, intent: intent, now: 105)
            try FileManager.default.removeItem(at: directory.appendingPathComponent(entries[1].name))
            #expect(throws: ManagedHistoryPersistenceError.incompleteInventory) {
                try ManagedHistoryFileErasure.advance(databaseURL: url, intent: intent, now: 106)
            }
            #expect(FileManager.default.fileExists(atPath: directory.appendingPathComponent(entries[0].name).path))
            let progress = try ManagedHistoryErasureProgressFile.load(in: root, intent: intent).progress
            #expect(progress == ManagedHistoryErasureProgress(intent: intent))
        }
    }

    @Test func `changed file and old generation block deletion`() throws {
        try fixture { url, repository, intent in
            let root = url.deletingLastPathComponent()
            let directory = root.appendingPathComponent(ManagedHistoryInventory.directoryName)
            let entry = try #require(intent.registry.entries.first)
            let file = directory.appendingPathComponent(entry.name)
            try ManagedHistoryErasureIntentFile.publish(intent, in: root)
            #expect(throws: ManagedHistoryPersistenceError.incompleteInventory) {
                try ManagedHistoryFileErasure.initialize(databaseURL: url, intent: intent, now: 103)
            }
            #expect(FileManager.default.fileExists(atPath: file.path))
            #expect(!FileManager.default.fileExists(
                atPath: root.appendingPathComponent(ManagedHistoryErasureProgressFile.filename).path
            ))
            let session = try repository.load(now: 104)
            #expect(session.version.epoch == intent.sourceEpoch)
        }
        try fixture { url, repository, intent in
            let root = url.deletingLastPathComponent()
            let directory = root.appendingPathComponent(ManagedHistoryInventory.directoryName)
            let entry = try #require(intent.registry.entries.first)
            let file = directory.appendingPathComponent(entry.name)
            try reset(repository, intent: intent)
            try ManagedHistoryFileErasure.initialize(databaseURL: url, intent: intent, now: 105)
            let bytes = Data("changed content".utf8)
            try bytes.write(to: file)
            #expect(throws: ManagedHistoryPersistenceError.incompleteInventory) {
                try ManagedHistoryFileErasure.advance(databaseURL: url, intent: intent, now: 106)
            }
            #expect(try Data(contentsOf: file) == bytes)
        }
    }

    @Test func `orphan progress is a startup fence even without an intent`() throws {
        try fixture { url, repository, intent in
            let root = url.deletingLastPathComponent()
            #expect(try !ManagedHistoryStartupFence.hasPending(in: root))
            try ManagedHistoryErasureProgressFile.publish(ManagedHistoryErasureProgress(intent: intent), in: root)
            #expect(try ManagedHistoryStartupFence.hasPending(in: root))
            #expect(throws: ManagedHistoryPersistenceError.pendingIntent) {
                try reset(repository, intent: intent)
            }
            let saved = try repository.load(now: 105)
            #expect(saved.version.epoch == intent.sourceEpoch)
        }
    }

    @Test func `interruption after durable arm preserves files until explicit resume`() throws {
        try fixture { url, repository, intent in
            let root = url.deletingLastPathComponent()
            let directory = root.appendingPathComponent(ManagedHistoryInventory.directoryName)
            try reset(repository, intent: intent)
            try ManagedHistoryFileErasure.initialize(databaseURL: url, intent: intent, now: 105)
            #expect(throws: ManagedHistoryPersistenceError.verificationFailed) {
                try ManagedHistoryFileErasure.advance(databaseURL: url, intent: intent, now: 106, afterArm: .init {
                    throw ManagedHistoryPersistenceError.verificationFailed
                })
            }
            let progress = try ManagedHistoryErasureProgressFile.load(in: root, intent: intent)
            #expect(progress.progress.armed)
            #expect(progress.progress.completedCount == 0)
            let files = try FileManager.default.contentsOfDirectory(atPath: directory.path)
            #expect(files.sorted() == intent.registry.entries.map(\.name).sorted())
            let plan = try ManagedErasureRecovery.preview(databaseURL: url, now: 107)
            #expect(plan.snapshot == .progress(completed: 0, total: 2, armed: true))
            try ManagedErasureRecovery.resume(plan, consent: "全履歴削除を再開", notificationsSettled: true, now: 108)
            #expect(try FileManager.default.contentsOfDirectory(atPath: directory.path).isEmpty)
            #expect(try !ManagedHistoryStartupFence.hasPending(in: root))
        }
    }

    @Test func `replacement after arm is not deleted and durable fence remains`() throws {
        try fixture { url, repository, intent in
            let root = url.deletingLastPathComponent()
            let directory = root.appendingPathComponent(ManagedHistoryInventory.directoryName)
            let entry = try #require(intent.registry.entries.sorted { $0.name < $1.name }.first)
            let file = directory.appendingPathComponent(entry.name)
            let preserved = root.appendingPathComponent("preserved.json")
            let original = try Data(contentsOf: file)
            let replacement = Data("synthetic replacement".utf8)
            try reset(repository, intent: intent)
            try ManagedHistoryFileErasure.initialize(databaseURL: url, intent: intent, now: 105)
            #expect(throws: ManagedHistoryPersistenceError.incompleteInventory) {
                try ManagedHistoryFileErasure.advance(databaseURL: url, intent: intent, now: 106, afterArm: .init {
                    try FileManager.default.moveItem(at: file, to: preserved)
                    try BackupFile.publish(replacement, to: file)
                })
            }
            #expect(try Data(contentsOf: file) == replacement)
            #expect(try Data(contentsOf: preserved) == original)
            let progress = try ManagedHistoryErasureProgressFile.load(in: root, intent: intent).progress
            #expect(progress.armed)
            #expect(progress.completedCount == 0)
            #expect(try ManagedHistoryStartupFence.hasPending(in: root))
            #expect(throws: ManagedErasureRecoveryError.notResumable) {
                try ManagedErasureRecovery.preview(databaseURL: url, now: 107)
            }
        }
    }
}
