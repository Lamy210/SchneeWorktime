import Foundation

public enum CompletedAttendanceDraftError: Error, Equatable {
    case invalidBounds, invalidNonworkingInterval, overlappingNonworkingIntervals, overlappingAttendance
}

/// Explicitly entered completed attendance. Pure preview only: never writes a journal or synthesizes observations.
public struct CompletedAttendanceDraft: Sendable, Equatable {
    public let startedAt: Int64
    public let endedAt: Int64
    public let nonworking: [RecordedInterval]
    public let profile: WorkdayProfile

    public init(startedAt: Int64, endedAt: Int64, nonworking: [RecordedInterval], profile: WorkdayProfile) {
        self.startedAt = startedAt
        self.endedAt = endedAt
        self.nonworking = nonworking
        self.profile = profile
    }

    public func preview(in catalog: WorkdayCatalog, now: Int64) throws -> CompletedAttendancePreview {
        try preview(in: catalog, now: now, excluding: nil)
    }

    func preview(in catalog: WorkdayCatalog, now: Int64, excluding: UUID?) throws -> CompletedAttendancePreview {
        let supported = -2_208_988_800 ... Int64(253_402_300_799)
        guard supported.contains(startedAt), supported.contains(endedAt),
              startedAt < endedAt, endedAt <= now
        else { throw CompletedAttendanceDraftError.invalidBounds }
        try profile.reference?.validate(startedAt: startedAt)
        for day in catalog.days where day.id != excluding {
            guard let first = day.intervals.first else { throw WorkdayError.invalidEventTime }
            let lastEnd = day.intervals.last?.end
            if first.start < endedAt, lastEnd.map({ $0 > startedAt }) ?? true {
                throw CompletedAttendanceDraftError.overlappingAttendance
            }
        }
        let intervals = try buildIntervals()
        let snapshot = try Timeline.snapshot(
            intervals: intervals, uncertainty: [], now: endedAt, target: profile.target,
            expectedRest: profile.expectedRest
        )
        return CompletedAttendancePreview(intervals: intervals, snapshot: snapshot)
    }

    private func buildIntervals() throws -> [RecordedInterval] {
        var result: [RecordedInterval] = []
        var cursor = startedAt
        for span in nonworking.sorted(by: { $0.start < $1.start }) {
            guard span.kind != .work, let end = span.end, startedAt < span.start,
                  span.start < end, end <= endedAt
            else { throw CompletedAttendanceDraftError.invalidNonworkingInterval }
            guard cursor <= span.start else { throw CompletedAttendanceDraftError.overlappingNonworkingIntervals }
            if cursor < span.start {
                result.append(.init(start: cursor, end: span.start, kind: .work))
            }
            result.append(span)
            cursor = end
        }
        if cursor < endedAt {
            result.append(.init(start: cursor, end: endedAt, kind: .work))
        }
        return result
    }
}

public struct CompletedAttendancePreview: Sendable {
    public let intervals: [RecordedInterval]
    public let snapshot: TimelineSnapshot

    package init(intervals: [RecordedInterval], snapshot: TimelineSnapshot) {
        self.intervals = intervals
        self.snapshot = snapshot
    }
}
