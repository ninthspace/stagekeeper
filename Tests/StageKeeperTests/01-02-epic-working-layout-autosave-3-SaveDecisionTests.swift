import CoreGraphics
import Foundation
import Testing
@testable import stagekeeper

/// Epic 01-02 Story 3: the fingerprint and the decider that say when to save a desktop's working
/// layout automatically.
@Suite struct SaveDecisionStory3Tests {
    // MARK: - Fixtures

    private static let t0 = Date(timeIntervalSince1970: 1_796_688_000)
    private static func at(_ seconds: TimeInterval) -> Date { t0.addingTimeInterval(seconds) }

    /// A desktop with a current stage holding windows 1 and 2, and another stage holding window 3,
    /// which is hidden.
    private static func desktop(current: [CGWindowID] = [1, 2], other: [CGWindowID] = [3]) -> Engine.DesktopState {
        var state = Engine.DesktopState()
        state.stages = [Engine.Stage(windows: current, savedID: nil), Engine.Stage(windows: other, savedID: nil)]
        state.current = 0
        for id in other { state.hidden[String(id)] = SavedRect(CGRect(x: 100, y: 100, width: 500, height: 400)) }
        return state
    }

    private static func server(_ frames: [CGWindowID: CGRect]) -> [CGWindowID: Snapshot.ServerWindow] {
        frames.mapValues { Snapshot.ServerWindow(pid: 1, frame: $0) }
    }

    private static let frames: [CGWindowID: CGRect] = [
        1: CGRect(x: 0, y: 40, width: 800, height: 600),
        2: CGRect(x: 820, y: 40, width: 600, height: 600),
        3: CGRect(x: 2559, y: 1439, width: 500, height: 400),
    ]

    /// Inputs that block nothing: the app started long ago, nothing else has happened.
    private static func clear() -> AutoSave.Inputs {
        AutoSave.Inputs(appStarted: at(-3600), windowCount: 10, lastSavedWindowCount: 10)
    }

    private static let first = AutoSave.Fingerprint(stages: [[1, 2], [3]], frames: [1: frames[1]!, 2: frames[2]!])
    private static let moved = AutoSave.Fingerprint(stages: [[1, 2], [3]], frames: [1: frames[1]!.offsetBy(dx: 50, dy: 0), 2: frames[2]!])

    // MARK: - Criterion 1: the fingerprint

    @Test func movingACurrentStageWindowChangesTheFingerprint() {
        let before = AutoSave.fingerprint(desktop: Self.desktop(), server: Self.server(Self.frames))
        var frames = Self.frames
        frames[1] = frames[1]!.offsetBy(dx: 40, dy: 0)
        let after = AutoSave.fingerprint(desktop: Self.desktop(), server: Self.server(frames))
        #expect(before != after)
        #expect(after.frames[1] == frames[1])
    }

    @Test func movingAWindowBetweenStagesChangesTheFingerprint() {
        let before = AutoSave.fingerprint(desktop: Self.desktop(), server: Self.server(Self.frames))
        let after = AutoSave.fingerprint(desktop: Self.desktop(current: [1], other: [3, 2]), server: Self.server(Self.frames))
        #expect(before != after)
        #expect(after.stages == [[1], [3, 2]])
    }

    @Test func movingAHiddenWindowLeavesTheFingerprint() {
        let before = AutoSave.fingerprint(desktop: Self.desktop(), server: Self.server(Self.frames))
        var frames = Self.frames
        frames[3] = frames[3]!.offsetBy(dx: -30, dy: -30)
        let after = AutoSave.fingerprint(desktop: Self.desktop(), server: Self.server(frames))
        #expect(before == after)
        #expect(after.frames[3] == nil)
    }

    // MARK: - Criterion 2: timing

    @Test func theFirstFingerprintIsABaselineAndGivesNoSave() {
        var decider = AutoSave.Decider()
        #expect(decider.tick(desktop: "A", fingerprint: Self.first, inputs: Self.clear(), now: Self.at(0)) == .wait)
        #expect(decider.tick(desktop: "A", fingerprint: Self.first, inputs: Self.clear(), now: Self.at(30)) == .wait)
    }

