import Foundation
import WorktimeDomain

public struct JournalV2AttendanceNoteProposal {
    public let dayID: UUID
    public let before: String?
    public let after: String?
    fileprivate let source: JournalV2Session
    fileprivate let preparedAt: Int64
}

public extension JournalV2Repository {
    func previewAttendanceNote(
        dayID: UUID, note: String?, now: Int64, matching session: JournalV2Session
    ) throws -> JournalV2AttendanceNoteProposal {
        let current = try revalidate(session, now: now)
        guard current.checkpoint == nil else { throw WorkdayError.activeDayExists }
        var proposed = current.catalog
        try proposed.setAttendanceNote(dayID: dayID, note: note, now: now, expected: proposed.reviewVersion)
        return JournalV2AttendanceNoteProposal(
            dayID: dayID, before: current.catalog.attendanceNotes[dayID], after: note,
            source: current, preparedAt: now
        )
    }

    func commitAttendanceNote(_ proposal: JournalV2AttendanceNoteProposal, now: Int64) throws -> JournalV2Session {
        guard now >= proposal.preparedAt else { throw WorkdayError.invalidEventTime }
        let current = try revalidate(proposal.source, now: now)
        guard current.checkpoint == nil else { throw WorkdayError.activeDayExists }
        var proposed = current.catalog
        try proposed.setAttendanceNote(
            dayID: proposal.dayID, note: proposal.after, now: now, expected: proposed.reviewVersion
        )
        let event = JournalEvent(action: .setAttendanceNote(dayID: proposal.dayID, note: proposal.after), now: now)
        return try commitVerified(event, matching: current, previewedCatalog: proposed)
    }
}
