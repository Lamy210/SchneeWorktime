import CSQLite
import Foundation
import WorktimeDomain

#if canImport(Darwin)
    import Darwin
#else
    import Glibc
#endif

/// Offline inspection artifact only. Never a grant to adopt a database or
/// resurrect an old epoch in the live application.
package struct JournalV2RecoveryCandidate {
    package let databaseURL: URL
    package let sourceVersion: StoreVersion
    package let candidateVersion: StoreVersion
}

package enum JournalV2IsolatedRecovery {
    static let markerName = "CANDIDATE_VERIFIED.txt"
    /// Bind the inspection marker to both generations, not only equal event rows.
    /// This is local consistency evidence, not a signature or adoption authorization.
    static func markerBytes(source: StoreVersion, candidate: StoreVersion) -> Data {
        let lines = [
            "Verified isolated candidate v2; NOT adopted; no portable checkpoint.",
            "source=\(source.epoch.uuidString):\(source.revision)",
            "candidate=\(candidate.epoch.uuidString):\(candidate.revision)"
        ]
        return Data((lines.joined(separator: "\n") + "\n").utf8)
    }

    /// Caller holds the live application owner lock and stops all writers.
    /// Both archive and destination must be outside the live root.
    /// Failure leaves any partial output isolated, never automatically adopted.
    package static func create(
        archive: URL, liveDatabase: URL, in directory: URL, now: Int64,
        beforeCommit: (() throws -> Void)? = nil
    ) throws -> JournalV2RecoveryCandidate {
        try createCandidate(
            archive: archive, liveDatabase: liveDatabase, in: directory, now: now,
            restrictGrowthForTesting: false, beforeCommit: beforeCommit
        )
    }

    /// Internal fault-injection entry point; no production UI can select the page limit.
    static func createCandidate(
        archive: URL, liveDatabase: URL, in directory: URL, now: Int64,
        restrictGrowthForTesting: Bool, beforeCommit: (() throws -> Void)? = nil
    ) throws -> JournalV2RecoveryCandidate {
        let live = try DatabaseFileGuard.canonicalURL(liveDatabase)
        let root = live.deletingLastPathComponent()
        let input = try DatabaseFileGuard.canonicalURL(archive)
        let parent = directory.resolvingSymlinksInPath()
        guard directory.isFileURL, !parent.pathComponents.starts(with: root.pathComponents),
              !input.pathComponents.starts(with: root.pathComponents)
        else { throw BackupFileError.invalidDestination }
        guard try !ManagedHistoryStartupFence.hasPending(in: root),
              try !ManagedHistoryRegistration.pending(in: root)
        else {
            throw ManagedHistoryPersistenceError.pendingIntent
        }
        let bytes = try BackupFile.load(input, maxBytes: JournalV2Backup.maxBytes)
        let decoded = try JournalV2Backup.decodeValidated(bytes, now: now)
        let staging = try makeDirectory(in: parent)
        let url = staging.appendingPathComponent("candidate.sqlite")
        let store = try JournalV2LiveStore(url: url, createIfMissing: true, requireNew: true)
        let empty = try store.load(now: now)
        guard empty.version.epoch != decoded.version.epoch else { throw RecoveryCandidateError.verificationFailed }
        try JournalV2RecoverySeed.write(
            decoded, to: url, matching: empty.version,
            restrictGrowthForTesting: restrictGrowthForTesting, beforeCommit: beforeCommit
        )
        let actual = try store.load(now: now)
        guard actual.version.epoch == empty.version.epoch, actual.version.revision == decoded.version.revision,
              actual.rows == decoded.rows, actual.catalog == decoded.catalog, actual.checkpoint == nil,
              try BackupFile.load(input, maxBytes: JournalV2Backup.maxBytes) == bytes,
              try !ManagedHistoryStartupFence.hasPending(in: root),
              try !ManagedHistoryRegistration.pending(in: root),
              try !ManagedHistoryStartupFence.hasPending(in: staging),
              try !ManagedHistoryRegistration.pending(in: staging)
        else { throw RecoveryCandidateError.verificationFailed }
        let marker = markerBytes(source: decoded.version, candidate: actual.version)
        try BackupFile.publish(marker, to: staging.appendingPathComponent(markerName))
        return JournalV2RecoveryCandidate(
            databaseURL: url, sourceVersion: decoded.version, candidateVersion: actual.version
        )
    }

    private static func makeDirectory(in parent: URL) throws -> URL {
        let fd = open(parent.path, O_RDONLY | O_DIRECTORY | O_NOFOLLOW | O_CLOEXEC)
        guard fd >= 0 else { throw RecoveryCandidateError.system(errno) }
        defer { close(fd) }
        var info = stat()
        guard fstat(fd, &info) == 0, info.st_uid == geteuid(), info.st_mode & 0o077 == 0 else {
            throw RecoveryCandidateError.unsafeDirectory
        }
        let name = "SchneeWorktime-isolated-recovery-\(UUID().uuidString)"
        guard mkdirat(fd, name, 0o700) == 0 else { throw RecoveryCandidateError.system(errno) }
        guard fsync(fd) == 0 else { throw RecoveryCandidateError.system(errno) }
        return parent.appendingPathComponent(name, isDirectory: true)
    }
}

