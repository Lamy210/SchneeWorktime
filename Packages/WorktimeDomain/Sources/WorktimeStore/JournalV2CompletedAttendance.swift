import Foundation
import WorktimeDomain

struct JournalCompletedAttendance: Codable, Equatable {
    struct Nonworking: Codable, Equatable {
        enum Kind: String, Codable {
            case rest, gap
        }

        let start: Int64
        let end: Int64
        let kind: Kind
    }

    let id: UUID
    let startedAt: Int64
    let endedAt: Int64
    let target: Int64
    let expectedRest: Int64
    let reference: CapturedReference?
    let nonworking: [Nonworking]
    let replacing: Bool?

    init(id: UUID, draft: CompletedAttendanceDraft, replacing: Bool = false) throws {
        self.id = id
        self.replacing = replacing ? true : nil
        startedAt = draft.startedAt
        endedAt = draft.endedAt
        target = draft.profile.target
        expectedRest = draft.profile.expectedRest
        reference = draft.profile.reference
        nonworking = try draft.nonworking.map { span in
            guard let end = span.end, span.kind != .work else {
                throw CompletedAttendanceDraftError.invalidNonworkingInterval
            }
            return Nonworking(start: span.start, end: end, kind: span.kind == .rest ? .rest : .gap)
        }
    }

    func draft() throws -> CompletedAttendanceDraft {
        try CompletedAttendanceDraft(
            startedAt: startedAt, endedAt: endedAt,
            nonworking: nonworking.map {
                RecordedInterval(start: $0.start, end: $0.end, kind: $0.kind == .rest ? .rest : .gap)
            },
            profile: WorkdayProfile(target: target, expectedRest: expectedRest, reference: reference)
        )
    }
}

public struct JournalV2CompletedAttendanceProposal {
    public let version: StoreVersion
    public let preview: CompletedAttendancePreview
    public let dayID: UUID
    fileprivate let record: JournalCompletedAttendance
    fileprivate let source: JournalV2Session
    fileprivate let preparedAt: Int64
}

public extension JournalV2Repository {
    /// Preview binds the new workday and its declaration to the entire journal generation.
    func previewCompletedAttendance(
        id: UUID, draft: CompletedAttendanceDraft, now: Int64, matching session: JournalV2Session,
        replacing: Bool = false
    ) throws -> JournalV2CompletedAttendanceProposal {
        let current = try revalidate(session, now: now)
        guard current.catalog.activeID == nil, current.checkpoint == nil else {
            throw WorkdayError.activeDayExists
        }
        guard current.journalCapacity.remainingEvents > 0 else {
            throw CatalogPersistenceError.eventLimit
        }
        let record = try JournalCompletedAttendance(id: id, draft: draft, replacing: replacing)
        var proposed = current.catalog
        try proposed.registerCompletedAttendance(
            id: id, draft: draft, now: now, expected: proposed.reviewVersion, replacing: replacing
        )
        guard let day = proposed.days.first(where: { $0.id == id }) else {
            throw JournalMigrationError.verificationFailed
        }
        let preview = try CompletedAttendancePreview(intervals: day.intervals, snapshot: day.snapshot(now: now))
        return JournalV2CompletedAttendanceProposal(
            version: current.version, preview: preview,
            dayID: id, record: record, source: current, preparedAt: now
        )
    }

    /// One append records the whole completed day. No checkpoint is created.
    func commitCompletedAttendance(
        _ proposal: JournalV2CompletedAttendanceProposal, now: Int64
    ) throws -> JournalV2Session {
        guard now >= proposal.preparedAt else { throw WorkdayError.invalidEventTime }
        let current = try revalidate(proposal.source, now: now)
        guard current.checkpoint == nil else { throw WorkdayError.activeDayExists }
        var proposed = current.catalog
        try proposed.registerCompletedAttendance(
            id: proposal.dayID, draft: proposal.record.draft(), now: now, expected: proposed.reviewVersion,
            replacing: proposal.record.replacing == true
        )
        return try commitVerified(
            JournalEvent(action: .registerCompletedAttendance(proposal.record), now: now),
            matching: current, previewedCatalog: proposed
        )
    }
}
