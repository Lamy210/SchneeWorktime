import Darwin
import Foundation
import WorktimeDomain
import WorktimeStore

/// Test-only process. Never packaged in SchneeWorktime.app.
@main
struct WorktimeFaultProbe {
    enum ProbeError: Error {
        case invalidFixture
        case unexpectedState
        case signalReturned
    }

    static func main() throws {
        let args = CommandLine.arguments
        guard args.count == 3 else { throw ProbeError.invalidFixture }
        let root = URL(fileURLWithPath: args[2], isDirectory: true).resolvingSymlinksInPath()
        guard root.lastPathComponent.hasPrefix("worktime-fault-probe-") else {
            throw ProbeError.invalidFixture
        }
        switch args[1] {
        case "prepare": try prepare(root)
        case "before": try reconstruct(root, beforeCommit: true)
        case "after": try reconstruct(root, beforeCommit: false)
        case "verify-before": try verify(root, committed: false)
        case "verify-after": try verify(root, committed: true)
        default: throw ProbeError.invalidFixture
        }
    }

    static func prepare(_ root: URL) throws {
        guard try FileManager.default.contentsOfDirectory(atPath: root.path).isEmpty else {
            throw ProbeError.invalidFixture
        }
        for name in ["live", "output"] {
            try FileManager.default.createDirectory(
                at: root.appendingPathComponent(name), withIntermediateDirectories: false,
                attributes: [.posixPermissions: 0o700]
            )
        }
        let live = root.appendingPathComponent("live/worktime.sqlite")
        let repo = try JournalV2Repository(url: live, createIfMissing: true, requireNew: true)
        let session = try repo.apply(
            .clockIn(id: UUID(), profile: WorkdayProfile()), at: 100, now: 100,
            matching: repo.load(now: 100), observedAt: 100
        )
        try repo.writeBackup(to: root.appendingPathComponent("backup.json"), now: 101, matching: session)
    }

    static func reconstruct(_ root: URL, beforeCommit: Bool) throws {
        let output = root.appendingPathComponent("output")
        guard try FileManager.default.contentsOfDirectory(atPath: output.path).isEmpty else {
            throw ProbeError.invalidFixture
        }
        _ = try JournalV2IsolatedRecovery.create(
            archive: root.appendingPathComponent("backup.json"),
            liveDatabase: root.appendingPathComponent("live/worktime.sqlite"),
            in: output, now: 110
        ) {
            if beforeCommit {
                try terminateSelf()
            }
        }
        guard !beforeCommit else { throw ProbeError.unexpectedState }
        try terminateSelf()
    }

    static func terminateSelf() throws {
        _ = kill(getpid(), SIGKILL)
        throw ProbeError.signalReturned
    }

    static func verify(_ root: URL, committed: Bool) throws {
        let output = root.appendingPathComponent("output")
        let folders = try FileManager.default.contentsOfDirectory(atPath: output.path)
        guard folders.count == 1, let name = folders.first,
              name.hasPrefix("SchneeWorktime-isolated-recovery-")
        else { throw ProbeError.unexpectedState }
        let staging = output.appendingPathComponent(name)
        let candidate = staging.appendingPathComponent("candidate.sqlite")
        let marker = staging.appendingPathComponent("CANDIDATE_VERIFIED.txt")
        // Recovery of a hot SQLite journal may require a writable connection.
        // This opens only the isolated candidate, never the preserved live DB.
        let repo = try JournalV2Repository(url: candidate)
        let actual = try repo.load(now: 111)
        let archive = try JournalV2Backup.inspect(
            Data(contentsOf: root.appendingPathComponent("backup.json")), now: 111
        )
        guard actual.checkpoint == nil, actual.version.epoch != archive.version.epoch else {
            throw ProbeError.unexpectedState
        }
        if committed {
            guard actual.version.revision == archive.version.revision, actual.catalog == archive.catalog,
                  FileManager.default.fileExists(atPath: marker.path)
            else { throw ProbeError.unexpectedState }
        } else {
            guard actual.version.revision == 0, actual.catalog.days.isEmpty,
                  !FileManager.default.fileExists(atPath: marker.path)
            else { throw ProbeError.unexpectedState }
        }
    }
}
