import Foundation
import Testing
@testable import stagekeeper

/// Acceptance tests for epic 01-03 Story 2, "Save As, list, rename and delete" (FR4, FR5).
///
/// Shapes these tests build to, where the story leaves them open:
///
/// - `NamedLayoutStore.save(_ layout: NamedLayout, replace: Bool) throws`. For a name whose key
///   is already stored, with `replace: false`, it throws `NamedLayoutError.exists(storedName)`,
///   a new case `exists(String)` holding the name as stored in the existing file.
/// - `NamedLayoutStore.rename(from: String, to: String) throws` and
///   `NamedLayoutStore.delete(_ name: String) throws`, each finding the layout by name as `load`
///   does. Any return value is ignored.
/// - A refused name (empty once trimmed, or starting "Before load" in any case once trimmed) is
///   thrown by `save` and by `rename` as `NamedLayoutError.invalidName(name)`, holding the name
///   exactly as given (`layout.name` for `save`, `to` for `rename`).
/// - A rename to a name whose key another layout has throws `NamedLayoutError.exists(storedName)`,
///   holding that other layout's stored name.
/// - `rename` looks only among the layouts in `Layouts/`, as `load` and `list()` do. A name that
///   is not there, a backup's included, throws `NamedLayoutError.notFound(from)`.
///
/// Every test runs inside `TemporaryRoots.with`. Dates are whole seconds, because named layouts
/// encode dates as ISO 8601 seconds. Bookmarks are built by decoding, because `Pin` has no
/// memberwise initialiser. Files are read through `Paths.layouts` and
/// `NamedLayoutStore.backupsFolder`, Story 1's boundary.
@Suite struct SaveListRenameDeleteStory2Tests {
    // MARK: - Fixture

    private static let fm = FileManager.default
    /// 2026-12-08T00:00:00Z.
    private static let now = Date(timeIntervalSince1970: 1_796_688_000)
    private static let desk = "11111111-AAAA-0000-0000-000000000001"
    private static let stageID = UUID(uuidString: "A0000000-0000-0000-0000-000000000001")!

    private static func pin(_ app: String, title: String) throws -> Pin {
        let object: [String: Any] = [
            "bundleID": "com.example.\(app)", "appName": app, "title": title,
            "windowID": 301, "bootTime": now.timeIntervalSinceReferenceDate, "desktop": desk,
        ]
        return try JSONDecoder().decode(Pin.self, from: JSONSerialization.data(withJSONObject: object))
    }

    /// A layout with a labelled, coloured stage holding one window, a non-default palette and a
    /// bookmark, so "every other field" has something in each field. `title` varies the content.
    private static func layout(_ name: String, savedAt: Date = now, title: String = "Inbox") throws -> NamedLayout {
        let window = SavedWindow(bundleID: "com.example.Mail", appName: "Mail", title: title,
                                 frame: SavedRect(CGRect(x: 10, y: 40, width: 800, height: 600)), windowID: 101)
        let stage = SavedStage(id: stageID, label: "Mail", color: "#0090FF", current: true, windows: [window])
        let desktop = Layout(savedAt: savedAt, bootTime: savedAt, stages: [stage], desktop: desk)
        let settings = Settings(palette: [.init(name: "Sea", hex: "#0090FF")])
        return NamedLayout.make(name: name, layouts: [desk: desktop], settings: settings,
                                pins: [try pin("Notes", title: "Shopping")], now: savedAt)
    }

    // MARK: - Folder helpers

    /// The `.json` files directly in `Layouts/`, by their names on disk.
    private static func jsonFiles() throws -> Set<String> {
        Set(try fm.contentsOfDirectory(atPath: Paths.layouts.path).filter { $0.hasSuffix(".json") })
    }

