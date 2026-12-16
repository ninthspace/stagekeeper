import AppKit
import Foundation
import Testing
@testable import stagekeeper

/// Epic 01-05 Story 1, "Layouts submenu and load confirmation" (FR18, FR4).
@Suite struct LayoutsMenuStory1Tests {
    private static func named(_ name: String, at seconds: Double = 0) -> NamedLayout {
        NamedLayout.make(name: name, layouts: [:], settings: Settings(), pins: [],
                         now: Date(timeIntervalSince1970: 1_796_688_000 + seconds))
    }

    // MARK: Confirmation

    static let phrases = ["replaces", "the stages on the desktops in the layout", "the palette", "all shortcuts",
                          "the bookmarks", "the Dock apps", "Undo Last Load brings them back"]

    @Test(arguments: phrases) func theConfirmationSaysWhatIsReplacedAndHowToUndoIt(_ phrase: String) {
        #expect(LayoutsMenu.confirmation(for: "Work").contains(phrase))
        #expect(LayoutsMenu.confirmation(for: "Before load 2026-12-16 10.04.02").contains(phrase))
    }

    @Test(arguments: ["Work", "Before load 2026-12-16 10.04.02"]) func theConfirmationNamesTheLayout(_ name: String) {
        #expect(LayoutsMenu.confirmation(for: name).contains("\"\(name)\""))
    }

    // MARK: Items

    /// Every kind of line, with each list passed out of order.
    @Test func theItemsComeInOrder() {
        let items = LayoutsMenu.items(
            lastLoaded: "Last loaded: Work (changed)",
            layouts: [.unreadable(fileName: "Broken.json"), .readable(Self.named("work")), .readable(Self.named("Home"))],
            backups: [Self.named("Before load B", at: 20), Self.named("Before load C", at: 30), Self.named("Before load A", at: 10)],
            pending: ["gone": "Work", "ten": "Work", "two": "Home"],
            numbers: ["one": 1, "two": 2, "ten": 10])
        #expect(items.map(\.title) == [
            "Last loaded: Work (changed)",
            "Save Layout As…",
            "Home", "work", "Broken.json (unreadable)",
            "Undo Last Load", "Before load B", "Before load A",
            "Desktop 2: Home applies when you go there", "Desktop 10: Work applies when you go there", "Removed desktop: Work",
        ])
        #expect(items.map(\.action) == [
            nil, .saveAs, .load("Home"), .load("work"), nil,
            .load("Before load C"), .load("Before load B"), .load("Before load A"), nil, nil, nil,
        ])
        #expect(items.map(\.enabled) == [false, true, true, true, false, true, true, true, true, true, true])
        #expect(items.suffix(3).map { $0.children.map(\.title) } == [["Cancel"], ["Cancel"], ["Cancel"]])
        #expect(items.suffix(3).map { $0.children.map(\.action) } == [
            [.cancelPending("two")], [.cancelPending("ten")], [.cancelPending("gone")],
        ])
    }

    @Test func theNewestBackupIsTheUndoInWhateverOrderTheyCome() {
        let backups = [Self.named("Before load A", at: 10), Self.named("Before load C", at: 30), Self.named("Before load B", at: 20)]
        for order in [backups, backups.reversed(), [backups[1], backups[0], backups[2]]] {
            let items = LayoutsMenu.items(lastLoaded: nil, layouts: [], backups: order, pending: [:], numbers: [:])
            #expect(items.filter { $0.section == .backups }.map(\.action)
                == [.load("Before load C"), .load("Before load B"), .load("Before load A")])
        }
    }

    /// `writeBackup` adds " 2" to the later of two backups made in the same second.
    @Test func ofTwoBackupsInOneSecondTheLaterIsTheUndo() {
        let items = LayoutsMenu.items(lastLoaded: nil, layouts: [], backups: [Self.named("Before load A"), Self.named("Before load A 2")],
                                      pending: [:], numbers: [:])
        #expect(items.first { $0.title == "Undo Last Load" }?.action == .load("Before load A 2"))
    }

    @Test func withNothingSavedTheMenuSaysSoAndUndoIsDisabled() {
        let items = LayoutsMenu.items(lastLoaded: nil, layouts: [], backups: [], pending: [:], numbers: ["one": 1])
        #expect(items.map(\.title) == ["Save Layout As…", "No saved layouts", "Undo Last Load"])
        #expect(items.map(\.enabled) == [true, false, false])
    }

    // MARK: Refusals

    /// The error the store throws for a save under `name`, with a layout called "Work" stored.
    private static func storeError(_ name: String) throws -> Error {
        try TemporaryRoots.with { _ in
            try NamedLayoutStore.write(named("Work"))
            do { try NamedLayoutStore.checkSave(name, replace: false) } catch { return error }
            throw StageError.other("\(name) was accepted")
        }
    }

    @Test func eachRefusalIsOneSentenceOfItsOwn() throws {
        #expect(LayoutsMenu.refusal(for: try Self.storeError(" WORK ")) == "A layout called “Work” already exists.")
        for name in ["", "  ", "..."] {
            #expect(LayoutsMenu.refusal(for: try Self.storeError(name)) == "A layout name cannot be empty or only dots.")
        }
        #expect(LayoutsMenu.refusal(for: try Self.storeError("before load x"))
            == "Names starting “Before load” are kept for the backups made before each load.")
    }
}

