import Foundation
import Testing
@testable import stagekeeper

/// Acceptance tests for epic 01-04 Story 1, "Load planner and pending loads" (FR8, FR14, NFR2).
///
/// Shapes these tests build to, where the story leaves them open:
///
/// - `LoadPlan` is a value type made by the non-throwing static function
///   `LoadPlan.make(layout: NamedLayout, existing: Set<String>, active: String) -> LoadPlan`.
///   `existing` is the set of desktop keys that exist on this Mac; `active` is the active
///   desktop's key.
/// - A `LoadPlan` exposes its three groups as properties:
///   - `restore: String?`, the active desktop's key when that desktop is in the layout, else nil;
///   - `pending: Set<String>`;
///   - `skip: Set<String>`.
///   It also carries the named layout it was made from, so that `PendingLoadStore` can take the
///   `Layout` and the name of each pending desktop from the plan alone.
/// - `PendingLoad` is an `Equatable` struct with `name: String` (the named layout's name) and
///   `layout: Layout`.
/// - `PendingLoadStore` has static functions:
///   - `replace(with plan: LoadPlan) throws`;
///   - `entry(for desktop: String) -> PendingLoad?`, non-throwing; nil when the desktop has no
///     entry or the file cannot be read;
///   - `remove(desktop: String) throws`.
/// - `pending-loads.json` is `Paths.pendingLoads` (`<Paths.root>/pending-loads.json`). Its top
///   level is a JSON object whose keys are desktop keys, one per entry, and nothing else. The
///   file set aside is `<Paths.root>/pending-loads.unreadable.json`.
///
/// Every test that touches files runs inside `TemporaryRoots.with`. Dates are fixed whole
/// seconds, so any date encoding round-trips.
@Suite struct LoadPlanAndPendingLoadsStory1Tests {
    // MARK: - Fixture

    private static let fm = FileManager.default
    /// 2026-12-08T00:00:00Z.
    private static let now = Date(timeIntervalSince1970: 1_796_688_000)

    /// The active desktop.
    private static let deskActive = "11111111-0000-0000-0000-00000000000A"
    /// Exists and is showing on a second display.
    private static let deskSecondDisplay = "22222222-0000-0000-0000-00000000000B"
    /// Exists and is not showing.
    private static let deskNotShowing = "33333333-0000-0000-0000-00000000000C"
    /// In the layout, no longer on this Mac.
    private static let deskGone = "44444444-0000-0000-0000-00000000000D"
    /// On this Mac, not in the layout.
    private static let deskNotInLayout = "55555555-0000-0000-0000-00000000000E"

    private static func window(_ app: String, x: Double = 0) -> SavedWindow {
        SavedWindow(bundleID: "com.example.\(app)", appName: app, title: "\(app) window",
                    frame: SavedRect(CGRect(x: x, y: 40, width: 800, height: 600)), windowID: nil)
    }

    /// A layout for `desktop`, with a labelled current stage whose window is `app`.
    private static func layout(_ desktop: String?, app: String, label: String) -> Layout {
        Layout(savedAt: now, bootTime: nil, stages: [
            SavedStage(id: UUID(), label: label, color: "#0090FF", current: true, windows: [window(app)]),
            SavedStage(id: nil, label: nil, color: nil, current: false, windows: [window("Terminal", x: 100)]),
        ], desktop: desktop)
    }

    private static func named(_ name: String, _ layouts: [String: Layout]) -> NamedLayout {
        NamedLayout.make(name: name, layouts: layouts, settings: Settings(), pins: [], now: now)
    }

    /// The story's fixture: the layout has the active desktop, the second display's desktop,
    /// the one not showing and the gone one; the Mac has all but the gone one, plus one desktop
    /// the layout does not have.
    private static func storyLayout(name: String = "Work") -> NamedLayout {
        named(name, [
            deskActive: layout(deskActive, app: "Mail", label: "Mail"),
            deskSecondDisplay: layout(deskSecondDisplay, app: "Safari", label: "Web"),
            deskNotShowing: layout(deskNotShowing, app: "Xcode", label: "Code"),
            deskGone: layout(deskGone, app: "Notes", label: "Notes"),
        ])
    }

