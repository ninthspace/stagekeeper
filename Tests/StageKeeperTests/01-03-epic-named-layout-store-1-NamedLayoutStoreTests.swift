import AppKit
import Foundation
import Testing
@testable import stagekeeper

/// Acceptance tests for epic 01-03 Story 1, "Named layout type and store" (FR3, FR14, NFR2).
///
/// Shapes these tests build to, where the story leaves them open:
///
/// - `NamedLayout` is `Codable` and `Equatable`, with the fields `version`, `name`, `savedAt`,
///   `desktops: [String: Layout]`, `settings: Settings` and `bookmarks: [Pin]`.
/// - `NamedLayout.make(name:layouts:settings:pins:now:)` is a static function whose `layouts`
///   argument is `[String: Layout]`, keyed by desktop like `desktops`. It may throw or not.
/// - `NamedLayoutStore` has static functions: `write(_:)`, `load(name:) -> NamedLayout`,
///   `key(for:) -> String`, `fileName(for:) -> String` (without ".json"), `list()` and
///   `backups()`. Any of `write`, `load`, `list` and `backups` may throw; `load` must throw for
///   an unreadable file.
/// - `list()` returns `[NamedLayoutStore.Entry]`, where
///   `enum Entry { case readable(NamedLayout); case unreadable(fileName: String) }`, and
///   `fileName` is the file's last path component with its extension, e.g. "Broken.json".
/// - `backups()` returns `[NamedLayout]`, the readable backups, newest first by `savedAt`.
/// - The folders are `<Paths.root>/Layouts/` and `<Paths.root>/Layouts/Backups/`. The tests
///   build these paths from `Paths.root` and name no `Paths` member for them.
///
/// Every test runs inside `TemporaryRoots.with`, so nothing touches the user's folders. Dates
/// are whole seconds, because named layouts encode dates as ISO 8601 seconds. Bookmarks are
/// built by decoding, because `Pin` has no memberwise initialiser.
@Suite struct NamedLayoutStoreStory1Tests {
    // MARK: - Fixture

    private static let fm = FileManager.default
    /// 2026-12-08T00:00:00Z.
    private static let now = Date(timeIntervalSince1970: 1_796_688_000)
    /// A boot time, whole seconds, before `now`.
    private static let boot = Date(timeIntervalSince1970: 1_796_600_000)

    private static let deskA = "11111111-AAAA-0000-0000-000000000001"
    private static let deskB = "22222222-BBBB-0000-0000-000000000002"

    private static let idLabelled = UUID(uuidString: "A0000000-0000-0000-0000-000000000001")!
    private static let idColoured = UUID(uuidString: "A0000000-0000-0000-0000-000000000002")!
    private static let idClosed = UUID(uuidString: "A0000000-0000-0000-0000-000000000003")!
    private static let idTwin1 = UUID(uuidString: "B0000000-0000-0000-0000-000000000001")!
    private static let idTwin2 = UUID(uuidString: "B0000000-0000-0000-0000-000000000002")!
    private static let idPlain = UUID(uuidString: "B0000000-0000-0000-0000-000000000003")!

    private static let twinColour = "#FF8800"
    private static let twinLabel = "Focus"

    private static func window(_ app: String, title: String? = nil, id: UInt32?, x: Double = 0) -> SavedWindow {
        SavedWindow(bundleID: "com.example.\(app)", appName: app, title: title ?? "\(app) window",
                    frame: SavedRect(CGRect(x: x, y: 40, width: 800, height: 600)), windowID: id)
    }

