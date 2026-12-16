import Foundation
import Testing
@testable import stagekeeper

/// 01-05 Story 4: the "Last loaded" line of the Layouts submenu (FR20).
@Suite struct LastLoadedStory4Tests {
    private typealias F = Story3Fixture
    private static let first = F.deskActive, second = F.deskPending

    private static func label(_ working: [String: Layout], applied: Set<String> = [first, second]) throws -> String {
        LayoutsMenu.lastLoadedLabel(name: "Work", named: try F.loadedLayout().desktops, working: working, applied: applied)
    }

    /// Changes the named layout's desktops as `change` says.
    private static func changed(_ change: (inout [String: Layout]) -> Void) throws -> [String: Layout] {
        var layouts = try F.loadedLayout().desktops
        change(&layouts)
        return layouts
    }

    // MARK: The comparison

    static let ignored: [(String, (inout Layout) -> Void)] = [
        ("frames", { $0.stages[0].windows[0].frame = SavedRect(CGRect(x: 9, y: 9, width: 9, height: 9)) }),
        ("stage order", { $0.stages.reverse() }),
        ("unlabelled stages", { $0.stages.append(SavedStage(id: UUID(), label: nil, color: nil, current: false, windows: [F.window("Extra")])) }),
        ("window titles", { $0.stages[0].windows[0].title = "Other" }),
        ("window IDs", { $0.stages[0].windows[0].windowID = 77 }),
        ("boot time", { $0.bootTime = F.loadTime }),
        ("savedAt", { $0.savedAt = F.loadTime }),
        ("current", { for i in $0.stages.indices { $0.stages[i].current.toggle() } }),
    ]

    @Test(arguments: ignored.indices) func anIgnoredFieldGivesThePlainLabel(_ index: Int) throws {
        let (field, change) = Self.ignored[index]
        let working = try Self.changed { change(&$0[Self.first]!) }
        #expect(try working != F.loadedLayout().desktops, "\(field)")
        #expect(try Self.label(working) == "Last loaded: Work", "\(field)")
    }

    @Test func everyIgnoredFieldTogetherGivesThePlainLabel() throws {
        let working = try Self.changed { layouts in for (_, change) in Self.ignored { change(&layouts[Self.first]!) } }
        #expect(try Self.label(working) == "Last loaded: Work")
    }

    static let compared: [(String, (inout Layout) -> Void)] = [
        ("label", { $0.stages[0].label = "Other" }),
        ("colour", { $0.stages[0].color = "#123456" }),
        ("ID", { $0.stages[0].id = UUID() }),
        ("window app", { $0.stages[0].windows[0].bundleID = "com.example.Other" }),
        ("window added", { $0.stages[0].windows.append(F.window("Extra")) }),
        ("second window of an app", { $0.stages[0].windows.append($0.stages[0].windows[0]) }),
        ("last window closed", { $0.stages[0].closed = true }),
        ("window moved", { $0.stages[1].windows.append($0.stages[0].windows.removeFirst()) }),
        ("window gone", { $0.stages[0].windows = [] }),
        ("stage gone", { $0.stages.removeFirst() }),
        ("stage labelled", { $0.stages.append(SavedStage(id: UUID(), label: "New", color: nil, current: false, windows: [])) }),
    ]

    @Test(arguments: compared.indices) func aComparedFieldGivesChanged(_ index: Int) throws {
        let (field, change) = Self.compared[index]
        #expect(try Self.label(Self.changed { change(&$0[Self.first]!) }) == "Last loaded: Work (changed)", "\(field)")
    }

    @Test func aLabelRenamedOnTheSecondDesktopGivesChanged() throws {
        #expect(try Self.label(Self.changed { $0[Self.second]!.stages[0].label = "House" }) == "Last loaded: Work (changed)")
    }

    @Test func aDesktopNotAppliedIsNotCompared() throws {
        let working = try Self.changed { $0[Self.second]!.stages[0].label = "House"; $0[F.deskGone] = nil }
        #expect(try Self.label(working, applied: [Self.first]) == "Last loaded: Work")
    }

    /// A stage closed in both is the same, whatever windows it had.
    @Test func aStageClosedInBothIsUnchanged() throws {
        let named = try Self.changed { $0[Self.first]!.stages[0].closed = true }
        var working = named
        working[Self.first]!.stages[0].windows = []
        #expect(LayoutsMenu.lastLoadedLabel(name: "Work", named: named, working: working, applied: [Self.first]) == "Last loaded: Work")
    }