/// What the submenu's actions rely on: loading a backup by its name, and cancelling a pending load.
@Suite struct LayoutsMenuActionsStory1Tests {
    private typealias F = Story3Fixture

    @Test func aBackupLoadsByItsName() throws {
        try TemporaryRoots.with { _ in
            try F.seedOriginal()
            try NamedLayoutStore.write(try F.loadedLayout())
            try LayoutLoader.load(name: "Work", plan: F.plan, now: F.loadTime)
            let backup = try #require(try NamedLayoutStore.backups().first)
            #expect(try NamedLayoutStore.load(name: backup.name) == backup)
            try LayoutLoader.load(name: backup.name, plan: F.plan, now: F.loadTime.addingTimeInterval(60))
            #expect(F.fields(try F.readWorking(F.deskActive)) == F.fields(F.originalLayouts()[F.deskActive]))
            #expect(try F.readSettings() == F.originalSettings())
        }
    }

    @Test func cancellingPutsBackThatDesktopsStagesAndNoOthers() throws {
        try TemporaryRoots.with { _ in
            try F.seedOriginal()
            let loaded = try F.loadedLayout()
            try NamedLayoutStore.write(loaded)
            try PendingLoadStore.replace(with: try LayoutLoader.load(name: "Work", plan: F.plan, now: F.loadTime).deferringRestore())
            #expect(F.fields(try F.readWorking(F.deskPending)) == F.fields(loaded.desktops[F.deskPending]))

            try PendingLoadStore.cancel(desktop: F.deskPending)
            let back = try F.readWorking(F.deskPending)
            #expect(back?.stages == F.originalLayouts()[F.deskPending]?.stages)
            #expect(back?.bootTime == F.before)
            #expect(PendingLoadStore.entries().keys.sorted() == [F.deskActive])
            #expect(F.fields(try F.readWorking(F.deskActive)) == F.fields(loaded.desktops[F.deskActive]))
        }
    }

    /// The first load was never set up on the desktop, so its stages are not what is there.
    @Test func cancellingAfterASecondLoadPutsBackWhatWasThereBeforeTheFirst() throws {
        try TemporaryRoots.with { _ in
            try F.seedOriginal()
            try NamedLayoutStore.write(try F.loadedLayout())
            try NamedLayoutStore.write(try F.loadedLayout(name: "Again"))
            try PendingLoadStore.replace(with: try LayoutLoader.load(name: "Work", plan: F.plan, now: F.loadTime))
            try PendingLoadStore.replace(with: try LayoutLoader.load(name: "Again", plan: F.plan, now: F.loadTime.addingTimeInterval(60)))
            try PendingLoadStore.cancel(desktop: F.deskPending)
            #expect(try F.readWorking(F.deskPending)?.stages == F.originalLayouts()[F.deskPending]?.stages)
        }
    }

