import Foundation
import Testing
@testable import WorktimeApplication
import WorktimeDomain

struct MenuDisplayModeTests {
    @Test func `unknown preferences fall back and uncertainty is preserved`() throws {
        #expect(MenuDisplayMode(storedValue: "invalid") == .countdown)
        var catalog = WorkdayCatalog()
        let id = UUID()
        try catalog.apply(.clockIn(id: id, profile: WorkdayProfile()), at: 100, now: 100, expectedRevision: 0)
        try catalog.recordObservation(
            dayID: id, gap: .init(start: 120, end: 150), now: 160, expected: catalog.reviewVersion
        )
        let glance = try WorktimeGlance(catalog: catalog, now: 160)
        #expect(MenuDisplayMode.worked.label(glance) == "実働 0:00:30〜0:01:00")
        #expect(MenuDisplayMode.status.label(glance) == "勤務中")
        #expect(MenuDisplayMode.iconOnly.label(glance) == "勤務中")
    }
}
