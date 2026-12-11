import Foundation
import Testing
@testable import stagekeeper

/// Epic 01-03 Story 2, audit round 1: names are stored trimmed (FR4), a reserved name is caught
/// after leading dots, and an unreadable file can be deleted by the name `layout list` prints.
@Suite struct StoredNameStory2Tests {
    private static func layout(_ name: String) -> NamedLayout {
        NamedLayout.make(name: name, layouts: [:], settings: Settings(), pins: [], now: Date(timeIntervalSince1970: 1_796_688_000))
    }

    private static func names() throws -> [String] {
        try NamedLayoutStore.list().compactMap { if case let .readable(layout) = $0 { return layout.name } else { return nil } }
    }

    @Test func saveStoresTheNameWithoutSurroundingSpaces() throws {
        try TemporaryRoots.with("01-03-2-trim-save") { _ in
            try NamedLayoutStore.save(Self.layout("  Work "), replace: false)
            #expect(try Self.names() == ["Work"])
            try NamedLayoutStore.save(Self.layout(" WORK  "), replace: true)
            #expect(try Self.names() == ["WORK"])
        }
    }

    @Test func renameStoresTheNameWithoutSurroundingSpaces() throws {
        try TemporaryRoots.with("01-03-2-trim-rename") { _ in
            try NamedLayoutStore.save(Self.layout("Work"), replace: false)
            try NamedLayoutStore.rename(from: "Work", to: " Office  ")
            #expect(try Self.names() == ["Office"])
        }
    }

    @Test func aReservedNameAfterLeadingDotsIsRefused() throws {
        try TemporaryRoots.with("01-03-2-dot-reserved") { _ in
            #expect(throws: NamedLayoutError.invalidName(". Before load x")) {
                try NamedLayoutStore.save(Self.layout(". Before load x"), replace: false)
            }
            let files = try FileManager.default.contentsOfDirectory(atPath: Paths.layouts.path)
            #expect(files.isEmpty)
        }
    }

    @Test func anUnreadableFileIsDeletedByTheNameListPrints() throws {
        try TemporaryRoots.with("01-03-2-delete-listed") { _ in
            let broken = Paths.layouts.appendingPathComponent("Broken.json")
            try Data("{ not json".utf8).write(to: broken)
            #expect(throws: Never.self) { try NamedLayoutStore.delete("Broken.json") }
            #expect(!FileManager.default.fileExists(atPath: broken.path))
        }
    }

    /// A rename to another key writes the new file before the old one goes, so no hidden file is
    /// ever made, and after a case-only rename the one file has the new spelling and content.
    @Test func renamesLeaveOnlyVisibleFiles() throws {
        try TemporaryRoots.with("01-03-2-no-aside") { _ in
            try NamedLayoutStore.save(Self.layout("work"), replace: false)
            try NamedLayoutStore.rename(from: "work", to: "Work")
            try NamedLayoutStore.rename(from: "Work", to: "Office")
            let files = try FileManager.default.contentsOfDirectory(atPath: Paths.layouts.path)
            #expect(files == ["Office.json"])
        }
    }
}

/// Audit round 2: a layout whose name ends ".json" is a layout of its own, never confused with the
/// layout named without it.
@Suite struct JSONSuffixStory2Tests {
    private static func layout(_ name: String, title: String) -> NamedLayout {
        let window = SavedWindow(bundleID: "com.example.Mail", appName: "Mail", title: title,
                                 frame: SavedRect(CGRect(x: 0, y: 40, width: 800, height: 600)), windowID: nil)
        let stage = SavedStage(id: UUID(uuidString: "C0000000-0000-0000-0000-000000000001")!, label: nil, color: nil, current: true, windows: [window])
        let desktop = Layout(savedAt: Date(timeIntervalSince1970: 1_796_688_000), bootTime: nil, stages: [stage], desktop: "main")
        return NamedLayout.make(name: name, layouts: ["main": desktop], settings: Settings(), pins: [],
                                now: Date(timeIntervalSince1970: 1_796_688_000))
    }

    @Test func aNameEndingJSONIsItsOwnLayout() throws {
        try TemporaryRoots.with("01-03-2-json-suffix") { _ in
            let report = Self.layout("Report", title: "Plain")
            let reportJSON = Self.layout("Report.json", title: "Suffixed")
            try NamedLayoutStore.save(reportJSON, replace: false)
            try NamedLayoutStore.save(report, replace: false)
            #expect(throws: NamedLayoutError.exists("Report.json")) {
                try NamedLayoutStore.save(Self.layout("Report.json", title: "Other"), replace: false)
            }
            try NamedLayoutStore.save(Self.layout("Report.json", title: "Replaced"), replace: true)
            #expect(try NamedLayoutStore.load(name: "Report") == report)
            #expect(try NamedLayoutStore.load(name: "Report.json") == Self.layout("Report.json", title: "Replaced"))

            try NamedLayoutStore.delete("Report.json")
            let left = try NamedLayoutStore.list().compactMap { entry -> NamedLayout? in
                if case let .readable(layout) = entry { return layout } else { return nil }
            }
            #expect(left == [report])
        }
    }

    /// With only "Report" stored, deleting "Report.json" finds nothing and leaves "Report".
    @Test func deletingANameEndingJSONNeverRemovesAReadableLayoutOfAnotherName() throws {
        try TemporaryRoots.with("01-03-2-json-delete-other") { _ in
            let report = Self.layout("Report", title: "Plain")
            try NamedLayoutStore.save(report, replace: false)
            #expect(throws: NamedLayoutError.notFound("Report.json")) { try NamedLayoutStore.delete("Report.json") }
            let left = try NamedLayoutStore.list().compactMap { entry -> NamedLayout? in
                if case let .readable(layout) = entry { return layout } else { return nil }
            }
            #expect(left == [report])
        }
    }
}