    private static let storyExisting: Set<String> = [deskActive, deskSecondDisplay, deskNotShowing, deskNotInLayout]

    /// Every desktop key any test uses, to look up entries by.
    private static let allDesks = [deskActive, deskSecondDisplay, deskNotShowing, deskGone, deskNotInLayout]

    // MARK: - File helpers

    private static var unreadableURL: URL { Paths.root.appendingPathComponent("pending-loads.unreadable.json") }

    /// Each top-level entry of `pending-loads.json`, serialised again with sorted keys, so two
    /// reads of the same entry give the same bytes.
    private static func rawEntries() throws -> [String: Data] {
        let data = try Data(contentsOf: Paths.pendingLoads)
        let object = try #require(try JSONSerialization.jsonObject(with: data) as? [String: Any])
        return try object.mapValues { try JSONSerialization.data(withJSONObject: $0, options: [.sortedKeys]) }
    }

    /// The desktops among `allDesks` that `entry(for:)` has an entry for.
    private static func desksWithEntries(_ keys: [String] = allDesks) -> Set<String> {
        Set(keys.filter { PendingLoadStore.entry(for: $0) != nil })
    }

    private static func temporaryFiles(in folder: URL) -> [String] {
        ((try? fm.contentsOfDirectory(atPath: folder.path)) ?? []).filter { $0.hasSuffix(".tmp") }
    }

    // MARK: - Criterion 1: the plan

    /// Criterion 1: "Given a `NamedLayout`, the desktop keys that exist and the active desktop's
    /// key, it gives: `restore` for the active desktop …; `pending` for each other desktop in the
    /// layout that exists, whether showing on another display or not showing; `skip` for each
    /// that does not exist. … The plan gives `restore`, `pending`, `pending`, `skip` and nothing.
    /// Control: a planner that restores every showing desktop gives the second display's desktop
    /// `restore` and fails."
    @Test func planGivesRestorePendingPendingSkipAndNothing() {
        let plan = LoadPlan.make(layout: Self.storyLayout(), existing: Self.storyExisting, active: Self.deskActive)

        #expect(plan.restore == Self.deskActive)
        #expect(plan.pending == [Self.deskSecondDisplay, Self.deskNotShowing])
        #expect(plan.skip == [Self.deskGone])
        // The control: the second display's desktop is pending, not restored.
        #expect(plan.restore != Self.deskSecondDisplay)
        #expect(plan.pending.contains(Self.deskSecondDisplay))
        // The desktop not in the layout is in no group.
        #expect(plan.restore != Self.deskNotInLayout)
        #expect(!plan.pending.contains(Self.deskNotInLayout))
        #expect(!plan.skip.contains(Self.deskNotInLayout))
    }

    /// Criterion 1: "Each desktop of the layout appears in exactly one of these. A desktop that
    /// exists but is not in the layout appears in none."
    @Test func eachLayoutDesktopIsInExactlyOneGroup() {
        let layout = Self.storyLayout()
        let plan = LoadPlan.make(layout: layout, existing: Self.storyExisting, active: Self.deskActive)

        let restored: [String] = plan.restore.map { [$0] } ?? []
        let all = restored + Array(plan.pending) + Array(plan.skip)
        #expect(all.count == layout.desktops.count)
        #expect(Set(all) == Set(layout.desktops.keys))
    }

    /// Criterion 1: "`restore` for the active desktop, when it is in the layout". When the active
    /// desktop is not in the layout, nothing is restored, and it is in no group.
    @Test func activeDesktopNotInLayoutIsNotRestored() {
        let plan = LoadPlan.make(layout: Self.storyLayout(), existing: Self.storyExisting, active: Self.deskNotInLayout)

        #expect(plan.restore == nil)
        #expect(plan.pending == [Self.deskActive, Self.deskSecondDisplay, Self.deskNotShowing])
        #expect(plan.skip == [Self.deskGone])
        #expect(!plan.pending.contains(Self.deskNotInLayout))
        #expect(!plan.skip.contains(Self.deskNotInLayout))
    }

