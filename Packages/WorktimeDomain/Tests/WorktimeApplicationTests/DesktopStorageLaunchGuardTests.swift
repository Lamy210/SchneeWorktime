import Foundation
import Testing
import WorktimeApplication
import WorktimeStore

struct DesktopStorageLaunchGuardTests {
    private func fixture(_ body: (URL) throws -> Void) throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(
            at: root, withIntermediateDirectories: false, attributes: [.posixPermissions: 0o700]
        )
        defer { try? FileManager.default.removeItem(at: root) }
        try body(root.appendingPathComponent("worktime.sqlite"))
    }

    @Test func `release never creates a legacy store for a fresh installation`() throws {
        try fixture { url in
            let newInstall = try DesktopStorageLaunchGuard.decide(
                url: url, createIfMissing: true, allowLegacyDevelopment: false
            )
            #expect(newInstall == .newInstallRequiresSchemaTwoUI)
            #expect(!FileManager.default.fileExists(atPath: url.path))
            let missing = try DesktopStorageLaunchGuard.decide(
                url: url, createIfMissing: false, allowLegacyDevelopment: false
            )
            #expect(missing == .missingDatabase)
            #expect(!FileManager.default.fileExists(atPath: url.path))
        }
    }

    @Test func `only explicit developer mode can continue schema one support`() throws {
        try fixture { url in
            _ = try SnapshotStore(url: url, createIfMissing: true)
            let bytes = try Data(contentsOf: url)
            let releaseDecision = try DesktopStorageLaunchGuard.decide(
                url: url, createIfMissing: false, allowLegacyDevelopment: false
            )
            #expect(releaseDecision == .legacyRequiresPreservation)
            let developmentDecision = try DesktopStorageLaunchGuard.decide(
                url: url, createIfMissing: false, allowLegacyDevelopment: true
            )
            #expect(developmentDecision == .legacyDevelopmentOnly)
            #expect(try Data(contentsOf: url) == bytes)
        }
    }

    @Test func `existing schema two is not passed into the old controller even in development`() throws {
        try fixture { url in
            _ = try JournalV2Repository(url: url, createIfMissing: true)
            let bytes = try Data(contentsOf: url)
            for development in [false, true] {
                let decision = try DesktopStorageLaunchGuard.decide(
                    url: url, createIfMissing: false, allowLegacyDevelopment: development
                )
                #expect(decision == .schemaTwoAwaitingUI)
                #expect(try Data(contentsOf: url) == bytes)
            }
        }
    }

    @Test func `unknown schema fails closed even under development override`() throws {
        try fixture { url in
            try Data("corrupt".utf8).write(to: url)
            try FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: url.path)
            #expect(throws: DatabaseFileError.unsafeFile) {
                try DesktopStorageLaunchGuard.decide(
                    url: url, createIfMissing: true, allowLegacyDevelopment: true
                )
            }
            #expect(try Data(contentsOf: url) == Data("corrupt".utf8))
        }
    }

    @Test func `pending erasure marker blocks existing and missing database launches`() throws {
        try fixture { url in
            let root = url.deletingLastPathComponent()
            let marker = root.appendingPathComponent("managed-history-erasure-v1.json")
            _ = try JournalV2Repository(url: url, createIfMissing: true)
            let bytes = try Data(contentsOf: url)
            try Data("malformed intent".utf8).write(to: marker)
            for development in [false, true] {
                #expect(throws: DesktopStorageLaunchError.pendingManagedErasure) {
                    try DesktopStorageLaunchGuard.decide(
                        url: url, createIfMissing: false, allowLegacyDevelopment: development
                    )
                }
            }
            #expect(try Data(contentsOf: url) == bytes)
            try FileManager.default.removeItem(at: url)
            #expect(throws: DesktopStorageLaunchError.pendingManagedErasure) {
                try DesktopStorageLaunchGuard.decide(
                    url: url, createIfMissing: true, allowLegacyDevelopment: false
                )
            }
            #expect(!FileManager.default.fileExists(atPath: url.path))
        }
    }

    @Test(arguments: [
        "managed-history-registry-v1.json", "managed-history-v1",
        "managed-history-registration-v1.json", "worktime.sqlite-wal",
        "worktime.sqlite-journal", "worktime.sqlite-shm"
    ])
    func `missing database with history artifacts cannot be initialized`(name: String) throws {
        try fixture { url in
            let artifact = url.deletingLastPathComponent().appendingPathComponent(name)
            let bytes = Data("remaining data".utf8)
            try bytes.write(to: artifact)
            try FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: artifact.path)
            for create in [false, true] {
                #expect(throws: DesktopStorageLaunchError.missingDatabaseWithHistoryArtifacts) {
                    try DesktopStorageLaunchGuard.decide(
                        url: url, createIfMissing: create, allowLegacyDevelopment: false
                    )
                }
            }
            #expect(throws: DatabaseFileError.unsafeFile) {
                try JournalV2Repository(url: url, createIfMissing: true, requireNew: true)
            }
            #expect(!FileManager.default.fileExists(atPath: url.path))
            #expect(try Data(contentsOf: artifact) == bytes)
        }
    }

    @Test func `missing database with dangling registry link cannot be initialized`() throws {
        try fixture { url in
            let root = url.deletingLastPathComponent()
            let registry = root.appendingPathComponent("managed-history-registry-v1.json")
            try FileManager.default.createSymbolicLink(
                at: registry, withDestinationURL: root.appendingPathComponent("absent.json")
            )
            #expect(throws: DesktopStorageLaunchError.missingDatabaseWithHistoryArtifacts) {
                try DesktopStorageLaunchGuard.decide(
                    url: url, createIfMissing: true, allowLegacyDevelopment: false
                )
            }
            #expect(!FileManager.default.fileExists(atPath: url.path))
        }
    }

    @Test func `dangling intent symlink blocks launch without following target`() throws {
        try fixture { url in
            let root = url.deletingLastPathComponent()
            let marker = root.appendingPathComponent("managed-history-erasure-v1.json")
            try FileManager.default.createSymbolicLink(
                at: marker, withDestinationURL: root.appendingPathComponent("absent.json")
            )
            #expect(throws: DesktopStorageLaunchError.pendingManagedErasure) {
                try DesktopStorageLaunchGuard.decide(
                    url: url, createIfMissing: true, allowLegacyDevelopment: false
                )
            }
            #expect(!FileManager.default.fileExists(atPath: url.path))
        }
    }
}
