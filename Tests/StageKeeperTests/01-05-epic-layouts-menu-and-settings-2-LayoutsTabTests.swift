import Foundation
import Testing
@testable import stagekeeper

/// 01-05 Story 2: what the Layouts tab in Settings lists and deletes.
@Suite struct LayoutsTabStory2Tests {
    private static func named(_ name: String, at seconds: Double) -> NamedLayout {
        NamedLayout.make(name: name, layouts: [:], settings: Settings(), pins: [], now: Date(timeIntervalSince1970: 1_796_688_000 + seconds))
    }

    private static func rows() throws -> [LayoutsMenu.Row] {
        LayoutsMenu.rows(layouts: try NamedLayoutStore.layoutFiles(), backups: try NamedLayoutStore.backupFiles())
    }

    @Test func theTabListsLayoutsWithTheirDatesThenBackupsNewestFirst() throws {
        try TemporaryRoots.with("layouts-tab") { _ in
            try Data("{".utf8).write(to: Paths.layouts.appendingPathComponent("Broken.json"))
            for (n, name) in ["work", "Home"].enumerated() { try NamedLayoutStore.write(Self.named(name, at: Double(n))) }
            for (n, name) in ["Before load A", "Before load B"].enumerated() {
                try NamedLayoutStore.writeBackup(Self.named(name, at: Double(n)))
            }
            let rows = try Self.rows()
            #expect(rows.map(\.name) == ["Home", "work", "Broken.json", "Before load B", "Before load A"])
            #expect(rows.map(\.kind) == [.layout, .layout, .unreadable, .backup, .backup])
            #expect(rows.map { $0.savedAt?.timeIntervalSince1970 } == [1_796_688_001, 1_796_688_000, nil, 1_796_688_001, 1_796_688_000])
        }
    }

    /// Files copied by hand still hold the name of the one they were copied from.
    @Test func eachLineHasTheFileItWasReadFrom() throws {
        try TemporaryRoots.with("layouts-tab") { _ in
            try NamedLayoutStore.write(Self.named("Work", at: 0))
            let copy = Paths.layouts.appendingPathComponent("Work copy.json"), spaced = Paths.layouts.appendingPathComponent(" Work.json")
            for url in [copy, spaced] {
                try FileManager.default.copyItem(at: Paths.layouts.appendingPathComponent("Work.json"), to: url)
            }
            let rows = try Self.rows()
            #expect(Set(rows.map(\.file.lastPathComponent)) == ["Work.json", "Work copy.json", " Work.json"])
            #expect(Set(rows.map(\.id)).count == 3)
            #expect(rows.first { $0.file.lastPathComponent == "Work copy.json" }?.name == "Work copy")
            #expect(try NamedLayoutStore.load(name: "Work copy").name == "Work copy")

            try NamedLayoutStore.rename(file: copy, to: "Home")
            #expect(throws: NamedLayoutError.exists("Work")) { try NamedLayoutStore.rename(file: spaced, to: "Work") }
            #expect(Set(try Self.rows().map(\.file.lastPathComponent)) == ["Work.json", "Home.json", " Work.json"])
        }
    }

    /// A name cut to 200 bytes just after a space is still the same layout.
    @Test func aLongNameCutAtASpaceIsFoundAgainAndNotOverwritten() throws {
        try TemporaryRoots.with("layouts-tab") { _ in
            let long = String(repeating: "a", count: 199) + " second half"
            #expect(NamedLayoutStore.key(for: NamedLayoutStore.fileName(for: long)) == NamedLayoutStore.key(for: long))
            try NamedLayoutStore.save(Self.named(long, at: 1), replace: false)
            try NamedLayoutStore.save(Self.named("Work", at: 2), replace: false)
            #expect(try Self.rows().map(\.name) == [long, "Work"])
            let work = try #require(try Self.rows().last).file
            #expect(throws: NamedLayoutError.exists(long)) { try NamedLayoutStore.rename(file: work, to: long) }
            #expect(throws: NamedLayoutError.exists(long)) { try NamedLayoutStore.save(Self.named(long, at: 3), replace: false) }
            #expect(try Self.rows().map { $0.savedAt?.timeIntervalSince1970 } == [1_796_688_001, 1_796_688_002])
        }
    }

