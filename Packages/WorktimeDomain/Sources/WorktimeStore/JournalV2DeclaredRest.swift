import Foundation
import WorktimeDomain

public struct JournalV2DeclaredRestProposal {
    public let dayID: UUID
    public let total: Int64?
    public let before: TimelineSnapshot
    public let after: TimelineSnapshot
    fileprivate let source: JournalV2Session
    fileprivate let preparedAt: Int64
}

public extension JournalV2Repository {
    func previewDeclaredRest(
        dayID: UUID, total: Int64?, now: Int64, matching session: JournalV2Session
    ) throws -> JournalV2DeclaredRestProposal {
        let current = try revalidate(session, now: now)
        guard current.checkpoint == nil else { throw WorkdayError.activeDayExists }
        var proposed = current.catalog
        try proposed.setDeclaredRestTotal(dayID: dayID, total: total, now: now, expected: proposed.reviewVersion)
        return try JournalV2DeclaredRestProposal(
            dayID: dayID, total: total, before: current.catalog.snapshot(dayID: dayID, now: now),
            after: proposed.snapshot(dayID: dayID, now: now), source: current, preparedAt: now
        )
    }

    func commitDeclaredRest(_ proposal: JournalV2DeclaredRestProposal, now: Int64) throws -> JournalV2Session {
        guard now >= proposal.preparedAt else { throw WorkdayError.invalidEventTime }
        let current = try revalidate(proposal.source, now: now)
        guard current.checkpoint == nil else { throw WorkdayError.activeDayExists }
        var proposed = current.catalog
        try proposed.setDeclaredRestTotal(
            dayID: proposal.dayID, total: proposal.total, now: now, expected: proposed.reviewVersion
        )
        let event = JournalEvent(action: .declareRestTotal(dayID: proposal.dayID, total: proposal.total), now: now)
        return try commitVerified(event, matching: current, previewedCatalog: proposed)
    }
}
