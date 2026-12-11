import Foundation
import Testing
@testable import stagekeeper

/// Acceptance tests for epic 01-01 Story 2, "Files written in one piece" (FR14).
///
/// Every test runs inside `TemporaryRoots.with`, so nothing here touches the user's folders.
/// The read-only cases make a folder read-only (`chmod 555`) and put its permissions back before
/// the temporary roots are deleted.
@Suite struct FilesWrittenInOnePieceStory2Tests {
    // MARK: - Helpers

    private static let fm = FileManager.default

    /// Every entry in `folder`, hidden ones included.
    private static func listing(_ folder: URL) throws -> Set<String> {
        Set(try fm.contentsOfDirectory(atPath: folder.path))
    }

    /// The file's inode number: a rename into place gives the target a new one, an in-place write keeps it.
    private static func inode(_ url: URL) throws -> UInt64 {
        let attributes = try fm.attributesOfItem(atPath: url.path)
        return (attributes[.systemFileNumber] as? NSNumber)?.uint64Value ?? 0
    }

    private static func setPermissions(_ mode: Int, _ folder: URL) throws {
        try fm.setAttributes([.posixPermissions: mode], ofItemAtPath: folder.path)
    }

    /// Runs `body` with `folder` read-only, and makes it writable again afterwards.
    private static func readOnly<T>(_ folder: URL, _ body: () throws -> T) throws -> T {
        try setPermissions(0o555, folder)
        defer { try? setPermissions(0o755, folder) }
        return try body()
    }

    /// A fresh, empty folder inside the temporary roots, for the `AtomicFile` cases.
    private static func emptyFolder(in roots: TemporaryRoots) throws -> URL {
        let folder = roots.base.appendingPathComponent("01-01-epic-layout-storage-foundations-2-\(UUID().uuidString)", isDirectory: true)
        try fm.createDirectory(at: folder, withIntermediateDirectories: true)
        return folder
    }

    /// What a writer did when asked to replace an existing file in a folder made read-only.
    struct ReadOnlyOutcome {
        var threw: Bool
        var contentAfter: Data?
        var listingBefore: Set<String>
        var listingAfter: Set<String>
    }

    /// The criterion 2 check: the call throws, the target keeps its old content, and no file is left behind.
    private static func meetsReadOnlyCriterion(_ outcome: ReadOnlyOutcome, old: Data) -> Bool {
        outcome.threw && outcome.contentAfter == old && outcome.listingAfter == outcome.listingBefore
    }

    /// Writes `old` to a target, makes the folder read-only, then asks `writer` to write `new`.
    private static func replaceInReadOnlyFolder(old: Data, new: Data, in roots: TemporaryRoots,
                                                writer: (Data, URL) throws -> Void) throws -> ReadOnlyOutcome {
        let folder = try emptyFolder(in: roots)
        let target = folder.appendingPathComponent("target.json")
        try old.write(to: target)
        let before = try listing(folder)
        return try readOnly(folder) {
            var threw = false
            do { try writer(new, target) } catch { threw = true }
            return ReadOnlyOutcome(threw: threw,
                                   contentAfter: try? Data(contentsOf: target),
                                   listingBefore: before,
                                   listingAfter: try listing(folder))
        }
    }

    /// The control writer: truncates the existing file and writes over it in place.
    private static func inPlaceWrite(_ data: Data, to url: URL) throws {
        let handle = try FileHandle(forWritingTo: url)
        defer { try? handle.close() }
        try handle.truncate(atOffset: 0)
        try handle.write(contentsOf: data)
    }

