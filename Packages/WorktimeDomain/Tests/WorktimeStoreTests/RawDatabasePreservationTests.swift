import Foundation
import Testing
@testable import WorktimeStore

struct RawDatabasePreservationTests {
    private func fixture(_ body: (URL, URL) throws -> Void) throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(
            at: root, withIntermediateDirectories: false, attributes: [.posixPermissions: 0o700]
        )
        defer { try? FileManager.default.removeItem(at: root) }
        let source = root.appendingPathComponent("source", isDirectory: true)
        let destination = root.appendingPathComponent("destination", isDirectory: true)
        for directory in [source, destination] {
            try FileManager.default.createDirectory(
                at: directory, withIntermediateDirectories: false, attributes: [.posixPermissions: 0o700]
            )
        }
        try body(source, destination)
    }

    @Test func `corrupt database and sidecars are preserved without SQLite recovery`() throws {
        try fixture { source, destination in
            let database = source.appendingPathComponent("worktime.sqlite")
            let names = [
                "worktime.sqlite", "worktime.sqlite-journal", "worktime.sqlite-wal", "worktime.sqlite-shm"
            ]
            for name in names {
                try BackupFile.publish(Data("invalid-\(name)".utf8), to: source.appendingPathComponent(name))
            }
            let result = try RawDatabasePreservation.write(from: database, in: destination)
            #expect(result.files == names)
            for name in names {
                let bytes = Data("invalid-\(name)".utf8)
                #expect(try Data(contentsOf: source.appendingPathComponent(name)) == bytes)
                #expect(try Data(contentsOf: result.directory.appendingPathComponent(name)) == bytes)
            }
            let marker = result.directory.appendingPathComponent("COPY_COMPLETE.txt")
            let expectedMarker = "Raw byte copy; NOT validated or restored.\n" + names.joined(separator: "\n") + "\n"
            #expect(try String(contentsOf: marker, encoding: .utf8) == expectedMarker)
            let remaining = try FileManager.default.contentsOfDirectory(atPath: source.path).sorted()
            #expect(remaining == names.sorted())
        }
    }

    @Test func `missing or linked sidecars never result in a claimed complete copy`() throws {
        try fixture { source, destination in
            let database = source.appendingPathComponent("worktime.sqlite")
            #expect(throws: RawDatabasePreservationError.missingDatabase) {
                try RawDatabasePreservation.write(from: database, in: destination)
            }
            try BackupFile.publish(Data("corrupt".utf8), to: database)
            let outside = destination.appendingPathComponent("outside")
            let bytes = Data("outside".utf8)
            try BackupFile.publish(bytes, to: outside)
            try FileManager.default.createSymbolicLink(
                at: source.appendingPathComponent("worktime.sqlite-wal"), withDestinationURL: outside
            )
            #expect(throws: BackupFileError.unsafeFile) {
                try RawDatabasePreservation.write(from: database, in: destination)
            }
            #expect(try Data(contentsOf: outside) == bytes)
            #expect(try FileManager.default.contentsOfDirectory(atPath: destination.path) == ["outside"])
        }
    }

    @Test func `database alone is preserved when optional sidecars are absent`() throws {
        try fixture { source, destination in
            let database = source.appendingPathComponent("worktime.sqlite")
            let bytes = Data("corrupt".utf8)
            try BackupFile.publish(bytes, to: database)
            let result = try RawDatabasePreservation.write(from: database, in: destination)
            #expect(result.files == ["worktime.sqlite"])
            #expect(try Data(contentsOf: result.directory.appendingPathComponent("worktime.sqlite")) == bytes)
            #expect(try Data(contentsOf: database) == bytes)
            let files = try FileManager.default.contentsOfDirectory(atPath: result.directory.path).sorted()
            #expect(files == ["COPY_COMPLETE.txt", "worktime.sqlite"])
        }
    }

    @Test func `total byte limit rejects oversized sidecar before any output`() throws {
        try fixture { source, destination in
            let database = source.appendingPathComponent("worktime.sqlite")
            let bytes = Data("x".utf8)
            try BackupFile.publish(bytes, to: database)
            let sidecar = source.appendingPathComponent("worktime.sqlite-wal")
            try BackupFile.publish(Data(), to: sidecar)
            let handle = try FileHandle(forWritingTo: sidecar)
            defer { try? handle.close() }
            // A sparse file exceeds the aggregate limit by one byte.
            try handle.truncate(atOffset: UInt64(BackupFile.maxSupportedBytes))
            #expect(throws: RawDatabasePreservationError.tooLarge) {
                try RawDatabasePreservation.write(from: database, in: destination)
            }
            #expect(try FileManager.default.contentsOfDirectory(atPath: destination.path).isEmpty)
            #expect(try Data(contentsOf: database) == bytes)
            #expect(try FileManager.default.attributesOfItem(atPath: sidecar.path)[.size] as? Int ==
                BackupFile.maxSupportedBytes)
        }
    }

    @Test func `managed directory and pending erasure are excluded from raw preservation`() throws {
        try fixture { source, destination in
            let database = source.appendingPathComponent("worktime.sqlite")
            try BackupFile.publish(Data("corrupt".utf8), to: database)
            #expect(throws: RawDatabasePreservationError.invalidDestination) {
                try RawDatabasePreservation.write(from: database, in: source)
            }
            let marker = source.appendingPathComponent(ManagedHistoryErasureIntentFile.filename)
            try BackupFile.publish(Data("malformed".utf8), to: marker)
            #expect(throws: ManagedHistoryPersistenceError.pendingIntent) {
                try RawDatabasePreservation.write(from: database, in: destination)
            }
            #expect(try FileManager.default.contentsOfDirectory(atPath: destination.path).isEmpty)
            #expect(try Data(contentsOf: database) == Data("corrupt".utf8))
        }
    }
}
