import Foundation

/// Retrospective reference against the current plan, never a payroll or absence calculation.
/// A missing ended record is not zero work. Compare only days with both a fixed plan and a completed record.
package struct WorktimeMonthlyPlanComparison: Equatable, Sendable {
    package let plannedSeconds: Int64
    package let plannedDays: Int
    package let matchedDays: Int
    package let matchedTarget: Int64
    package let matchedWork: ClosedRange<Int64>
    package let pastPlannedWithoutRecord: Int
    package let futurePlannedDays: Int
    package let todayPlannedWithoutRecord: Bool
    package let holidayOrLeaveWorkedDays: Int
    package let unplannedWorkedDays: Int

    package var matchedDifference: ClosedRange<Int64>? {
        guard matchedDays > 0 else { return nil }
        return (matchedWork.lowerBound - matchedTarget) ... (matchedWork.upperBound - matchedTarget)
    }

    package init(summary: WorktimeSummary, plan: WorktimePlan) throws {
        guard plan.timeZoneID == summary.period.timeZoneID,
              let zone = TimeZone(identifier: plan.timeZoneID)
        else { throw WorktimeSummaryError.invalidTimeZone }
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = zone
        let today = calendar.startOfDay(for: Date(timeIntervalSince1970: Double(summary.loadedAt)))
        var totals = Totals()
        for day in try WorktimeCalendarDay.month(summary) {
            let date = Date(timeIntervalSince1970: Double(day.id))
            try totals.add(day: day, entry: plan.entry(on: date), today: today, date: date)
        }
        plannedSeconds = totals.plannedSeconds
        plannedDays = totals.plannedDays
        matchedDays = totals.matchedDays
        matchedTarget = totals.matchedTarget
        matchedWork = totals.matchedLower ... totals.matchedUpper
        pastPlannedWithoutRecord = totals.pastMissing
        futurePlannedDays = totals.future
        todayPlannedWithoutRecord = totals.todayMissing
        holidayOrLeaveWorkedDays = totals.holidayWorked
        unplannedWorkedDays = totals.unplannedWorked
    }

    private struct Totals {
        var plannedSeconds: Int64 = 0
        var plannedDays = 0
        var matchedDays = 0
        var matchedTarget: Int64 = 0
        var matchedLower: Int64 = 0
        var matchedUpper: Int64 = 0
        var pastMissing = 0
        var future = 0
        var todayMissing = false
        var holidayWorked = 0
        var unplannedWorked = 0

        mutating func add(
            day: WorktimeCalendarDay, entry: WorktimePlan.Entry?, today: Date, date: Date
        ) throws {
            switch entry {
            case let .fixed(encoded):
                guard let fixed = FixedWorktimeSchedulePreference(encoded: encoded) else {
                    throw WorktimePlanError.invalidEntry
                }
                let target = Int64(fixed.schedule.targetMinutes) * 60
                plannedSeconds += target
                plannedDays += 1
                if let record = day.summary {
                    matchedDays += 1
                    matchedTarget += target
                    matchedLower = try Self.sum(matchedLower, record.worked.lowerBound)
                    matchedUpper = try Self.sum(matchedUpper, record.worked.upperBound)
                } else if date > today {
                    future += 1
                } else if date == today {
                    todayMissing = true
                } else {
                    pastMissing += 1
                }
            case .holiday, .leave:
                if day.summary != nil {
                    holidayWorked += 1
                }
            case nil:
                if day.summary != nil {
                    unplannedWorked += 1
                }
            }
        }

        private static func sum(_ lhs: Int64, _ rhs: Int64) throws -> Int64 {
            let (value, overflow) = lhs.addingReportingOverflow(rhs)
            guard !overflow else { throw WorktimeSummaryError.overflow }
            return value
        }
    }
}
