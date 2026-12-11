import ApplicationServices
import Foundation
import Testing
@testable import stagekeeper

/// Epic 01-04 Story 2, "Restore takes a layout and a desktop": the pure plan
/// `Restorer.plan(layout:desktop:snapshot:)`, from a fixed engine state and fixed live windows.
@Suite struct RestorePlanStory2Tests {
    // MARK: - Fixture

    private static let element = AXUIElementCreateApplication(getpid())
    private static let a = UUID(uuidString: "AAAAAAAA-0000-0000-0000-000000000001")!
    private static let b = UUID(uuidString: "BBBBBBBB-0000-0000-0000-000000000002")!
    private static let c = UUID(uuidString: "CCCCCCCC-0000-0000-0000-000000000003")!
    /// The saved ID a live stage holds from before, which the layout does not have.
    private static let z = UUID(uuidString: "DDDDDDDD-0000-0000-0000-000000000004")!

    private static let frameDocs = CGRect(x: 10, y: 20, width: 800, height: 600)
    private static let frameInbox = CGRect(x: 30, y: 40, width: 900, height: 700)
    private static let frameList = CGRect(x: 50, y: 60, width: 400, height: 500)

    private static func saved(_ bundle: String, _ title: String, _ frame: CGRect = .zero) -> SavedWindow {
        SavedWindow(bundleID: bundle, appName: bundle, title: title, frame: SavedRect(frame), windowID: nil)
    }

    private static func live(_ id: CGWindowID, _ bundle: String, _ title: String) -> LiveWindow {
        LiveWindow(id: id, pid: getpid(), bundleID: bundle, appName: bundle, title: title,
                   frame: CGRect(x: 0, y: 0, width: 100, height: 100), element: element)
    }

    /// Stages A and B (B current) and closed stage C. C's windows are a Terminal "Build" and a
    /// Terminal "Old"; a live Terminal "Build" (its app and title) and a live Terminal "Other"
    /// (only its app) are open, and neither may go to C.
    private static let layout = Layout(savedAt: Date(timeIntervalSince1970: 1_796_688_000), bootTime: nil, stages: [
        SavedStage(id: a, label: "A", color: nil, current: false, windows: [saved("safari", "Docs", frameDocs)]),
        SavedStage(id: b, label: "B", color: "#0090FF", current: true,
                   windows: [saved("mail", "Inbox", frameInbox), saved("notes", "List", frameList)]),
        SavedStage(id: c, label: "C", color: nil, current: false,
                   windows: [saved("terminal", "Build"), saved("terminal", "Old")], closed: true),
    ])

    /// Live windows 1–6. Window 6 (Finder) is one the layout does not list.
    private static let snapshot: Snapshot = {
        let windows = [
            live(1, "safari", "Docs"), live(2, "mail", "Inbox"), live(3, "notes", "List"),
            live(4, "terminal", "Build"), live(5, "terminal", "Other"), live(6, "finder", "Downloads"),
        ]
        let order = windows.map(\.id)
        return Snapshot(windows: Dictionary(uniqueKeysWithValues: windows.map { ($0.id, $0) }),
                        order: order, current: [1, 2, 4], stages: [])
    }()

    /// The engine's stages before the restore: the first holds old saved ID Z. Window 7 is in an
    /// engine stage but Accessibility does not list it.
    private static let engine: Engine.DesktopState = {
        var state = Engine.DesktopState()
        state.stages = [
            Engine.Stage(windows: [1, 2, 4], savedID: z),
            Engine.Stage(windows: [3, 5, 6, 7], savedID: nil),
        ]
        state.current = 0
        return state
    }()

    private static func plan() -> RestorePlan {
        Restorer.plan(layout: layout, desktop: engine, snapshot: snapshot)
    }

    // MARK: - Criterion 1

    @Test func matchedWindowsAreInTheirSavedStagesWithSavedFrames() {
        let plan = Self.plan()
        #expect(plan.stages.count == 5)
        #expect(plan.stages.first { $0.savedID == Self.a }?.windows == [1])
        #expect(plan.stages.first { $0.savedID == Self.b }?.windows == [2, 3])
        #expect(plan.frames == [1: Self.frameDocs, 2: Self.frameInbox, 3: Self.frameList])
    }

    @Test func theLayoutsCurrentStageIsCurrent() {
        let plan = Self.plan()
        #expect(plan.stages.indices.contains(plan.current))
        #expect(plan.stages[plan.current].savedID == Self.b)
    }

    @Test func theClosedStageHasNoWindow() {
        let plan = Self.plan()
        let closed = plan.stages.filter { $0.savedID == Self.c }
        #expect(closed.count == 1)
        #expect(closed.first?.windows == [])
        #expect(plan.matched[2] == [nil, nil])
    }

    @Test func unlistedAndUnmatchedWindowsStayTogetherInTheirStages() {
        let plan = Self.plan()
        let rest = plan.stages.filter { $0.savedID == nil }.map(\.windows)
        #expect(rest == [[4], [5, 6, 7]])
    }

    @Test func planIsPure() {
        #expect(Self.plan() == Self.plan())
    }

    // MARK: - Criterion 2

    @Test func savedIDsAreExactlyTheLayoutStagesWithWindowsPlusClosedOnes() {
        let ids = Set(Self.plan().stages.compactMap(\.savedID))
        #expect(ids == [Self.a, Self.b, Self.c])
    }
}

/// Criterion 2, with a layout stage that has no label or colour: it gets its windows but no saved
/// ID, as the engine keeps saved IDs only for identified stages (see the story's Inline change).
@Suite struct RestorePlanUnidentifiedStory2Tests {
    @Test func aStageWithNoLabelOrColourGetsNoSavedID() {
        let element = AXUIElementCreateApplication(getpid())
        let plain = UUID(uuidString: "EEEEEEEE-0000-0000-0000-000000000005")!
        let layout = Layout(savedAt: Date(timeIntervalSince1970: 1_796_688_000), bootTime: nil, stages: [
            SavedStage(id: plain, label: nil, color: nil, current: true, windows: [
                SavedWindow(bundleID: "mail", appName: "Mail", title: "Inbox", frame: SavedRect(.zero), windowID: nil),
            ]),
        ])
        let window = LiveWindow(id: 1, pid: getpid(), bundleID: "mail", appName: "Mail", title: "Inbox",
                                frame: .zero, element: element)
        let snapshot = Snapshot(windows: [1: window], order: [1], current: [1], stages: [])
        let plan = Restorer.plan(layout: layout, desktop: Engine.DesktopState(), snapshot: snapshot)
        #expect(plan.stages.map(\.windows) == [[1]])
        #expect(plan.stages.compactMap(\.savedID).isEmpty)
    }

    /// Criterion 1, "the closed stage has no window": with no window matched or open, the closed
    /// stage is not made current; a new empty stage with no saved ID is.
    @Test func aClosedStageIsNeverCurrent() {
        let closed = UUID(uuidString: "FFFFFFFF-0000-0000-0000-000000000006")!
        let layout = Layout(savedAt: Date(timeIntervalSince1970: 1_796_688_000), bootTime: nil, stages: [
            SavedStage(id: closed, label: "Old", color: nil, current: false, windows: [], closed: true),
        ])
        let snapshot = Snapshot(windows: [:], order: [], current: [], stages: [])
        let plan = Restorer.plan(layout: layout, desktop: Engine.DesktopState(), snapshot: snapshot)
        #expect(plan.stages.contains { $0.savedID == closed })
        #expect(plan.stages[plan.current].savedID == nil)
    }
}