    /// The second load leaves the active desktop before it is set up, so it stores its plan twice.
    @Test func aDeferredSecondLoadStillKeepsWhatWasThereBeforeTheFirst() throws {
        try TemporaryRoots.with { _ in
            try F.seedOriginal()
            try NamedLayoutStore.write(try F.loadedLayout())
            try NamedLayoutStore.write(try F.loadedLayout(name: "Again"))
            try PendingLoadStore.replace(with: try LayoutLoader.load(name: "Work", plan: F.plan, now: F.loadTime))
            let second = try LayoutLoader.load(name: "Again", plan: F.plan, now: F.loadTime.addingTimeInterval(60))
            try PendingLoadStore.replace(with: second)
            try PendingLoadStore.replace(with: second.deferringRestore())
            #expect(PendingLoadStore.entry(for: F.deskPending)?.replaced?.stages == F.originalLayouts()[F.deskPending]?.stages)
        }
    }

    /// Settings edits the loaded stages, which were never set up; the stages there are the old ones.
    @Test func afterAnEditInSettingsCancellingStillPutsBackWhatWasThere() throws {
        try TemporaryRoots.with { _ in
            try F.seedOriginal()
            try NamedLayoutStore.write(try F.loadedLayout())
            try NamedLayoutStore.write(try F.loadedLayout(name: "Again"))
            try PendingLoadStore.replace(with: try LayoutLoader.load(name: "Work", plan: F.plan, now: F.loadTime))
            try Actions.setLabel(of: F.idHome, "Renamed")
            #expect(try F.readWorking(F.deskPending)?.stages.map(\.label) == ["Renamed"])
            try PendingLoadStore.replace(with: try LayoutLoader.load(name: "Again", plan: F.plan, now: F.loadTime.addingTimeInterval(60)))
            try Actions.setLabel(of: F.idHome, "Renamed")
            try PendingLoadStore.cancel(desktop: F.deskPending)
            #expect(try F.readWorking(F.deskPending)?.stages == F.originalLayouts()[F.deskPending]?.stages)
        }
    }

    /// A save on the waiting desktop itself (a label, a colour, Save Layout) keeps the labels of the
    /// stages there, and cancelling leaves what it saved.
    @Test func aSaveOnAWaitingDesktopKeepsItsLabelsAndCancellingKeepsTheSave() throws {
        try TemporaryRoots.with { _ in
            try F.seedOriginal()
            try NamedLayoutStore.write(try F.loadedLayout())
            try PendingLoadStore.replace(with: try LayoutLoader.load(name: "Work", plan: F.plan, now: F.loadTime))
            let window = LiveWindow(id: 201, pid: 1, bundleID: "com.example.Safari", appName: "Safari", title: "New page",
                                    frame: CGRect(x: 0, y: 40, width: 800, height: 600), element: AXUIElementCreateSystemWide())
            let snapshot = Snapshot(windows: [201: window], order: [201], current: [201],
                                    stages: [LiveStage(kind: .current, windowIDs: [201], savedID: F.idWeb)])
            try Desktops.acting(as: Desktop(key: F.deskPending, number: 2, spaceID: 2)) {
                _ = try Actions.save(automatic: true, snapshot: snapshot)
            }
            for _ in 0..<2 {
                let stages = try #require(try F.readWorking(F.deskPending)?.stages)
                #expect(stages.map(\.label) == ["Web"])
                #expect(stages.map(\.id) == [F.idWeb])
                #expect(stages.flatMap(\.windows).map(\.title) == ["New page"])
                try PendingLoadStore.cancel(desktop: F.deskPending)
            }
            #expect(PendingLoadStore.entry(for: F.deskPending) == nil)
        }
    }

    /// The desktop waiting for "Work", with a Notes window as its only open stage and "Web", from
    /// before the load, empty.
    private static func waitingWithWebEmpty(_ body: (Snapshot) throws -> Void) throws -> [SavedStage] {
        try F.seedOriginal()
        try NamedLayoutStore.write(try F.loadedLayout())
        try PendingLoadStore.replace(with: try LayoutLoader.load(name: "Work", plan: F.plan, now: F.loadTime))
        let notes = LiveWindow(id: 202, pid: 1, bundleID: "com.example.Notes", appName: "Notes", title: "Notes",
                               frame: CGRect(x: 0, y: 40, width: 800, height: 600), element: AXUIElementCreateSystemWide())
        let snapshot = Snapshot(windows: [202: notes], order: [202], current: [202], stages: [LiveStage(kind: .current, windowIDs: [202])])
        try Desktops.acting(as: Desktop(key: F.deskPending, number: 2, spaceID: 2)) { try body(snapshot) }
        try PendingLoadStore.cancel(desktop: F.deskPending)
        return try #require(try F.readWorking(F.deskPending)?.stages)
    }

