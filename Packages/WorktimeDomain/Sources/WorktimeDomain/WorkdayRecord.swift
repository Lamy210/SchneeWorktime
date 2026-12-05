import Foundation

public enum WorkdayState: Sendable, Equatable {
    case working, onBreak, ended
}

public enum WorkdayError: Error, Equatable {
    case staleRevision, revisionOverflow, activeDayExists, noActiveDay
    case duplicateID, invalidTransition, confirmationRequired, invalidEventTime
    case zeroLengthInterval, notLatestEndedDay, invalidProfile
}

public struct WorkdayProfile: Sendable, Equatable {
    public let target: Int64
    public let expectedRest: Int64
    public let reference: CapturedReference?

    public init(target: Int64 = 25200, expectedRest: Int64 = 3600, reference: CapturedReference? = nil) throws {
        guard target > 0, expectedRest >= 0 else { throw WorkdayError.invalidProfile }
        self.target = target
        self.expectedRest = expectedRest
        self.reference = reference
    }
}

public struct FutureRestPlan: Sendable, Equatable {
    public let plan: RestPlan
    public let revision: UInt64
}

public struct Workday: Sendable, Equatable {
    public let id: UUID
    public let profile: WorkdayProfile
    public let state: WorkdayState
    public let intervals: [RecordedInterval]
    public internal(set) var revision: UInt64
    public internal(set) var futureRestPlan: FutureRestPlan?
    public internal(set) var declaredRestTotal: Int64?

    public func snapshot(now: Int64, uncertainty: [ObservationGap] = []) throws -> TimelineSnapshot {
        guard let last = intervals.last, now >= last.start else { throw WorkdayError.invalidEventTime }
        if let end = last.end, now < end {
            throw WorkdayError.invalidEventTime
        }
        let evaluation = last.end ?? now
        var relevant: [ObservationGap] = []
        for gap in uncertainty {
            guard gap.start < gap.end, gap.end <= now else { throw WorktimeError.invalidInterval }
            if gap.start < evaluation {
                relevant.append(.init(start: gap.start, end: min(gap.end, evaluation)))
            }
        }
        let snapshot = try Timeline.snapshot(
            intervals: intervals, uncertainty: relevant, now: evaluation,
            target: profile.target, expectedRest: profile.expectedRest, override: futureRestPlan?.plan
        )
        guard let declaredRestTotal else { return snapshot }
        guard state == .ended, relevant.isEmpty, futureRestPlan == nil else { throw WorkdayError.invalidTransition }
        return try CompletedRestTotalPreview(
            snapshot: snapshot, declaredRest: declaredRestTotal,
            target: profile.target, expectedRest: profile.expectedRest
        ).snapshot
    }
}
