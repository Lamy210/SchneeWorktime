import Foundation
import Testing
import WorktimeDomain
@testable import WorktimeStore

struct JournalV2ReservedExitTests {
    @Test func `combined row marks unobserved time and closes without changing original on failure`() throws {
        let id = UUID()
        var catalog = WorkdayCatalog()
        try catalog.apply(
            .clockIn(id: id, profile: WorkdayProfile()), at: 100, now: 100,
            expectedRevision: catalog.revision
        )
        let initial = catalog
        let invalid = JournalEvent(action: .unobservedClockOut(dayID: id, start: 99, end: 130), now: 130)
        #expect(throws: WorkdayError.invalidEventTime) {
            try invalid.apply(to: &catalog)
        }
        #expect(catalog == initial)
        let valid = JournalEvent(action: .unobservedClockOut(dayID: id, start: 110, end: 130), now: 130)
        try valid.apply(to: &catalog)
        #expect(catalog.activeID == nil)
        let snapshot = try catalog.snapshot(dayID: id, now: 130)
        #expect(snapshot.bounds.lower == 10)
        #expect(snapshot.bounds.upper == 30)
        #expect(catalog.observations[id] == [ObservationGap(start: 110, end: 130)])
    }

    @Test func `combined row cannot advance checkpoint or omit part of unknown interval`() throws {
        let id = UUID()
        var catalog = WorkdayCatalog()
        try catalog.apply(
            .clockIn(id: id, profile: WorkdayProfile()), at: 100, now: 100,
            expectedRevision: catalog.revision
        )
        let version = StoreVersion(epoch: UUID(), revision: 1)
        let unobserved = JournalV2LiveState(version: version, rows: [], catalog: catalog, checkpoint: nil)
        #expect(unobserved.reservedExitStart == 100)
        let checkpoint = ObservationCheckpoint(version: version, dayID: id, observedAt: 110)
        let state = JournalV2LiveState(version: version, rows: [], catalog: catalog, checkpoint: checkpoint)
        let limit = Int64(JournalRowCodec.maxRows)
        let reserve = JournalCapacity(revision: limit - 1, limit: limit, remainingBytes: JournalRowCodec.maxRowBytes)
        let wrong = JournalEvent(action: .unobservedClockOut(dayID: id, start: 120, end: 130), now: 130)
        #expect(throws: CatalogPersistenceError.reservedExitCapacity) {
            try state.validateReservedExit(wrong, observedAt: nil, capacity: reserve)
        }
        let correct = JournalEvent(action: .unobservedClockOut(dayID: id, start: 110, end: 130), now: 130)
        #expect(throws: CatalogPersistenceError.reservedExitCapacity) {
            try state.validateReservedExit(correct, observedAt: 130, capacity: reserve)
        }
        try state.validateReservedExit(correct, observedAt: nil, capacity: reserve)
        #expect(reserve.allowsActiveMutation(correct.action))
        #expect(reserve.permitsPayload(correct.action, bytes: JournalRowCodec.maxRowBytes, active: true))
    }
}
