import Foundation
import Testing
@testable import stagekeeper

/// Acceptance tests for epic 01-04 Story 3, "Applying a load to files and settings" (FR6, FR9,
/// FR14): the loader's file steps, its backups and the bookmarks it writes.
///
/// Shapes these tests build to, where the story leaves them open:
///
/// - `LayoutLoader` has two static functions:
///   - `load(name: String, plan: (NamedLayout) -> LoadPlan, now: Date) throws`. It reads the
///     named layout from `Layouts/` (as `NamedLayoutStore.load(name:)` finds it), makes the plan
///     by passing that layout to `plan`, then calls `applyFiles`. `plan` may also be declared
///     `throws`, and the function may return a value (the plan it applied, for the caller to
///     give `PendingLoadStore.replace`); the tests discard it.
///   - `applyFiles(_ layout: NamedLayout, plan: LoadPlan, now: Date) throws`, which may also
///     return a value; the tests discard it.
/// - A backup is a `NamedLayout` file in `NamedLayoutStore.backupsFolder` (`Layouts/Backups/`),
///   read back through `NamedLayoutStore.backups()`. Its `name` is the backup's name.
///   Its `desktops` hold every desktop's working layout, its `settings` the settings and its
///   `bookmarks` the bookmarks, as they were before the load.
/// - The backup name's time is `now`, written "yyyy-MM-dd HH.mm.ss". The story does not say in
///   which time zone, so this Mac's and UTC are both accepted.
/// - A newest backup is applied by passing it to `applyFiles` with a plan made from it.
///
/// The files the tests read are the stored formats of today's code: `Paths.layout(for:)`,
/// `Paths.settings` and `Paths.state` (see `Story3Fixture`). Every test runs inside
/// `TemporaryRoots.with`.
@Suite struct LayoutLoaderStory3Tests {
    private typealias F = Story3Fixture

    /// Every file under the root, by relative path, with its bytes.
    private static func rootFiles() throws -> [String: Data] { try F.files(under: Paths.root) }

    private static func load(_ name: String, at date: Date = F.loadTime) throws {
        _ = try LayoutLoader.load(name: name, plan: F.plan, now: date)
    }

    private static func apply(_ layout: NamedLayout, at date: Date = F.loadTime) throws {
        _ = try LayoutLoader.applyFiles(layout, plan: F.plan(layout), now: date)
    }

    // MARK: - Criterion 1: load reads the layout first

    /// Criterion 1: "`LayoutLoader.load(name:plan:now:)` reads the named layout and then calls
    /// `applyFiles`. When the named layout cannot be read, it throws and no file under the root
    /// changes." The layout file holds bytes that are not a layout.
    @Test func loadOfAnUnreadableLayoutThrowsAndChangesNoFile() throws {
        try TemporaryRoots.with("01-04-3-unreadable") { _ in
            try F.seedOriginal()
            try Data("{ \"version\": 1, \"name\": \"Work\", \"desktops\": [".utf8)
                .write(to: Paths.layouts.appendingPathComponent("Work.json"))
            let before = try Self.rootFiles()

            #expect(throws: (any Error).self) { try Self.load("Work") }

            #expect(try Self.rootFiles() == before)
        }
    }

    /// Criterion 1: "When the named layout cannot be read, it throws and no file under the root
    /// changes." No layout has the name.
    @Test func loadOfAMissingLayoutThrowsAndChangesNoFile() throws {
        try TemporaryRoots.with("01-04-3-missing") { _ in
            try F.seedOriginal()
            _ = Paths.layouts
            let before = try Self.rootFiles()

            #expect(throws: (any Error).self) { try Self.load("Work") }

            #expect(try Self.rootFiles() == before)
        }
    }

    /// Criterion 1: "Control: the same call with a readable layout changes the working files."
    @Test func loadOfAReadableLayoutChangesTheWorkingFiles() throws {
        try TemporaryRoots.with("01-04-3-readable") { _ in
            try F.seedOriginal()
            let layout = try F.loadedLayout(name: "Work")
            try NamedLayoutStore.save(layout, replace: false)
            let workingBefore = try F.files(under: Paths.desktops)

            #expect(throws: Never.self) { try Self.load("Work") }

            #expect(try F.files(under: Paths.desktops) != workingBefore)
            for desk in [F.deskActive, F.deskPending] {
                let working = try F.readWorking(desk)
                #expect(F.fields(working) == F.fields(layout.desktops[desk]), "working file of \(desk)")
            }
        }
    }

    // MARK: - Criterion 2: what applyFiles writes, and in what order