    /// Criterion 1: "`LoadPlan.make(layout:existing:active:)` is pure." The same inputs give the
    /// same plan, and making it writes nothing under the root.
    @Test func makeIsPure() throws {
        try TemporaryRoots.with("plan-pure") { roots in
            let layout = Self.storyLayout()
            let first = LoadPlan.make(layout: layout, existing: Self.storyExisting, active: Self.deskActive)
            let second = LoadPlan.make(layout: layout, existing: Self.storyExisting, active: Self.deskActive)

            #expect(first.restore == second.restore)
            #expect(first.pending == second.pending)
            #expect(first.skip == second.skip)
            let files = try Self.fm.contentsOfDirectory(atPath: roots.root.path)
            #expect(files.isEmpty)
            #expect(!Self.fm.fileExists(atPath: roots.logFile.path))
        }
    }

    // MARK: - Criterion 2: whole-file replacement

    /// Criterion 2: "`PendingLoadStore.replace(with plan:)`, on a temporary root, writes
    /// `pending-loads.json` through `AtomicFile`. It replaces the whole file with exactly the
    /// plan's pending desktops, keyed by desktop, each holding its `Layout` and the named
    /// layout's name."
    @Test func replaceWritesExactlyThePendingDesktopsWithLayoutAndName() throws {
        try TemporaryRoots.with("pending-replace") { roots in
            let layout = Self.storyLayout(name: "Work")
            let plan = LoadPlan.make(layout: layout, existing: Self.storyExisting, active: Self.deskActive)
            try PendingLoadStore.replace(with: plan)

            #expect(Self.fm.fileExists(atPath: Paths.pendingLoads.path))
            #expect(Self.temporaryFiles(in: roots.root).isEmpty)
            #expect(Set(try Self.rawEntries().keys) == [Self.deskSecondDisplay, Self.deskNotShowing])
            #expect(Self.desksWithEntries() == [Self.deskSecondDisplay, Self.deskNotShowing])

            for desk in [Self.deskSecondDisplay, Self.deskNotShowing] {
                let entry = try #require(PendingLoadStore.entry(for: desk))
                #expect(entry.layout == layout.desktops[desk])
                #expect(entry.name == "Work")
            }
            // The restored, skipped and unlisted desktops have no entry.
            #expect(PendingLoadStore.entry(for: Self.deskActive) == nil)
            #expect(PendingLoadStore.entry(for: Self.deskGone) == nil)
            #expect(PendingLoadStore.entry(for: Self.deskNotInLayout) == nil)
        }
    }

    /// Criterion 2: "The test does two loads: X pending in the first, and X restored directly …
    /// in the second. After the second, X has no entry. Control: a per-desktop merge keeps X and
    /// fails." X is the desktop not showing; in the second load it is the active desktop.
    @Test func secondLoadThatRestoresXRemovesXsEntry() throws {
        try TemporaryRoots.with("pending-restored") { _ in
            let x = Self.deskNotShowing
            let first = LoadPlan.make(layout: Self.storyLayout(name: "Work"), existing: Self.storyExisting,
                                      active: Self.deskActive)
            try PendingLoadStore.replace(with: first)
            #expect(PendingLoadStore.entry(for: x) != nil)

            let homeLayout = Self.named("Home", [
                Self.deskActive: Self.layout(Self.deskActive, app: "Music", label: "Music"),
                x: Self.layout(x, app: "Photos", label: "Photos"),
            ])
            let second = LoadPlan.make(layout: homeLayout, existing: Self.storyExisting, active: x)
            #expect(second.restore == x)
            try PendingLoadStore.replace(with: second)

            #expect(PendingLoadStore.entry(for: x) == nil)
            // The second load's own pending desktop holds the second load's layout and name.
            let active = try #require(PendingLoadStore.entry(for: Self.deskActive))
            #expect(active.layout == homeLayout.desktops[Self.deskActive])
            #expect(active.name == "Home")
            // The first load's other pending desktop is gone with the rest of the old file.
            #expect(PendingLoadStore.entry(for: Self.deskSecondDisplay) == nil)
            #expect(Set(try Self.rawEntries().keys) == [Self.deskActive])
        }
    }