    /// Every file under `Layouts/`, `Backups/` included, by path relative to `Layouts/`, with its bytes.
    private static func snapshot() throws -> [String: Data] {
        let base = Paths.layouts.standardizedFileURL.resolvingSymlinksInPath().path
        var result: [String: Data] = [:]
        guard let walk = fm.enumerator(at: Paths.layouts, includingPropertiesForKeys: [.isRegularFileKey]) else { return result }
        for case let url as URL in walk {
            guard (try url.resourceValues(forKeys: [.isRegularFileKey])).isRegularFile == true else { continue }
            let path = url.standardizedFileURL.resolvingSymlinksInPath().path
            let relative = path.hasPrefix(base) ? String(path.dropFirst(base.count)) : path
            result[relative] = try Data(contentsOf: url)
        }
        return result
    }

    private static func readable(_ entries: [NamedLayoutStore.Entry]) -> [NamedLayout] {
        entries.compactMap { entry in
            if case let .readable(layout) = entry { return layout }
            return nil
        }
    }

    /// Writes `layout` through the store, then moves its file into `Layouts/Backups/`.
    private static func putBackup(_ layout: NamedLayout) throws {
        try NamedLayoutStore.write(layout)
        let name = "\(NamedLayoutStore.fileName(for: layout.name)).json"
        try fm.moveItem(at: Paths.layouts.appendingPathComponent(name),
                        to: NamedLayoutStore.backupsFolder.appendingPathComponent(name))
    }

    /// The check for one file per key: `Layouts/` holds exactly one `.json` file whose stored name
    /// has `key`, and it decodes to `expected`.
    private static func oneFileHolds(_ expected: NamedLayout, key: String) throws -> Bool {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        var matching: [NamedLayout] = []
        for file in try jsonFiles() {
            let data = try Data(contentsOf: Paths.layouts.appendingPathComponent(file))
            guard let layout = try? decoder.decode(NamedLayout.self, from: data) else { continue }
            if NamedLayoutStore.key(for: layout.name) == key { matching.append(layout) }
        }
        return matching == [expected]
    }

    // MARK: - Criterion 1: save

    /// "`NamedLayoutStore.save(_:replace:)` adds one file for a new name."
    @Test func saveAddsOneFileForANewName() throws {
        try TemporaryRoots.with("01-03-2-save-new") { _ in
            let home = try Self.layout("Home")
            try NamedLayoutStore.save(home, replace: false)
            #expect(try Self.jsonFiles().count == 1)

            let work = try Self.layout("Work", title: "Drafts")
            try NamedLayoutStore.save(work, replace: false)
            #expect(try Self.jsonFiles().count == 2)
            #expect(try NamedLayoutStore.load(name: "Work") == work)
            #expect(try NamedLayoutStore.load(name: "Home") == home)
        }
    }

    /// Identity: two layouts with different names and every other field the same are both kept.
    /// A store keyed on content or `savedAt` fails it.
    @Test func twoNamesWithTheSameContentAndTimeAreBothKept() throws {
        try TemporaryRoots.with("01-03-2-save-twins") { _ in
            let a = try Self.layout("Work")
            let b = try Self.layout("Home")
            try NamedLayoutStore.save(a, replace: false)
            try NamedLayoutStore.save(b, replace: false)
            #expect(try Self.jsonFiles().count == 2)
            #expect(try NamedLayoutStore.load(name: "Work") == a)
            #expect(try NamedLayoutStore.load(name: "Home") == b)
        }
    }

    /// "for a name whose key exists, with `replace: true`, replaces that file, so the folder still
    /// holds one file for the key, and the stored name takes the new spelling."
    @Test func saveWithReplaceReplacesTheFileAndTakesTheNewSpelling() throws {
        try TemporaryRoots.with("01-03-2-save-replace") { _ in
            try NamedLayoutStore.save(try Self.layout("Home"), replace: false)
            try NamedLayoutStore.save(try Self.layout("Work"), replace: false)
            let replacement = try Self.layout("WORK", savedAt: Self.now.addingTimeInterval(60), title: "Drafts")
            try NamedLayoutStore.save(replacement, replace: true)

            #expect(try Self.jsonFiles().count == 2)
            #expect(try Self.oneFileHolds(replacement, key: NamedLayoutStore.key(for: "Work")))
            #expect(try NamedLayoutStore.load(name: "work") == replacement)
            #expect(Self.readable(try NamedLayoutStore.list()).map(\.name) == ["Home", "WORK"])
        }
    }

