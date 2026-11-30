import Foundation
import Testing
import WorktimeDomain
@testable import WorktimeStore

struct ManagedErasureAbandonmentTests {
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
        let registry = try ManagedHistoryRegistryFile.load(in: root)
        let inventory = try ManagedHistoryInventoryReader.inspect(applicationDirectory: root, registry: registry)
        let intent = try ManagedHistoryErasureIntent(
            source: session.version, registry: registry, inventory: inventory
        )
        try body(url, repository, intent)
    }

    @Test func `explicit abandonment leaves journal checkpoint and backup unchanged`() throws {
        try fixture { url, repository, intent in
            let root = url.deletingLastPathComponent()
            let original = try repository.load(now: 102)
            try ManagedHistoryErasureIntentFile.publish(intent, in: root)
            let entry = try #require(intent.registry.entries.first)
            let file = root.appendingPathComponent(ManagedHistoryInventory.directoryName)
                .appendingPathComponent(entry.name)
            let bytes = try Data(contentsOf: file)
            let plan = try ManagedErasureAbandonment.preview(databaseURL: url, now: 103)
            #expect(plan.registeredFiles == 1)
            #expect(throws: ManagedErasureAbandonmentError.missingConsent) {
                try ManagedErasureAbandonment.abandon(plan, consent: "削除", notificationsSettled: true, now: 104)
            }
            #expect(throws: ManagedErasureAbandonmentError.notificationsNotSettled) {
                try ManagedErasureAbandonment.abandon(
                    plan, consent: "未確定の消去を取り消す", notificationsSettled: false, now: 104
                )
            }
            #expect(try ManagedHistoryStartupFence.hasPending(in: root))
            try ManagedErasureAbandonment.abandon(
                plan, consent: "未確定の消去を取り消す", notificationsSettled: true, now: 105
            )
            #expect(try !ManagedHistoryStartupFence.hasPending(in: root))
            #expect(try ManagedHistoryRegistryFile.load(in: root) == intent.registry)
            #expect(try Data(contentsOf: file) == bytes)
            let saved = try JournalV2Repository.inspectReadOnly(url: url, now: 106)
            #expect(JournalV2Repository.sameCommittedState(original, saved))
        }
    }

    @Test func `checkpoint only change invalidates abandonment at the same revision`() throws {
        try fixture { url, repository, intent in
            let root = url.deletingLastPathComponent()
            try ManagedHistoryErasureIntentFile.publish(intent, in: root)
            let plan = try ManagedErasureAbandonment.preview(databaseURL: url, now: 103)
            let original = try repository.load(now: 104)
            let id = try #require(original.catalog.activeID)
            let updated = try repository.saveObservationCheckpoint(
                dayID: id, observedAt: 110, now: 110, matching: original
            )
            #expect(updated.version == original.version)
            #expect(throws: ManagedErasureAbandonmentError.staleConfirmation) {
                try ManagedErasureAbandonment.abandon(
                    plan, consent: "未確定の消去を取り消す", notificationsSettled: true, now: 111
                )
            }
            #expect(try ManagedHistoryStartupFence.hasPending(in: root))
        }
    }

    @Test func `byte changes invalidate an otherwise identical intent before abandonment`() throws {
        try fixture { url, repository, intent in
            let root = url.deletingLastPathComponent()
            let original = try repository.load(now: 102)
            try ManagedHistoryErasureIntentFile.publish(intent, in: root)
            let plan = try ManagedErasureAbandonment.preview(databaseURL: url, now: 103)
            let marker = root.appendingPathComponent(ManagedHistoryErasureIntentFile.filename)
            let bytes = try BackupFile.load(marker, maxBytes: ManagedHistoryErasureIntent.maxBytes)
            var modified = bytes
            modified.append(10)
            try BackupFile.replaceMetadata(
                modified, at: marker, matching: bytes, maxBytes: ManagedHistoryErasureIntent.maxBytes
            )
            #expect(throws: ManagedErasureAbandonmentError.staleConfirmation) {
                try ManagedErasureAbandonment.abandon(
                    plan, consent: "未確定の消去を取り消す", notificationsSettled: true, now: 104
                )
            }
            #expect(try BackupFile.load(marker, maxBytes: ManagedHistoryErasureIntent.maxBytes) == modified)
            #expect(try ManagedHistoryStartupFence.hasPending(in: root))
            let saved = try JournalV2Repository.inspectReadOnly(url: url, now: 105)
            #expect(JournalV2Repository.sameCommittedState(original, saved))
        }
    }

    @Test func `target generation cannot abandon a committed reset`() throws {
        try fixture { url, repository, intent in
            let root = url.deletingLastPathComponent()
            let session = try repository.load(now: 102)
            let reset = try repository.previewReset(now: 103, matching: session)
            _ = try repository.commitManagedReset(reset, intent: intent, now: 104)
            #expect(throws: ManagedErasureAbandonmentError.notAbandonable) {
                try ManagedErasureAbandonment.preview(databaseURL: url, now: 105)
            }
            #expect(try ManagedHistoryStartupFence.hasPending(in: root))
            #expect(try ManagedHistoryRegistryFile.load(in: root) == intent.registry)
        }
    }

    @Test func `even malformed progress blocks abandonment on the source generation`() throws {
        try fixture { url, _, intent in
            let root = url.deletingLastPathComponent()
            try ManagedHistoryErasureIntentFile.publish(intent, in: root)
            let plan = try ManagedErasureAbandonment.preview(databaseURL: url, now: 103)
            let progress = root.appendingPathComponent(ManagedHistoryErasureProgressFile.filename)
            let bytes = Data("malformed".utf8)
            try BackupFile.publish(bytes, to: progress)
            #expect(throws: ManagedErasureAbandonmentError.notAbandonable) {
                try ManagedErasureAbandonment.abandon(
                    plan, consent: "未確定の消去を取り消す", notificationsSettled: true, now: 104
                )
            }
            #expect(try Data(contentsOf: progress) == bytes)
            #expect(try ManagedHistoryStartupFence.hasPending(in: root))
        }
    }
}
