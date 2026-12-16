import AppKit
import Testing
@testable import stagekeeper

/// Tabs of one window (Ghostty, Finder) are windows of their own, and Accessibility lists only the
/// selected one. The case seen on 2026-12-08: the window showing in the current stage had three
/// background tabs recorded in another stage, beside another Ghostty window, so selecting a tab
/// switched stages.
@Suite struct GhosttyTabsTests {
    private static let ghostty: pid_t = 900
    private static let other: pid_t = 901
    private static let frame = CGRect(x: 62, y: 73, width: 1274, height: 769)
    private static let elsewhere = CGRect(x: 1992, y: 319, width: 947, height: 733)
    private static let corner = CGRect(x: 5119, y: 2159, width: 1274, height: 769)

    private static func server(_ entries: [CGWindowID: (pid_t, CGRect)]) -> [CGWindowID: Snapshot.ServerWindow] {
        entries.mapValues { Snapshot.ServerWindow(pid: $0.0, frame: $0.1) }
    }

    /// Stage 0 (current): the shown tab 14039 and a Chrome window. Stage 1: another Ghostty window
    /// 22081 and three background tabs of 14039's window.
    private static func desktop() -> Engine.DesktopState {
        var state = Engine.DesktopState()
        state.stages = [
            Engine.Stage(windows: [14039, 500], savedID: nil),
            Engine.Stage(windows: [22081, 19879, 20963, 22846], savedID: nil),
        ]
        state.current = 0
        return state
    }

    private static let windows = server([
        14039: (ghostty, frame), 500: (other, frame),
        22081: (ghostty, elsewhere), 19879: (ghostty, frame), 20963: (ghostty, frame), 22846: (ghostty, frame),
    ])

    @Test func aFocusedTabOfAShownWindowBringsItsTabsIntoTheCurrentStage() {
        let tabs = Engine.tabsJoiningCurrent(19879, in: Self.desktop(), server: Self.windows)
        #expect(Set(tabs) == [19879, 20963, 22846])
    }

    @Test func anotherWindowOfTheSameAppInAnotherStageIsNotATab() {
        #expect(Engine.tabsJoiningCurrent(22081, in: Self.desktop(), server: Self.windows).isEmpty)
    }

    @Test func aHiddenWindowInTheCornerIsNotATab() {
        var desktop = Self.desktop()
        desktop.stages[1].windows = [30000]
        desktop.hidden["30000"] = SavedRect(Self.frame)
        let windows = Self.windows.merging(Self.server([30000: (Self.ghostty, Self.corner)])) { $1 }
        #expect(Engine.tabsJoiningCurrent(30000, in: desktop, server: windows).isEmpty)
    }

    @Test func aWindowOfAnotherAppAtTheSameFrameIsNotATab() {
        var desktop = Self.desktop()
        desktop.stages[0].windows = [500]
        #expect(Engine.tabsJoiningCurrent(19879, in: desktop, server: Self.windows).isEmpty)
    }

    @Test func aWindowAlreadyInTheCurrentStageJoinsNothing() {
        #expect(Engine.tabsJoiningCurrent(14039, in: Self.desktop(), server: Self.windows).isEmpty)
    }

    /// Moving 22081 must not carry the background tabs of 14039's window, which are unlisted
    /// windows of the same app in the same stage.
    @Test func movingAWindowCarriesOnlyItsOwnBackgroundTabs() {
        var desktop = Self.desktop()
        desktop.stages[1].windows.append(22900)
        let windows = Self.windows.merging(Self.server([22900: (Self.ghostty, Self.elsewhere)])) { $1 }
        let tabs = Engine.backgroundTabs(of: 22081, in: desktop.stages[1].windows, listed: [14039, 500, 22081],
                                         server: windows)
        #expect(tabs == [22900])
    }

    @Test func aListedWindowIsNotABackgroundTab() {
        let tabs = Engine.backgroundTabs(of: 19879, in: [19879, 20963, 22846], listed: [19879, 20963], server: Self.windows)
        #expect(tabs == [22846])
    }

    // The case seen on 2026-12-16: tab 700 was selected when its stage was hidden, so it holds the
    // record; tab 701 was then selected in the hidden group, and was moved to the middle of the
    // screen until 700 was selected again.

    private static func hiddenGroup() -> Engine.DesktopState {
        var state = desktop()
        state.stages.append(Engine.Stage(windows: [700, 701], savedID: nil))
        state.hidden["700"] = SavedRect(frame)
        return state
    }

    private static let hiddenWindows = windows.merging(server([700: (ghostty, corner), 701: (ghostty, corner)])) { $1 }

    @Test func aTabSelectedWhileItsGroupIsHiddenTakesTheGroupsFrame() {
        var desktop = Self.hiddenGroup()
        Engine.takeTabGroupFrame(for: 701, size: Self.corner.size, in: &desktop, listed: [14039, 701], server: Self.hiddenWindows)
        #expect(desktop.hidden == ["701": SavedRect(Self.frame)])
    }

    @Test func aListedHiddenWindowKeepsItsOwnFrame() {
        var desktop = Self.hiddenGroup()
        Engine.takeTabGroupFrame(for: 701, size: Self.corner.size, in: &desktop, listed: [700, 701], server: Self.hiddenWindows)
        #expect(desktop.hidden == ["700": SavedRect(Self.frame)])
    }

    @Test func aFrameOfAnotherSizeAppOrStageIsNotTaken() {
        let before = Self.hiddenGroup()
        var desktop = before
        Engine.takeTabGroupFrame(for: 701, size: CGSize(width: 900, height: 600), in: &desktop, listed: [701], server: Self.hiddenWindows)
        #expect(desktop.hidden == before.hidden)

        let otherApp = Self.hiddenWindows.merging(Self.server([700: (Self.other, Self.corner)])) { $1 }
        Engine.takeTabGroupFrame(for: 701, size: Self.corner.size, in: &desktop, listed: [701], server: otherApp)
        #expect(desktop.hidden == before.hidden)

        Engine.takeTabGroupFrame(for: 22081, size: Self.corner.size, in: &desktop, listed: [22081], server: Self.hiddenWindows)
        #expect(desktop.hidden == before.hidden)
    }
}
