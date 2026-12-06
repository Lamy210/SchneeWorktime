import Foundation
import Testing
import WorktimeDomain
@testable import WorktimeStore

struct JournalV2AttendanceNoteTests {
    @Test func `note is durable without altering work totals and stale proposals are rejected`() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(
            at: root, withIntermediateDirectories: false, attributes: [.posixPermissions: 0o700]
        )
        defer { try? FileManager.default.removeItem(at: root) }
        let repo = try JournalV2Repository(url: root.appendingPathComponent("worktime.sqlite"), createIfMissing: true)
        let id = UUID()
        let first = try repo.apply(
            .clockIn(id: id, profile: WorkdayProfile()), at: 100, now: 100, matching: repo.load(now: 100)
        )
        let ended = try repo.apply(.clockOut(confirmBreak: false), at: 600, now: 600, matching: first)
        let proposal = try repo.previewAttendanceNote(dayID: id, note: "作業記録", now: 601, matching: ended)
        let saved = try repo.commitAttendanceNote(proposal, now: 601)
        #expect(saved.catalog.attendanceNotes[id] == "作業記録")
        #expect(saved.catalog.days == ended.catalog.days)
        #expect(try repo.load(now: 601).catalog == saved.catalog)
        let backup = try repo.makeBackup(now: 601, matching: saved)
        #expect(try JournalV2Backup.inspect(backup, now: 601).catalog == saved.catalog)
        let csv = try #require(String(bytes: repo.makeCSV(now: 601, matching: saved), encoding: .utf8))
        #expect(!csv.contains("作業記録"))
        let clear = try repo.previewAttendanceNote(dayID: id, note: nil, now: 602, matching: saved)
        let cleared = try repo.commitAttendanceNote(clear, now: 602)
        #expect(cleared.catalog.attendanceNotes[id] == nil)
        #expect(throws: SnapshotStoreError.staleVersion) {
            try repo.commitAttendanceNote(proposal, now: 603)
        }
    }

    @Test func `note validation bounds UTF8 and rejects control characters`() {
        #expect(AttendanceNote.isValid(nil))
        #expect(AttendanceNote.isValid("改行\nメモ"))
        #expect(!AttendanceNote.isValid(" "))
        #expect(!AttendanceNote.isValid(String(repeating: "あ", count: 1000)))
        #expect(!AttendanceNote.isValid("\u{0000}"))
    }
}
