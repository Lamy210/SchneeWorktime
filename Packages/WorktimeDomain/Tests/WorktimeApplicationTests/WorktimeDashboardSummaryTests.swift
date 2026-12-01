import Foundation
import Testing
import WorktimeDomain
@testable import WorktimeApplication

struct WorktimeDashboardSummaryTests {
    private func started(target: Int64 = 25200, rest: Int64 = 3600) throws -> WorkdayCatalog {
        var catalog = WorkdayCatalog()
        let profile = try WorkdayProfile(target: target, expectedRest: rest)
        try catalog.apply(.clockIn(id: UUID(), profile: profile), at: 0, now: 0, expectedRevision: 0)
        return catalog
    }

    @Test func `dashboard preserves absolute departure and remaining work separately from rest`() throws {
        let summary = try WorktimeDashboardSummary(WorktimeGlance(catalog: started(), now: 1800))
        #expect(summary.state == .working)
        #expect(summary.goal == .projected(earliestGoalAt: 25200, estimatedDepartureAt: 28800))
        #expect(summary.worked == 1800 ... 1800)
        #expect(summary.remaining == 23400 ... 23400)
        #expect(summary.target == 25200)
        #expect(summary.recordedRest == 0)
        #expect(summary.remainingRest == 3600)
        #expect(summary.endedAt == nil)
        #expect(!summary.needsReview)
    }

    @Test func `dashboard on break never invents a departure time`() throws {
        var catalog = try started()
        try catalog.apply(.startBreak, at: 1800, now: 1800, expectedRevision: catalog.revision)
        let summary = try WorktimeDashboardSummary(WorktimeGlance(catalog: catalog, now: 2400))
        #expect(summary.state == .onBreak)
        #expect(summary.goal == .onBreak)
        #expect(summary.worked == 1800 ... 1800)
        #expect(summary.recordedRest == 600)
        #expect(summary.remainingRest == 3000)
        #expect(summary.endedAt == nil)
    }

    @Test func `dashboard uncertainty keeps bounds and refuses fixed forecast`() throws {
        var catalog = try started(target: 100, rest: 0)
        let id = try #require(catalog.activeID)
        try catalog.recordObservation(dayID: id, gap: .init(start: 20, end: 80), now: 90,
                                      expected: catalog.reviewVersion)
        let summary = try WorktimeDashboardSummary(WorktimeGlance(catalog: catalog, now: 90))
        #expect(summary.goal == .uncertain)
        #expect(summary.worked == 30 ... 90)
        #expect(summary.remaining == 10 ... 70)
        #expect(summary.needsReview)
    }

    @Test func `dashboard after clock out retains recorded end and does not advance work`() throws {
        var catalog = try started()
        try catalog.apply(.clockOut(confirmBreak: false), at: 1800, now: 1800, expectedRevision: catalog.revision)
        let first = try WorktimeDashboardSummary(WorktimeGlance(catalog: catalog, now: 1800))
        let later = try WorktimeDashboardSummary(WorktimeGlance(catalog: catalog, now: 9000))
        #expect(first == later)
        #expect(later.state == .ended)
        #expect(later.goal == .ended)
        #expect(later.endedAt == 1800)
        #expect(later.worked == 1800 ... 1800)
    }
}