    /// Criterion 2: "Afterwards: each file holds the layout's values; `originalWallpapers` is
    /// unchanged; `skip` desktops get no working file; desktops not in the layout keep their
    /// working files byte-for-byte." FR6: working files are written "with no boot time and no
    /// window IDs"; FR14: every file is written in one piece, leaving no temporary file.
    @Test func applyFilesLeavesEachFileHoldingTheLayoutsValues() throws {
        try TemporaryRoots.with("01-04-3-values") { roots in
            try F.seedOriginal()
            let outsideBefore = try Data(contentsOf: Paths.layout(for: F.deskOutside))
            let layout = try F.loadedLayout()
            let plan = F.plan(layout)
            #expect(plan.restore == F.deskActive)
            #expect(plan.pending == [F.deskPending])
            #expect(plan.skip == [F.deskGone])

            try Self.apply(layout)

            for desk in [F.deskActive, F.deskPending] {
                let working = try #require(try F.readWorking(desk), "no working file for \(desk)")
                #expect(F.fields(working) == F.fields(layout.desktops[desk]), "working file of \(desk)")
                #expect(working.bootTime == nil)
                #expect(working.stages.flatMap(\.windows).allSatisfy { $0.windowID == nil })
            }
            #expect(try F.readSettings() == layout.settings)
            let state = try F.readState()
            #expect(state.pins == layout.bookmarks)
            #expect(state.originalWallpapers == F.originalWallpapers)
            // FR6: "keeping the rest of state.json".
            #expect(state.manualSavesMigrated == true)

            #expect(!F.fm.fileExists(atPath: Paths.layout(for: F.deskGone).path))
            #expect(try Data(contentsOf: Paths.layout(for: F.deskOutside)) == outsideBefore)
            #expect(try F.temporaryFiles(under: roots.root).isEmpty)
        }
    }

    /// Criterion 2: "1. a backup in `Layouts/Backups/`, named "Before load yyyy-MM-dd HH.mm.ss"
    /// …, holding every desktop's working layout, the settings and the bookmarks". Every desktop
    /// means the one not in the layout too.
    @Test func applyFilesBacksUpEveryDesktopTheSettingsAndTheBookmarks() throws {
        try TemporaryRoots.with("01-04-3-backup") { _ in
            try F.seedOriginal()
            let originalPins = try F.originalPins()

            try Self.apply(try F.loadedLayout())

            #expect(try F.backupFiles().count == 1)
            let backups = try NamedLayoutStore.backups()
            #expect(backups.count == 1)
            let backup = try #require(backups.first)
            #expect(F.backupNames(for: F.loadTime).contains(backup.name), "backup named \"\(backup.name)\"")
            #expect(Set(backup.desktops.keys) == F.existing)
            for (desk, original) in F.originalLayouts() {
                #expect(F.fields(backup.desktops[desk]) == F.fields(original), "backup of \(desk)")
            }
            #expect(backup.settings == F.originalSettings())
            #expect(F.fields(backup.bookmarks) == F.fields(originalPins))
        }
    }

    /// Criterion 2: "writes in this order: 1. a backup …; 2. the working file of each `restore`
    /// and `pending` desktop, from the layout; 3. `settings.json`; 4. `pins` in `state.json`."
    /// The order is read from the files' modification times, to the nanosecond.
    @Test func applyFilesWritesBackupThenWorkingFilesThenSettingsThenState() throws {
        try TemporaryRoots.with("01-04-3-order") { _ in
            try F.seedOriginal()

            try Self.apply(try F.loadedLayout())

            let backup = try #require(try F.backupFiles().first)
            let backupTime = F.modified(backup)
            let working = [F.deskActive, F.deskPending].map { F.modified(Paths.layout(for: $0)) }
            let settingsTime = F.modified(Paths.settings)
            let stateTime = F.modified(Paths.state)
            for time in working {
                #expect(backupTime < time, "backup written after a working file")
                #expect(time < settingsTime, "working file written after settings.json")
            }
            #expect(settingsTime < stateTime, "settings.json written after state.json")
        }
    }

    /// Criterion 2: the backup is named "Before load yyyy-MM-dd HH.mm.ss" "(with " 2", " 3"
    /// added when the name exists)". Three loads in the same second.
    @Test func backupNamesTakeASuffixWhenTheNameExists() throws {
        try TemporaryRoots.with("01-04-3-suffix") { _ in
            try F.seedOriginal()
            let layout = try F.loadedLayout()

            try Self.apply(layout)
            let first = try #require(try NamedLayoutStore.backups().first?.name)
            #expect(F.backupNames(for: F.loadTime).contains(first))
            try Self.apply(layout)
            try Self.apply(layout)

            let names = try NamedLayoutStore.backups().map(\.name)
            #expect(names.count == 3)
            #expect(Set(names) == [first, "\(first) 2", "\(first) 3"])
        }
    }

    // MARK: - Criterion 3: a failed backup changes nothing

    /// Criterion 3: "When the backup write fails (the backups folder read-only), no working file,
    /// `settings.json` or `state.json` changes."
    @Test func aFailedBackupWriteChangesNoOtherFile() throws {
        try TemporaryRoots.with("01-04-3-backup-fails") { _ in
            try F.seedOriginal()
            let folder = NamedLayoutStore.backupsFolder
            try F.fm.setAttributes([.posixPermissions: 0o555], ofItemAtPath: folder.path)
            defer { try? F.fm.setAttributes([.posixPermissions: 0o755], ofItemAtPath: folder.path) }
            let before = try Self.rootFiles()
            let layout = try F.loadedLayout()

            _ = try? LayoutLoader.applyFiles(layout, plan: F.plan(layout), now: F.loadTime)

            let after = try Self.rootFiles()
            #expect(try F.backupFiles().isEmpty)
            for desk in [F.deskActive, F.deskPending, F.deskOutside, F.deskGone] {
                let path = "/Desktops/\(desk).json"
                #expect(after[path] == before[path], "working file of \(desk) changed")
            }
            #expect(after["/settings.json"] == before["/settings.json"])
            #expect(after["/state.json"] == before["/state.json"])
            #expect(after == before)
        }
    }

