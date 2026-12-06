import Foundation
import WorktimeDomain
import WorktimeStore

public struct AttendanceNoteIntent {
    public let proposal: JournalV2AttendanceNoteProposal
    let context: JournalV2WorkActionContext
}

public extension JournalV2WorktimeController {
    func attendanceNote(for day: Workday, matching expected: JournalV2WorkActionContext) throws -> String? {
        guard expected == workActionContext, session.catalog.days.contains(day) else {
            throw JournalV2WorkActionError.staleContext
        }
        return session.catalog.attendanceNotes[day.id]
    }

    func previewAttendanceNote(
        day: Workday, note: String?, matching expected: JournalV2WorkActionContext, sample: ClockSample
    ) throws -> AttendanceNoteIntent {
        _ = try attendanceNote(for: day, matching: expected)
        var checked = clock
        _ = try checked.advance(to: sample)
        let proposal = try repository.previewAttendanceNote(
            dayID: day.id, note: note, now: sample.wall, matching: session
        )
        return AttendanceNoteIntent(proposal: proposal, context: expected)
    }

    mutating func commitAttendanceNote(_ intent: AttendanceNoteIntent, sample: ClockSample) throws -> WorktimeGlance? {
        guard intent.context == workActionContext else { throw JournalV2WorkActionError.staleContext }
        var checked = clock
        _ = try checked.advance(to: sample)
        session = try repository.commitAttendanceNote(intent.proposal, now: sample.wall)
        clock = checked
        return try glance(now: sample.wall)
    }
}
