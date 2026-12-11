import AppKit
import Foundation
import Testing
@testable import stagekeeper

/// Acceptance tests for epic 01-02 Story 2, "Automatic saves keep stages with a label or colour, and
/// real frames" (FR15, FR16, FR3).
///
/// Every test calls a pure step with values built in the test: no Accessibility call, no `NSScreen`,
/// no desktop call and no file, so no temporary roots are needed.
@Suite struct KeptStagesAndFramesStory2Tests {
    // MARK: - Fixture helpers

    private static func window(_ bundleID: String, _ appName: String, _ title: String,
                               x: Double = 0, windowID: UInt32? = nil) -> SavedWindow
    {
        SavedWindow(bundleID: bundleID, appName: appName, title: title,
                    frame: SavedRect(CGRect(x: x, y: 40, width: 800, height: 600)), windowID: windowID)
    }

    private static func stage(_ label: String?, _ color: String?, current: Bool = false,
                              _ windows: [SavedWindow]) -> SavedStage
    {
        SavedStage(id: UUID(), label: label, color: color, current: current, windows: windows)
    }

    private static func isIdentified(_ stage: SavedStage) -> Bool {
        stage.label != nil || stage.color != nil
    }

    // MARK: - Labelled and coloured-only stages are kept

    /// The story's fixture: unmatched previous stages, one labelled, one coloured-only, one with neither.
    private static var keptFixture: [SavedStage] { [
        stage("Write", nil, current: true, [window("com.apple.Notes", "Notes", "Plan", windowID: 301)]),
        stage(nil, "#33AA55", [window("com.apple.Music", "Music", "Library", windowID: 302)]),
        stage(nil, nil, [window("com.apple.Safari", "Safari", "News", windowID: 303)]),
    ] }

    /// "`Actions.keptStages(previous:matched:)` uses one fixture of unmatched previous stages: one
    /// labelled, one coloured-only and one with neither. It keeps the first two, each with the same
    /// `id`, `label` and `color`, and each with `closed: true`. It drops the third. Control: a step that
    /// keeps only labelled stages loses the coloured-only stage and fails."
    @Test func keepsTheLabelledAndColouredOnlyStagesClosedAndDropsTheThird() throws {
        let previous = Self.keptFixture
        // The fixture holds the control's case: the coloured-only stage has no label.
        #expect(previous[1].label == nil)
        #expect(previous[1].color != nil)

        let kept = Actions.keptStages(previous: previous, matched: [])

        #expect(kept.count == 2)
        let labelled = try #require(kept.first { $0.id == previous[0].id })
        #expect(labelled.label == "Write")
        #expect(labelled.color == nil)
        #expect(labelled.closed == true)

        let coloured = try #require(kept.first { $0.id == previous[1].id })
        #expect(coloured.label == nil)
        #expect(coloured.color == "#33AA55")
        #expect(coloured.closed == true)

        #expect(!kept.contains { $0.id == previous[2].id })
    }

    // MARK: - Stages alike in everything but ID

    /// "Two previous coloured-only stages with the same colour and the same window apps and titles are
    /// both kept, each with its own `id`. Control: keying kept stages on colour fails it."
    @Test func twoColouredOnlyStagesAlikeInEverythingButIDAreBothKept() {
        let a = Self.stage(nil, "#0090FF", [Self.window("com.apple.Terminal", "Terminal", "zsh"),
                                           Self.window("com.apple.Notes", "Notes", "Plan")])
        var b = a
        b.id = UUID()
        // The fixture holds the control's case: the two differ only in ID.
        #expect(a.id != b.id)
        var bWithAsID = b
        bWithAsID.id = a.id
        #expect(bWithAsID == a)

        let kept = Actions.keptStages(previous: [a, b], matched: [])

        #expect(kept.count == 2)
        #expect(kept.filter { $0.id == a.id }.count == 1)
        #expect(kept.filter { $0.id == b.id }.count == 1)
        #expect(kept.allSatisfy { $0.color == "#0090FF" && $0.closed == true })
    }

    /// The same rule for labelled stages: two stages with the same label, colour, apps and titles,
    /// differing only in ID, are both kept with their own IDs.
    @Test func twoLabelledStagesAlikeInEverythingButIDAreBothKept() {
        let a = Self.stage("Write", "#FF5500", [Self.window("com.apple.Notes", "Notes", "Plan")])
        var b = a
        b.id = UUID()

        let kept = Actions.keptStages(previous: [a, b], matched: [])

        #expect(kept.count == 2)
        #expect(Set(kept.compactMap(\.id)) == Set([a.id, b.id].compactMap { $0 }))
    }

    // MARK: - Every previous stage accounted for

    /// Six previous stages: for each of labelled, coloured-only and neither, one of each.
    /// Index 0 labelled, 1 coloured-only, 2 neither, 3 labelled and coloured, 4 coloured-only with
    /// the same colour and windows as 1, 5 neither.
    private static var accountingFixture: [SavedStage] {
        let music = [window("com.apple.Music", "Music", "Library")]
        return [
            stage("Write", nil, current: true, [window("com.apple.Notes", "Notes", "Plan", windowID: 401)]),
            stage(nil, "#33AA55", music),
            stage(nil, nil, [window("com.apple.Safari", "Safari", "News", windowID: 403)]),
            stage("Code", "#0090FF", [window("com.apple.dt.Xcode", "Xcode", "StageKeeper", windowID: 404)]),
            stage(nil, "#33AA55", music),
            stage(nil, nil, [window("com.apple.mail", "Mail", "Inbox")]),
        ]
    }