/// Separate from rollback: accepts only a freshly created empty isolated DB.
/// The caller has already validated every row and owns the isolated root.
private enum JournalV2RecoverySeed {
    static func write(
        _ backup: JournalV2RestorableBackup, to url: URL, matching version: StoreVersion,
        restrictGrowthForTesting: Bool, beforeCommit: (() throws -> Void)?
    ) throws {
        guard version.revision == 0 else { throw RecoveryCandidateError.verificationFailed }
        let identity = try DatabaseFileGuard.preservationIdentity(url)
        var pointer: OpaquePointer?
        let status = sqlite3_open_v2(url.path, &pointer, SQLITE_OPEN_READWRITE | SQLITE_OPEN_FULLMUTEX, nil)
        defer { sqlite3_close(pointer) }
        guard status == SQLITE_OK, let db = pointer else { throw SnapshotStoreError.sqlite(status) }
        guard try DatabaseFileGuard.preservationIdentity(url) == identity else { throw DatabaseFileError.unsafeFile }
        try execute(db, "PRAGMA trusted_schema = OFF")
        try execute(db, "PRAGMA synchronous = FULL")
        if restrictGrowthForTesting {
            // SQLite returns SQLITE_FULL when inserting a row requires an additional page.
            try restrictGrowth(db)
        }
        try execute(db, "BEGIN IMMEDIATE")
        do {
            try seed(db, backup: backup, matching: version)
            try beforeCommit?()
            try execute(db, "COMMIT")
        } catch {
            try? execute(db, "ROLLBACK")
            throw error
        }
    }

    private static func restrictGrowth(_ db: OpaquePointer) throws {
        var pages: Int64 = 0
        try statement(db, "PRAGMA page_count") { stmt in
            try check(sqlite3_step(stmt), expected: SQLITE_ROW)
            pages = sqlite3_column_int64(stmt, 0)
        }
        guard pages > 0 else { throw RecoveryCandidateError.verificationFailed }
        try statement(db, "PRAGMA max_page_count = \(pages)") { stmt in
            try check(sqlite3_step(stmt), expected: SQLITE_ROW)
            guard sqlite3_column_int64(stmt, 0) == pages else {
                throw RecoveryCandidateError.verificationFailed
            }
        }
    }

    private static func seed(
        _ db: OpaquePointer, backup: JournalV2RestorableBackup, matching version: StoreVersion
    ) throws {
        try statement(db, """
        UPDATE live_generation SET revision = ?
        WHERE id = 1 AND epoch = ? AND revision = 0
          AND NOT EXISTS (SELECT 1 FROM journal_event)
          AND NOT EXISTS (SELECT 1 FROM observation_checkpoint)
        """) { stmt in
            try check(sqlite3_bind_int64(stmt, 1, backup.version.revision))
            try check(sqlite3_bind_text(stmt, 2, version.epoch.uuidString, -1, transient))
            try check(sqlite3_step(stmt), expected: SQLITE_DONE)
            guard sqlite3_changes(db) == 1 else { throw RecoveryCandidateError.verificationFailed }
        }
        try statement(db, "INSERT INTO journal_event (sequence, payload) VALUES (?, ?)") { stmt in
            for row in backup.rows {
                try check(sqlite3_reset(stmt))
                try check(sqlite3_clear_bindings(stmt))
                try check(sqlite3_bind_int64(stmt, 1, row.sequence))
                try row.payload.withUnsafeBytes { bytes in
                    try check(sqlite3_bind_blob(stmt, 2, bytes.baseAddress, Int32(bytes.count), transient))
                }
                try check(sqlite3_step(stmt), expected: SQLITE_DONE)
            }
        }
    }

    private static var transient: sqlite3_destructor_type {
        unsafeBitCast(-1, to: sqlite3_destructor_type.self)
    }

    private static func statement(
        _ db: OpaquePointer, _ sql: String, _ body: (OpaquePointer) throws -> Void
    ) throws {
        var pointer: OpaquePointer?
        try check(sqlite3_prepare_v2(db, sql, -1, &pointer, nil))
        guard let stmt = pointer else { throw RecoveryCandidateError.verificationFailed }
        defer { sqlite3_finalize(stmt) }
        try body(stmt)
    }

    private static func execute(_ db: OpaquePointer, _ sql: String) throws {
        try check(sqlite3_exec(db, sql, nil, nil, nil))
    }

    private static func check(_ status: Int32, expected: Int32 = SQLITE_OK) throws {
        guard status == expected else { throw SnapshotStoreError.sqlite(status) }
    }
}