    /// The bookmarked window is in another stage, as after a stage switch; then a second window too.
    @Test func aBookmarkedWindowInAnotherStageIsUnchanged() throws {
        let app = try #require(F.loadedLayout().desktops[Self.first]?.stages[0].windows.first).bundleID
        var named = try F.loadedLayout().desktops
        named[Self.first]!.stages[0].windows.append(named[Self.first]!.stages[0].windows[0])
        var working = named
        func label(_ bookmarked: [String: [String: Int]]) -> String {
            LayoutsMenu.lastLoadedLabel(name: "Work", named: named, working: working, applied: [Self.first], bookmarked: bookmarked)
        }
        working[Self.first]!.stages[1].windows.append(working[Self.first]!.stages[0].windows.removeFirst())
        #expect(label([Self.first: [app: 1]]) == "Last loaded: Work")
        #expect(label([Self.second: [app: 1]]) == "Last loaded: Work (changed)")
        #expect(label([Self.first: ["com.example.Other": 1]]) == "Last loaded: Work (changed)")
        working[Self.first]!.stages[1].windows.append(working[Self.first]!.stages[0].windows.removeFirst())
        #expect(label([Self.first: [app: 1]]) == "Last loaded: Work (changed)")
        #expect(label([Self.first: [app: 2]]) == "Last loaded: Work")
    }

    /// The first desktop with an unlabelled stage, the app of its first stage bookmarked.
    private static func bookmarkedLabel(_ change: (inout [SavedStage]) -> Void) throws -> String {
        let named = try changed {
            $0[first]!.stages.append(SavedStage(id: UUID(), label: nil, color: nil, current: false, windows: [$0[first]!.stages[0].windows[0]]))
        }
        var working = named
        change(&working[first]!.stages)
        let app = named[first]!.stages[0].windows[0].bundleID
        return LayoutsMenu.lastLoadedLabel(name: "Work", named: named, working: working, applied: [first], bookmarked: [first: [app: 1]])
    }

    @Test func aBookmarkedWindowCarriedToAnUnlabelledStageIsUnchanged() throws {
        #expect(try Self.bookmarkedLabel { $0[3].windows.append($0[0].windows.removeFirst()) } == "Last loaded: Work")
    }

    @Test func aBookmarkedWindowCarriedFromAnUnlabelledStageIsUnchanged() throws {
        #expect(try Self.bookmarkedLabel { $0[1].windows.append($0[3].windows.removeFirst()) } == "Last loaded: Work")
    }

    @Test func aWindowOpenedInABookmarkedAppGivesChanged() throws {
        #expect(try Self.bookmarkedLabel { $0[1].windows.append($0[0].windows[0]) } == "Last loaded: Work (changed)")
    }

    @Test func aWindowClosedInABookmarkedAppGivesChanged() throws {
        #expect(try Self.bookmarkedLabel { $0[0].closed = true } == "Last loaded: Work (changed)")
    }

    // MARK: The stored name

    private static func line() throws -> String? {
        LayoutsMenu.lastLoadedLabel(layouts: try NamedLayoutStore.list(), backups: try NamedLayoutStore.backups())
    }

    /// Loads `name` as the app does: the files, then the pending loads.
    private static func load(_ name: String, at seconds: Double = 0) throws {
        try PendingLoadStore.replace(with: LayoutLoader.load(name: name, plan: F.plan, now: F.loadTime + seconds))
    }

    private static func relabel(_ desk: String) throws {
        var working = try #require(LayoutStore.load(desk))
        working.stages[0].label = "House"
        try F.writeWorking(working, desk: desk)
    }

    private static func withWork(_ body: () throws -> Void) throws {
        try TemporaryRoots.with("last-loaded") { _ in
            try F.seedOriginal()
            try NamedLayoutStore.save(F.loadedLayout(), replace: false)
            try body()
        }
    }

    @Test func theNameIsKeptInTheStateFile() throws {
        try Self.withWork {
            #expect(try Self.line() == nil)
            try Self.load("work")
            let state = try F.readState()
            #expect(state.lastLoaded?.name == "Work")
            #expect(state.lastLoaded.map { Set($0.desktops.keys) } == [Self.first, Self.second])
            #expect(state.originalWallpapers == F.originalWallpapers)
            #expect(try Self.line() == "Last loaded: Work")
            try Self.relabel(Self.first)
            #expect(try Self.line() == "Last loaded: Work (changed)")
        }
    }

    @Test func afterLoadingABackupItNamesTheBackup() throws {
        try Self.withWork {
            try Self.load("Work")
            let backup = try #require(NamedLayoutStore.backups().first).name
            #expect(backup.hasPrefix("Before load 2026-12-"))
            try Self.load(backup, at: 1)
            #expect(try Self.line() == "Last loaded: \(backup)")
        }
    }

    /// Each load deletes all but the newest three backups, the one just loaded included.
    @Test func theOldestBackupIsStillNamedOnceItsFileIsGone() throws {
        try Self.withWork {
            for second in 0..<3 { try Self.load("Work", at: Double(second)) }
            let oldest = try #require(NamedLayoutStore.backups().last).name
            try Self.load(oldest, at: 3)
            #expect(try !NamedLayoutStore.backups().map(\.name).contains(oldest))
            #expect(try Self.line() == "Last loaded: \(oldest)")
            try Self.relabel(Self.first)
            #expect(try Self.line() == "Last loaded: \(oldest) (changed)")
        }
    }

