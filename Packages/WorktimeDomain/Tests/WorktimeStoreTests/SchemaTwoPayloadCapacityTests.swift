import Foundation
import Testing
import WorktimeDomain
@testable import WorktimeStore

struct SchemaTwoPayloadCapacityTests {
    @Test func `observation can consume its reserve but not the exit reserve`() {
        let row = JournalRowCodec.maxRowBytes
        let observation = JournalAction.observation(dayID: UUID(), start: 100, end: 200)
        let exit = JournalAction.command(.clockOut(confirmBreak: false), at: 200)
        let available = JournalCapacity(revision: 10, limit: 100000, remainingBytes: 2 * row)
        #expect(available.allowsActiveMutation(observation))
        #expect(available.permitsPayload(observation, bytes: row, active: true))
        let last = JournalCapacity(revision: 11, limit: 100000, remainingBytes: row)
        #expect(!last.permitsPayload(observation, bytes: 1, active: true))
        #expect(last.permitsPayload(exit, bytes: row, active: true))
        #expect(!last.permitsPayload(exit, bytes: row + 1, active: true))
        let empty = JournalCapacity(revision: 12, limit: 100000, remainingBytes: 0)
        #expect(!empty.permitsPayload(exit, bytes: 1, active: true))
    }

    @Test func `byte reservation protects observation and exit independently of row count`() {
        let row = JournalRowCodec.maxRowBytes
        let id = UUID()
        let start = JournalAction.command(.clockIn(id: id, target: 25200, expectedRest: 3600), at: 100)
        let exit = JournalAction.command(.clockOut(confirmBreak: false), at: 200)
        let optional = JournalAction.futureRest(dayID: id, remainingSeconds: 60)
        let almost = JournalCapacity(revision: 10, limit: 100000, remainingBytes: 2 * row)
        #expect(!almost.canOpenWorkday)
        #expect(almost.shouldWarn)
        #expect(almost.isExitReserve)
        #expect(!almost.permitsPayload(optional, bytes: 1, active: true))
        #expect(almost.permitsPayload(exit, bytes: row, active: true))
        let admission = JournalCapacity(revision: 10, limit: 100000, remainingBytes: 3 * row)
        #expect(admission.canOpenWorkday)
        #expect(admission.permitsPayload(start, bytes: row, active: false))
        #expect(admission.permitsPayload(optional, bytes: row, active: true))
        #expect(!admission.permitsPayload(optional, bytes: row + 1, active: true))
    }
}
