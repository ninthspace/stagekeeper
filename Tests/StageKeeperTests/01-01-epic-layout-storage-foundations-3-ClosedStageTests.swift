import AppKit
import ApplicationServices
import Foundation
import Testing
@testable import stagekeeper

/// Acceptance tests for epic 01-01 Story 3, "Equality for saved types and the closed marker" (FR16, AD1).
///
/// Every value here is built in the test: no Accessibility call, no `NSScreen`, no desktop call and
/// none of the user's files. The one test that reads a layout file runs inside `TemporaryRoots.with`.
/// `LiveWindow`s use `AXUIElementCreateApplication(getpid())` as their element, which asks for no
/// permission.
@Suite struct ClosedStageStory3Tests {
    // MARK: - Fixture helpers

    private static func window(_ bundleID: String, _ appName: String, _ title: String,
                               x: Double = 0, windowID: UInt32? = nil) -> SavedWindow
    {
        SavedWindow(bundleID: bundleID, appName: appName, title: title,
                    frame: SavedRect(CGRect(x: x, y: 40, width: 800, height: 600)), windowID: windowID)
    }

    private static func live(_ id: CGWindowID, _ bundleID: String, _ appName: String, _ title: String) -> LiveWindow {
        LiveWindow(id: id, pid: getpid(), bundleID: bundleID, appName: appName, title: title,
                   frame: CGRect(x: 0, y: 40, width: 800, height: 600),
                   element: AXUIElementCreateApplication(getpid()))
    }

    private static func snapshot(_ windows: [LiveWindow]) -> Snapshot {
        let ids = windows.map(\.id)
        return Snapshot(windows: Dictionary(uniqueKeysWithValues: windows.map { ($0.id, $0) }),
                        order: ids, current: ids,
                        stages: [LiveStage(kind: .current, windowIDs: ids)])
    }

    private static let savedAt = Date(timeIntervalSince1970: 1_796_000_000)

    // MARK: - Equatable conformances

    /// "`SavedWindow`, `SavedStage`, `Layout` and `Settings` are `Equatable`."
    @Test func savedWindowIsEquatable() {
        let a = Self.window("com.apple.Notes", "Notes", "Plan", windowID: 7)
        var b = a
        #expect(a == b)
        b.title = "Other"
        #expect(a != b)
        b = a
        b.windowID = nil
        #expect(a != b)
    }

    /// "`SavedWindow`, `SavedStage`, `Layout` and `Settings` are `Equatable`."
    @Test func savedStageIsEquatable() {
        let a = SavedStage(id: UUID(), label: "Write", color: "#0090FF", current: true,
                           windows: [Self.window("com.apple.Notes", "Notes", "Plan")])
        var b = a
        #expect(a == b)
        b.label = "Read"
        #expect(a != b)
        b = a
        b.color = nil
        #expect(a != b)
        b = a
        b.closed = true
        #expect(a != b)
        b = a
        b.windows = []
        #expect(a != b)
    }

    /// "`SavedWindow`, `SavedStage`, `Layout` and `Settings` are `Equatable`."
    @Test func layoutIsEquatable() {
        let stage = SavedStage(id: UUID(), label: "Write", color: nil, current: true,
                               windows: [Self.window("com.apple.Notes", "Notes", "Plan")])
        let a = Layout(savedAt: Self.savedAt, bootTime: Self.savedAt, stages: [stage], desktop: "main")
        var b = a
        #expect(a == b)
        b.desktop = "second"
        #expect(a != b)
        b = a
        b.stages[0].label = "Read"
        #expect(a != b)
        b = a
        b.savedAt = Self.savedAt.addingTimeInterval(1)
        #expect(a != b)
    }

    /// "`SavedWindow`, `SavedStage`, `Layout` and `Settings` are `Equatable`."
    @Test func settingsIsEquatable() {
        var a = Settings()
        a.palette = [Settings.PaletteColour(name: "Blue", hex: "#0090FF")]
        a.radialShortcut = Shortcut.radial
        a.stageShortcuts = ["A": Shortcut.digit(1)]
        var b = a
        #expect(a == b)
        b.stageShortcuts = ["A": Shortcut.digit(2)]
        #expect(a != b)
        b = a
        b.palette = []
        #expect(a != b)
        #expect(Settings() == Settings())
    }

    // MARK: - Closed marker encoding

    private static func keys(_ stage: SavedStage) throws -> [String: Any] {
        let data = try JSONEncoder().encode(stage)
        return try #require(try JSONSerialization.jsonObject(with: data) as? [String: Any])
    }