    @Test func aWaitingDesktopIsComparedOnceItIsSetUp() throws {
        try Self.withWork {
            try Self.load("Work")
            try Self.relabel(Self.second)
            #expect(try Self.line() == "Last loaded: Work")
            try PendingLoadStore.remove(desktop: Self.second)
            #expect(try Self.line() == "Last loaded: Work (changed)")
        }
    }

    /// The layout bookmarks an Xcode window on the first desktop. Moving it to another stage is
    /// no change, with the layout's file there or gone, or with the bookmark removed since.
    @Test func aBookmarkOfTheLayoutIsFollowed() throws {
        try Self.withWork {
            try Self.load("Work")
            var working = try #require(LayoutStore.load(Self.first))
            working.stages[1].windows.append(working.stages[0].windows.removeFirst())
            try F.writeWorking(working, desk: Self.first)
            #expect(try Self.line() == "Last loaded: Work")
            try AgentState.update { $0.pins = [] }
            #expect(try Self.line() == "Last loaded: Work")
            try NamedLayoutStore.delete("Work")
            #expect(try Self.line() == "Last loaded: Work")
        }
    }

    /// The layout has no bookmark for this window.
    @Test func aBookmarkAddedSinceTheLoadIsFollowed() throws {
        try Self.withWork {
            try Self.load("Work")
            var working = try #require(LayoutStore.load(Self.first))
            working.stages[0].windows.append(working.stages[1].windows.removeFirst())
            try F.writeWorking(working, desk: Self.first)
            #expect(try Self.line() == "Last loaded: Work (changed)")
            try AgentState.update { $0.pins?.append(try F.pin("Mail", title: "Inbox", desktop: Self.first, id: 9)) }
            #expect(try Self.line() == "Last loaded: Work")
        }
    }

    @Test func aCancelledDesktopIsNotCompared() throws {
        try Self.withWork {
            try Self.load("Work")
            try PendingLoadStore.cancel(desktop: Self.second)
            #expect(try LayoutStore.load(Self.second)?.stages.first?.label == "Web")
            #expect(try Self.line() == "Last loaded: Work")
        }
    }

    /// Saving again under the same name makes the stored layout the one in use.
    @Test func savingOverTheLayoutMakesItPlainAgain() throws {
        try Self.withWork {
            try Self.load("Work")
            try Self.relabel(Self.first)
            var named = try F.loadedLayout()
            named.desktops[Self.first] = LayoutStore.load(Self.first)
            try NamedLayoutStore.save(named, replace: true)
            #expect(try Self.line() == "Last loaded: Work")
        }
    }

    /// Names that differ only in case, outer spaces, or `/` and `:` are one layout, and so are ones
    /// the disk takes for one file.
    @Test(arguments: [("Work", " work"), ("A/B", "a:b"), ("Straße", "Strasse")])
    func savingOverItInAnotherSpellingMakesItPlainAgain(_ loaded: String, _ typed: String) throws {
        try Self.withWork {
            try NamedLayoutStore.save(F.loadedLayout(name: loaded), replace: true)
            try Self.load(loaded)
            try Self.relabel(Self.first)
            var named = try F.loadedLayout(name: typed)
            named.desktops[Self.first] = LayoutStore.load(Self.first)
            try NamedLayoutStore.save(named, replace: true)
            let stored = typed.trimmingCharacters(in: .whitespaces)
            #expect(try Self.line() == "Last loaded: \(stored)")
            try NamedLayoutStore.rename(from: stored, to: "Job")
            #expect(try Self.line() == "Last loaded: Job")
        }
    }

    /// With the name in `state.json` still in the old spelling, the stored layout is found.
    @Test func aStoredLayoutIsFoundWhateverTheSpelling() throws {
        try Self.withWork {
            try Self.load("Work")
            try NamedLayoutStore.delete("Work")
            try Self.relabel(Self.first)
            var named = try F.loadedLayout(name: "work")
            named.desktops[Self.first] = LayoutStore.load(Self.first)
            try NamedLayoutStore.save(named, replace: false)
            #expect(try Self.line() == "Last loaded: work")
        }
    }

    @Test func aRenameIsFollowedAndAnotherLayoutsIsNot() throws {
        try Self.withWork {
            try NamedLayoutStore.save(F.loadedLayout(name: "Home"), replace: false)
            try Self.load("Work")
            try NamedLayoutStore.rename(from: "Home", to: "House")
            #expect(try Self.line() == "Last loaded: Work")
            try NamedLayoutStore.rename(from: "Work", to: "Job")
            #expect(try Self.line() == "Last loaded: Job")
        }
    }
}
