import Foundation
import Testing
import WorktimeApplication
import WorktimeDomain
@testable import WorktimeStore

struct WorktimeResumeDayBoundaryTests {
    @Test func `previous civil day cannot resume but old journal remains readable`() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(
            at: root, withIntermediateDirectories: false, attributes: [.posixPermissions: 0o700]
        )
        defer { try? FileManager.default.removeItem(at: root) }
        let url = root.appendingPathComponent("worktime.sqlite")
        let id = UUID()
        let first = try ClockSample(wall: 100, uptime: 100)
        var current = try JournalV2WorktimeController(url: url, createIfMissing: true, sample: first)
        let profile = try WorkdayProfile().capturingReference(at: 100, timeZoneID: "UTC", wallTime: nil)
        _ = try current.perform(.clockIn(id: id, profile: profile), sample: first)
        _ = try current.perform(.clockOut(confirmBreak: false), sample: ClockSample(wall: 200, uptime: 200))
        let before = try JournalV2Repository(url: url).load(now: 86401)
        #expect(throws: JournalV2WorkActionError.invalidTransition) {
            try current.performConfirmed(
                .resume(id: id), matching: current.workActionContext,
                sample: ClockSample(wall: 86401, uptime: 86401)
            )
        }
        let after = try JournalV2Repository(url: url).load(now: 86401)
        #expect(after.version == before.version)
        #expect(after.catalog == before.catalog)
        #expect(after.checkpoint == before.checkpoint)
        // The legacy repository replay still understands already-committed resume events.
        let old = try JournalV2Repository(url: url).apply(
            .resume(id: id), at: 86401, now: 86401, matching: after, observedAt: 86401
        )
        #expect(try JournalV2Repository(url: url).load(now: 86401).catalog == old.catalog)
    }
}
