import Foundation
import Testing
@testable import stagekeeper

/// Epic 01-04 Story 1, criterion 5, for a `pending-loads.json` that is there but cannot be
/// opened: it counts as unreadable, not missing, so it is logged and moved aside, not written over.
@Suite struct UnopenablePendingFileStory1Tests {
    private static let active = "11111111-0000-0000-0000-00000000000A"
    private static let other = "33333333-0000-0000-0000-00000000000C"

    private static func plan() -> LoadPlan {
        let layout = Layout(savedAt: Date(timeIntervalSince1970: 1_796_688_000), bootTime: nil, stages: [
            SavedStage(id: UUID(), label: "Mail", color: nil, current: true, windows: []),
        ])
        let named = NamedLayout.make(name: "Work", layouts: [active: layout, other: layout], settings: Settings(),
                                     pins: [], now: Date(timeIntervalSince1970: 1_796_688_000))
        return LoadPlan.make(layout: named, existing: [active, other], active: active)
    }

    private static var aside: URL { Paths.root.appendingPathComponent("pending-loads.unreadable.json") }

    @Test func fileWithNoReadPermissionIsLoggedAndMovedAsideNotWrittenOver() throws {
        try TemporaryRoots.with("pending-no-permission") { roots in
            let original = Data("{\"kept\": true}".utf8)
            try original.write(to: Paths.pendingLoads)
            try FileManager.default.setAttributes([.posixPermissions: 0o000], ofItemAtPath: Paths.pendingLoads.path)
            defer { try? FileManager.default.setAttributes([.posixPermissions: 0o644], ofItemAtPath: Self.aside.path) }
            let logBefore = (try? Data(contentsOf: roots.logFile)) ?? Data()

            #expect(PendingLoadStore.entry(for: Self.other) == nil)
            let logAfter = (try? Data(contentsOf: roots.logFile)) ?? Data()
            #expect(logAfter.count > logBefore.count)

            #expect(throws: Never.self) { try PendingLoadStore.replace(with: Self.plan()) }
            try? FileManager.default.setAttributes([.posixPermissions: 0o644], ofItemAtPath: Self.aside.path)
            #expect((try? Data(contentsOf: Self.aside)) == original)
            #expect(PendingLoadStore.entry(for: Self.other)?.name == "Work")
        }
    }

    @Test func folderAtThePathIsMovedAsideNotLeftInTheWay() throws {
        try TemporaryRoots.with("pending-folder") { _ in
            try FileManager.default.createDirectory(at: Paths.pendingLoads, withIntermediateDirectories: true)
            #expect(PendingLoadStore.entry(for: Self.other) == nil)

            #expect(throws: Never.self) { try PendingLoadStore.replace(with: Self.plan()) }
            var isFolder: ObjCBool = false
            #expect(FileManager.default.fileExists(atPath: Self.aside.path, isDirectory: &isFolder) && isFolder.boolValue)
            #expect(PendingLoadStore.entry(for: Self.other)?.name == "Work")
        }
    }
}