    /// Each subset of the six indices, as a bit mask, used as `matched`.
    private static let matchedMasks = Array(0 ..< 64)

    /// "For N previous stages, the step accounts for every one: kept plus dropped plus matched equals
    /// N. A matched stage is never also kept. Control: a step that ignores `matched` keeps a matched
    /// stage twice and fails."
    ///
    /// Each previous stage is exactly one of: matched (in `matched`, absent from the output), kept
    /// (unmatched with a label or colour, in the output once) or dropped (unmatched with neither,
    /// absent from the output). The output holds nothing else.
    @Test(arguments: matchedMasks)
    func everyPreviousStageIsKeptDroppedOrMatched(mask: Int) {
        let previous = Self.accountingFixture
        let matched = Set((0 ..< previous.count).filter { mask & (1 << $0) != 0 })

        let kept = Actions.keptStages(previous: previous, matched: matched)

        var keptCount = 0, droppedCount = 0, matchedCount = 0
        for (index, stage) in previous.enumerated() {
            let copies = kept.filter { $0.id == stage.id }.count
            if matched.contains(index) {
                #expect(copies == 0, "matched stage \(index) is also kept")
                matchedCount += 1
            } else if Self.isIdentified(stage) {
                #expect(copies == 1, "unmatched stage \(index) with a label or colour is kept \(copies) times")
                keptCount += copies
            } else {
                #expect(copies == 0, "unmatched stage \(index) with neither label nor colour is kept")
                droppedCount += 1
            }
        }
        #expect(keptCount + droppedCount + matchedCount == previous.count)
        #expect(kept.count == keptCount)
        let previousIDs = Set(previous.compactMap(\.id))
        #expect(kept.allSatisfy { $0.id.map(previousIDs.contains) == true })
    }

    /// The control's case named outright: with every labelled or coloured stage matched, nothing is
    /// kept. A step that ignores `matched` would keep all four of them.
    @Test func withEveryIdentifiedStageMatchedNothingIsKept() {
        let previous = Self.accountingFixture
        let kept = Actions.keptStages(previous: previous, matched: [0, 1, 3, 4])
        #expect(kept.isEmpty)
    }

    // MARK: - Repeated automatic saves

    /// "Feeding the step's output back in as `previous`, with no live stages, gives the same stages and
    /// IDs. This is what repeated automatic saves do. Control: a step that gives a kept stage a new UUID
    /// on each run fails."
    @Test func feedingTheOutputBackInGivesTheSameStagesAndIDs() {
        let first = Actions.keptStages(previous: Self.accountingFixture, matched: [])
        #expect(first.count == 4)

        var previous = first
        for run in 2 ... 4 {
            let next = Actions.keptStages(previous: previous, matched: [])
            #expect(next == first, "run \(run) changed the kept stages")
            #expect(next.map(\.id) == first.map(\.id), "run \(run) changed the kept stages' IDs")
            previous = next
        }
    }

    /// The same rule from a first run with some stages matched: the kept stages, fed back in with no
    /// live stages, come out unchanged.
    @Test func feedingBackKeptStagesAfterAMatchedRunGivesTheSameStages() {
        let first = Actions.keptStages(previous: Self.accountingFixture, matched: [0, 4])
        #expect(first.count == 2)
        let second = Actions.keptStages(previous: first, matched: [])
        #expect(second == first)
        #expect(second.map(\.id) == first.map(\.id))
    }

    // MARK: - Hidden windows' frames

    /// Where Accessibility reports a hidden window: tucked into the screen's corner.
    private static let cornerFrame = CGRect(x: 2559, y: 1439, width: 1200, height: 800)
    /// Where the hidden window goes back to, as the engine records it.
    private static let realFrame = CGRect(x: 120, y: 80, width: 1200, height: 800)

    /// "`Actions.save` takes each hidden window's frame from `Engine.hiddenFrames()`, not from
    /// Accessibility, which reports the hiding corner. This uses the pure step
    /// `Actions.savedFrame(of:live:hidden:)`. For a window in the hidden map it returns the map's
    /// frame … Control: returning the live frame for a hidden window fails."
    @Test func aHiddenWindowGetsTheHiddenMapsFrame() {
        let hidden: [CGWindowID: CGRect] = [
            42: Self.realFrame,
            43: CGRect(x: 600, y: 300, width: 500, height: 400),
        ]
        // The fixture holds the control's case: the live frame differs from the map's.
        #expect(Self.cornerFrame != Self.realFrame)

        #expect(Actions.savedFrame(of: 42, live: Self.cornerFrame, hidden: hidden) == Self.realFrame)
        #expect(Actions.savedFrame(of: 43, live: Self.cornerFrame, hidden: hidden)
            == CGRect(x: 600, y: 300, width: 500, height: 400))
    }

    /// "… otherwise it returns the live frame."
    @Test func aWindowNotInTheHiddenMapGetsItsLiveFrame() {
        let live = CGRect(x: 300, y: 200, width: 900, height: 700)
        let hidden: [CGWindowID: CGRect] = [42: Self.realFrame]

        #expect(Actions.savedFrame(of: 7, live: live, hidden: hidden) == live)
        #expect(Actions.savedFrame(of: 7, live: live, hidden: [:]) == live)
    }
}