    /// "`SavedStage` has `closed: Bool?`, encoded only when true."
    @Test func closedIsEncodedOnlyWhenTrue() throws {
        let open = SavedStage(id: UUID(), label: "Write", color: nil, current: false, windows: [])
        #expect(open.closed == nil)
        let openKeys = try Self.keys(open)
        #expect(openKeys["closed"] == nil)

        let closed = SavedStage(id: UUID(), label: "Write", color: nil, current: false, windows: [], closed: true)
        let closedKeys = try Self.keys(closed)
        #expect((closedKeys["closed"] as? Bool) == true)

        let notClosed = SavedStage(id: UUID(), label: "Write", color: nil, current: false, windows: [], closed: false)
        let notClosedKeys = try Self.keys(notClosed)
        #expect(notClosedKeys["closed"] == nil)
    }

    /// "`SavedStage` has `closed: Bool?`, encoded only when true." A closed stage reads back closed.
    @Test func closedStageRoundTrips() throws {
        let stage = SavedStage(id: UUID(), label: "Write", color: "#0090FF", current: false,
                               windows: [Self.window("com.apple.Notes", "Notes", "Plan")], closed: true)
        let decoded = try JSONDecoder().decode(SavedStage.self, from: JSONEncoder().encode(stage))
        #expect(decoded.closed == true)
        #expect(decoded == stage)
    }

    /// "A layout file written before this story, with no `closed` key, decodes with `closed == nil`."
    @Test func layoutFileWithoutClosedKeyDecodesWithClosedNil() throws {
        let stageID = UUID(uuidString: "6F1C2A4E-1B2D-4C3E-9F80-0A1B2C3D4E5F")!
        let json = """
        {
          "bootTime" : "2026-12-01T08:00:00Z",
          "savedAt" : "2026-12-01T09:00:00Z",
          "stages" : [
            {
              "color" : "#0090FF",
              "current" : true,
              "id" : "\(stageID.uuidString)",
              "label" : "Write",
              "windows" : [
                {
                  "appName" : "Notes",
                  "bundleID" : "com.apple.Notes",
                  "frame" : { "height" : 600, "width" : 800, "x" : 10, "y" : 40 },
                  "title" : "Plan",
                  "windowID" : 4321
                }
              ]
            },
            {
              "current" : false,
              "windows" : [
                {
                  "appName" : "Mail",
                  "bundleID" : "com.apple.mail",
                  "frame" : { "height" : 600, "width" : 800, "x" : 0, "y" : 40 },
                  "title" : "Inbox"
                }
              ]
            }
          ],
          "version" : 1
        }
        """
        let iso = ISO8601DateFormatter()
        let expected = Layout(
            savedAt: iso.date(from: "2026-12-01T09:00:00Z")!,
            bootTime: iso.date(from: "2026-12-01T08:00:00Z")!,
            stages: [
                SavedStage(id: stageID, label: "Write", color: "#0090FF", current: true,
                           windows: [Self.window("com.apple.Notes", "Notes", "Plan", x: 10, windowID: 4321)]),
                SavedStage(id: nil, label: nil, color: nil, current: false,
                           windows: [Self.window("com.apple.mail", "Mail", "Inbox")]),
            ],
            desktop: "main"
        )

        try TemporaryRoots.with("01-01-epic-layout-storage-foundations-3") { _ in
            try Data(json.utf8).write(to: Paths.layout(for: "main"))
            let loaded = try #require(LayoutStore.load("main"))
            #expect(loaded.stages.count == 2)
            #expect(loaded.stages.allSatisfy { $0.closed == nil })
            #expect(loaded == expected)
        }
    }

    // MARK: - Kept stages are marked closed

    /// The story's fixture: four labelled previous stages. Index 0 and 1 have no live stage, index 2
    /// matched an empty live stage (so it is not in `matched`), index 3 matched a live stage with windows.
    private static var keptFixture: [SavedStage] { [
        SavedStage(id: UUID(), label: "Write", color: "#0090FF", current: true,
                   windows: [window("com.apple.Notes", "Notes", "Plan", windowID: 101)]),
        SavedStage(id: UUID(), label: "Read", color: nil, current: false,
                   windows: [window("com.apple.Safari", "Safari", "News", windowID: 102),
                             window("com.apple.Preview", "Preview", "Paper.pdf", windowID: 103)]),
        SavedStage(id: UUID(), label: "Mail", color: "#FF5500", current: false,
                   windows: [window("com.apple.mail", "Mail", "Inbox", windowID: 104)]),
        SavedStage(id: UUID(), label: "Code", color: nil, current: false,
                   windows: [window("com.apple.dt.Xcode", "Xcode", "StageKeeper", windowID: 105)]),
    ] }

