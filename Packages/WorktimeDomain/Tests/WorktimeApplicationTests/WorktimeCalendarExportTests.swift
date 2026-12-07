import Foundation
import Testing
import WorktimeApplication
import WorktimeDomain
@testable import WorktimeStore

struct WorktimeCalendarExportTests {
    @Test func `calendar export includes ended spans only and leaves journal unchanged`() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(
            at: root, withIntermediateDirectories: false, attributes: [.posixPermissions: 0o700]
        )
        defer { try? FileManager.default.removeItem(at: root) }
        let live = root.appendingPathComponent("live")
        try FileManager.default.createDirectory(
            at: live, withIntermediateDirectories: false, attributes: [.posixPermissions: 0o700]
        )
        let url = live.appendingPathComponent("worktime.sqlite")
        let repo = try JournalV2Repository(url: url, createIfMissing: true)
        let id = UUID()
        let saved = try annotatedDay(repo, id: id)
        let active = try repo.apply(
            .clockIn(id: UUID(), profile: WorkdayProfile()), at: 700, now: 700, matching: saved, observedAt: 700
        )
        let period = try WorktimeSummaryPeriod(containing: 100, unit: .day, timeZoneID: "UTC")
        let bytes = try Data(contentsOf: url)
        let export = try WorktimeCalendarExport(url: url, now: 800, period: period)
        #expect(export.eventCount == 1)
        let destination = root.appendingPathComponent("calendar.ics")
        try export.write(from: url, to: destination, now: 800)
        let data = try Data(contentsOf: destination)
        let text = try #require(String(data: data, encoding: .utf8))
        #expect(text.contains("DTSTART:19700101T000140Z\r\n"))
        #expect(text.contains("DTEND:19700101T001000Z\r\n"))
        #expect(text.contains("UID:\(id.uuidString.lowercased())@schneeworktime.local\r\n"))
        #expect(text.contains("TRANSP:TRANSPARENT\r\n"))
        #expect(!text.contains("private note"))
        #expect(!text.contains("DTSTART:19700101T001140Z"))
        #expect(text.components(separatedBy: "\r\n").allSatisfy { $0.utf8.count <= 75 })
        #expect(throws: BackupFileError.self) {
            try export.write(from: url, to: destination, now: 800)
        }
        #expect(try Data(contentsOf: destination) == data)
        #expect(throws: WorktimeCalendarExportError.invalidDestination) {
            try export.write(from: url, to: live.appendingPathComponent("calendar.ics"), now: 800)
        }
        #expect(try Data(contentsOf: url) == bytes)
        let marker = live.appendingPathComponent(ManagedHistoryErasureIntentFile.filename)
        try BackupFile.publish(Data("pending".utf8), to: marker)
        #expect(throws: WorktimeCalendarExportError.stalePreview) {
            try export.write(from: url, to: root.appendingPathComponent("blocked.ics"), now: 800)
        }
        #expect(throws: WorktimeCalendarExportError.stalePreview) {
            try WorktimeCalendarExport(url: url, now: 800, period: period)
        }
        #expect(!FileManager.default.fileExists(atPath: root.appendingPathComponent("blocked.ics").path))
        try FileManager.default.removeItem(at: marker)
        let activeID = try #require(active.catalog.activeID)
        _ = try repo.saveObservationCheckpoint(dayID: activeID, observedAt: 801, now: 801, matching: active)
        #expect(throws: JournalMigrationError.verificationFailed) {
            try export.write(from: url, to: root.appendingPathComponent("stale.ics"), now: 802)
        }
        #expect(!FileManager.default.fileExists(atPath: root.appendingPathComponent("stale.ics").path))
    }

    private func annotatedDay(_ repo: JournalV2Repository, id: UUID) throws -> JournalV2Session {
        let first = try repo.apply(
            .clockIn(id: id, profile: WorkdayProfile()), at: 100, now: 100, matching: repo.load(now: 100)
        )
        let ended = try repo.apply(.clockOut(confirmBreak: false), at: 600, now: 600, matching: first)
        let proposal = try repo.previewAttendanceNote(dayID: id, note: "private note", now: 601, matching: ended)
        return try repo.commitAttendanceNote(proposal, now: 601)
    }
}
