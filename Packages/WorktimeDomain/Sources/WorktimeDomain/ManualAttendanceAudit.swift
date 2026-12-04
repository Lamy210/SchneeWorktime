import Foundation

/// The original declaration is retained even when a later correction changes the workday.
public struct ManualAttendanceAudit: Sendable, Equatable {
    public let dayID: UUID
    public let revision: UInt64
    public let registeredAt: Int64
    public let startedAt: Int64
    public let endedAt: Int64
}