    /// Criterion 2: "The test does two loads: X pending in the first, and X … left out of the
    /// second. After the second, X has no entry. Control: a per-desktop merge keeps X and fails."
    @Test func secondLoadThatLeavesXOutRemovesXsEntry() throws {
        try TemporaryRoots.with("pending-left-out") { _ in
            let x = Self.deskNotShowing
            let first = LoadPlan.make(layout: Self.storyLayout(name: "Work"), existing: Self.storyExisting,
                                      active: Self.deskActive)
            try PendingLoadStore.replace(with: first)
            #expect(PendingLoadStore.entry(for: x) != nil)

            let homeLayout = Self.named("Home", [
                Self.deskActive: Self.layout(Self.deskActive, app: "Music", label: "Music"),
                Self.deskSecondDisplay: Self.layout(Self.deskSecondDisplay, app: "Maps", label: "Maps"),
            ])
            let second = LoadPlan.make(layout: homeLayout, existing: Self.storyExisting, active: Self.deskActive)
            try PendingLoadStore.replace(with: second)

            #expect(PendingLoadStore.entry(for: x) == nil)
            let kept = try #require(PendingLoadStore.entry(for: Self.deskSecondDisplay))
            #expect(kept.layout == homeLayout.desktops[Self.deskSecondDisplay])
            #expect(kept.name == "Home")
            #expect(Set(try Self.rawEntries().keys) == [Self.deskSecondDisplay])
        }
    }

    /// Criterion 2: the file holds "exactly the plan's pending desktops". The same plan given
    /// twice leaves the same entries as giving it once.
    @Test func replacingWithTheSamePlanTwiceChangesNothing() throws {
        try TemporaryRoots.with("pending-twice") { _ in
            let plan = LoadPlan.make(layout: Self.storyLayout(), existing: Self.storyExisting, active: Self.deskActive)
            try PendingLoadStore.replace(with: plan)
            let once = try Self.rawEntries()
            try PendingLoadStore.replace(with: plan)

            #expect(try Self.rawEntries() == once)
            #expect(once.count == plan.pending.count)
        }
    }

    // MARK: - Criterion 3: identical content

    /// Criterion 3: "Two pending desktops whose `Layout` content is identical are both kept, one
    /// entry each. The number of entries equals the number of pending desktops in the plan."
    @Test func pendingDesktopsWithIdenticalLayoutsAreBothKept() throws {
        try TemporaryRoots.with("pending-identical") { _ in
            // One value for both desktops: same stages, same IDs, same date, no desktop field.
            let twin = Self.layout(nil, app: "Xcode", label: "Code")
            let layout = Self.named("Twins", [
                Self.deskActive: Self.layout(Self.deskActive, app: "Mail", label: "Mail"),
                Self.deskSecondDisplay: twin,
                Self.deskNotShowing: twin,
            ])
            #expect(layout.desktops[Self.deskSecondDisplay] == layout.desktops[Self.deskNotShowing])
            let plan = LoadPlan.make(layout: layout, existing: Self.storyExisting, active: Self.deskActive)
            #expect(plan.pending == [Self.deskSecondDisplay, Self.deskNotShowing])
            try PendingLoadStore.replace(with: plan)

            #expect(try Self.rawEntries().count == plan.pending.count)
            #expect(Self.desksWithEntries().count == plan.pending.count)
            for desk in [Self.deskSecondDisplay, Self.deskNotShowing] {
                let entry = try #require(PendingLoadStore.entry(for: desk))
                #expect(entry.layout == layout.desktops[desk])
                #expect(entry.name == "Twins")
            }
        }
    }

    // MARK: - Criterion 4: read and remove

    /// A plan with three pending desktops: the second display's, the one not showing and the
    /// one not in the story's layout.
    private static func threePendingPlan() -> (NamedLayout, LoadPlan) {
        let three = named("Three", [
            deskActive: Self.layout(deskActive, app: "Mail", label: "Mail"),
            deskSecondDisplay: Self.layout(deskSecondDisplay, app: "Safari", label: "Web"),
            deskNotShowing: Self.layout(deskNotShowing, app: "Xcode", label: "Code"),
            deskNotInLayout: Self.layout(deskNotInLayout, app: "Music", label: "Music"),
        ])
        return (three, LoadPlan.make(layout: three, existing: storyExisting, active: deskActive))
    }

