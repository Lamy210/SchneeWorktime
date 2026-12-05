import Testing
@testable import WorktimeDomain

struct CompletedRestTotalPreviewTests {
    private func snapshot(uncertain: Bool = false) throws -> TimelineSnapshot {
        try Timeline.snapshot(
            intervals: [
                .init(start: 0, end: 7200, kind: .work),
                .init(start: 7200, end: 9900, kind: .rest),
                .init(start: 9900, end: 28800, kind: .work)
            ],
            uncertainty: uncertain ? [.init(start: 100, end: 200)] : [],
            now: 28800, target: 25200, expectedRest: 3600
        )
    }

    @Test func `total rest subtracts only the unknown additional duration`() throws {
        let original = try snapshot()
        let result = try CompletedRestTotalPreview(
            snapshot: original, declaredRest: 3600, target: 25200, expectedRest: 3600
        )
        #expect(result.recordedRest == 2700)
        #expect(result.unplacedRest == 900)
        #expect(result.snapshot.recordedRest == 3600)
        #expect(result.snapshot.bounds.lower == 25200)
        #expect(result.snapshot.bounds.upper == 25200)
        #expect(result.snapshot.bounds.crossing == .unavailable)
        #expect(result.snapshot.bounds.attainment == .reached)
        #expect(result.snapshot.remainingRest == 0)
    }

    @Test func `rest equal to known intervals preserves crossing`() throws {
        let original = try snapshot()
        let result = try CompletedRestTotalPreview(
            snapshot: original, declaredRest: 2700, target: 25200, expectedRest: 3600
        )
        #expect(result.unplacedRest == 0)
        #expect(result.snapshot == original)
    }

    @Test func `reject insufficient excess and uncertain duration`() throws {
        let original = try snapshot()
        for rest in [Int64(2699), 28801, -1] {
            #expect(throws: WorktimeError.invalidDuration) {
                try CompletedRestTotalPreview(
                    snapshot: original, declaredRest: rest, target: 25200, expectedRest: 3600
                )
            }
        }
        let uncertain = try snapshot(uncertain: true)
        #expect(throws: WorktimeError.invalidDuration) {
            try CompletedRestTotalPreview(
                snapshot: uncertain, declaredRest: 3600, target: 25200, expectedRest: 3600
            )
        }
    }
}
