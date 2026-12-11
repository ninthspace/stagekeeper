import Foundation
import Testing
@testable import stagekeeper

/// Acceptance tests for epic 01-01 Story 1, "Movable file root" (FR13).
///
/// Every test binds `Paths.root`, `Paths.dockAppsRoot` and `Paths.logFile` to fresh temporary
/// directories with `withValue`, so nothing here reads or writes
/// `~/Library/Application Support/StageKeeper`, `~/Applications` or the user's log. No test uses
/// Accessibility, `NSScreen` or the desktop calls: layouts name their desktop ("main") and are
/// written with no boot time.
@Suite struct MovableFileRootStory1Tests {
    // MARK: - Temporary roots

    /// One set of temporary task-local roots, all inside `base`.
    struct Roots {
        let base: URL
        let root: URL
        let dockAppsRoot: URL
        let logFile: URL
    }

    /// A fresh base directory with symlinks resolved (`/var` → `/private/var`), so a prefix check
    /// holds whether or not the code resolves them.
    private static func makeBase(_ name: String = "base") throws -> URL {
        let tmp = URL(fileURLWithPath: FileManager.default.temporaryDirectory.resolvingSymlinksInPath().path, isDirectory: true)
        let url = tmp.appendingPathComponent("01-01-epic-layout-storage-foundations-1-\(name)-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        return url
    }

    private static func makeRoots() throws -> Roots {
        let base = try makeBase()
        let root = base.appendingPathComponent("StageKeeper", isDirectory: true)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        return Roots(base: base,
                     root: root,
                     dockAppsRoot: base.appendingPathComponent("StageKeeper Stages", isDirectory: true),
                     logFile: base.appendingPathComponent("Logs/StageKeeper.log"))
    }

    /// Runs `body` with all three task-local roots bound to `roots`.
    private static func bound<T>(_ roots: Roots, _ body: () throws -> T) rethrows -> T {
        try Paths.$root.withValue(roots.root) {
            try Paths.$dockAppsRoot.withValue(roots.dockAppsRoot) {
                try Paths.$logFile.withValue(roots.logFile) {
                    try body()
                }
            }
        }
    }

    private static func bound<T>(_ roots: Roots, _ body: () async throws -> T) async rethrows -> T {
        try await Paths.$root.withValue(roots.root) {
            try await Paths.$dockAppsRoot.withValue(roots.dockAppsRoot) {
                try await Paths.$logFile.withValue(roots.logFile) {
                    try await body()
                }
            }
        }
    }

    private static func isUnder(_ url: URL, _ directory: URL) -> Bool {
        let path = url.standardizedFileURL.path
        let dir = directory.standardizedFileURL.path
        return path.hasPrefix(dir.hasSuffix("/") ? dir : dir + "/")
    }

    // MARK: - Fixtures

    private static let savedAt = Date(timeIntervalSince1970: 1_796_688_000) // 2026-12-08

    /// A layout whose only stage carries `label`, so each root's file is told apart by it.
    /// No boot time, and a named desktop, so writing it needs no live state.
    private static func layout(_ label: String) -> Layout {
        let window = SavedWindow(bundleID: "com.example.\(label)", appName: label, title: "\(label) window",
                                 frame: SavedRect(CGRect(x: 10, y: 20, width: 800, height: 600)), windowID: nil)
        let stage = SavedStage(id: UUID(), label: label, color: "#0090FF", current: true, windows: [window])
        return Layout(savedAt: savedAt, bootTime: nil, stages: [stage], desktop: "main")
    }

    private static func layoutData(_ label: String) throws -> Data {
        let e = JSONEncoder()
        e.outputFormatting = [.prettyPrinted, .sortedKeys]
        e.dateEncodingStrategy = .iso8601
        return try e.encode(layout(label))
    }

    private static func label(of url: URL) throws -> String? {
        let d = JSONDecoder()
        d.dateDecodingStrategy = .iso8601
        return try d.decode(Layout.self, from: Data(contentsOf: url)).stages.first?.label
    }

    /// `engine.json` in the shape the engine reads: this boot, and the "main" desktop holding one
    /// stage of `windows`.
    private struct EngineFile: Encodable {
        struct Desktop: Encodable { var stages: [[String: [UInt32]]]; var current = 0; var hidden: [String: SavedRect] = [:] }
        var boot: Date
        var desktops: [String: Desktop]
    }

    private static func writeEngine(_ windows: [UInt32], in root: URL, modified: Date? = nil) throws {
        let file = EngineFile(boot: System.bootTime, desktops: ["main": .init(stages: [["windows": windows]])])
        let url = root.appendingPathComponent("engine.json")
        try JSONEncoder().encode(file).write(to: url)
        if let modified { try FileManager.default.setAttributes([.modificationDate: modified], ofItemAtPath: url.path) }
    }

    private static func writeSettings(fetchKeyCode: UInt32, in root: URL, modified: Date? = nil) throws {
        let json = #"{"fetchShortcut":{"keyCode":\#(fetchKeyCode),"modifiers":786432}}"#
        let url = root.appendingPathComponent("settings.json")
        try Data(json.utf8).write(to: url)
        if let modified { try FileManager.default.setAttributes([.modificationDate: modified], ofItemAtPath: url.path) }
    }

    // MARK: - Criterion 1: task-local roots, and every written path under them

    @Test func rootsDefaultToTheUsersFolders() {
        let home = FileManager.default.homeDirectoryForCurrentUser
        #expect(Paths.root.standardizedFileURL.path
            == home.appendingPathComponent("Library/Application Support/StageKeeper").standardizedFileURL.path)
        #expect(Paths.dockAppsRoot.standardizedFileURL.path
            == home.appendingPathComponent("Applications/StageKeeper Stages").standardizedFileURL.path)
    }

    @Test func everyWrittenPathResolvesUnderTheTemporaryRoots() throws {
        let roots = try Self.makeRoots()
        defer { try? FileManager.default.removeItem(at: roots.base) }

        try Self.bound(roots) {
            #expect(Paths.root.standardizedFileURL.path == roots.root.standardizedFileURL.path)
            #expect(Paths.dockAppsRoot.standardizedFileURL.path == roots.dockAppsRoot.standardizedFileURL.path)
            #expect(Paths.logFile.standardizedFileURL.path == roots.logFile.standardizedFileURL.path)

            let underRoot: [(String, URL)] = [
                ("desktops", Paths.desktops),
                ("layout(for:)", Paths.layout(for: "main")),
                ("previousLayout(for:)", Paths.previousLayout(for: "main")),
                ("state", Paths.state),
                ("settings", Paths.settings),
                ("layouts", Paths.layouts),
                ("pendingLoads", Paths.pendingLoads),
                ("wallpapers", Paths.wallpapers),
                ("engine", Paths.engine),
                ("recent", Paths.recent),
                ("stages", Paths.stages),
                ("legacyLayout", Paths.legacyLayout),
                ("legacyPreviousLayout", Paths.legacyPreviousLayout),
            ]
            for (name, url) in underRoot {
                #expect(Self.isUnder(url, roots.root), "\(name) is \(url.path), not under \(roots.root.path)")
            }

            #expect(Paths.engine.lastPathComponent == "engine.json")
            #expect(Paths.recent.lastPathComponent == "recent.json")
            #expect(Paths.stages.lastPathComponent == "stages.json")
            #expect(Paths.legacyLayout.standardizedFileURL.path
                == roots.root.appendingPathComponent("layout.json").standardizedFileURL.path)

            let dock = Paths.dockApps.standardizedFileURL.path
            #expect(dock == roots.dockAppsRoot.standardizedFileURL.path || Self.isUnder(Paths.dockApps, roots.dockAppsRoot),
                    "dockApps is \(dock), not under \(roots.dockAppsRoot.path)")

            let log = Paths.log.standardizedFileURL.path
            #expect(log == roots.logFile.standardizedFileURL.path || Self.isUnder(Paths.log, roots.logFile),
                    "log is \(log), not under \(roots.logFile.path)")
        }
    }

    // MARK: - Criterion 2: concurrent roots see only their own layout

    /// A one-shot signal between two tasks.
    private actor Gate {
        private var isOpen = false
        private var waiters: [CheckedContinuation<Void, Never>] = []
        func open() {
            isOpen = true
            for waiter in waiters { waiter.resume() }
            waiters = []
        }
        func wait() async {
            if isOpen { return }
            await withCheckedContinuation { waiters.append($0) }
        }
    }

    /// Two tasks run at once with different roots. A writes, then B writes, then A reads: a root
    /// shared between them would have A read B's file.
    @Test func twoConcurrentRootsEachReadOnlyTheirOwnLayout() async throws {
        let a = try Self.makeRoots()
        let b = try Self.makeRoots()
        defer {
            try? FileManager.default.removeItem(at: a.base)
            try? FileManager.default.removeItem(at: b.base)
        }
        let aWritten = Gate()
        let bWritten = Gate()

        let labels = try await withThrowingTaskGroup(of: (String, String?).self) { group in
            group.addTask {
                try await Self.bound(a) {
                    try LayoutStore.write(Self.layout("Root A"), keepPrevious: false)
                    await aWritten.open()
                    await bWritten.wait()
                    return ("A", LayoutStore.load("main")?.stages.first?.label)
                }
            }
            group.addTask {
                await aWritten.wait()
                return try await Self.bound(b) {
                    try LayoutStore.write(Self.layout("Root B"), keepPrevious: false)
                    await bWritten.open()
                    return ("B", LayoutStore.load("main")?.stages.first?.label)
                }
            }
            var result: [String: String?] = [:]
            for try await (name, label) in group { result[name] = label }
            return result
        }

        #expect(labels["A"] == .some("Root A"))
        #expect(labels["B"] == .some("Root B"))
        #expect(try Self.label(of: a.root.appendingPathComponent("Desktops/main.json")) == "Root A")
        #expect(try Self.label(of: b.root.appendingPathComponent("Desktops/main.json")) == "Root B")
    }

    /// The same rule as separate test cases that Swift Testing runs in parallel, each writing and
    /// reading many times under its own root.
    @Test(arguments: 1...6)
    func parallelTestsEachReadOnlyTheirOwnLayout(_ n: Int) throws {
        let roots = try Self.makeRoots()
        defer { try? FileManager.default.removeItem(at: roots.base) }
        try Self.bound(roots) {
            for i in 0..<40 {
                let label = "Test \(n) write \(i)"
                try LayoutStore.write(Self.layout(label), keepPrevious: false)
                #expect(LayoutStore.load("main")?.stages.first?.label == label)
            }
        }
        #expect(try Self.label(of: roots.root.appendingPathComponent("Desktops/main.json")) == "Test \(n) write 39")
    }

    // MARK: - Criterion 3: migrateLegacy moves only the temporary root's layout.json

    @Test func migrateLegacyMovesOnlyTheTemporaryRootsLayout() throws {
        let roots = try Self.makeRoots()
        let standIn = try Self.makeBase("default")
        defer {
            try? FileManager.default.removeItem(at: roots.base)
            try? FileManager.default.removeItem(at: standIn)
        }
        let fm = FileManager.default
        try Self.layoutData("Temp root").write(to: roots.root.appendingPathComponent("layout.json"))
        try Self.layoutData("Temp root previous").write(to: roots.root.appendingPathComponent("layout.previous.json"))
        let standInLayout = try Self.layoutData("Default folder")
        let standInPrevious = try Self.layoutData("Default folder previous")
        try standInLayout.write(to: standIn.appendingPathComponent("layout.json"))
        try standInPrevious.write(to: standIn.appendingPathComponent("layout.previous.json"))

        Self.bound(roots) { LayoutStore.migrateLegacy() }

        // The temporary root's legacy files moved into Desktops/.
        #expect(!fm.fileExists(atPath: roots.root.appendingPathComponent("layout.json").path))
        #expect(try Self.label(of: roots.root.appendingPathComponent("Desktops/main.json")) == "Temp root")
        #expect(try Self.label(of: roots.root.appendingPathComponent("Desktops/main.previous.json")) == "Temp root previous")

        // The stand-in for the default folder is untouched.
        #expect(try Data(contentsOf: standIn.appendingPathComponent("layout.json")) == standInLayout)
        #expect(try Data(contentsOf: standIn.appendingPathComponent("layout.previous.json")) == standInPrevious)
        #expect(!fm.fileExists(atPath: standIn.appendingPathComponent("Desktops/main.json").path))
        #expect(!fm.fileExists(atPath: standIn.appendingPathComponent("Desktops").path))
    }

    // MARK: - Criterion 4: caches remember the file they were read from

    @Test func engineStateUnderASecondRootWithNoFileIsEmpty() throws {
        let a = try Self.makeRoots()
        let b = try Self.makeRoots()
        defer {
            try? FileManager.default.removeItem(at: a.base)
            try? FileManager.default.removeItem(at: b.base)
        }
        try Self.writeEngine([101, 102], in: a.root)

        let first = Self.bound(a) { Engine.desktopState(for: "main") }
        #expect(first?.stages.map(\.windows) == [[101, 102]])

        let second = Self.bound(b) { Engine.desktopState(for: "main") }
        #expect((second?.stages ?? []).isEmpty, "read the first root's state under the second: \(String(describing: second?.stages))")
        #expect(second?.stages.flatMap(\.windows).contains(101) != true)
    }

    /// Two roots whose `engine.json` files carry the same modification date: a cache keyed only by
    /// the date returns the first root's state for the second.
    @Test func engineStateIsNotReusedAcrossRootsWithTheSameModificationDate() throws {
        let a = try Self.makeRoots()
        let b = try Self.makeRoots()
        defer {
            try? FileManager.default.removeItem(at: a.base)
            try? FileManager.default.removeItem(at: b.base)
        }
        let date = Date(timeIntervalSince1970: 1_796_688_000)
        try Self.writeEngine([101], in: a.root, modified: date)
        try Self.writeEngine([202], in: b.root, modified: date)

        #expect(Self.bound(a) { Engine.desktopState(for: "main") }?.stages.map(\.windows) == [[101]])
        #expect(Self.bound(b) { Engine.desktopState(for: "main") }?.stages.map(\.windows) == [[202]])
        #expect(Self.bound(a) { Engine.desktopState(for: "main") }?.stages.map(\.windows) == [[101]])
    }

    @Test func settingsUnderASecondRootWithNoFileAreTheDefaults() throws {
        let a = try Self.makeRoots()
        let b = try Self.makeRoots()
        defer {
            try? FileManager.default.removeItem(at: a.base)
            try? FileManager.default.removeItem(at: b.base)
        }
        try Self.writeSettings(fetchKeyCode: 3, in: a.root)

        #expect(Self.bound(a) { Settings.current.fetchShortcut?.keyCode } == 3)
        #expect(Self.bound(b) { Settings.current.fetchShortcut } == nil)
    }

    @Test func settingsAreNotReusedAcrossRootsWithTheSameModificationDate() throws {
        let a = try Self.makeRoots()
        let b = try Self.makeRoots()
        defer {
            try? FileManager.default.removeItem(at: a.base)
            try? FileManager.default.removeItem(at: b.base)
        }
        let date = Date(timeIntervalSince1970: 1_796_688_000)
        try Self.writeSettings(fetchKeyCode: 3, in: a.root, modified: date)
        try Self.writeSettings(fetchKeyCode: 5, in: b.root, modified: date)

        #expect(Self.bound(a) { Settings.current.fetchShortcut?.keyCode } == 3)
        #expect(Self.bound(b) { Settings.current.fetchShortcut?.keyCode } == 5)
        #expect(Self.bound(a) { Settings.current.fetchShortcut?.keyCode } == 3)
    }
}