    @Test func aChangeIsSavedAtTheFirstTickAtOrAfterFiveSecondsAndOnlyOnce() {
        var decider = AutoSave.Decider()
        _ = decider.tick(desktop: "A", fingerprint: Self.first, inputs: Self.clear(), now: Self.at(0))
        #expect(decider.tick(desktop: "A", fingerprint: Self.moved, inputs: Self.clear(), now: Self.at(1)) == .wait)
        #expect(decider.tick(desktop: "A", fingerprint: Self.moved, inputs: Self.clear(), now: Self.at(5.9)) == .wait)
        #expect(decider.tick(desktop: "A", fingerprint: Self.moved, inputs: Self.clear(), now: Self.at(6)) == .save)
        // The app saves and reports it, as Story 4 does after each automatic save.
        decider.saved(desktop: "A", fingerprint: Self.moved, now: Self.at(6))
        #expect(decider.tick(desktop: "A", fingerprint: Self.moved, inputs: Self.clear(), now: Self.at(9)) == .wait)
        #expect(decider.tick(desktop: "A", fingerprint: Self.moved, inputs: Self.clear(), now: Self.at(60)) == .wait)
    }

    /// A save that fails is not reported with `saved`: the change stays pending and is asked for
    /// again 5 s later, not on every tick before that.
    @Test func aSaveThatIsNotReportedIsAskedForAgainAfterFiveSeconds() {
        var decider = Self.changed()
        #expect(decider.tick(desktop: "A", fingerprint: Self.moved, inputs: Self.clear(), now: Self.at(6)) == .save)
        #expect(decider.tick(desktop: "A", fingerprint: Self.moved, inputs: Self.clear(), now: Self.at(10.9)) == .wait)
        #expect(decider.tick(desktop: "A", fingerprint: Self.moved, inputs: Self.clear(), now: Self.at(11)) == .save)
    }

    /// A change seen after the save was asked for, and before it was reported, is not lost when
    /// the report names the earlier fingerprint.
    @Test func aChangeAfterTheSaveWasAskedForStaysPending() {
        var decider = Self.changed()
        #expect(decider.tick(desktop: "A", fingerprint: Self.moved, inputs: Self.clear(), now: Self.at(6)) == .save)
        #expect(decider.tick(desktop: "A", fingerprint: Self.first, inputs: Self.clear(), now: Self.at(7)) == .wait)
        decider.saved(desktop: "A", fingerprint: Self.moved, now: Self.at(7))
        #expect(decider.tick(desktop: "A", fingerprint: Self.first, inputs: Self.clear(), now: Self.at(12)) == .save)
    }

    /// Control: a decider with one timer for every desktop gives only one save and fails.
    @Test func twoDesktopsThatChangeTogetherEachGetASave() {
        var decider = AutoSave.Decider()
        _ = decider.tick(desktop: "A", fingerprint: Self.first, inputs: Self.clear(), now: Self.at(0))
        _ = decider.tick(desktop: "B", fingerprint: Self.first, inputs: Self.clear(), now: Self.at(0))
        _ = decider.tick(desktop: "A", fingerprint: Self.moved, inputs: Self.clear(), now: Self.at(1))
        _ = decider.tick(desktop: "B", fingerprint: Self.moved, inputs: Self.clear(), now: Self.at(1))
        let a = decider.tick(desktop: "A", fingerprint: Self.moved, inputs: Self.clear(), now: Self.at(6))
        let b = decider.tick(desktop: "B", fingerprint: Self.moved, inputs: Self.clear(), now: Self.at(6))
        #expect([a, b] == [.save, .save])
    }

    // MARK: - Criterion 3: blocks

    /// Each block alone, applied at a tick that otherwise gives `save` (change at 1 s, tick at
    /// 100 s), with the time-based ones at their boundary: blocked just inside, allowed at it.
    enum Block: String, CaseIterable, CustomTestStringConvertible {
        case appStarted, desktopSwitch, wake, unlock
        case locked, waiting, loadRunning, restoreRunning, pendingLoadRunning, pendingLoadHere
        case fewWindows, noWindows

        var testDescription: String { rawValue }

        /// The inputs with this block, `margin` seconds past its boundary for a time-based one
        /// (negative: inside it).
        func inputs(now: Date, margin: TimeInterval = -0.1) -> AutoSave.Inputs {
            var inputs = SaveDecisionStory3Tests.clear()
            switch self {
            case .appStarted: inputs.appStarted = now.addingTimeInterval(-(AutoSave.startGrace + margin))
            case .desktopSwitch: inputs.lastDesktopSwitch = now.addingTimeInterval(-(5 + margin))
            case .wake: inputs.lastWake = now.addingTimeInterval(-(5 + margin))
            case .unlock: inputs.lastUnlock = now.addingTimeInterval(-(5 + margin))
            case .locked: inputs.locked = true
            case .waiting: inputs.waiting = true
            case .loadRunning: inputs.loadRunning = true
            case .restoreRunning: inputs.restoreRunning = true
            case .pendingLoadRunning: inputs.pendingLoadRunning = true
            case .pendingLoadHere: inputs.pendingLoadHere = true
            case .fewWindows: inputs.windowCount = 4
            case .noWindows: inputs.windowCount = 0; inputs.lastSavedWindowCount = 3
            }
            return inputs
        }

