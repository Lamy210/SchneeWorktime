import WorktimeDomain

/// A read-only presentation snapshot; does not sample a new clock or modify attendance.
package struct WorktimeDashboardSummary: Sendable, Equatable {
    package let state: WorkdayState
    package let goal: GoalForecast
    package let worked: ClosedRange<Int64>
    package let remaining: ClosedRange<Int64>
    package let target: Int64
    package let recordedRest: Int64
    package let remainingRest: Int64
    package let endedAt: Int64?
    package let needsReview: Bool

    package init(_ glance: WorktimeGlance) {
        state = glance.day.state
        goal = glance.forecast.goal
        worked = glance.snapshot.bounds.lower ... glance.snapshot.bounds.upper
        remaining = glance.forecast.remaining
        target = glance.day.profile.target
        recordedRest = glance.snapshot.recordedRest
        remainingRest = glance.snapshot.remainingRest
        endedAt = state == .ended ? glance.day.intervals.last?.end : nil
        needsReview = !glance.reviewableGaps.isEmpty || worked.lowerBound != worked.upperBound
    }
}
