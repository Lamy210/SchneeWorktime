import Foundation

#if canImport(Darwin)
    import Darwin
#else
    import Glibc
#endif

public enum DatabaseFileError: Error, Equatable {
    case invalidURL, unsafeFile, system(Int32)
}

/// Defense in depth for the app's private local directory. The caller owns its directory and session lock.
enum DatabaseFileGuard {
    /// macOS exposes legitimate ancestor aliases (for example /var -> /private/var).
    /// Resolve only the parent: resolving the final component would hide prohibited database links.
    static func canonicalURL(_ url: URL) throws -> URL {
        guard url.isFileURL, !url.hasDirectoryPath else { throw DatabaseFileError.invalidURL }
        return url.deletingLastPathComponent().resolvingSymlinksInPath()
            .appendingPathComponent(url.lastPathComponent)
    }

    static func prepare(_ url: URL, createIfMissing: Bool) throws -> Bool {
        guard url.isFileURL, !url.hasDirectoryPath else { throw DatabaseFileError.invalidURL }
        try validateSidecars(url)
        if try existsAndValidate(url.path) {
            return false
        }
        guard createIfMissing else { throw DatabaseFileError.system(ENOENT) }
        guard try !ManagedHistoryStartupFence.hasPriorHistoryArtifacts(for: url) else {
            throw DatabaseFileError.unsafeFile
        }
        let fd = open(url.path, O_RDWR | O_CREAT | O_EXCL | O_NOFOLLOW | O_CLOEXEC, 0o600)
        guard fd >= 0 else { throw DatabaseFileError.system(errno) }
        defer { close(fd) }
        guard fchmod(fd, 0o600) == 0 else { throw DatabaseFileError.system(errno) }
        // Do not remove a partially initialized database on error; normal reopen must fail closed.
        return true
    }

    struct Identity: Equatable {
        let device: UInt64
        let inode: UInt64
    }

    static func identity(_ url: URL) throws -> Identity {
        guard let info = try metadata(url.path) else { throw DatabaseFileError.system(ENOENT) }
        try validateSidecars(url)
        return Identity(device: UInt64(truncatingIfNeeded: info.st_dev), inode: UInt64(info.st_ino))
    }

    /// Do not let SQLite recover a hot journal or initialize WAL sidecars during preservation.
    static func preservationIdentity(_ url: URL) throws -> Identity {
        let original = try identity(url)
        for suffix in ["-journal", "-wal", "-shm"] {
            guard try !existsAndValidate(url.path + suffix) else { throw DatabaseFileError.unsafeFile }
        }
        let handle = try FileHandle(forReadingFrom: url)
        defer { try? handle.close() }
        let header = try handle.read(upToCount: 20) ?? Data()
        // SQLite format header offsets 18/19: write/read version 1 = rollback journal.
        guard header.count == 20, header[18] == 1, header[19] == 1,
              try identity(url) == original
        else { throw DatabaseFileError.unsafeFile }
        return original
    }

    private static func validateSidecars(_ url: URL) throws {
        for suffix in ["-journal", "-wal", "-shm"] {
            _ = try existsAndValidate(url.path + suffix)
        }
    }

    private static func existsAndValidate(_ path: String) throws -> Bool {
        try metadata(path) != nil
    }

    private static func metadata(_ path: String) throws -> stat? {
        var info = stat()
        guard lstat(path, &info) == 0 else {
            let code = errno
            if code == ENOENT {
                return nil
            }
            throw DatabaseFileError.system(code)
        }
        guard info.st_mode & mode_t(S_IFMT) == mode_t(S_IFREG), info.st_uid == geteuid(),
              info.st_nlink == 1, info.st_mode & 0o077 == 0
        else { throw DatabaseFileError.unsafeFile }
        return info
    }
}
