import Foundation
import WorktimeDomain
import WorktimeStore

public struct CompletedAttendanceIntent {
    public let draft: CompletedAttendanceDraft
    public let preview: CompletedAttendancePreview
    let context: JournalV2WorkActionContext
    let proposal: JournalV2CompletedAttendanceProposal
}

public extension JournalV2WorktimeController {
    func previewCompletedAttendance(
        id: UUID, draft: CompletedAttendanceDraft, matching expected: JournalV2WorkActionContext,
        sample: ClockSample, replacing: Bool = false, displayedDay: Workday? = nil
    ) throws -> CompletedAttendanceIntent {
        guard expected == workActionContext else { throw JournalV2WorkActionError.staleContext }
        if replacing {
            try requireDisplayedDay(displayedDay, id: id)
        }
        var checked = clock
        _ = try checked.advance(to: sample)
        let proposal = try repository.previewCompletedAttendance(
            id: id, draft: draft, now: sample.wall, matching: session, replacing: replacing
        )
        return CompletedAttendanceIntent(draft: draft, preview: proposal.preview, context: expected, proposal: proposal)
    }

    mutating func commitCompletedAttendance(
        _ intent: CompletedAttendanceIntent, matching draft: CompletedAttendanceDraft, sample: ClockSample
    ) throws -> WorktimeGlance? {
        guard intent.context == workActionContext, intent.draft == draft else {
            throw JournalV2WorkActionError.staleContext
        }
        var checked = clock
        _ = try checked.advance(to: sample)
        session = try repository.commitCompletedAttendance(intent.proposal, now: sample.wall)
        clock = checked
        return try glance(now: sample.wall)
    }
}