    // MARK: - Criterion 4: the newest backup undoes the load

    /// Criterion 4: "Applying the newest backup brings back what was there before the first load.
    /// "Brings back" means equal on decoded values: stages, with ID, label, colour, current and
    /// closed; each window's app, title and frame; the settings; each bookmark's app, title and
    /// desktop. Window IDs, boot times and `savedAt` are not compared."
    @Test func applyingTheNewestBackupBringsBackWhatWasThere() throws {
        try TemporaryRoots.with("01-04-3-undo") { _ in
            try F.seedOriginal()
            let originalPins = try F.originalPins()
            let layout = try F.loadedLayout()
            try Self.apply(layout)
            // The load changed what the backup must bring back.
            #expect(F.fields(try F.readWorking(F.deskActive)) != F.fields(F.originalLayouts()[F.deskActive]))
            #expect(try F.readSettings() != F.originalSettings())

            let newest = try #require(try NamedLayoutStore.backups().first)
            try Self.apply(newest, at: F.loadTime.addingTimeInterval(60))

            for (desk, original) in F.originalLayouts() {
                #expect(F.fields(try F.readWorking(desk)) == F.fields(original), "working file of \(desk)")
            }
            #expect(try F.readSettings() == F.originalSettings())
            let state = try F.readState()
            #expect(F.fields(state.pins) == F.fields(originalPins))
            #expect(state.originalWallpapers == F.originalWallpapers)
        }
    }

    // MARK: - Criterion 5: rotation

    /// Criterion 5: "After loads at four different times, the backups left are exactly those of
    /// loads 2, 3 and 4."
    @Test func afterFourLoadsTheBackupsOfLoadsTwoToFourAreLeft() throws {
        try TemporaryRoots.with("01-04-3-rotation") { _ in
            try F.seedOriginal()
            let layout = try F.loadedLayout()
            let times = (0..<4).map { F.loadTime.addingTimeInterval(Double($0) * 3_661) }
            for time in times { try Self.apply(layout, at: time) }

            let names = try NamedLayoutStore.backups().map(\.name)
            #expect(names.count == 3)
            #expect(try F.backupFiles().count == 3)
            #expect(!names.contains { F.backupNames(for: times[0]).contains($0) }, "load 1's backup was kept")
            for (index, time) in times.enumerated().dropFirst() {
                let matching = names.filter { F.backupNames(for: time).contains($0) }
                #expect(matching.count == 1, "load \(index + 1)'s backup: \(names)")
            }
        }
    }

    // MARK: - Criterion 6: loaded bookmarks

    private static let noWindows = Snapshot(windows: [:], order: [], current: [], stages: [])

    /// Criterion 6: "Loaded bookmarks have `bootTime == .distantPast`. On a temporary root,
    /// inside `Desktops.acting(as:)`, `Pins.resolve` with no matching window keeps them."
    @Test func loadedBookmarksHaveNoBootTimeAndAreKeptWithNoWindow() throws {
        try TemporaryRoots.with("01-04-3-bookmarks") { _ in
            try F.seedOriginal()
            let layout = try F.loadedLayout()
            try Self.apply(layout)

            let loaded = try #require(try F.readState().pins)
            #expect(loaded.count == layout.bookmarks.count)
            #expect(loaded.allSatisfy { $0.bootTime == .distantPast })

            for (number, desk) in [F.deskActive, F.deskPending].enumerated() {
                Desktops.acting(as: Desktop(key: desk, number: number + 1, spaceID: 0)) {
                    _ = Pins.resolve(Self.noWindows)
                }
            }

            let after = try #require(try F.readState().pins)
            #expect(F.fields(after) == F.fields(layout.bookmarks))
            #expect(after.contains { $0.desktop == F.deskActive && $0.title == "StageKeeper" })
            #expect(after.contains { $0.desktop == F.deskPending && $0.title == "Album" })
        }
    }

    /// Criterion 6: "Control: a bookmark with this boot's time and no window is dropped." The
    /// same `Pins.resolve` call as above, as the same desktop, on a bookmark from this boot.
    @Test func aBookmarkFromThisBootWithNoWindowIsDropped() throws {
        try TemporaryRoots.with("01-04-3-bookmark-control") { _ in
            let thisBoot = try F.pin("Xcode", title: "StageKeeper", desktop: F.deskActive, id: 77, boot: System.bootTime)
            try F.writeState(pins: [thisBoot], wallpapers: F.originalWallpapers, migrated: true)

            Desktops.acting(as: Desktop(key: F.deskActive, number: 1, spaceID: 0)) {
                _ = Pins.resolve(Self.noWindows, existing: [1])
            }

            #expect(try F.readState().pins ?? [] == [])
        }
    }
}
