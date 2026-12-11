import Foundation
import Testing
@testable import stagekeeper

/// Epic 01-02 Story 4: a save the decider asked for is not written when the window read itself
/// is too short, whatever the engine's count.
@Suite struct ShortReadStory4Tests {
    private static let t0 = Date(timeIntervalSince1970: 1_796_688_000)
    private static func at(_ seconds: TimeInterval) -> Date { t0.addingTimeInterval(seconds) }

    private static func clear() -> AutoSave.Inputs {
        AutoSave.Inputs(appStarted: at(-3600), windowCount: 10, lastSavedWindowCount: 10)
    }

    @Test func aSaveIsNotWrittenFromAReadWithFewerThanHalfTheSavedWindows() {
        // The engine still counts 10 windows; the read found 4 of the 10 the last save listed.
        let inputs = Self.clear()
        #expect(!AutoSave.mayWrite(inputs, readCount: 4))
        #expect(!AutoSave.mayWrite(inputs, readCount: 0))
        #expect(AutoSave.mayWrite(inputs, readCount: 5))
    }
}
