import Foundation

/// The original declaration is retained even when a later correction changes the workday.
public struct ManualAttendanceAudit: Sendable, Equatable {
    public let dayID: UUID
    public let revision: UInt64
    public let registeredAt: Int64
    public let startedAt: Int64
    public let endedAt: Int64
    public let previousIntervals: [RecordedInterval]?
}

struct ManualAttendanceRegistration {
    let day: Workday
    let index: Int
    let audit: ManualAttendanceAudit

    init(catalog: WorkdayCatalog, id: UUID, draft: CompletedAttendanceDraft, now: Int64, replacing: Bool) throws {
        guard catalog.activeID == nil else { throw WorkdayError.activeDayExists }
        let old = catalog.days.first { $0.id == id }
        if replacing {
            guard let old, catalog.manualAttendanceAudit.contains(where: { $0.dayID == id }),
                  old.state == .ended, old.futureRestPlan == nil, old.declaredRestTotal == nil,
                  catalog.desiredDepartures[id] == nil,
                  Self.canRepresent(old),
                  catalog.observations[id, default: []].isEmpty,
                  old.profile.target == draft.profile.target, old.profile.expectedRest == draft.profile.expectedRest,
                  old.profile.reference?.timeZoneID == draft.profile.reference?.timeZoneID,
                  old.profile.reference?.wallTime == draft.profile.reference?.wallTime
            else { throw WorkdayError.invalidTransition }
        } else if old != nil {
            throw WorkdayError.duplicateID
        }
        guard catalog.revision < UInt64.max else { throw WorkdayError.revisionOverflow }
        let preview = try draft.preview(in: catalog, now: now, excluding: replacing ? id : nil)
        if let old, old.intervals == preview.intervals, old.profile == draft.profile {
            throw WorkdayError.invalidTransition
        }
        let next = catalog.revision + 1
        let day = Workday(id: id, profile: draft.profile, state: .ended,
                          intervals: preview.intervals, revision: next)
        _ = try day.snapshot(now: now)
        self.day = day
        let remaining = catalog.days.filter { $0.id != id }
        index = remaining.firstIndex {
            ($0.intervals.first?.start ?? Int64.min) > draft.startedAt
        } ?? remaining.count
        audit = ManualAttendanceAudit(
            dayID: id, revision: next, registeredAt: now, startedAt: draft.startedAt, endedAt: draft.endedAt,
            previousIntervals: old?.intervals
        )
    }

    private static func canRepresent(_ day: Workday) -> Bool {
        var previousEnd = day.intervals.first?.start
        for interval in day.intervals {
            guard previousEnd == interval.start, interval.start.isMultiple(of: 60),
                  let end = interval.end, end.isMultiple(of: 60)
            else { return false }
            previousEnd = end
        }
        return true
    }
}
