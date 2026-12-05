/// A duration-only rest declaration for a completed record. No synthetic timed interval is created.
/// This is a pure calculation; persistence and all projections must adopt the same semantics before use.
public struct CompletedRestTotalPreview: Sendable, Equatable {
    public let recordedRest: Int64
    public let declaredRest: Int64
    public let unplacedRest: Int64
    public let snapshot: TimelineSnapshot

    public init(snapshot: TimelineSnapshot, declaredRest: Int64, target: Int64, expectedRest: Int64) throws {
        guard target > 0, expectedRest >= 0, snapshot.recordedRest >= 0,
              declaredRest >= snapshot.recordedRest,
              snapshot.bounds.lower == snapshot.bounds.upper
        else { throw WorktimeError.invalidDuration }
        let unplaced = declaredRest - snapshot.recordedRest
        guard unplaced <= snapshot.bounds.lower else { throw WorktimeError.invalidDuration }
        let worked = snapshot.bounds.lower - unplaced
        let bounds = if unplaced == 0 {
            snapshot.bounds
        } else {
            WorkBounds(lower: worked, upper: worked, attainment: worked >= target ? .reached : .notReached,
                       crossing: .unavailable)
        }
        recordedRest = snapshot.recordedRest
        self.declaredRest = declaredRest
        unplacedRest = unplaced
        self.snapshot = TimelineSnapshot(
            bounds: bounds, recordedRest: declaredRest, remainingRest: max(0, expectedRest - declaredRest)
        )
    }
}