    @Test func forgettingAnEmptyStageOfAWaitingDesktopIsForGood() throws {
        try TemporaryRoots.with { _ in
            let stages = try Self.waitingWithWebEmpty { snapshot in
                #expect(throws: Never.self) { try Actions.forget(F.idWeb, snapshot: snapshot) }
                #expect(LayoutStore.load()?.stages.contains { $0.id == F.idWeb } == false)
            }
            #expect(stages.map(\.label) == [nil])
            #expect(stages.flatMap(\.windows).map(\.appName) == ["Notes"])
        }
    }

    @Test func aWindowMovesToAnEmptyStageOfAWaitingDesktop() throws {
        try TemporaryRoots.with { _ in
            let stages = try Self.waitingWithWebEmpty { snapshot in
                #expect(throws: Never.self) { try Actions.moveWindow(202, toEmptyStage: F.idWeb, snapshot: snapshot) }
            }
            #expect(stages.map(\.label) == ["Web"])
            #expect(stages.flatMap(\.windows).map(\.appName) == ["Notes"])
        }
    }

    /// The stages there are the old ones, so a name one of them has moves with its identity.
    @Test func labellingOnAWaitingDesktopWithAnotherStagesNameMovesThatStage() throws {
        try TemporaryRoots.with { _ in
            try F.seedOriginal()
            try NamedLayoutStore.write(try F.loadedLayout())
            try PendingLoadStore.replace(with: try LayoutLoader.load(name: "Work", plan: F.plan, now: F.loadTime))
            func window(_ id: CGWindowID, _ app: String) -> LiveWindow {
                LiveWindow(id: id, pid: 1, bundleID: "com.example.\(app)", appName: app, title: app,
                           frame: CGRect(x: 0, y: 40, width: 800, height: 600), element: AXUIElementCreateSystemWide())
            }
            let snapshot = Snapshot(windows: [201: window(201, "Safari"), 202: window(202, "Notes")], order: [202, 201], current: [202],
                                    stages: [LiveStage(kind: .current, windowIDs: [202]), LiveStage(kind: .other, windowIDs: [201], savedID: F.idWeb)])
            try Desktops.acting(as: Desktop(key: F.deskPending, number: 2, spaceID: 2)) {
                #expect(LayoutStore.load()?.stages.map(\.label) == ["Web"])
                try Actions.labelCurrent("web", snapshot: snapshot)
            }
            let stages = try #require(try F.readWorking(F.deskPending)?.stages)
            #expect(stages.filter { $0.label != nil }.map(\.id) == [F.idWeb])
            #expect(stages.first { $0.label == "Web" }?.windows.map(\.appName) == ["Notes"])
        }
    }

    @Test func aDesktopWaitingForALoadIsNotSaved() {
        let all = [Desktop(key: "A", number: 1, spaceID: 1), Desktop(key: "B", number: 2, spaceID: 2), Desktop(key: "C", number: 3, spaceID: 3)]
        #expect(Actions.desktopsToSave(all, showing: [1, 2], pending: ["B", "C"]).map(\.key) == ["A"])
        #expect(Actions.desktopsToSave(all, showing: [1, 2], pending: []).map(\.key) == ["A", "B"])
    }

    @Test func thePendingFileOfAnEarlierBuildStillReads() throws {
        try TemporaryRoots.with { _ in
            let old = ["B": ["name": "Work"]]
            var object = try #require(try JSONSerialization.jsonObject(with: JSONEncoder().encode(old)) as? [String: [String: Any]])
            let layout = try #require(try F.loadedLayout().desktops[F.deskPending])
            object["B"]?["layout"] = try JSONSerialization.jsonObject(with: F.encoder.encode(layout))
            try JSONSerialization.data(withJSONObject: object).write(to: Paths.pendingLoads)
            #expect(PendingLoadStore.entry(for: "B")?.name == "Work")
            try PendingLoadStore.cancel(desktop: "B")
            #expect(PendingLoadStore.entry(for: "B") == nil)
        }
    }
}