    /// Two desktops. Desktop A: a labelled stage, a coloured-only stage and a closed stage.
    /// Desktop B: two stages that share a colour (and a label) and each hold a window with the
    /// same app, title and frame, plus an unlabelled current stage. Every window has a window ID
    /// and every layout a boot time, so `make` has something to clear.
    private static func inputLayouts() -> [String: Layout] {
        let a = Layout(savedAt: now, bootTime: boot, stages: [
            SavedStage(id: idLabelled, label: "Mail", color: nil, current: true,
                       windows: [window("Mail", id: 101), window("Calendar", id: 102, x: 100)]),
            SavedStage(id: idColoured, label: nil, color: "#0090FF", current: false,
                       windows: [window("Safari", id: 103)]),
            SavedStage(id: idClosed, label: "Archive", color: "#00AA00", current: false,
                       windows: [window("Finder", id: 104)], closed: true),
        ], desktop: deskA)
        let b = Layout(savedAt: now, bootTime: boot, stages: [
            SavedStage(id: idPlain, label: nil, color: nil, current: true,
                       windows: [window("Terminal", id: 201)]),
            SavedStage(id: idTwin1, label: twinLabel, color: twinColour, current: false,
                       windows: [window("Xcode", title: "StageKeeper", id: 202)]),
            SavedStage(id: idTwin2, label: twinLabel, color: twinColour, current: false,
                       windows: [window("Xcode", title: "StageKeeper", id: 203)]),
        ], desktop: deskB)
        return [deskA: a, deskB: b]
    }

    private static let control: UInt = NSEvent.ModifierFlags.control.rawValue
    private static let option: UInt = NSEvent.ModifierFlags.option.rawValue
    private static let shift: UInt = NSEvent.ModifierFlags.shift.rawValue
    private static let command: UInt = NSEvent.ModifierFlags.command.rawValue

    /// A non-default palette, all four global shortcuts set, and a stage shortcut.
    private static func inputSettings() -> Settings {
        Settings(
            palette: [
                .init(name: "Tangerine", hex: "#FF8800"),
                .init(name: "Sea", hex: "#0090FF"),
                .init(name: "Moss", hex: "#00AA00"),
            ],
            fetchShortcut: Shortcut(keyCode: 3, modifiers: control | command), // ⌃⌘F
            radialShortcut: Shortcut(keyCode: 49, modifiers: control | shift), // ⌃⇧Space
            backShortcut: Shortcut(keyCode: 123, modifiers: control | option | shift), // ⌃⌥⇧←
            forwardShortcut: Shortcut(keyCode: 124, modifiers: control | option | shift), // ⌃⌥⇧→
            stageShortcuts: [idLabelled.uuidString: Shortcut(keyCode: 46, modifiers: control | option)] // ⌃⌥M
        )
    }

    private static func pin(_ app: String, title: String, id: UInt32, desktop: String) throws -> Pin {
        let object: [String: Any] = [
            "bundleID": "com.example.\(app)", "appName": app, "title": title,
            "windowID": id, "bootTime": boot.timeIntervalSinceReferenceDate, "desktop": desktop,
        ]
        return try JSONDecoder().decode(Pin.self, from: JSONSerialization.data(withJSONObject: object))
    }

    /// Two bookmarks, each with a live window ID and boot time.
    private static func inputPins() throws -> [Pin] {
        [try pin("Notes", title: "Shopping", id: 301, desktop: deskA),
         try pin("Music", title: "Music", id: 302, desktop: deskB)]
    }

    private static func fixture(name: String = "Work", at date: Date = now) throws -> NamedLayout {
        try NamedLayout.make(name: name, layouts: inputLayouts(), settings: inputSettings(),
                             pins: inputPins(), now: date)
    }

    // MARK: - Folder helpers

    private static func layoutsFolder(_ roots: TemporaryRoots) -> URL {
        roots.root.appendingPathComponent("Layouts", isDirectory: true)
    }

    private static func backupsFolder(_ roots: TemporaryRoots) -> URL {
        layoutsFolder(roots).appendingPathComponent("Backups", isDirectory: true)
    }

    private static func file(for name: String, _ roots: TemporaryRoots) -> URL {
        layoutsFolder(roots).appendingPathComponent("\(NamedLayoutStore.fileName(for: name)).json")
    }

    private static func listing(_ folder: URL) throws -> Set<String> {
        Set(try fm.contentsOfDirectory(atPath: folder.path))
    }

    private static func inode(_ url: URL) throws -> UInt64 {
        let attributes = try fm.attributesOfItem(atPath: url.path)
        return (attributes[.systemFileNumber] as? NSNumber)?.uint64Value ?? 0
    }

