import Foundation

/// Logical event/payload admission headroom, not a guarantee against disk exhaustion.
public struct JournalCapacity: Sendable, Equatable {
    public let remainingEvents: Int64

    /// nil denotes the legacy event-only budget.
    public let remainingBytes: Int?

    public init(revision: Int64) {
        self.init(revision: revision, limit: Int64(CatalogJournal.maxEvents))
    }

    public init(revision: Int64, limit: Int64, remainingBytes: Int? = nil) {
        remainingEvents = max(0, limit - min(max(revision, 0), limit))
        self.remainingBytes = remainingBytes.map { max(0, $0) }
    }

    public var shouldWarn: Bool {
        remainingEvents <= 500 || remainingBytes.map { $0 <= 5 * JournalRowCodec.maxRowBytes } == true
    }

    public var canOpenWorkday: Bool {
        remainingEvents > 100 && (remainingBytes.map { $0 >= 3 * JournalRowCodec.maxRowBytes } ?? true)
    }

    /// With an active day, reserve the last two slots for observation and clock-out.
    public var isExitReserve: Bool {
        remainingEvents <= 2 || remainingBytes.map { $0 <= 2 * JournalRowCodec.maxRowBytes } == true
    }
}

extension JournalCapacity {
    /// Reserve a full encoded row per observation/exit rather than guessing their size.
    func permitsPayload(_ action: JournalAction, bytes: Int, active: Bool) -> Bool {
        guard let remainingBytes else { return true }
        guard bytes > 0, bytes <= JournalRowCodec.maxRowBytes, bytes <= remainingBytes else { return false }
        let reserve: Int
        switch action {
        case let .command(command, _) where command.opensWorkday:
            reserve = 2
        case .command(.clockOut, at: _):
            reserve = 0
        case .observation:
            reserve = active ? 1 : 0
        default:
            reserve = active ? 2 : 0
        }
        return remainingBytes - bytes >= reserve * JournalRowCodec.maxRowBytes
    }

    func allowsActiveMutation(_ action: JournalAction) -> Bool {
        switch action {
        case .command(.clockOut, at: _):
            remainingEvents > 0
        case .observation:
            remainingEvents > 1
        default:
            !isExitReserve
        }
    }
}

public extension CatalogSession {
    var journalCapacity: JournalCapacity {
        JournalCapacity(revision: version.revision)
    }
}

extension JournalCommand {
    var opensWorkday: Bool {
        switch self {
        case .clockIn, .clockInWithReference, .resume: true
        case .startBreak, .endBreak, .clockOut: false
        }
    }
}
