import Foundation
import Testing
@testable import stagekeeper

/// 01-05 Story 6: the named layouts the radial menu's Save offers (FR12).
@Suite struct RadialLayoutsStory6Tests {
    private static func entry(_ name: String, at seconds: Double) -> NamedLayoutStore.Entry {
        .readable(NamedLayout.make(name: name, layouts: [:], settings: Settings(), pins: [],
                                   now: Date(timeIntervalSince1970: 1_796_688_000 + seconds)))
    }

    @Test func theEightSavedLastAreOfferedLatestFirst() {
        let layouts = (1...10).map { Self.entry("L\($0)", at: Double($0)) } + [.unreadable(fileName: "Broken.json")]
        #expect(LayoutsMenu.radial(layouts.shuffled()) == ["L10", "L9", "L8", "L7", "L6", "L5", "L4", "L3"])
    }

    @Test func fewerThanEightAreAllOffered() {
        #expect(LayoutsMenu.radial([Self.entry("B", at: 1), Self.entry("A", at: 1)]) == ["A", "B"])
        #expect(LayoutsMenu.radial([.unreadable(fileName: "Broken.json")]).isEmpty)
    }
}