    /// "The step marks `closed: true` on each kept stage, and kept stages have `current = false` and
    /// no window IDs. … The first three are kept closed; the fourth is not in the output."
    @Test func keptStagesAreTheUnmatchedOnesMarkedClosed() {
        let previous = Self.keptFixture
        let kept = Actions.keptStages(previous: previous, matched: [3])

        #expect(kept.count == 3)
        #expect(Set(kept.compactMap(\.id)) == Set(previous[0...2].compactMap(\.id)))
        #expect(!kept.contains { $0.id == previous[3].id })
        for stage in kept {
            #expect(stage.closed == true)
            #expect(stage.current == false)
            #expect(stage.windows.allSatisfy { $0.windowID == nil })
        }
        for original in previous[0...2] {
            let stage = kept.first { $0.id == original.id }
            #expect(stage?.label == original.label)
            #expect(stage?.color == original.color)
        }
    }

    /// Control for the criterion above: "a step that treats 'matched to an empty live stage' as
    /// matched loses the third stage and fails." Passing index 2 as matched removes it from the output.
    @Test func keptStagesControlTreatingEmptyMatchAsMatchedLosesTheThirdStage() {
        let previous = Self.keptFixture
        let kept = Actions.keptStages(previous: previous, matched: [2, 3])
        #expect(!kept.contains { $0.id == previous[2].id })
        #expect(kept.count == 2)
    }

    /// FR16: "A saved stage kept because it has a label or a colour but no open windows carries
    /// `closed: true`." A coloured-only stage with no live stage is kept and closed.
    @Test func keptStagesMarksAColouredOnlyStageClosed() throws {
        let coloured = SavedStage(id: UUID(), label: nil, color: "#33AA55", current: true,
                                  windows: [Self.window("com.apple.Music", "Music", "Library", windowID: 201)])
        let matchedStage = SavedStage(id: UUID(), label: "Code", color: nil, current: false,
                                      windows: [Self.window("com.apple.dt.Xcode", "Xcode", "StageKeeper", windowID: 202)])
        let kept = Actions.keptStages(previous: [coloured, matchedStage], matched: [1])

        #expect(kept.count == 1)
        let stage = try #require(kept.first)
        #expect(stage.id == coloured.id)
        #expect(stage.color == "#33AA55")
        #expect(stage.closed == true)
        #expect(stage.current == false)
        #expect(stage.windows.allSatisfy { $0.windowID == nil })
    }

    // MARK: - Matcher skips closed stages

    private static let notes = "com.apple.Notes"
    private static let mail = "com.apple.mail"

    /// A closed "Write" stage with a Notes window titled "Plan" and one titled "Gone", and an open
    /// "Mail" stage. Live: Notes "Plan" (same app and title), Notes "Scratch" (same app only), Mail "Inbox".
    private static func matcherLayout(closed: Bool?, bootTime: Date? = nil,
                                      planWindowID: UInt32? = nil) -> Layout
    {
        Layout(savedAt: savedAt, bootTime: bootTime, stages: [
            SavedStage(id: UUID(), label: "Mail", color: nil, current: true,
                       windows: [window(mail, "Mail", "Inbox")]),
            SavedStage(id: UUID(), label: "Write", color: nil, current: false,
                       windows: [window(notes, "Notes", "Plan", windowID: planWindowID),
                                 window(notes, "Notes", "Gone")],
                       closed: closed),
        ])
    }

    private static var matcherSnapshot: Snapshot {
        snapshot([
            live(11, notes, "Notes", "Plan"),
            live(12, notes, "Notes", "Scratch"),
            live(13, mail, "Mail", "Inbox"),
        ])
    }

    /// "`Matcher.match` assigns no live window to a stage with `closed: true`, with `loose: false` and
    /// with `loose: true`."
    @Test(arguments: [false, true])
    func matcherAssignsNoWindowToAClosedStage(loose: Bool) {
        let result = Matcher.match(Self.matcherLayout(closed: true), Self.matcherSnapshot, loose: loose)
        #expect(result.count == 2)
        #expect(result[1] == [nil, nil])
        #expect(result[0] == [13])
    }

