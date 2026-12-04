import Foundation

/// The original declaration is retained even when a later correction changes the workday.
public struct ManualAttendanceAudit: Sendable, Equatable {
    public let dayID: UUID
    public let revision: UInt64
    public let registeredAt: Int64
    public let startedAt: Int64
    public let endedAt: Int64
}

struct ManualAttendanceRegistration {
    let day: Workday
    let index: Int
    let audit: ManualAttendanceAudit

    init(catalog: WorkdayCatalog, id: UUID, draft: CompletedAttendanceDraft, now: Int64) throws {
        guard catalog.activeID == nil else { throw WorkdayError.activeDayExists }
        guard !catalog.days.contains(where: { $0.id == id }) else { throw WorkdayError.duplicateID }
        guard catalog.revision < UInt64.max else { throw WorkdayError.revisionOverflow }
        let preview = try draft.preview(in: catalog, now: now)
        let next = catalog.revision + 1
        let day = Workday(id: id, profile: draft.profile, state: .ended,
                          intervals: preview.intervals, revision: next)
        _ = try day.snapshot(now: now)
        self.day = day
        index = catalog.days.firstIndex {
            ($0.intervals.first?.start ?? Int64.min) > draft.startedAt
        } ?? catalog.days.count
        audit = ManualAttendanceAudit(
            dayID: id, revision: next, registeredAt: now, startedAt: draft.startedAt, endedAt: draft.endedAt
        )
    }
}