    /// The same save delivered again changes nothing beyond the first: still one file.
    @Test func savingTheSameLayoutTwiceWithReplaceLeavesOneFile() throws {
        try TemporaryRoots.with("01-03-2-save-repeat") { _ in
            let work = try Self.layout("Work")
            try NamedLayoutStore.save(work, replace: true)
            try NamedLayoutStore.save(work, replace: true)
            #expect(try Self.jsonFiles().count == 1)
            #expect(try Self.oneFileHolds(work, key: NamedLayoutStore.key(for: "Work")))
        }
    }

    /// Control for the one-file check: the same inputs with the forbidden outcome present (a second
    /// file written for the same key, as a store that writes a new file on every save leaves) fail it.
    @Test func controlASecondFileForTheSameKeyFailsTheCheck() throws {
        try TemporaryRoots.with("01-03-2-save-control") { _ in
            try NamedLayoutStore.write(try Self.layout("Work"))
            let replacement = try Self.layout("WORK", savedAt: Self.now.addingTimeInterval(60), title: "Drafts")
            let encoder = JSONEncoder()
            encoder.dateEncodingStrategy = .iso8601
            try encoder.encode(replacement).write(to: Paths.layouts.appendingPathComponent("WORK-2.json"))
            #expect(try !Self.oneFileHolds(replacement, key: NamedLayoutStore.key(for: "Work")))
        }
    }

    /// "with `replace: false`, throws `exists(storedName)` and writes nothing."
    @Test func saveWithoutReplaceThrowsExistsWithTheStoredNameAndWritesNothing() throws {
        try TemporaryRoots.with("01-03-2-save-exists") { _ in
            try NamedLayoutStore.save(try Self.layout("Work"), replace: false)
            try NamedLayoutStore.save(try Self.layout("Home"), replace: false)
            let before = try Self.snapshot()

            for name in ["WORK", "work", " Work "] {
                let other = try Self.layout(name, savedAt: Self.now.addingTimeInterval(60), title: "Drafts")
                #expect(throws: NamedLayoutError.exists("Work")) { try NamedLayoutStore.save(other, replace: false) }
                #expect(try Self.snapshot() == before)
            }
        }
    }

    // MARK: - Criterion 2: refused names

    private static let reserved = ["Before load 2026-12-08 10:00:00", "before load", "BEFORE LOAD x", "Before Load", "  Before load 1"]
    private static let empty = ["", "   "]

