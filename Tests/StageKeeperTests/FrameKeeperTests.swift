import Foundation
import Testing
@testable import stagekeeper

@Suite struct FrameKeeperTests {
    private let main = CGRect(x: 0, y: 0, width: 3840, height: 2160)
    private let right = CGRect(x: 3840, y: -840, width: 2160, height: 3840)
    private let onRight = CGRect(x: 4000, y: 100, width: 1200, height: 900)
    private let gathered = CGRect(x: 1000, y: 500, width: 1200, height: 900)
    private let t0 = Date(timeIntervalSince1970: 1_000)

    private func at(_ seconds: TimeInterval) -> Date { t0.addingTimeInterval(seconds) }

    private func recorded() -> FrameKeeper {
        var keeper = FrameKeeper()
        _ = keeper.tick(screens: [main, right], onScreen: [1: onRight], current: [1: onRight], at: at(0))
        return keeper
    }

    @Test func putsBackAWindowTheDisplaysMovedAfterWake() {
        var keeper = recorded()
        keeper.interrupt(at: at(10))
        // Asleep with the right display gone: windows are gathered, nothing is recorded or due.
        #expect(keeper.tick(screens: [main], onScreen: [1: gathered], current: [1: gathered], at: at(12)).isEmpty)
        // The right display is back, but not yet settled.
        #expect(keeper.tick(screens: [main, right], onScreen: [1: gathered], current: [1: gathered], at: at(20)).isEmpty)
        let due = keeper.tick(screens: [main, right], onScreen: [1: gathered], current: [1: gathered], at: at(24))
        #expect(due == [1: onRight])
        keeper.handled([1])
        // The next tick records again, from where the window now is.
        #expect(keeper.tick(screens: [main, right], onScreen: [1: onRight], current: [1: onRight], at: at(26)).isEmpty)
        #expect(!keeper.waiting)
    }

    @Test func aDisplayChangeWithoutSleepStopsRecording() {
        var keeper = recorded()
        _ = keeper.tick(screens: [main], onScreen: [1: gathered], current: [1: gathered], at: at(5))
        #expect(keeper.waiting)
        #expect(keeper.frames == [1: onRight])
    }

    @Test func windowsLeftWhereTheyWereAreNotMoved() {
        var keeper = recorded()
        keeper.interrupt(at: at(10))
        let due = keeper.tick(screens: [main, right], onScreen: [1: onRight], current: [1: onRight], at: at(14))
        #expect(due.isEmpty)
        #expect(!keeper.waiting)
    }

    @Test func closedWindowsAreDropped() {
        var keeper = recorded()
        keeper.interrupt(at: at(10))
        #expect(keeper.tick(screens: [main, right], onScreen: [:], current: [:], at: at(14)).isEmpty)
        #expect(!keeper.waiting)
    }

    @Test func nothingIsPutBackWhileTheDisplaysDiffer() {
        var keeper = recorded()
        keeper.interrupt(at: at(10))
        #expect(keeper.tick(screens: [main], onScreen: [1: gathered], current: [1: gathered], at: at(20)).isEmpty)
        #expect(keeper.tick(screens: [main], onScreen: [1: gathered], current: [1: gathered], at: at(40)).isEmpty)
        #expect(keeper.waiting)
    }

    @Test func aWindowNotYetReachableStaysDueUntilHandled() {
        var keeper = recorded()
        keeper.interrupt(at: at(10))
        #expect(keeper.tick(screens: [main, right], onScreen: [1: gathered], current: [1: gathered], at: at(14)) == [1: onRight])
        keeper.handled([])
        #expect(keeper.tick(screens: [main, right], onScreen: [1: gathered], current: [1: gathered], at: at(16)) == [1: onRight])
    }

    @Test func recordingStartsAgainAfterTheExpiry() {
        var keeper = recorded()
        keeper.interrupt(at: at(10))
        let later = at(10 + FrameKeeper.expiry + 1)
        #expect(keeper.tick(screens: [main, right], onScreen: [1: gathered], current: [1: gathered], at: later).isEmpty)
        #expect(!keeper.waiting)
        #expect(keeper.frames == [1: gathered])
    }
}