    /// Criterion 4: "`PendingLoadStore.entry(for:)` returns a desktop's `Layout` without removing
    /// it."
    @Test func entryReturnsTheLayoutWithoutRemovingIt() throws {
        try TemporaryRoots.with("pending-entry") { _ in
            let (layout, plan) = Self.threePendingPlan()
            try PendingLoadStore.replace(with: plan)
            let before = try Data(contentsOf: Paths.pendingLoads)

            let first = try #require(PendingLoadStore.entry(for: Self.deskNotShowing))
            #expect(first.layout == layout.desktops[Self.deskNotShowing])
            let second = try #require(PendingLoadStore.entry(for: Self.deskNotShowing))
            #expect(second == first)
            #expect(try Data(contentsOf: Paths.pendingLoads) == before)
        }
    }

    /// Criterion 4: "`PendingLoadStore.remove(desktop:)` removes only that entry. Control: the
    /// other entries are byte-for-byte unchanged."
    @Test func removeTakesOutOnlyThatEntry() throws {
        try TemporaryRoots.with("pending-remove") { roots in
            let (layout, plan) = Self.threePendingPlan()
            try PendingLoadStore.replace(with: plan)
            let before = try Self.rawEntries()
            #expect(Set(before.keys) == [Self.deskSecondDisplay, Self.deskNotShowing, Self.deskNotInLayout])

            try PendingLoadStore.remove(desktop: Self.deskNotShowing)

            #expect(PendingLoadStore.entry(for: Self.deskNotShowing) == nil)
            let after = try Self.rawEntries()
            #expect(Set(after.keys) == [Self.deskSecondDisplay, Self.deskNotInLayout])
            for desk in [Self.deskSecondDisplay, Self.deskNotInLayout] {
                #expect(after[desk] == before[desk])
                let entry = try #require(PendingLoadStore.entry(for: desk))
                #expect(entry.layout == layout.desktops[desk])
                #expect(entry.name == "Three")
            }
            #expect(Self.temporaryFiles(in: roots.root).isEmpty)
        }
    }

    // MARK: - Criterion 5: unreadable file

    /// Criterion 5: "An unreadable `pending-loads.json` gives no entries and is logged to
    /// `Paths.logFile`." The file is a readable one cut in half; it stays in place (NFR2).
    @Test func unreadableFileGivesNoEntriesAndIsLogged() throws {
        try TemporaryRoots.with("pending-unreadable") { roots in
            let (_, plan) = Self.threePendingPlan()
            try PendingLoadStore.replace(with: plan)
            // Readable, the file gives its entries.
            #expect(Self.desksWithEntries() == plan.pending)

            let whole = try Data(contentsOf: Paths.pendingLoads)
            let cut = whole.prefix(whole.count / 2)
            try cut.write(to: Paths.pendingLoads)
            let logBefore = (try? Data(contentsOf: roots.logFile)) ?? Data()

            #expect(Self.desksWithEntries().isEmpty)

            let logAfter = (try? Data(contentsOf: roots.logFile)) ?? Data()
            #expect(logAfter.count > logBefore.count)
            #expect(try Data(contentsOf: Paths.pendingLoads) == cut)
            #expect(!Self.fm.fileExists(atPath: Self.unreadableURL.path))
        }
    }

    /// Criterion 5: "The next `replace` first moves it aside to `pending-loads.unreadable.json`."
    @Test func nextReplaceMovesTheUnreadableFileAside() throws {
        try TemporaryRoots.with("pending-aside") { _ in
            let garbage = Data("{ \"not\": [ a pending-loads file".utf8)
            try garbage.write(to: Paths.pendingLoads)
            #expect(Self.desksWithEntries().isEmpty)

            let layout = Self.storyLayout(name: "Work")
            let plan = LoadPlan.make(layout: layout, existing: Self.storyExisting, active: Self.deskActive)
            try PendingLoadStore.replace(with: plan)

            #expect(try Data(contentsOf: Self.unreadableURL) == garbage)
            #expect(Set(try Self.rawEntries().keys) == plan.pending)
            for desk in plan.pending {
                let entry = try #require(PendingLoadStore.entry(for: desk))
                #expect(entry.layout == layout.desktops[desk])
                #expect(entry.name == "Work")
            }
        }
    }
}