    /// "An empty name, or one starting "Before load" in any case, is refused by `save` ... and
    /// nothing is written."
    @Test func saveRefusesAnEmptyOrReservedNameAndWritesNothing() throws {
        try TemporaryRoots.with("01-03-2-save-refused") { _ in
            try NamedLayoutStore.save(try Self.layout("Work"), replace: false)
            let before = try Self.snapshot()
            for name in Self.empty + Self.reserved {
                for replace in [false, true] {
                    #expect(throws: NamedLayoutError.invalidName(name)) {
                        try NamedLayoutStore.save(try Self.layout(name), replace: replace)
                    }
                    #expect(try Self.snapshot() == before)
                }
            }
        }
    }

    /// "... is refused ... by `rename`, and nothing is written."
    @Test func renameRefusesAnEmptyOrReservedNameAndWritesNothing() throws {
        try TemporaryRoots.with("01-03-2-rename-refused") { _ in
            try NamedLayoutStore.save(try Self.layout("Work"), replace: false)
            let before = try Self.snapshot()
            for name in Self.empty + Self.reserved {
                #expect(throws: NamedLayoutError.invalidName(name)) { try NamedLayoutStore.rename(from: "Work", to: name) }
                #expect(try Self.snapshot() == before)
            }
        }
    }

    /// "A name containing "Before load" later in it ("My Before load") is accepted."
    @Test func aNameWithBeforeLoadLaterInItIsAccepted() throws {
        try TemporaryRoots.with("01-03-2-later") { _ in
            let saved = try Self.layout("My Before load")
            try NamedLayoutStore.save(saved, replace: false)
            #expect(try NamedLayoutStore.load(name: "My Before load") == saved)

            try NamedLayoutStore.save(try Self.layout("Work"), replace: false)
            try NamedLayoutStore.rename(from: "Work", to: "Work Before load")
            #expect(Self.readable(try NamedLayoutStore.list()).map(\.name) == ["My Before load", "Work Before load"])
        }
    }

    // MARK: - Criterion 3: backups

    /// "`rename(from:to:)` refuses to rename a backup." Nothing in `Layouts/` or `Layouts/Backups/`
    /// changes.
    @Test func renameRefusesToRenameABackup() throws {
        try TemporaryRoots.with("01-03-2-rename-backup") { _ in
            let backupName = "Before load 2026-12-08 10:00:00"
            try Self.putBackup(try Self.layout(backupName))
            try NamedLayoutStore.save(try Self.layout("Work"), replace: false)
            let before = try Self.snapshot()
            #expect(before.keys.contains { $0.contains("Backups/") })

            #expect(throws: NamedLayoutError.notFound(backupName)) {
                try NamedLayoutStore.rename(from: backupName, to: "Kept")
            }
            #expect(try Self.snapshot() == before)
            #expect(try NamedLayoutStore.backups().map(\.name) == [backupName])
        }
    }

    // MARK: - Criterion 4: list

    /// "Given files for "gamma", "Alpha" and "beta", it returns exactly ["Alpha", "beta", "gamma"],
    /// each with `savedAt`."
    @Test func listReturnsEachLayoutOnceSortedByNameWithItsSavedAt() throws {
        try TemporaryRoots.with("01-03-2-list") { _ in
            let saved = [
                try Self.layout("gamma", savedAt: Self.now),
                try Self.layout("Alpha", savedAt: Self.now.addingTimeInterval(60)),
                try Self.layout("beta", savedAt: Self.now.addingTimeInterval(120)),
            ]
            for layout in saved { try NamedLayoutStore.write(layout) }

            let listed = Self.readable(try NamedLayoutStore.list())
            #expect(listed.map(\.name) == ["Alpha", "beta", "gamma"])
            #expect(listed.map(\.savedAt) == [Self.now.addingTimeInterval(60), Self.now.addingTimeInterval(120), Self.now])
        }
    }

    /// "sorted by name without regard to case": a case-sensitive order would put "Gamma" before "beta".
    @Test func listSortsWithoutRegardToCase() throws {
        try TemporaryRoots.with("01-03-2-list-case") { _ in
            for name in ["beta", "Gamma", "alpha", "Delta"] { try NamedLayoutStore.write(try Self.layout(name)) }
            #expect(Self.readable(try NamedLayoutStore.list()).map(\.name) == ["alpha", "beta", "Delta", "Gamma"])
        }
    }

    // MARK: - Criterion 5: rename

    /// "`rename(from:to:)` changes the stored name and the file name, removes the old file, keeps the
    /// file count, and keeps every other field equal."
    @Test func renameChangesTheNameAndFileAndKeepsEverythingElse() throws {
        try TemporaryRoots.with("01-03-2-rename") { _ in
            let work = try Self.layout("Work", savedAt: Self.now.addingTimeInterval(60))
            try NamedLayoutStore.save(work, replace: false)
            try NamedLayoutStore.save(try Self.layout("Home", title: "Drafts"), replace: false)
            let homeFile = Paths.layouts.appendingPathComponent("\(NamedLayoutStore.fileName(for: "Home")).json")
            let homeBytes = try Data(contentsOf: homeFile)

            try NamedLayoutStore.rename(from: "Work", to: "Office")

            #expect(try Self.jsonFiles() == ["Home.json", "Office.json"])
            var expected = work
            expected.name = "Office"
            #expect(try NamedLayoutStore.load(name: "Office") == expected)
            #expect(throws: NamedLayoutError.notFound("Work")) { try NamedLayoutStore.load(name: "Work") }
            #expect(try Data(contentsOf: homeFile) == homeBytes)
        }
    }

    /// "A rename to another layout's key in any case is refused and changes nothing."
    @Test func renameToAnotherLayoutsKeyInAnyCaseIsRefusedAndChangesNothing() throws {
        try TemporaryRoots.with("01-03-2-rename-taken") { _ in
            try NamedLayoutStore.save(try Self.layout("Work"), replace: false)
            try NamedLayoutStore.save(try Self.layout("Home", title: "Drafts"), replace: false)
            let before = try Self.snapshot()
            for name in ["Home", "home", "HOME", " hOmE "] {
                #expect(throws: NamedLayoutError.exists("Home")) { try NamedLayoutStore.rename(from: "Work", to: name) }
                #expect(try Self.snapshot() == before)
            }
        }
    }

    /// "A rename that changes only case ("work" to "Work") is allowed." The stored name and the
    /// file name on disk both take the new case, and no other file is left.
    @Test func aRenameThatChangesOnlyCaseIsAllowed() throws {
        try TemporaryRoots.with("01-03-2-rename-case") { _ in
            let work = try Self.layout("work")
            try NamedLayoutStore.save(work, replace: false)

            try NamedLayoutStore.rename(from: "work", to: "Work")

            #expect(try Self.jsonFiles() == ["Work.json"])
            var expected = work
            expected.name = "Work"
            #expect(try NamedLayoutStore.load(name: "Work") == expected)
            #expect(Self.readable(try NamedLayoutStore.list()).map(\.name) == ["Work"])
        }
    }

    // MARK: - Criterion 6: delete

    /// "`delete(_:)` removes only that layout's file. Control: the other files in `Layouts/` are
    /// byte-for-byte unchanged."
    @Test func deleteRemovesOnlyThatLayoutsFile() throws {
        try TemporaryRoots.with("01-03-2-delete") { _ in
            try NamedLayoutStore.save(try Self.layout("Work"), replace: false)
            try NamedLayoutStore.save(try Self.layout("Home", title: "Drafts"), replace: false)
            try NamedLayoutStore.save(try Self.layout("Play", title: "Games"), replace: false)
            try Data("{ not json".utf8).write(to: Paths.layouts.appendingPathComponent("Broken.json"))
            try Self.putBackup(try Self.layout("Before load 2026-12-08 10:00:00"))
            let workPath = "/\(NamedLayoutStore.fileName(for: "Work")).json"
            var expected = try Self.snapshot()
            #expect(expected.keys.contains(workPath))
            expected[workPath] = nil

            try NamedLayoutStore.delete("Work")

            #expect(try Self.snapshot() == expected)
            #expect(Self.readable(try NamedLayoutStore.list()).map(\.name) == ["Home", "Play"])
        }
    }

    /// Control for the byte-for-byte check: the same fixture with one other file changed by one
    /// byte fails it.
    @Test func controlAChangedOtherFileFailsTheByteCheck() throws {
        try TemporaryRoots.with("01-03-2-delete-control") { _ in
            try NamedLayoutStore.save(try Self.layout("Work"), replace: false)
            try NamedLayoutStore.save(try Self.layout("Home", title: "Drafts"), replace: false)
            let workPath = "/\(NamedLayoutStore.fileName(for: "Work")).json"
            var expected = try Self.snapshot()
            expected[workPath] = nil

            try Self.fm.removeItem(at: Paths.layouts.appendingPathComponent("Work.json"))
            let home = Paths.layouts.appendingPathComponent("Home.json")
            var bytes = try Data(contentsOf: home)
            bytes.append(0x20)
            try bytes.write(to: home)

            #expect(try Self.snapshot() != expected)
        }
    }
}
