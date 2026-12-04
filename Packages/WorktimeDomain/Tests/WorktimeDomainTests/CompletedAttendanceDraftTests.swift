import Foundation
import Testing
@testable import WorktimeDomain

struct CompletedAttendanceDraftTests {
    private func draft(
        start: Int64 = 0, end: Int64 = 28800, nonworking: [RecordedInterval] = []
    ) throws -> CompletedAttendanceDraft {
        try CompletedAttendanceDraft(
            startedAt: start, endedAt: end, nonworking: nonworking,
            profile: WorkdayProfile(target: 25200, expectedRest: 3600)
        )
    }

    @Test func `completed draft calculates multiple breaks and nonworking gaps without mutation`() throws {
        let catalog = WorkdayCatalog()
        let input = try draft(nonworking: [
            .init(start: 14400, end: 16200, kind: .rest),
            .init(start: 7200, end: 9000, kind: .rest),
            .init(start: 18000, end: 19800, kind: .gap)
        ])
        let value = try input.preview(in: catalog, now: 28800)
        #expect(value.snapshot.bounds.lower == 23400)
        #expect(value.snapshot.bounds.upper == 23400)
        #expect(value.snapshot.recordedRest == 3600)
        #expect(value.intervals.count == 7)
        #expect(catalog.days.isEmpty)
        #expect(catalog.revision == 0)
    }

    @Test func `completed draft rejects future empty and overlapping nonworking intervals`() throws {
        let catalog = WorkdayCatalog()
        #expect(throws: CompletedAttendanceDraftError.invalidBounds) {
            try draft().preview(in: catalog, now: 28799)
        }
        #expect(throws: CompletedAttendanceDraftError.invalidBounds) {
            try draft(start: 10, end: 10).preview(in: catalog, now: 10)
        }
        let overlapping = try draft(nonworking: [
            .init(start: 10, end: 30, kind: .rest),
            .init(start: 20, end: 40, kind: .gap)
        ])
        #expect(throws: CompletedAttendanceDraftError.overlappingNonworkingIntervals) {
            try overlapping.preview(in: catalog, now: 28800)
        }
        let open = try draft(nonworking: [.init(start: 10, end: nil, kind: .rest)])
        #expect(throws: CompletedAttendanceDraftError.invalidNonworkingInterval) {
            try open.preview(in: catalog, now: 28800)
        }
    }

    @Test func `historical insertion preview permits touching boundary and rejects overlapping workdays`() throws {
        var catalog = WorkdayCatalog()
        try catalog.apply(
            .clockIn(id: UUID(), profile: WorkdayProfile()), at: 30000, now: 30000, expectedRevision: 0
        )
        let before = catalog
        let value = try draft(end: 30000).preview(in: catalog, now: 30000)
        #expect(value.snapshot.bounds.lower == 30000)
        #expect(throws: CompletedAttendanceDraftError.overlappingAttendance) {
            try draft(start: 29999, end: 30001).preview(in: catalog, now: 30001)
        }
        #expect(catalog == before)
    }
}
