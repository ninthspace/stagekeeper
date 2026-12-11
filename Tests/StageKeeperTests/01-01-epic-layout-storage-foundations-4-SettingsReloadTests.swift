import Foundation
import Testing
@testable import stagekeeper

/// 01-01 Story 4: `Settings.current` reads `settings.json` again when its modification date
/// changes, and not after its own write.
@Suite struct SettingsReloadStory4Tests {
    private final class Counter: @unchecked Sendable {
        private let lock = NSLock()
        private var value = 0
        func add() { lock.lock(); value += 1; lock.unlock() }
        var count: Int { lock.lock(); defer { lock.unlock() }; return value }
    }

    private static func write(_ json: String, to url: URL, modified: Date) throws {
        try Data(json.utf8).write(to: url)
        try FileManager.default.setAttributes([.modificationDate: modified], ofItemAtPath: url.path)
    }

    @Test func aFileReplacedWithALaterDateIsReadAgain() throws {
        try TemporaryRoots.with("settings-reload") { _ in
            let url = Paths.settings
            let first = Date(timeIntervalSince1970: 1_796_688_000)
            try Self.write(##"{"palette":[{"name":"Red","hex":"#FF0000"}],"fetchShortcut":{"keyCode":3,"modifiers":786432}}"##,
                           to: url, modified: first)
            let before = Settings.current
            #expect(before.palette?.map(\.hex) == ["#FF0000"])

            try Self.write(##"{"palette":[{"name":"Blue","hex":"#0000FF"}],"fetchShortcut":{"keyCode":5,"modifiers":786432},"backShortcut":{"keyCode":7,"modifiers":786432}}"##,
                           to: url, modified: first.addingTimeInterval(10))
            let after = Settings.current
            #expect(after.palette?.map(\.hex) == ["#0000FF"])
            #expect(after.fetchShortcut?.keyCode == 5)
            #expect(after.backShortcut?.keyCode == 7)
        }
    }

    @Test func anUpdateDoesNotReadTheFileAgain() throws {
        try TemporaryRoots.with("settings-reload") { _ in
            let reads = Counter()
            try Settings.$onRead.withValue({ reads.add() }) {
                _ = Settings.current
                let afterFirst = reads.count
                #expect(afterFirst == 1)
                Settings.update { $0.fetchShortcut = Shortcut(keyCode: 9, modifiers: 786432) }
                #expect(FileManager.default.fileExists(atPath: Paths.settings.path))
                let again = Settings.current
                #expect(again.fetchShortcut?.keyCode == 9)
                #expect(reads.count == afterFirst)
            }
        }
    }
}
