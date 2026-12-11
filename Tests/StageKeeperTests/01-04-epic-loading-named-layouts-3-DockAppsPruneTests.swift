import AppKit
import Foundation
import Testing
@testable import stagekeeper

/// Acceptance tests for epic 01-04 Story 3, "Applying a load to files and settings" (FR9): the
/// Dock apps after a load.
///
/// Shapes these tests build to, where the story leaves them open:
///
/// - `DockApps.prune(keeping: Set<UUID>)`, non-throwing, removes from `Paths.dockApps` each app
///   whose stage ID is not in the set. The test computes the set as the story states it: the
///   IDs of the labelled stages in every desktop's working file after the load, read through
///   `LayoutStore.loadAll()`. The test calls `prune` and then `DockApps.sync()`, the order the
///   load runs them in.
/// - The load is `LayoutLoader.applyFiles(_:plan:now:)` (see the loader tests' header).
/// - An app's stage ID is the `StageKeeperStageID` key of its `Contents/Info.plist`, as
///   `DockApps` writes it today.
///
/// `DockApps` runs `NSWorkspace.setIcon` on the apps in the temporary Dock folder.
@Suite struct DockAppsPruneStory3Tests {
    private typealias F = Story3Fixture

    private static let oldWork = UUID(uuidString: "C0000000-3333-0000-0000-000000000001")!
    private static let oldArchive = UUID(uuidString: "C0000000-3333-0000-0000-000000000002")!
    private static let newWork = UUID(uuidString: "D0000000-3333-0000-0000-000000000001")!
    private static let home = UUID(uuidString: "D0000000-3333-0000-0000-000000000002")!
    private static let outsideNotes = UUID(uuidString: "D0000000-3333-0000-0000-000000000003")!

    private static func stage(_ id: UUID?, _ label: String?, colour: String?, current: Bool, app: String) -> SavedStage {
        SavedStage(id: id, label: label, color: colour, current: current, windows: [F.window(app)])
    }

    /// Before the load: "Work" (old ID) on the active desktop, "Archive" on the pending desktop,
    /// and "Notes" on a desktop the layout does not have.
    private static func seedOld() throws {
        try F.writeWorking(Layout(savedAt: F.before, bootTime: F.before, stages: [
            stage(oldWork, "Work", colour: "#FF0000", current: true, app: "Mail"),
        ]), desk: F.deskActive)
        try F.writeWorking(Layout(savedAt: F.before, bootTime: F.before, stages: [
            stage(oldArchive, "Archive", colour: nil, current: true, app: "Finder"),
        ]), desk: F.deskPending)
        try F.writeWorking(Layout(savedAt: F.before, bootTime: F.before, stages: [
            stage(outsideNotes, "Notes", colour: "#00AA00", current: true, app: "Notes"),
        ]), desk: F.deskOutside)
    }

    /// The layout loaded: a new "Work" with another ID and an unlabelled stage on the active
    /// desktop, and "Home" on the pending desktop. No stage has the old Work's or Archive's ID.
    private static func newLayout() -> NamedLayout {
        NamedLayout.make(name: "Home and Work", layouts: [
            F.deskActive: Layout(savedAt: F.before, bootTime: nil, stages: [
                stage(newWork, "Work", colour: "#0090FF", current: true, app: "Xcode"),
                stage(nil, nil, colour: nil, current: false, app: "Terminal"),
            ]),
            F.deskPending: Layout(savedAt: F.before, bootTime: nil, stages: [
                stage(home, "Home", colour: nil, current: true, app: "Photos"),
            ]),
        ], settings: Settings(), pins: [], now: F.before)
    }

    /// Each `.app` in the Dock folder, by file name, with the stage ID in its Info.plist.
    private static func apps() throws -> [String: UUID?] {
        let names = (try? F.fm.contentsOfDirectory(atPath: Paths.dockApps.path)) ?? []
        var result: [String: UUID?] = [:]
        for name in names where name.hasSuffix(".app") {
            let plist = NSDictionary(contentsOf: Paths.dockApps.appendingPathComponent("\(name)/Contents/Info.plist"))
            result[name] = (plist?["StageKeeperStageID"] as? String).flatMap(UUID.init(uuidString:))
        }
        return result
    }

    /// The labelled stage IDs in every desktop's working file.
    private static func labelledIDs() -> Set<UUID> {
        Set(LayoutStore.loadAll().flatMap(\.stages).filter { $0.label != nil }.compactMap(\.id))
    }

    /// Sets up the old apps, loads the new layout, then prunes to the labelled stage IDs and syncs.
    private static func loadThenPruneAndSync(roots: TemporaryRoots, marker: Bool = false) throws {
        try seedOld()
        DockApps.sync()
        #expect(try apps() == ["Work.app": oldWork, "Archive.app": oldArchive, "Notes.app": outsideNotes])
        if marker {
            try Data("old bundle".utf8).write(to: roots.dockApps.appendingPathComponent("Work.app/Contents/old-bundle-marker"))
        }

        let layout = newLayout()
        _ = try LayoutLoader.applyFiles(layout, plan: F.plan(layout), now: F.loadTime)

        let kept = labelledIDs()
        // Floor: the kept set holds the new stages and the stage of the desktop outside the layout.
        #expect(kept == [newWork, home, outsideNotes])
        DockApps.prune(keeping: kept)
        DockApps.sync()
    }

    /// Criterion 7: "The set kept is the labelled stage IDs in every desktop's working file after
    /// the load. … Afterwards: the folder holds exactly one app per kept ID, by name; "Work.app"
    /// carries the new ID. Control: sync without prune leaves the old ID and fails." The old
    /// Archive app's ID is in no layout, so sync alone would leave it.
    @Test func theFolderHoldsExactlyOneAppPerKeptIDAndWorkCarriesTheNewID() throws {
        try TemporaryRoots.with("01-04-3-dock") { roots in
            try Self.loadThenPruneAndSync(roots: roots)

            let apps = try Self.apps()
            #expect(apps == ["Work.app": Self.newWork, "Home.app": Self.home, "Notes.app": Self.outsideNotes])
            #expect(!apps.values.contains(Self.oldWork))
            #expect(!apps.values.contains(Self.oldArchive))
            #expect(apps["Work.app"] == Self.newWork)
        }
    }

    /// Criterion 7: "`DockApps.prune(keeping:)` runs before `DockApps.sync()`". The review behind
    /// the Amended line (docs/reviews/01-review-named-layouts-epics.md: "`sync` before `prune`
    /// lets a new stage take over an old app's bundle") is why: the new "Work" gets a new app,
    /// not the old Work app's bundle rewritten.
    @Test func theNewWorkStageDoesNotTakeOverTheOldWorkBundle() throws {
        try TemporaryRoots.with("01-04-3-dock-bundle") { roots in
            try Self.loadThenPruneAndSync(roots: roots, marker: true)

            #expect(try Self.apps()["Work.app"] == Self.newWork)
            #expect(!F.fm.fileExists(atPath: roots.dockApps.appendingPathComponent("Work.app/Contents/old-bundle-marker").path))
        }
    }
}
