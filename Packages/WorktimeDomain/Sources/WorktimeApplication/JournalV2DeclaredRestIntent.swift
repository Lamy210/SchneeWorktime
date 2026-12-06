import Foundation
import WorktimeDomain
import WorktimeStore

public struct DeclaredRestIntent {
    public let proposal: JournalV2DeclaredRestProposal
    let context: JournalV2WorkActionContext
}

public extension JournalV2WorktimeController {
    func previewDeclaredRest(
        dayID: UUID, total: Int64?, sample: ClockSample, displayedDay: Workday? = nil
    ) throws -> DeclaredRestIntent {
        try requireDisplayedDay(displayedDay, id: dayID)
        var checked = clock
        _ = try checked.advance(to: sample)
        let proposal = try repository.previewDeclaredRest(
            dayID: dayID, total: total, now: sample.wall, matching: session
        )
        return DeclaredRestIntent(proposal: proposal, context: workActionContext)
    }

    mutating func commitDeclaredRest(_ intent: DeclaredRestIntent, sample: ClockSample) throws -> WorktimeGlance? {
        guard intent.context == workActionContext else { throw JournalV2WorkActionError.staleContext }
        var checked = clock
        _ = try checked.advance(to: sample)
        session = try repository.commitDeclaredRest(intent.proposal, now: sample.wall)
        clock = checked
        return try glance(now: sample.wall)
    }
}