    private static let oldData = Data(#"{"content":"old"}"#.utf8)
    private static let newData = Data(#"{"content":"new, and longer than the old content"}"#.utf8)

    // MARK: - Criterion 1: temporary file in the target's folder, renamed into place

    /// "Afterwards the target holds the new data and the folder holds no other new file."
    @Test func writingANewTargetLeavesOnlyTheTargetWithTheNewData() throws {
        try TemporaryRoots.with("atomic-new") { roots in
            let folder = try Self.emptyFolder(in: roots)
            let target = folder.appendingPathComponent("target.json")
            let before = try Self.listing(folder)

            try AtomicFile.write(Self.newData, to: target)

            #expect(try Data(contentsOf: target) == Self.newData)
            #expect(try Self.listing(folder) == before.union(["target.json"]))
        }
    }

    /// "Afterwards the target holds the new data and the folder holds no other new file."
    @Test func replacingAnExistingTargetLeavesOnlyTheTargetWithTheNewData() throws {
        try TemporaryRoots.with("atomic-replace") { roots in
            let folder = try Self.emptyFolder(in: roots)
            let target = folder.appendingPathComponent("target.json")
            let neighbour = folder.appendingPathComponent("neighbour.json")
            try Self.oldData.write(to: target)
            try Self.oldData.write(to: neighbour)
            let before = try Self.listing(folder)

            try AtomicFile.write(Self.newData, to: target)

            #expect(try Data(contentsOf: target) == Self.newData)
            #expect(try Data(contentsOf: neighbour) == Self.oldData)
            #expect(try Self.listing(folder) == before)
        }
    }

    /// "writes a temporary file in the target's folder and renames it into place": the target
    /// is a new file after the write, and a hard link to the old file still holds the old data.
    /// An in-place write keeps the inode and changes what the link reads.
    @Test func replacingATargetRenamesANewFileIntoPlace() throws {
        try TemporaryRoots.with("atomic-rename") { roots in
            let folder = try Self.emptyFolder(in: roots)
            let target = folder.appendingPathComponent("target.json")
            try Self.oldData.write(to: target)
            let link = roots.base.appendingPathComponent("old-target-link.json")
            try Self.fm.linkItem(at: target, to: link)
            let oldInode = try Self.inode(target)

            try AtomicFile.write(Self.newData, to: target)

            #expect(try Data(contentsOf: target) == Self.newData)
            #expect(try Self.inode(target) != oldInode)
            #expect(try Data(contentsOf: link) == Self.oldData)
        }
    }

    // MARK: - Criterion 2: a read-only folder

    /// "When the folder is made read-only after the target exists, the call throws, the target
    /// keeps its old content, and no temporary file is left."
    @Test func aReadOnlyFolderThrowsKeepsTheOldContentAndLeavesNoFile() throws {
        try TemporaryRoots.with("atomic-readonly") { roots in
            let outcome = try Self.replaceInReadOnlyFolder(old: Self.oldData, new: Self.newData, in: roots) { data, url in
                try AtomicFile.write(data, to: url)
            }
            #expect(outcome.threw)
            #expect(outcome.contentAfter == Self.oldData)
            #expect(outcome.listingAfter == outcome.listingBefore)
            #expect(Self.meetsReadOnlyCriterion(outcome, old: Self.oldData))
        }
    }

    /// Control: "an in-place writer (`FileHandle` truncate and write), which succeeds on an
    /// existing file in a read-only folder, fails this test."
    @Test func controlAnInPlaceWriterFailsTheReadOnlyCheck() throws {
        try TemporaryRoots.with("atomic-control") { roots in
            let outcome = try Self.replaceInReadOnlyFolder(old: Self.oldData, new: Self.newData, in: roots) { data, url in
                try Self.inPlaceWrite(data, to: url)
            }
            #expect(!outcome.threw)
            #expect(outcome.contentAfter == Self.newData)
            #expect(!Self.meetsReadOnlyCriterion(outcome, old: Self.oldData))
        }
    }

    // MARK: - Criterion 3: settings and state

    private static func settingsJSON(fetchKeyCode: UInt32) -> Data {
        Data(#"{"fetchShortcut":{"keyCode":\#(fetchKeyCode),"modifiers":786432}}"#.utf8)
    }

    private static let oldStateJSON = Data(#"{"originalWallpapers":{"Main":"/old.png"}}"#.utf8)

    private static func decodedSettings(_ url: URL) throws -> Settings {
        try JSONDecoder().decode(Settings.self, from: Data(contentsOf: url))
    }

    /// "On a temporary root, each replaces its file and leaves no temporary file." (`Settings.update`)
    @Test func settingsUpdateReplacesItsFileAndLeavesNoTemporaryFile() throws {
        try TemporaryRoots.with("atomic-settings") { roots in
            let file = roots.root.appendingPathComponent("settings.json")
            try Self.settingsJSON(fetchKeyCode: 3).write(to: file)
            let before = try Self.listing(roots.root)
            let oldInode = try Self.inode(file)

            Settings.update { $0.fetchShortcut = Shortcut(keyCode: 5, modifiers: 786432) }

            #expect(try Self.decodedSettings(file).fetchShortcut?.keyCode == 5)
            #expect(try Self.inode(file) != oldInode)
            #expect(try Self.listing(roots.root) == before)
        }
    }

    /// "On a temporary root, each replaces its file and leaves no temporary file." (`Settings.update`, no file yet)
    @Test func settingsUpdateWithNoFileYetWritesOnlyItsFile() throws {
        try TemporaryRoots.with("atomic-settings-new") { roots in
            let file = roots.root.appendingPathComponent("settings.json")
            let before = try Self.listing(roots.root)

            Settings.update { $0.fetchShortcut = Shortcut(keyCode: 5, modifiers: 786432) }

            #expect(try Self.decodedSettings(file).fetchShortcut?.keyCode == 5)
            #expect(try Self.listing(roots.root) == before.union(["settings.json"]))
        }
    }

    /// "With the folder read-only, each leaves the old content." (`Settings.update`)
    @Test func settingsUpdateInAReadOnlyFolderLeavesTheOldContent() throws {
        try TemporaryRoots.with("atomic-settings-readonly") { roots in
            let file = roots.root.appendingPathComponent("settings.json")
            let old = Self.settingsJSON(fetchKeyCode: 3)
            try old.write(to: file)
            let before = try Self.listing(roots.root)

            try Self.readOnly(roots.root) {
                Settings.update { $0.fetchShortcut = Shortcut(keyCode: 5, modifiers: 786432) }
            }

            #expect(try Data(contentsOf: file) == old)
            #expect(try Self.listing(roots.root) == before)
        }
    }

    /// "On a temporary root, each replaces its file and leaves no temporary file." (`AgentState.write()`)
    @Test func agentStateWriteReplacesItsFileAndLeavesNoTemporaryFile() throws {
        try TemporaryRoots.with("atomic-state") { roots in
            let file = roots.root.appendingPathComponent("state.json")
            try Self.oldStateJSON.write(to: file)
            let before = try Self.listing(roots.root)
            let oldInode = try Self.inode(file)

            AgentState(pins: nil, originalWallpapers: ["Main": "/new.png"]).write()

            #expect(AgentState.load().originalWallpapers == ["Main": "/new.png"])
            #expect(try Self.inode(file) != oldInode)
            #expect(try Self.listing(roots.root) == before)
        }
    }

    /// "On a temporary root, each replaces its file and leaves no temporary file." (`AgentState.write()`, no file yet)
    @Test func agentStateWriteWithNoFileYetWritesOnlyItsFile() throws {
        try TemporaryRoots.with("atomic-state-new") { roots in
            let before = try Self.listing(roots.root)

            AgentState(pins: nil, originalWallpapers: ["Main": "/new.png"]).write()

            #expect(AgentState.load().originalWallpapers == ["Main": "/new.png"])
            #expect(try Self.listing(roots.root) == before.union(["state.json"]))
        }
    }

    /// "With the folder read-only, each leaves the old content." (`AgentState.write()`)
    @Test func agentStateWriteInAReadOnlyFolderLeavesTheOldContent() throws {
        try TemporaryRoots.with("atomic-state-readonly") { roots in
            let file = roots.root.appendingPathComponent("state.json")
            try Self.oldStateJSON.write(to: file)
            let before = try Self.listing(roots.root)

            try Self.readOnly(roots.root) {
                AgentState(pins: nil, originalWallpapers: ["Main": "/new.png"]).write()
            }

            #expect(try Data(contentsOf: file) == Self.oldStateJSON)
            #expect(try Self.listing(roots.root) == before)
        }
    }
}
