import Foundation
import Testing
@testable import stagekeeper

/// Acceptance tests for epic 01-04 Story 3, "Applying a load to files and settings": `state.json`
/// changed under one lock.
///
/// Shape these tests build to, where the story leaves it open:
///
/// - `AgentState.update(_ change: (inout AgentState) -> Void)` reads `state.json`, applies
///   `change` and writes the result, holding one lock from the read to the write. It may be
///   declared `throws` or `rethrows`; the tests call it with `try?`.
///
/// Each update runs on its own thread with the temporary roots bound there, and its change
/// waits 0.3 s between the read and the write, so the two updates overlap. A plain
/// read-modify-write then reads the same file twice and the second write loses the first change.
@Suite struct AgentStateUpdateStory3Tests {
    private typealias F = Story3Fixture

    /// Runs `bodies` at once, each on its own thread with `roots` bound, and waits for all.
    private static func together(_ roots: TemporaryRoots, _ bodies: [() -> Void]) {
        let group = DispatchGroup()
        for body in bodies {
            group.enter()
            let thread = Thread {
                roots.bind { body() }
                group.leave()
            }
            thread.start()
        }
        group.wait()
    }

    /// Criterion 8: "`AgentState.update(_:)` reads, changes and writes `state.json` under one
    /// lock. … Two concurrent updates, one to `pins` and one to `originalWallpapers`, both land.
    /// Control: plain read-modify-write loses one and fails."
    @Test func twoConcurrentUpdatesBothLand() throws {
        try TemporaryRoots.with("01-04-3-state-lock") { roots in
            let pin = try F.pin("Notes", title: "Shopping", desktop: F.deskActive, id: 301)
            let wallpapers = ["1@\(F.deskActive)": "file:///Users/example/Pictures/Beach.jpg"]
            try F.writeState(pins: nil, wallpapers: nil, migrated: true)

            Self.together(roots, [
                {
                    try? AgentState.update { state in
                        Thread.sleep(forTimeInterval: 0.3)
                        state.pins = [pin]
                    }
                },
                {
                    try? AgentState.update { state in
                        Thread.sleep(forTimeInterval: 0.3)
                        state.originalWallpapers = wallpapers
                    }
                },
            ])

            let state = try F.readState()
            #expect(state.pins == [pin])
            #expect(state.originalWallpapers == wallpapers)
            #expect(state.manualSavesMigrated == true)
        }
    }

    /// Criterion 8: an update keeps every field it does not change. One update at a time.
    @Test func anUpdateKeepsTheFieldsItDoesNotChange() throws {
        try TemporaryRoots.with("01-04-3-state-keep") { _ in
            let pin = try F.pin("Notes", title: "Shopping", desktop: F.deskActive, id: 301)
            try F.writeState(pins: [pin], wallpapers: F.originalWallpapers, migrated: true)
            let newPin = try F.pin("Slack", title: "General", desktop: F.deskPending, id: 302)

            try? AgentState.update { $0.pins = [newPin] }

            let state = try F.readState()
            #expect(state.pins == [newPin])
            #expect(state.originalWallpapers == F.originalWallpapers)
            #expect(state.manualSavesMigrated == true)
        }
    }
}