    /// Control: "the same fixture with `closed` removed gives the stage a window in both modes."
    @Test func matcherControlWithoutClosedGivesTheStageWindows() {
        let layout = Self.matcherLayout(closed: nil)
        let strict = Matcher.match(layout, Self.matcherSnapshot, loose: false)
        #expect(strict[1] == [11, nil])
        let loose = Matcher.match(layout, Self.matcherSnapshot, loose: true)
        #expect(loose[1] == [11, 12])
    }

    /// The window-ID pass: a closed stage whose saved window carries a live window's ID, in a layout
    /// of this boot, still gets no window; with `closed` removed it gets that window.
    @Test(arguments: [false, true])
    func matcherWindowIDPassSkipsAClosedStage(loose: Bool) {
        let closed = Self.matcherLayout(closed: true, bootTime: System.bootTime, planWindowID: 12)
        #expect(Matcher.match(closed, Self.matcherSnapshot, loose: loose)[1] == [nil, nil])

        let open = Self.matcherLayout(closed: nil, bootTime: System.bootTime, planWindowID: 12)
        #expect(Matcher.match(open, Self.matcherSnapshot, loose: loose)[1][0] == 12)
    }

    // MARK: - Filling a closed stage

    /// "`Actions.filling(_:with:)` is tested to give the stage the window and `closed == nil`."
    @Test func fillingGivesTheStageTheWindowAndClearsClosed() {
        let stage = SavedStage(id: UUID(), label: "Write", color: "#0090FF", current: false,
                               windows: [Self.window(Self.notes, "Notes", "Plan")], closed: true)
        let window = Self.window("com.apple.TextEdit", "TextEdit", "Draft", x: 30, windowID: 77)
        let filled = Actions.filling(stage, with: window)

        #expect(filled.windows == [window])
        #expect(filled.closed == nil)
        #expect(filled.id == stage.id)
        #expect(filled.label == "Write")
        #expect(filled.color == "#0090FF")
    }

    /// "A saved stage with windows never carries `closed`." Filling a stage that was not closed
    /// leaves it unmarked as well.
    @Test func fillingAnOpenStageLeavesItUnmarked() {
        let stage = SavedStage(id: UUID(), label: "Read", color: nil, current: false, windows: [])
        let window = Self.window("com.apple.Safari", "Safari", "News", windowID: 78)
        let filled = Actions.filling(stage, with: window)
        #expect(filled.windows == [window])
        #expect(filled.closed == nil)
    }

    // MARK: - Restorer wants only open stages

    /// An open stage (Mail "Inbox", Notes "Plan") and a closed stage (Notes "Old", Calendar "Week").
    /// Calendar belongs only to the closed stage; Notes belongs to both.
    private static func restoreLayout(closed: Bool?) -> Layout {
        Layout(savedAt: savedAt, stages: [
            SavedStage(id: UUID(), label: "Work", color: nil, current: true,
                       windows: [window(mail, "Mail", "Inbox"), window(notes, "Notes", "Plan")]),
            SavedStage(id: UUID(), label: "Later", color: nil, current: false,
                       windows: [window(notes, "Notes", "Old"), window("com.apple.iCal", "Calendar", "Week")],
                       closed: closed),
        ])
    }

    /// "`Restorer` opens no app and waits for no window that belongs only to closed stages. The pure
    /// step `Restorer.wanted(_ layout:)` returns the windows and bundle IDs of stages that are not closed."
    @Test func restorerWantsOnlyTheWindowsAndAppsOfOpenStages() {
        let layout = Self.restoreLayout(closed: true)
        let wanted = Restorer.wanted(layout)

        #expect(wanted.bundleIDs == [Self.mail, Self.notes])
        #expect(!wanted.bundleIDs.contains("com.apple.iCal"))
        #expect(wanted.windows.count == 2)
        for window in layout.stages[0].windows {
            #expect(wanted.windows.contains(window))
        }
        for window in layout.stages[1].windows {
            #expect(!wanted.windows.contains(window))
        }
    }

    /// Control: the same layout with `closed` removed wants every window and every app.
    @Test func restorerControlWithoutClosedWantsEveryWindow() {
        let layout = Self.restoreLayout(closed: nil)
        let wanted = Restorer.wanted(layout)

        #expect(wanted.bundleIDs == [Self.mail, Self.notes, "com.apple.iCal"])
        #expect(wanted.windows.count == 4)
        for window in layout.stages.flatMap(\.windows) {
            #expect(wanted.windows.contains(window))
        }
    }
}
