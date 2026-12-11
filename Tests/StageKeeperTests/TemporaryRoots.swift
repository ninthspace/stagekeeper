import Foundation
@testable import stagekeeper

/// Fresh temporary folders bound to `Paths.root`, `Paths.dockAppsRoot` and `Paths.logFile` for
/// the length of a test body, and deleted afterwards. Nothing run inside touches the user's
/// Application Support folder, ~/Applications or the user's log.
struct TemporaryRoots {
    let base: URL
    let root: URL
    let dockApps: URL
    let logFile: URL

    init(_ name: String = "roots") throws {
        let tmp = URL(fileURLWithPath: FileManager.default.temporaryDirectory.resolvingSymlinksInPath().path, isDirectory: true)
        base = tmp.appendingPathComponent("stagekeeper-\(name)-\(UUID().uuidString)", isDirectory: true)
        root = base.appendingPathComponent("StageKeeper", isDirectory: true)
        dockApps = base.appendingPathComponent("StageKeeper Stages", isDirectory: true)
        logFile = base.appendingPathComponent("Logs/StageKeeper.log")
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
    }

    func remove() { try? FileManager.default.removeItem(at: base) }

    /// Runs `body` with the three roots bound to these folders.
    func bind<T>(_ body: () throws -> T) rethrows -> T {
        try Paths.$root.withValue(root) {
            try Paths.$dockAppsRoot.withValue(dockApps) {
                try Paths.$logFile.withValue(logFile) { try body() }
            }
        }
    }

    func bind<T>(_ body: () async throws -> T) async rethrows -> T {
        try await Paths.$root.withValue(root) {
            try await Paths.$dockAppsRoot.withValue(dockApps) {
                try await Paths.$logFile.withValue(logFile) { try await body() }
            }
        }
    }

    /// Runs `body` inside fresh roots and deletes them afterwards.
    static func with<T>(_ name: String = "roots", _ body: (TemporaryRoots) throws -> T) throws -> T {
        let roots = try TemporaryRoots(name)
        defer { roots.remove() }
        return try roots.bind { try body(roots) }
    }

    static func with<T>(_ name: String = "roots", _ body: (TemporaryRoots) async throws -> T) async throws -> T {
        let roots = try TemporaryRoots(name)
        defer { roots.remove() }
        return try await roots.bind { try await body(roots) }
    }
}