    /// The disk decides which names are one file; on one that tells these apart they are two layouts.
    @Test(arguments: [("Straße", "Strasse"), ("ΟΔΟΣ", "οδος"), ("ſet", "set")])
    func aNameTheDiskTakesForAnotherLayoutsIsNotOverwritten(_ first: String, _ second: String) throws {
        try TemporaryRoots.with("layouts-tab") { _ in
            try NamedLayoutStore.save(Self.named(first, at: 1), replace: false)
            let other = Paths.layouts.appendingPathComponent("\(second).json")
            guard FileManager.default.fileExists(atPath: other.path) else { return }
            try NamedLayoutStore.save(Self.named("Work", at: 2), replace: false)
            let work = try #require(try Self.rows().first { $0.name == "Work" }).file
            #expect(throws: NamedLayoutError.exists(first)) { try NamedLayoutStore.rename(file: work, to: second) }
            #expect(throws: NamedLayoutError.exists(first)) { try NamedLayoutStore.checkSave(second, replace: false) }
            #expect(Set(try Self.rows().map(\.name)) == [first, "Work"])

            // Replacing it on purpose, or renaming it so, leaves one file with the new name.
            try NamedLayoutStore.save(Self.named(second, at: 3), replace: true)
            #expect(Set(try Self.rows().map(\.name)) == [second, "Work"])
            let file = try #require(try Self.rows().first { $0.name == second }).file
            try NamedLayoutStore.rename(file: file, to: first)
            #expect(Set(try Self.rows().map(\.name)) == [first, "Work"])
        }
    }

    @Test(arguments: [".\u{200B}.a", "\u{200B}. a \u{200B}", " .. a"])
    func aNameStartingWithDotsAndSpacesIsNotAHiddenFile(_ name: String) throws {
        try TemporaryRoots.with("layouts-tab") { _ in
            #expect(NamedLayoutStore.fileName(for: name) == "a")
            try NamedLayoutStore.save(Self.named(name, at: 1), replace: false)
            #expect(try Self.rows().count == 1)
            #expect(throws: NamedLayoutError.self) { try NamedLayoutStore.checkSave(name, replace: false) }
        }
    }

    /// A file gone since the tab was read is reported by its name.
    @Test func aFileAlreadyGoneIsReportedByName() throws {
        try TemporaryRoots.with("layouts-tab") { _ in
            try NamedLayoutStore.write(Self.named("Work", at: 0))
            let file = try #require(try Self.rows().first).file
            try NamedLayoutStore.delete(file: file)
            #expect(try Self.rows().isEmpty)
            #expect(throws: NamedLayoutError.notFound("Work")) { try NamedLayoutStore.delete(file: file) }
            #expect(throws: NamedLayoutError.notFound("Work")) { try NamedLayoutStore.rename(file: file, to: "Home") }
        }
    }

    @Test func eachChangeToALayoutOrABackupIsNoticed() throws {
        try TemporaryRoots.with("layouts-tab") { _ in
            try NamedLayoutStore.write(Self.named("Work", at: 0))
            try NamedLayoutStore.writeBackup(Self.named("Before load A", at: 0))
            let steps: [() throws -> Void] = [
                { try NamedLayoutStore.save(Self.named("Work", at: 5), replace: true) },
                { try NamedLayoutStore.rename(from: "Work", to: "Home") },
                { try NamedLayoutStore.delete("Home") },
                { try FileManager.default.removeItem(at: NamedLayoutStore.backupFiles()[0].url) },
            ]
            for step in steps {
                let before = NamedLayoutStore.changed
                #expect(NamedLayoutStore.changed == before)
                try step()
                #expect(NamedLayoutStore.changed != before)
            }
        }
    }
}