        var timeBased: Bool { [.appStarted, .desktopSwitch, .wake, .unlock].contains(self) }
    }

    private static func changed() -> AutoSave.Decider {
        var decider = AutoSave.Decider()
        _ = decider.tick(desktop: "A", fingerprint: first, inputs: clear(), now: at(0))
        _ = decider.tick(desktop: "A", fingerprint: moved, inputs: clear(), now: at(1))
        return decider
    }

    @Test(arguments: Block.allCases)
    func eachBlockAloneGivesNoSave(_ block: Block) {
        var decider = Self.changed()
        let now = Self.at(100)
        #expect(decider.tick(desktop: "A", fingerprint: Self.moved, inputs: block.inputs(now: now), now: now) == .wait)
    }

    /// A time-based block ends at its boundary: blocked 0.1 s inside it, allowed at it.
    @Test(arguments: Block.allCases.filter(\.timeBased))
    func eachTimeBlockEndsAtItsBoundary(_ block: Block) {
        var inside = Self.changed()
        var at = Self.changed()
        let now = Self.at(100)
        #expect(inside.tick(desktop: "A", fingerprint: Self.moved, inputs: block.inputs(now: now, margin: -0.1), now: now) == .wait)
        #expect(at.tick(desktop: "A", fingerprint: Self.moved, inputs: block.inputs(now: now, margin: 0), now: now) == .save)
    }

    /// Control: the same fingerprints and times with no block give `save`; half the last save's
    /// windows is not too few.
    @Test func controlTheSameInputsWithNoBlockGiveSave() {
        var decider = Self.changed()
        #expect(decider.tick(desktop: "A", fingerprint: Self.moved, inputs: Self.clear(), now: Self.at(100)) == .save)
        var half = Self.changed()
        var inputs = Self.clear()
        inputs.windowCount = 5
        #expect(half.tick(desktop: "A", fingerprint: Self.moved, inputs: inputs, now: Self.at(100)) == .save)
    }

    // MARK: - Criterion 4: a change seen while blocked

    /// A change at 0 s and a lock from 1 s to 8 s: `save` at 13 s and not before. Control: a
    /// decider that drops changes seen while blocked gives no save and fails.
    @Test func aChangeSeenWhileBlockedIsSavedFiveSecondsAfterTheBlockEnds() {
        var decider = AutoSave.Decider()
        _ = decider.tick(desktop: "A", fingerprint: Self.first, inputs: Self.clear(), now: Self.at(-1))
        var decisions: [Int: AutoSave.Decision] = [:]
        for t in 0...20 {
            var inputs = Self.clear()
            inputs.locked = (1...8).contains(t)
            decisions[t] = decider.tick(desktop: "A", fingerprint: Self.moved, inputs: inputs, now: Self.at(TimeInterval(t)))
            if decisions[t] == .save { decider.saved(desktop: "A", fingerprint: Self.moved, now: Self.at(TimeInterval(t))) }
        }
        #expect((0...12).allSatisfy { decisions[$0] == .wait })
        #expect(decisions[13] == .save)
        #expect((14...20).allSatisfy { decisions[$0] == .wait })
    }

    // MARK: - Criterion 5: saves made elsewhere

    @Test func aManualSaveMakesItsFingerprintTheBaseline() {
        var decider = Self.changed()
        decider.saved(desktop: "A", fingerprint: Self.moved, now: Self.at(3))
        #expect(decider.tick(desktop: "A", fingerprint: Self.moved, inputs: Self.clear(), now: Self.at(6)) == .wait)
        #expect(decider.tick(desktop: "A", fingerprint: Self.moved, inputs: Self.clear(), now: Self.at(30)) == .wait)
    }

    /// Control: without the call, the same sequence gives `save`.
    @Test func controlWithoutTheSavedCallTheChangeIsSaved() {
        var decider = Self.changed()
        #expect(decider.tick(desktop: "A", fingerprint: Self.moved, inputs: Self.clear(), now: Self.at(6)) == .save)
    }
}
