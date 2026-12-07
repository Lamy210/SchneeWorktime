import Foundation
import Testing
import WorktimeDomain
@testable import WorktimeStore

struct ManagedHistoryAttendanceErasureTests {
    @Test func `managed erasure includes notes and preserves external archive`() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(
            at: root, withIntermediateDirectories: false, attributes: [.posixPermissions: 0o700]
        )
        defer { try? FileManager.default.removeItem(at: root) }
        let url = root.appendingPathComponent("worktime.sqlite")
        let repo = try JournalV2Repository(url: url, createIfMissing: true)
        let session = try annotatedAttendance(repo)
        try ManagedHistoryBackupWriter.initializeEmpty(in: root)
        let entry = try repo.writeManagedBackup(now: 1005, matching: session)
        let external = root.appendingPathComponent("external.json")
        try repo.writeBackup(to: external, now: 1005, matching: session)
        let original = try BackupFile.load(external)
        let reset = try repo.previewReset(now: 1006, matching: session)
        #expect(reset.corrections == 1)
        #expect(reset.currentNotes == 1)
        let plan = try repo.previewManagedErasure(now: 1006, matching: session)
        #expect(plan.scope.corrections == 1)
        #expect(plan.scope.currentNotes == 1)
        #expect(plan.scope.registeredBackups == 1)
        let cleared = try repo.beginManagedErasure(plan, now: 1007, matching: session)
        try repo.finishManagedErasure(plan, now: 1007)
        #expect(cleared.version.epoch != session.version.epoch)
        let reopened = try JournalV2Repository.inspectReadOnly(url: url, now: 1008)
        #expect(reopened.catalog == WorkdayCatalog())
        #expect(reopened.version.revision == 0)
        #expect(!FileManager.default.fileExists(
            atPath: root.appendingPathComponent(ManagedHistoryInventory.directoryName)
                .appendingPathComponent(entry.name).path
        ))
        #expect(try !ManagedHistoryStartupFence.hasPending(in: root))
        #expect(try BackupFile.load(external) == original)
        #expect(try JournalV2Backup.inspect(original, now: 1008).catalog == session.catalog)
    }

    private func annotatedAttendance(_ repo: JournalV2Repository) throws -> JournalV2Session {
        let id = UUID()
        let profile = try WorkdayProfile()
        let draft = CompletedAttendanceDraft(startedAt: 60, endedAt: 600, nonworking: [], profile: profile)
        let original = try repo.previewCompletedAttendance(
            id: id, draft: draft, now: 1000, matching: repo.load(now: 1000)
        )
        let saved = try repo.commitCompletedAttendance(original, now: 1000)
        let amended = CompletedAttendanceDraft(startedAt: 60, endedAt: 660, nonworking: [], profile: profile)
        let edit = try repo.previewCompletedAttendance(
            id: id, draft: amended, now: 1001, matching: saved, replacing: true
        )
        let edited = try repo.commitCompletedAttendance(edit, now: 1001)
        let note = try repo.previewAttendanceNote(dayID: id, note: "synthetic note", now: 1002, matching: edited)
        return try repo.commitAttendanceNote(note, now: 1002)
    }
}
