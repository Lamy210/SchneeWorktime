import Foundation

public struct DeclaredRestAudit: Sendable, Equatable {
    public let dayID: UUID
    public let revision: UInt64
    public let changedAt: Int64
    public let previousTotal: Int64?
    public let total: Int64?
}

extension Workday {
    mutating func updateDeclaredRest(
        _ total: Int64?, now: Int64, uncertainty: [ObservationGap], revision: UInt64
    ) throws -> DeclaredRestAudit {
        guard state == .ended, futureRestPlan == nil, uncertainty.isEmpty,
              total != declaredRestTotal
        else { throw WorkdayError.invalidTransition }
        let previous = declaredRestTotal
        var proposed = self
        proposed.declaredRestTotal = nil
        let raw = try proposed.snapshot(now: now)
        if let total {
            let checked = try CompletedRestTotalPreview(
                snapshot: raw, declaredRest: total, target: profile.target, expectedRest: profile.expectedRest
            )
            guard checked.unplacedRest > 0 else { throw WorkdayError.invalidTransition }
        }
        proposed.declaredRestTotal = total
        proposed.revision = revision
        _ = try proposed.snapshot(now: now)
        self = proposed
        return DeclaredRestAudit(
            dayID: id, revision: revision, changedAt: now, previousTotal: previous, total: total
        )
    }
}
