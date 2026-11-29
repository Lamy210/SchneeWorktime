import Foundation

#if canImport(Darwin)
    import Darwin
#else
    import Glibc
#endif

public enum RawDatabasePreservationError: Error, Equatable {
    case sourceChanged, invalidDestination, missingDatabase, tooLarge, system(Int32)
}

public struct RawDatabasePreservationResult: Sendable {
    public let directory: URL
    public let files: [String]
}

/// Byte preservation, not SQLite recovery or a validated restorable archive.
/// The caller holds the exclusive app session lock and stops all DB writers.
/// Never opens SQLite, repairs the source, or promotes the copy to a live DB.
public enum RawDatabasePreservation {
    private static let names = [
        "worktime.sqlite", "worktime.sqlite-journal", "worktime.sqlite-wal", "worktime.sqlite-shm"
    ]
    private static let maxTotalBytes = BackupFile.maxSupportedBytes

    private struct Capture: Equatable {
        let name: String
        let identity: ManagedHistoryFileIdentity
        let data: Data
    }

    public static func write(from database: URL, in destination: URL) throws -> RawDatabasePreservationResult {
        guard database.isFileURL, database.lastPathComponent == names[0], destination.isFileURL else {
            throw RawDatabasePreservationError.invalidDestination
        }
        let source = database.deletingLastPathComponent().resolvingSymlinksInPath()
        let parent = destination.resolvingSymlinksInPath()
        guard !parent.pathComponents.starts(with: source.pathComponents) else {
            throw RawDatabasePreservationError.invalidDestination
        }
        let fd = open(parent.path, O_RDONLY | O_DIRECTORY | O_NOFOLLOW | O_CLOEXEC)
        guard fd >= 0 else { throw RawDatabasePreservationError.system(errno) }
        defer { close(fd) }
        var info = stat()
        guard fstat(fd, &info) == 0, info.st_uid == geteuid(), info.st_mode & 0o077 == 0 else {
            throw BackupFileError.unsafeDirectory
        }
        guard try !ManagedHistoryStartupFence.hasPending(in: source) else {
            throw ManagedHistoryPersistenceError.pendingIntent
        }
        let captures = try capture(in: source)
        let name = "SchneeWorktime-raw-preservation-\(UUID().uuidString)"
        guard mkdirat(fd, name, 0o700) == 0 else { throw RawDatabasePreservationError.system(errno) }
        let output = parent.appendingPathComponent(name, isDirectory: true)
        try sync(fd)
        for item in captures {
            try BackupFile.publish(
                item.data, to: output.appendingPathComponent(item.name), maxBytes: maxTotalBytes
            )
        }
        guard try capture(in: source) == captures, try !ManagedHistoryStartupFence.hasPending(in: source) else {
            throw RawDatabasePreservationError.sourceChanged
        }
        for item in captures {
            guard try BackupFile.load(output.appendingPathComponent(item.name), maxBytes: maxTotalBytes) == item.data
            else { throw RawDatabasePreservationError.sourceChanged }
        }
        // A marker distinguishes a complete byte copy from an interrupted
        // output directory. It is not proof of recoverability or authenticity.
        let fileList = captures.map(\.name).joined(separator: "\n")
        let manifest = Data("Raw byte copy; NOT validated or restored.\n\(fileList)\n".utf8)
        try BackupFile.publish(manifest, to: output.appendingPathComponent("COPY_COMPLETE.txt"))
        return RawDatabasePreservationResult(directory: output, files: captures.map(\.name))
    }

    private static func capture(in directory: URL) throws -> [Capture] {
        var remaining = maxTotalBytes
        var result: [Capture] = []
        for name in names {
            let url = directory.appendingPathComponent(name)
            guard let before = try identity(url) else {
                if name == names[0] {
                    throw RawDatabasePreservationError.missingDatabase
                }
                continue
            }
            guard before.bytes <= Int64(remaining) else { throw RawDatabasePreservationError.tooLarge }
            let data = try BackupFile.load(url, maxBytes: maxTotalBytes)
            guard data.count <= remaining, Int64(data.count) == before.bytes, try identity(url) == before else {
                throw RawDatabasePreservationError.sourceChanged
            }
            remaining -= data.count
            result.append(Capture(name: name, identity: before, data: data))
        }
        return result
    }

    private static func identity(_ url: URL) throws -> ManagedHistoryFileIdentity? {
        var info = stat()
        guard lstat(url.path, &info) == 0 else {
            let code = errno
            if code == ENOENT {
                return nil
            }
            throw RawDatabasePreservationError.system(code)
        }
        guard info.st_mode & mode_t(S_IFMT) == mode_t(S_IFREG), info.st_uid == geteuid(),
              info.st_nlink == 1, info.st_mode & 0o077 == 0, info.st_size >= 0
        else { throw BackupFileError.unsafeFile }
        return ManagedHistoryFileIdentity(info)
    }

    private static func sync(_ fd: Int32) throws {
        while fsync(fd) != 0 {
            let code = errno
            guard code == EINTR else { throw RawDatabasePreservationError.system(code) }
        }
    }
}