    private static func readable(_ entries: [NamedLayoutStore.Entry]) -> [NamedLayout] {
        entries.compactMap { entry in
            switch entry {
            case let .readable(layout): return layout
            case .unreadable: return nil
            }
        }
    }

    private static func unreadable(_ entries: [NamedLayoutStore.Entry]) -> [String] {
        entries.compactMap { entry in
            switch entry {
            case .readable: return nil
            case let .unreadable(fileName): return fileName
            }
        }
    }

    /// Writes `layout` through the store, then moves its file into `Layouts/Backups/`, so the
    /// backup is in the store's own format.
    private static func putBackup(_ layout: NamedLayout, _ roots: TemporaryRoots) throws {
        try NamedLayoutStore.write(layout)
        let written = file(for: layout.name, roots)
        try fm.createDirectory(at: backupsFolder(roots), withIntermediateDirectories: true)
        try fm.moveItem(at: written, to: backupsFolder(roots).appendingPathComponent(written.lastPathComponent))
    }

    // MARK: - Criterion 1: make

    /// "`NamedLayout.make(name:layouts:settings:pins:now:)` clears every window's `windowID` in
    /// every stage of every desktop, and every layout's `bootTime`." "The fixture has windows in
    /// several stages on two desktops, and every one is checked."
    @Test func makeClearsEveryWindowIDAndEveryBootTime() throws {
        let input = Self.inputLayouts()
        // The fixture is meaningful only if every window starts with an ID and every layout with a boot time.
        for layout in input.values {
            #expect(layout.bootTime != nil)
            for stage in layout.stages { for window in stage.windows { #expect(window.windowID != nil) } }
        }
        #expect(input.values.flatMap(\.stages).count >= 6)

        let made = try Self.fixture()

        #expect(Set(made.desktops.keys) == [Self.deskA, Self.deskB])
        var checked = 0
        for (desktop, layout) in made.desktops {
            #expect(layout.bootTime == nil, "bootTime kept on \(desktop)")
            for stage in layout.stages {
                for window in stage.windows {
                    #expect(window.windowID == nil, "windowID kept for \(window.appName) on \(desktop)")
                    checked += 1
                }
            }
        }
        #expect(checked == input.values.flatMap(\.stages).flatMap(\.windows).count)
    }

    /// "`NamedLayout` holds ... `desktops: [String: Layout]`": apart from the cleared window IDs
    /// and boot times, every stage of every desktop is kept as given.
    @Test func makeKeepsEveryStageOtherwiseAsGiven() throws {
        let input = Self.inputLayouts()

        let made = try Self.fixture()

        for (desktop, layout) in input {
            var expected = layout.stages
            for s in expected.indices {
                for w in expected[s].windows.indices { expected[s].windows[w].windowID = nil }
            }
            #expect(made.desktops[desktop]?.stages == expected, "stages changed on \(desktop)")
        }
    }

    /// "It sets each bookmark's `windowID` to 0 and its `bootTime` to `Date.distantPast`."
    @Test func makeSetsEveryBookmarksWindowIDToZeroAndBootTimeToDistantPast() throws {
        let pins = try Self.inputPins()
        #expect(pins.allSatisfy { $0.windowID != 0 && $0.bootTime != .distantPast })

        let made = try Self.fixture()

        #expect(made.bookmarks.count == pins.count)
        for bookmark in made.bookmarks {
            #expect(bookmark.windowID == 0)
            #expect(bookmark.bootTime == .distantPast)
        }
        // "NamedLayout holds ... bookmarks: [Pin]": the rest of each bookmark is kept.
        let kept = made.bookmarks.map { [$0.bundleID, $0.appName, $0.title, $0.desktop] }
        let given = pins.map { [$0.bundleID, $0.appName, $0.title, $0.desktop] }
        #expect(kept == given)
    }

    /// "`NamedLayout` holds `version`, `name` and `savedAt`; ... `settings: Settings`".
    @Test func makeHoldsTheNameTheTimeAndTheSettings() throws {
        let made = try Self.fixture()

        #expect(made.name == "Work")
        #expect(made.savedAt == Self.now)
        #expect(made.settings == Self.inputSettings())
    }

    // MARK: - Criterion 2: write and load round trip

    /// "`NamedLayoutStore.write(_:)` writes `Layouts/<file name>.json` ... on a temporary root.
    /// `NamedLayoutStore.load(name:)` reads it back equal (`==`) to what was written", for the
    /// fixture with two desktops, a labelled, a coloured-only and a closed stage, two stages that
    /// share a colour with windows of the same app and title, a non-default palette, all four
    /// global shortcuts, a stage shortcut and two bookmarks.
    @Test func writeThenLoadReadsBackEqual() throws {
        try TemporaryRoots.with("01-03-1-roundtrip") { roots in
            let written = try Self.fixture()
            // The fixture's own identities are distinct.
            let ids = written.desktops.values.flatMap(\.stages).compactMap(\.id)
            #expect(ids.count == 6)
            #expect(Set(ids).count == ids.count)
            // The fixture is not the default settings.
            #expect(written.settings != Settings())
            #expect(written.settings.palette != nil)
            #expect(written.settings.fetchShortcut != nil && written.settings.radialShortcut != nil)
            #expect(written.settings.backShortcut != nil && written.settings.forwardShortcut != nil)
            #expect(written.settings.stageShortcuts?.isEmpty == false)
            #expect(written.bookmarks.count == 2)
            #expect(written.desktops[Self.deskA]?.stages.contains { $0.closed == true } == true)

            try NamedLayoutStore.write(written)

            #expect(Self.fm.fileExists(atPath: Self.file(for: "Work", roots).path))
            let loaded = try NamedLayoutStore.load(name: "Work")
            #expect(loaded == written)
            #expect(loaded.version == written.version)
            #expect(loaded.savedAt == Self.now)
            #expect(loaded.desktops == written.desktops)
            #expect(loaded.settings == written.settings)
            #expect(loaded.bookmarks == written.bookmarks)
        }
    }

    /// "writes `Layouts/<file name>.json` through `AtomicFile.write`": writing again replaces the
    /// file by rename (new inode; a hard link to the old file still reads the old bytes), and no
    /// temporary file is left in `Layouts/`.
    @Test func writeReplacesTheFileByRenameAndLeavesNoTemporaryFile() throws {
        try TemporaryRoots.with("01-03-1-atomic") { roots in
            try NamedLayoutStore.write(Self.fixture(at: Self.now))
            let url = Self.file(for: "Work", roots)
            #expect(try Self.listing(Self.layoutsFolder(roots)) == [url.lastPathComponent])
            let old = try Data(contentsOf: url)
            let oldInode = try Self.inode(url)
            let link = roots.base.appendingPathComponent("link-work.json")
            try Self.fm.linkItem(at: url, to: link)

            let changed = try Self.fixture(at: Self.now.addingTimeInterval(60))
            try NamedLayoutStore.write(changed)

            #expect(try Self.inode(url) != oldInode)
            #expect(try Data(contentsOf: link) == old)
            #expect(try Data(contentsOf: url) != old)
            #expect(try Self.listing(Self.layoutsFolder(roots)) == [url.lastPathComponent])
            #expect(try NamedLayoutStore.load(name: "Work") == changed)
        }
    }

    /// "through `AtomicFile.write`" (FR14: "a write that fails before the rename leaves the old
    /// content"): with `Layouts/` read-only, a write throws and the old file keeps its bytes.
    @Test func aWriteThatFailsLeavesTheOldFile() throws {
        try TemporaryRoots.with("01-03-1-atomic-readonly") { roots in
            try NamedLayoutStore.write(Self.fixture(at: Self.now))
            let url = Self.file(for: "Work", roots)
            let old = try Data(contentsOf: url)
            let folder = Self.layoutsFolder(roots)
            let before = try Self.listing(folder)

            try Self.fm.setAttributes([.posixPermissions: 0o555], ofItemAtPath: folder.path)
            defer { try? Self.fm.setAttributes([.posixPermissions: 0o755], ofItemAtPath: folder.path) }
            let changed = try Self.fixture(at: Self.now.addingTimeInterval(60))
            #expect(throws: (any Error).self) { try NamedLayoutStore.write(changed) }

            #expect(try Data(contentsOf: url) == old)
            #expect(try Self.listing(folder) == before)
        }
    }

    // MARK: - Criterion 3: stages that share a colour stay apart

    /// The two desktop-B stages that share a colour come back as two stages with their own IDs.
    private static func keepsTheTwinStages(_ layout: NamedLayout) -> Bool {
        let twins = layout.desktops[deskB]?.stages.filter { $0.color == twinColour } ?? []
        return twins.count == 2 && Set(twins.compactMap(\.id)) == [idTwin1, idTwin2]
    }

    /// `layout` with the stages of each desktop merged by `key`: every stage whose key matches an
    /// earlier stage's is folded into that one, as a store keyed on that attribute would.
    private static func merged(_ layout: NamedLayout, by key: (SavedStage) -> String?) -> NamedLayout {
        var result = layout
        for (desktop, var l) in layout.desktops {
            var seen: [String: Int] = [:]
            var stages: [SavedStage] = []
            for stage in l.stages {
                if let k = key(stage), let i = seen[k] {
                    stages[i].windows += stage.windows
                } else {
                    if let k = key(stage) { seen[k] = stages.count }
                    stages.append(stage)
                }
            }
            l.stages = stages
            result.desktops[desktop] = l
        }
        return result
    }

    /// "In that round trip, the two stages that share a colour come back as two stages with
    /// their own `id`s."
    @Test func stagesThatShareAColourComeBackAsTwoStagesWithTheirOwnIDs() throws {
        try TemporaryRoots.with("01-03-1-twins") { _ in
            try NamedLayoutStore.write(Self.fixture())

            let loaded = try NamedLayoutStore.load(name: "Work")

            #expect(Self.keepsTheTwinStages(loaded))
            let twins = loaded.desktops[Self.deskB]?.stages.filter { $0.color == Self.twinColour } ?? []
            #expect(twins.allSatisfy { $0.windows.count == 1 })
            #expect(loaded.desktops[Self.deskB]?.stages.count == 3)
        }
    }

    /// Control: "a store that merges stages by colour or label fails it". The same check on the
    /// fixture merged by colour, and merged by label, is false.
    @Test func controlAStoreThatMergesByColourOrLabelFailsTheCheck() throws {
        let fixture = try Self.fixture()
        #expect(Self.keepsTheTwinStages(fixture))

        #expect(!Self.keepsTheTwinStages(Self.merged(fixture, by: \.color)))
        #expect(!Self.keepsTheTwinStages(Self.merged(fixture, by: \.label)))
    }

    // MARK: - Criterion 4: key and file name

    /// "`key("Work") == key("work") == key(" WORK ")` as plain string equality, not through the
    /// filesystem."
    @Test func keyIgnoresCaseAndSurroundingSpaces() {
        let a = NamedLayoutStore.key(for: "Work")
        let b = NamedLayoutStore.key(for: "work")
        let c = NamedLayoutStore.key(for: " WORK ")
        #expect(a == b)
        #expect(b == c)
        #expect(a == "work")
    }

    /// "`"A/B"`, `"A:B"` and `"A-B"` give one key."
    @Test func slashColonAndHyphenGiveOneKey() {
        let slash = NamedLayoutStore.key(for: "A/B")
        #expect(slash == NamedLayoutStore.key(for: "A:B"))
        #expect(slash == NamedLayoutStore.key(for: "A-B"))
        #expect(slash == "a-b")
    }

    /// "`"Work"` and `"Home"` give different keys."
    @Test func workAndHomeGiveDifferentKeys() {
        #expect(NamedLayoutStore.key(for: "Work") != NamedLayoutStore.key(for: "Home"))
        #expect(NamedLayoutStore.fileName(for: "Work") != NamedLayoutStore.fileName(for: "Home"))
    }

    /// The key "normalises to NFC": a decomposed and a precomposed "Café" give the same bytes,
    /// the precomposed ones. (Swift's `==` treats the two spellings as equal, so bytes are compared.)
    @Test func keyAndFileNameNormaliseToNFC() {
        let decomposed = "Cafe\u{301}"
        let precomposed = "Caf\u{E9}"
        #expect(Array(NamedLayoutStore.key(for: decomposed).utf8) == Array("caf\u{E9}".utf8))
        #expect(Array(NamedLayoutStore.key(for: precomposed).utf8) == Array("caf\u{E9}".utf8))
        #expect(Array(NamedLayoutStore.fileName(for: decomposed).utf8) == Array(precomposed.utf8))
    }

    /// The key "removes leading dots", after trimming.
    @Test func keyAndFileNameRemoveLeadingDots() {
        #expect(NamedLayoutStore.key(for: "..Work") == "work")
        #expect(NamedLayoutStore.key(for: " .Work") == "work")
        #expect(NamedLayoutStore.fileName(for: ".Work") == "Work")
        #expect(NamedLayoutStore.fileName(for: "...Hidden Stuff") == "Hidden Stuff")
    }

    /// The key "cuts to 200 bytes".
    @Test func keyAndFileNameCutTo200Bytes() {
        let long = String(repeating: "A", count: 300)
        let key = NamedLayoutStore.key(for: long)
        #expect(key.utf8.count == 200)
        #expect(key == String(repeating: "a", count: 200))
        let file = NamedLayoutStore.fileName(for: long)
        #expect(file == String(repeating: "A", count: 200))

        let accented = String(repeating: "\u{E9}", count: 150) // 300 bytes in UTF-8
        #expect(NamedLayoutStore.key(for: accented).utf8.count <= 200)
        #expect(NamedLayoutStore.fileName(for: accented).utf8.count <= 200)
    }

    /// "`fileName(for:)` is the same, without the lowercasing."
    @Test func fileNameIsTheKeyWithoutLowercasing() {
        #expect(NamedLayoutStore.fileName(for: " Work ") == "Work")
        #expect(NamedLayoutStore.fileName(for: "A/B") == "A-B")
        #expect(NamedLayoutStore.fileName(for: "A:B") == "A-B")
        let mixed = " Cafe\u{301}/Work: "
        #expect(Array(NamedLayoutStore.fileName(for: mixed).utf8) == Array("Caf\u{E9}-Work-".utf8))
        #expect(Array(NamedLayoutStore.key(for: mixed).utf8) == Array("caf\u{E9}-work-".utf8))
        #expect(NamedLayoutStore.fileName(for: mixed).lowercased() == NamedLayoutStore.key(for: mixed))
    }

    /// "The store finds an existing layout by key": a layout written as "Work" loads as "WORK"
    /// and " work ", and one written as "A/B" loads as "A:B" and "a-b".
    @Test func theStoreFindsAnExistingLayoutByKey() throws {
        try TemporaryRoots.with("01-03-1-bykey") { _ in
            let work = try Self.fixture(name: "Work")
            let ab = try Self.fixture(name: "A/B")
            try NamedLayoutStore.write(work)
            try NamedLayoutStore.write(ab)

            #expect(try NamedLayoutStore.load(name: "WORK") == work)
            #expect(try NamedLayoutStore.load(name: " work ") == work)
            #expect(try NamedLayoutStore.load(name: "A:B") == ab)
            #expect(try NamedLayoutStore.load(name: "a-b") == ab)
            #expect(try NamedLayoutStore.load(name: "A:B").name == "A/B")
        }
    }

    // MARK: - Criterion 5: unreadable files

    /// "A file in `Layouts/` that does not decode ... is listed by `NamedLayoutStore.list()` as
    /// unreadable, with its file name. `load` throws for it and leaves the file in place."
    /// Floor: the readable layout beside it is still listed.
    @Test func aFileThatDoesNotDecodeIsListedUnreadableAndLoadThrows() throws {
        try TemporaryRoots.with("01-03-1-undecodable") { roots in
            try NamedLayoutStore.write(Self.fixture(name: "Work"))
            let broken = Self.layoutsFolder(roots).appendingPathComponent("Broken.json")
            let bytes = Data("{ \"name\": \"Broken\", not json".utf8)
            try bytes.write(to: broken)

            let entries = try NamedLayoutStore.list()

            #expect(Self.unreadable(entries) == ["Broken.json"])
            #expect(Self.readable(entries).map(\.name) == ["Work"])
            #expect(throws: (any Error).self) { try NamedLayoutStore.load(name: "Broken") }
            #expect(Self.fm.fileExists(atPath: broken.path))
            #expect(try Data(contentsOf: broken) == bytes)
        }
    }

    /// "A file in `Layouts/` ... whose `version` is newer than the app knows, is listed by
    /// `NamedLayoutStore.list()` as unreadable, with its file name. `load` throws for it and
    /// leaves the file in place." Control: the same file at the version the store wrote loads.
    @Test func aFileWithANewerVersionIsListedUnreadableAndLoadThrows() throws {
        try TemporaryRoots.with("01-03-1-newer") { roots in
            let future = try Self.fixture(name: "Future")
            try NamedLayoutStore.write(future)
            let url = Self.file(for: "Future", roots)
            // Control: before its version is raised, the file loads and is listed as readable.
            #expect(try NamedLayoutStore.load(name: "Future") == future)
            #expect(Self.unreadable(try NamedLayoutStore.list()).isEmpty)

            var object = try #require(try JSONSerialization.jsonObject(with: Data(contentsOf: url)) as? [String: Any])
            let version = try #require(object["version"] as? Int)
            object["version"] = version + 1
            let bytes = try JSONSerialization.data(withJSONObject: object, options: [.sortedKeys])
            try bytes.write(to: url)

            let entries = try NamedLayoutStore.list()

            #expect(Self.unreadable(entries) == [url.lastPathComponent])
            #expect(Self.readable(entries).isEmpty)
            #expect(throws: (any Error).self) { try NamedLayoutStore.load(name: "Future") }
            #expect(Self.fm.fileExists(atPath: url.path))
            #expect(try Data(contentsOf: url) == bytes)
        }
    }

    // MARK: - Criterion 6: backups

    /// "Backups are stored in `Layouts/Backups/` and listed by `NamedLayoutStore.backups()`,
    /// newest first by `savedAt`." The names and the order the files were written in both give a
    /// different order from `savedAt`, so only a sort by `savedAt` passes.
    @Test func backupsAreListedNewestFirstBySavedAt() throws {
        try TemporaryRoots.with("01-03-1-backups") { roots in
            let oldest = try Self.fixture(name: "Before load 1", at: Self.now)
            let middle = try Self.fixture(name: "Before load 3", at: Self.now.addingTimeInterval(3600))
            let newest = try Self.fixture(name: "Before load 2", at: Self.now.addingTimeInterval(7200))
            try Self.putBackup(newest, roots)
            try Self.putBackup(oldest, roots)
            try Self.putBackup(middle, roots)
            #expect(try Self.listing(Self.backupsFolder(roots)).count == 3)

            let backups = try NamedLayoutStore.backups()

            #expect(backups.map(\.name) == ["Before load 2", "Before load 3", "Before load 1"])
            #expect(backups.map(\.savedAt) == [newest.savedAt, middle.savedAt, oldest.savedAt])
            #expect(backups.first == newest)
        }
    }

    /// "`list()` does not include them": with two layouts in `Layouts/` and three backups in
    /// `Layouts/Backups/`, `list()` gives exactly the two layouts and no unreadable entry.
    @Test func listDoesNotIncludeBackups() throws {
        try TemporaryRoots.with("01-03-1-list-nobackups") { roots in
            try Self.putBackup(Self.fixture(name: "Before load 1", at: Self.now), roots)
            try Self.putBackup(Self.fixture(name: "Before load 2", at: Self.now.addingTimeInterval(60)), roots)
            try Self.putBackup(Self.fixture(name: "Before load 3", at: Self.now.addingTimeInterval(120)), roots)
            try NamedLayoutStore.write(Self.fixture(name: "Work"))
            try NamedLayoutStore.write(Self.fixture(name: "Home"))

            let entries = try NamedLayoutStore.list()

            #expect(entries.count == 2)
            #expect(Set(Self.readable(entries).map(\.name)) == ["Work", "Home"])
            #expect(Self.unreadable(entries).isEmpty)
            #expect(try NamedLayoutStore.backups().count == 3)
        }
    }
}
