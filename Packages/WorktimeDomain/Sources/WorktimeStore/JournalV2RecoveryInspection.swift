import Foundation

extension JournalV2IsolatedRecovery {
    /// Reinspect an existing candidate and a separately selected archive.
    /// Matching data is not proof of authenticity, provenance, or permission to adopt.
    /// Caller holds the live owner lock; all writers to the candidate must be stopped.
    package static func reinspect(
        archive: URL, liveDatabase: URL, in directory: URL, now: Int64
    ) throws -> JournalV2RecoveryCandidate {
        let root = try DatabaseFileGuard.canonicalURL(liveDatabase).deletingLastPathComponent()
        let input = try DatabaseFileGuard.canonicalURL(archive)
        guard directory.isFileURL else { throw BackupFileError.invalidDestination }
        let staging = directory.resolvingSymlinksInPath()
        guard !staging.pathComponents.starts(with: root.pathComponents),
              !input.pathComponents.starts(with: root.pathComponents)
        else { throw BackupFileError.invalidDestination }
        try requireNoPendingRecovery(in: root)
        try requireNoPendingRecovery(in: staging)
        let marker = staging.appendingPathComponent(markerName)
        let recordedMarker = try BackupFile.load(marker, maxBytes: 1024)

        let bytes = try BackupFile.load(input, maxBytes: JournalV2Backup.maxBytes)
        let decoded = try JournalV2Backup.decodeValidated(bytes, now: now)
        let url = staging.appendingPathComponent("candidate.sqlite")
        let identity = try DatabaseFileGuard.preservationIdentity(url)
        let actual = try JournalV2LiveStore.inspectReadOnly(url: url, now: now)
        guard actual.version.epoch != decoded.version.epoch, actual.version.revision == decoded.version.revision,
              actual.rows == decoded.rows, actual.catalog == decoded.catalog, actual.checkpoint == nil,
              recordedMarker == markerBytes(source: decoded.version, candidate: actual.version)
        else { throw RecoveryCandidateError.verificationFailed }

        // Detect changes during inspection. This cannot prevent a later change or hostile same-UID writes.
        guard try BackupFile.load(input, maxBytes: JournalV2Backup.maxBytes) == bytes,
              try BackupFile.load(marker, maxBytes: 1024) == recordedMarker,
              try DatabaseFileGuard.preservationIdentity(url) == identity
        else { throw RecoveryCandidateError.verificationFailed }
        let fresh = try JournalV2LiveStore.inspectReadOnly(url: url, now: now)
        guard fresh.version == actual.version, fresh.rows == actual.rows, fresh.catalog == actual.catalog,
              fresh.checkpoint == nil, try DatabaseFileGuard.preservationIdentity(url) == identity
        else { throw RecoveryCandidateError.verificationFailed }
        try requireNoPendingRecovery(in: root)
        try requireNoPendingRecovery(in: staging)
        return JournalV2RecoveryCandidate(
            databaseURL: url, sourceVersion: decoded.version, candidateVersion: actual.version
        )
    }

    private static func requireNoPendingRecovery(in directory: URL) throws {
        guard try !ManagedHistoryStartupFence.hasPending(in: directory),
              try !ManagedHistoryRegistration.pending(in: directory)
        else { throw ManagedHistoryPersistenceError.pendingIntent }
    }
}
