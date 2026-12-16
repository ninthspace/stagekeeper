import Foundation
import Testing
@testable import stagekeeper

/// Epic 01-04 Story 3, criterion 8 ("`Pins` … use[s]" `AgentState.update`): the bookmarks are
/// read and written in one update, so a bookmark list written meanwhile (a load) is not put back
/// to the list read before it.
@Suite struct PinsUnderLockStory3Tests {
    private typealias F = Story3Fixture

    private static let noWindows = Snapshot(windows: [:], order: [], current: [], stages: [])

    /// A load writes new bookmarks while `Pins.resolve` runs. The load's update holds the lock
    /// for 0.3 s; resolve starts 0.1 s in. Read outside the lock, resolve would read the old
    /// bookmark, drop it (its window is gone this boot) and write an empty list over the load's.
    @Test func resolveDoesNotWriteOverBookmarksLoadedMeanwhile() throws {
        try TemporaryRoots.with("01-04-3-pins-lock") { roots in
            let stale = try F.pin("Xcode", title: "Old", desktop: F.deskActive, id: 77, boot: System.bootTime)
            let loaded = try F.pin("Photos", title: "Album", desktop: F.deskActive, id: 0, boot: .distantPast)
            try F.writeState(pins: [stale], wallpapers: F.originalWallpapers, migrated: true)

            let group = DispatchGroup()
            group.enter()
            Thread {
                roots.bind {
                    try? AgentState.update { state in
                        Thread.sleep(forTimeInterval: 0.3)
                        state.pins = [loaded]
                    }
                }
                group.leave()
            }.start()
            group.enter()
            Thread {
                Thread.sleep(forTimeInterval: 0.1)
                roots.bind {
                    Desktops.acting(as: Desktop(key: F.deskActive, number: 1, spaceID: 0)) {
                        _ = Pins.resolve(Self.noWindows, existing: [1])
                    }
                }
                group.leave()
            }.start()
            group.wait()

            let state = try F.readState()
            #expect(state.pins == [loaded])
            #expect(state.originalWallpapers == F.originalWallpapers)
        }
    }
}
