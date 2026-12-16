import ApplicationServices
import Foundation
import Testing
@testable import stagekeeper

/// A bookmark is dropped only when its window has closed, not when one reading of the windows
/// leaves it out (the app did not answer Accessibility, or the window is minimised).
@Suite struct PinsKeptTests {
    private typealias F = Story3Fixture

    private static func snapshot(_ windows: [LiveWindow]) -> Snapshot {
        Snapshot(windows: Dictionary(uniqueKeysWithValues: windows.map { ($0.id, $0) }),
                 order: windows.map(\.id), current: windows.map(\.id), stages: [])
    }

    private static func window(_ id: CGWindowID, title: String) -> LiveWindow {
        LiveWindow(id: id, pid: 1, bundleID: "com.example.Planner", appName: "Planner", title: title,
                   frame: .zero, element: AXUIElementCreateApplication(1))
    }

    private static func resolve(_ windows: [LiveWindow], existing: Set<CGWindowID>) -> [CGWindowID] {
        Desktops.acting(as: Desktop(key: F.deskActive, number: 1, spaceID: 0)) {
            Pins.resolve(snapshot(windows), existing: existing)
        }
    }

    private static func withPin(_ body: (Pin) throws -> Void) throws {
        try TemporaryRoots.with("pins-kept") { _ in
            let pin = try F.pin("Planner", title: "", desktop: F.deskActive, id: 77, boot: System.bootTime)
            try F.writeState(pins: [pin], wallpapers: nil, migrated: true)
            try body(pin)
        }
    }

    @Test func anOpenWindowMissingFromOneReadingKeepsItsBookmarkAndIsCarried() throws {
        try Self.withPin { pin in
            #expect(Self.resolve([], existing: [77]) == [77])
            let pins = try F.readState().pins
            #expect(pins == [pin])
            #expect(Self.resolve([Self.window(77, title: "")], existing: [77]) == [77])
        }
    }

    /// Another window of the app with the same title must not take the bookmark meanwhile.
    @Test func anOpenWindowsBookmarkDoesNotPassToAnotherWindowWithItsTitle() throws {
        try Self.withPin { pin in
            #expect(Self.resolve([Self.window(78, title: "")], existing: [77, 78]) == [77])
            let pins = try F.readState().pins
            #expect(pins == [pin])
        }
    }

    @Test func theBookmarkIsKeptWhenTheWindowServerCannotBeRead() throws {
        try Self.withPin { pin in
            _ = Self.resolve([], existing: [])
            let pins = try F.readState().pins
            #expect(pins == [pin])
        }
    }

    @Test func aClosedWindowLosesItsBookmark() throws {
        try Self.withPin { _ in
            #expect(Self.resolve([], existing: [1]) == [])
            let pins = try F.readState().pins
            #expect(pins == [])
        }
    }
}
