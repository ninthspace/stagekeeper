import Foundation
import Testing
@testable import stagekeeper

/// Acceptance tests for epic 01-02 Story 1, "Manual save and Restore as a checkpoint" (FR2, FR14).
///
/// Every test runs inside `TemporaryRoots.with`, so nothing here touches the user's folders.
/// Fixture layouts name their desktop and carry no boot time, so writing them needs no live
/// state, no Accessibility and no desktop call. Files are compared byte for byte where a
/// criterion says a file is unchanged, and by decoded stages where it says a file holds a layout.
@Suite struct ManualCheckpointStory1Tests {
    // MARK: - Helpers

    private static let fm = FileManager.default
    private static let savedAt = Date(timeIntervalSince1970: 1_796_688_000) // 2026-12-08

    private static var encoder: JSONEncoder {
        let e = JSONEncoder()
        e.outputFormatting = [.prettyPrinted, .sortedKeys]
        e.dateEncodingStrategy = .iso8601
        return e
    }

    private static var decoder: JSONDecoder {
        let d = JSONDecoder()
        d.dateDecodingStrategy = .iso8601
        return d
    }

    private static func desktopsFolder(_ roots: TemporaryRoots) throws -> URL {
        let folder = roots.root.appendingPathComponent("Desktops", isDirectory: true)
        try fm.createDirectory(at: folder, withIntermediateDirectories: true)
        return folder
    }

    private static func working(_ roots: TemporaryRoots, _ d: String) throws -> URL {
        try desktopsFolder(roots).appendingPathComponent("\(d).json")
    }

    private static func manual(_ roots: TemporaryRoots, _ d: String) throws -> URL {
        try desktopsFolder(roots).appendingPathComponent("\(d).saved.json")
    }

    private static func previous(_ roots: TemporaryRoots, _ d: String) throws -> URL {
        try desktopsFolder(roots).appendingPathComponent("\(d).previous.json")
    }

    private static func window(_ app: String, x: Double = 0) -> SavedWindow {
        SavedWindow(bundleID: "com.example.\(app)", appName: app, title: "\(app) window",
                    frame: SavedRect(CGRect(x: x, y: 40, width: 800, height: 600)), windowID: nil)
    }

    private static func stage(_ id: UUID = UUID(), label: String? = nil, color: String? = nil,
                              current: Bool = false, app: String, x: Double = 0) -> SavedStage
    {
        SavedStage(id: id, label: label, color: color, current: current, windows: [window(app, x: x)])
    }

    /// A one-stage layout told apart by its label.
    private static func layout(_ tag: String, desktop: String) -> Layout {
        Layout(savedAt: savedAt, bootTime: nil,
               stages: [stage(label: tag, color: "#0090FF", current: true, app: tag)], desktop: desktop)
    }

    /// Writes `layout` to `url` as the fixture, without going through the store.
    private static func put(_ layout: Layout, _ url: URL) throws {
        var stored = layout
        stored.desktop = nil
        try encoder.encode(stored).write(to: url)
    }

    private static func stages(at url: URL) throws -> [SavedStage] {
        try decoder.decode(Layout.self, from: Data(contentsOf: url)).stages
    }

    private static func bytes(_ url: URL) throws -> Data { try Data(contentsOf: url) }

    private static func listing(_ folder: URL) throws -> Set<String> {
        Set(try fm.contentsOfDirectory(atPath: folder.path))
    }

    /// The file's inode number: a rename into place gives the target a new one.
    private static func inode(_ url: URL) throws -> UInt64 {
        let attributes = try fm.attributesOfItem(atPath: url.path)
        return (attributes[.systemFileNumber] as? NSNumber)?.uint64Value ?? 0
    }

    /// The criterion 1 fixture: desktop `d` with a working file, a manual save and a previous
    /// manual save, each with different content.
    struct WriteFixture {
        let d: String
        let working: URL
        let manual: URL
        let previous: URL
        let oldWorking: Data
        let oldManual: Data
        let oldPrevious: Data
        let new: Layout
    }

    private static func writeFixture(_ roots: TemporaryRoots, withPrevious: Bool = true) throws -> WriteFixture {
        let d = "desk-write"
        let workingURL = try working(roots, d)
        let manualURL = try manual(roots, d)
        let previousURL = try previous(roots, d)
        try put(layout("Old working", desktop: d), workingURL)
        try put(layout("Old manual", desktop: d), manualURL)
        if withPrevious { try put(layout("Older manual", desktop: d), previousURL) }
        let oldPrevious = try withPrevious ? bytes(previousURL) : Data()
        return WriteFixture(d: d, working: workingURL, manual: manualURL, previous: previousURL,
                            oldWorking: try bytes(workingURL), oldManual: try bytes(manualURL),
                            oldPrevious: oldPrevious,
                            new: layout("New layout", desktop: d))
    }

    // MARK: - Criterion 1: write kinds

    /// "A `.working` write changes only `<d>.json`."
    @Test func aWorkingWriteChangesOnlyTheWorkingFile() throws {
        try TemporaryRoots.with("01-02-1-working") { roots in
            let f = try Self.writeFixture(roots)
            let folder = try Self.desktopsFolder(roots)
            let before = try Self.listing(folder)

            try LayoutStore.write(f.new, kind: .working)

            #expect(try Self.stages(at: f.working) == f.new.stages)
            #expect(try Self.bytes(f.manual) == f.oldManual)
            #expect(try Self.bytes(f.previous) == f.oldPrevious)
            #expect(try Self.listing(folder) == before)
        }
    }

    /// Control: "the same write as `.manual` changes both" `.saved.json` and `.previous.json`.
    @Test func controlTheSameWriteAsManualChangesTheManualAndPreviousFiles() throws {
        try TemporaryRoots.with("01-02-1-working-control") { roots in
            let f = try Self.writeFixture(roots)

            try LayoutStore.write(f.new, kind: .manual)

            #expect(try Self.bytes(f.manual) != f.oldManual)
            #expect(try Self.bytes(f.previous) != f.oldPrevious)
        }
    }

    /// "A `.manual` write makes `.previous.json` equal to the old `.saved.json` bytes, and
    /// `.saved.json` and `<d>.json` equal to the new layout."
    @Test func aManualWriteKeepsTheOldManualSaveAsPreviousAndWritesBoth() throws {
        try TemporaryRoots.with("01-02-1-manual") { roots in
            let f = try Self.writeFixture(roots)

            try LayoutStore.write(f.new, kind: .manual)

            #expect(try Self.bytes(f.previous) == f.oldManual)
            #expect(try Self.stages(at: f.manual) == f.new.stages)
            #expect(try Self.stages(at: f.working) == f.new.stages)
        }
    }

    /// "A `.manual` write with no earlier `.saved.json` writes no `.previous.json`."
    @Test func aManualWriteWithNoEarlierManualSaveWritesNoPrevious() throws {
        try TemporaryRoots.with("01-02-1-manual-first") { roots in
            let d = "desk-first"
            let workingURL = try Self.working(roots, d)
            try Self.put(Self.layout("Old working", desktop: d), workingURL)
            let new = Self.layout("New layout", desktop: d)

            try LayoutStore.write(new, kind: .manual)

            let previousURL = try Self.previous(roots, d)
            #expect(!Self.fm.fileExists(atPath: previousURL.path))
            #expect(try Self.stages(at: Self.manual(roots, d)) == new.stages)
            #expect(try Self.stages(at: workingURL) == new.stages)
        }
    }

    /// "Every write goes through `AtomicFile.write`": each file a `.manual` write produces is a
    /// new file renamed into place (new inode; a hard link to the old file still reads the old
    /// bytes), and no temporary file is left in the folder.
    @Test func aManualWriteReplacesEachFileByRenameAndLeavesNoTemporaryFile() throws {
        try TemporaryRoots.with("01-02-1-atomic") { roots in
            let f = try Self.writeFixture(roots)
            let folder = try Self.desktopsFolder(roots)
            let before = try Self.listing(folder)
            var links: [(url: URL, link: URL, old: Data, inode: UInt64)] = []
            for (n, url) in [f.working, f.manual, f.previous].enumerated() {
                let link = roots.base.appendingPathComponent("link-\(n).json")
                try Self.fm.linkItem(at: url, to: link)
                links.append((url, link, try Self.bytes(url), try Self.inode(url)))
            }

            try LayoutStore.write(f.new, kind: .manual)

            for entry in links {
                #expect(try Self.inode(entry.url) != entry.inode, "\(entry.url.lastPathComponent) was written in place")
                #expect(try Self.bytes(entry.link) == entry.old, "\(entry.url.lastPathComponent) was written in place")
            }
            #expect(try Self.listing(folder) == before)
        }
    }

    /// "Every write goes through `AtomicFile.write`": a `.working` write replaces `<d>.json` by
    /// rename and leaves no temporary file.
    @Test func aWorkingWriteReplacesTheWorkingFileByRenameAndLeavesNoTemporaryFile() throws {
        try TemporaryRoots.with("01-02-1-atomic-working") { roots in
            let f = try Self.writeFixture(roots)
            let folder = try Self.desktopsFolder(roots)
            let before = try Self.listing(folder)
            let link = roots.base.appendingPathComponent("link-working.json")
            try Self.fm.linkItem(at: f.working, to: link)
            let oldInode = try Self.inode(f.working)

            try LayoutStore.write(f.new, kind: .working)

            #expect(try Self.inode(f.working) != oldInode)
            #expect(try Self.bytes(link) == f.oldWorking)
            #expect(try Self.listing(folder) == before)
        }
    }

    /// "Every write goes through `AtomicFile.write`" (FR14: "a write that fails before the
    /// rename leaves the old content"): with the folder read-only, a `.manual` write throws and
    /// all three files keep their old bytes, with no file added.
    @Test func aManualWriteInAReadOnlyFolderThrowsAndChangesNoFile() throws {
        try TemporaryRoots.with("01-02-1-atomic-readonly") { roots in
            let f = try Self.writeFixture(roots)
            let folder = try Self.desktopsFolder(roots)
            let before = try Self.listing(folder)

            try Self.fm.setAttributes([.posixPermissions: 0o555], ofItemAtPath: folder.path)
            defer { try? Self.fm.setAttributes([.posixPermissions: 0o755], ofItemAtPath: folder.path) }
            #expect(throws: (any Error).self) { try LayoutStore.write(f.new, kind: .manual) }

            #expect(try Self.bytes(f.working) == f.oldWorking)
            #expect(try Self.bytes(f.manual) == f.oldManual)
            #expect(try Self.bytes(f.previous) == f.oldPrevious)
            #expect(try Self.listing(folder) == before)
        }
    }

    // MARK: - Criterion 2: loadAll

    /// "`LayoutStore.loadAll()` on a root holding `X.json`, `X.saved.json`, `X.previous.json`
    /// and `Y.json` returns exactly two layouts, for desktops "X" and "Y"."
    @Test func loadAllReturnsOneLayoutPerDesktopAndSkipsManualAndPreviousFiles() throws {
        try TemporaryRoots.with("01-02-1-loadall") { roots in
            let xWorking = Self.layout("X working", desktop: "X")
            let yWorking = Self.layout("Y working", desktop: "Y")
            try Self.put(xWorking, Self.working(roots, "X"))
            try Self.put(Self.layout("X manual", desktop: "X"), Self.manual(roots, "X"))
            try Self.put(Self.layout("X previous", desktop: "X"), Self.previous(roots, "X"))
            try Self.put(yWorking, Self.working(roots, "Y"))

            let layouts = LayoutStore.loadAll()

            #expect(layouts.count == 2)
            #expect(Set(layouts.compactMap(\.desktop)) == ["X", "Y"])
            #expect(layouts.first { $0.desktop == "X" }?.stages == xWorking.stages)
            #expect(layouts.first { $0.desktop == "Y" }?.stages == yWorking.stages)
        }
    }

    /// Control: "today's filter, which drops only `.previous.json`, returns three and fails."
    @Test func controlTodaysFilterReturnsThreeFilesForTheSameRoot() throws {
        try TemporaryRoots.with("01-02-1-loadall-control") { roots in
            try Self.put(Self.layout("X working", desktop: "X"), Self.working(roots, "X"))
            try Self.put(Self.layout("X manual", desktop: "X"), Self.manual(roots, "X"))
            try Self.put(Self.layout("X previous", desktop: "X"), Self.previous(roots, "X"))
            try Self.put(Self.layout("Y working", desktop: "Y"), Self.working(roots, "Y"))

            let files = try Self.fm.contentsOfDirectory(at: Self.desktopsFolder(roots), includingPropertiesForKeys: nil)
            let todays = files.filter { $0.pathExtension == "json" && !$0.lastPathComponent.hasSuffix(".previous.json") }

            #expect(todays.count == 3)
            #expect(todays.count != 2)
        }
    }

    // MARK: - Criterion 3: loadManual

    /// "`LayoutStore.loadManual(_ desktop:)` returns `<d>.saved.json`'s content, not
    /// `<d>.json`'s, for a fixture where the two differ."
    @Test func loadManualReturnsTheManualSaveNotTheWorkingLayout() throws {
        try TemporaryRoots.with("01-02-1-loadmanual") { roots in
            let d = "desk-manual"
            let workingLayout = Self.layout("Working", desktop: d)
            let manualLayout = Self.layout("Manual", desktop: d)
            try Self.put(workingLayout, Self.working(roots, d))
            try Self.put(manualLayout, Self.manual(roots, d))

            let loaded = try LayoutStore.loadManual(d)

            #expect(loaded.stages == manualLayout.stages)
            #expect(loaded.stages != workingLayout.stages)
        }
    }

    /// "When there is no manual save, it throws an error that names `<d>.saved.json` and says
    /// to use **Save Layout** first."
    @Test func loadManualWithNoManualSaveThrowsNamingTheFileAndSaveLayout() throws {
        try TemporaryRoots.with("01-02-1-loadmanual-missing") { roots in
            let d = "desk-nomanual"
            try Self.put(Self.layout("Working", desktop: d), Self.working(roots, d))

            var message: String?
            do {
                _ = try LayoutStore.loadManual(d)
            } catch {
                message = String(describing: error) + "\n" + error.localizedDescription
            }

            let text = try #require(message, "loadManual did not throw")
            #expect(text.contains("\(d).saved.json"))
            #expect(text.contains("Save Layout"))
        }
    }

    // MARK: - Criterion 4: writeKind

    /// "`LayoutStore.writeKind(automatic:)` returns `.working` for `true` and `.manual` for `false`."
    @Test func writeKindIsWorkingForAutomaticAndManualOtherwise() {
        #expect(LayoutStore.writeKind(automatic: true) == .working)
        #expect(LayoutStore.writeKind(automatic: false) == .manual)
    }

    // MARK: - Criterion 6: identity changes reach the manual save

    private static let idA = UUID(uuidString: "AAAAAAAA-0000-0000-0000-000000000001")!
    private static let idB = UUID(uuidString: "BBBBBBBB-0000-0000-0000-000000000002")!
    private static let idC = UUID(uuidString: "CCCCCCCC-0000-0000-0000-000000000003")!

    /// Stage A labelled and coloured, B labelled, C coloured only.
    private static func identityLayout(_ desktop: String, x: Double = 0) -> Layout {
        Layout(savedAt: savedAt, bootTime: nil, stages: [
            stage(idA, label: "Alpha", color: "#FF0000", current: true, app: "Mail", x: x),
            stage(idB, label: "Bravo", app: "Safari", x: x),
            stage(idC, color: "#00FF00", app: "Notes", x: x),
        ], desktop: desktop)
    }

    private static func stage(_ id: UUID, in layout: Layout) -> SavedStage? {
        layout.stages.first { $0.id == id }
    }

    /// "A label ... change is also applied to the stage with the same ID": `applyingIdentity`.
    @Test func applyingALabelChangesOnlyThatStagesLabel() {
        let before = Self.identityLayout("desk-id")

        let after = LayoutStore.applyingIdentity(.label(Self.idB, "Beta"), to: before)

        var expected = Self.stage(Self.idB, in: before)!
        expected.label = "Beta"
        #expect(Self.stage(Self.idB, in: after) == expected)
        #expect(Self.stage(Self.idA, in: after) == Self.stage(Self.idA, in: before))
        #expect(Self.stage(Self.idC, in: after) == Self.stage(Self.idC, in: before))
        #expect(after.stages.count == before.stages.count)
    }

    /// "A ... colour ... change is also applied to the stage with the same ID": `applyingIdentity`.
    @Test func applyingAColourChangesOnlyThatStagesColour() {
        let before = Self.identityLayout("desk-id")

        let after = LayoutStore.applyingIdentity(.colour(Self.idC, "#0000FF"), to: before)

        var expected = Self.stage(Self.idC, in: before)!
        expected.color = "#0000FF"
        #expect(Self.stage(Self.idC, in: after) == expected)
        #expect(Self.stage(Self.idA, in: after) == Self.stage(Self.idA, in: before))
        #expect(Self.stage(Self.idB, in: after) == Self.stage(Self.idB, in: before))
        #expect(after.stages.count == before.stages.count)
    }

    /// "A ... forget ... change is also applied to the stage with the same ID": `applyingIdentity`.
    @Test func applyingAForgetRemovesOnlyThatStage() {
        let before = Self.identityLayout("desk-id")

        let after = LayoutStore.applyingIdentity(.forget(Self.idA), to: before)

        #expect(Self.stage(Self.idA, in: after) == nil)
        #expect(Self.stage(Self.idB, in: after) == Self.stage(Self.idB, in: before))
        #expect(Self.stage(Self.idC, in: after) == Self.stage(Self.idC, in: before))
    }

    /// "A ... delete change is also applied to the stage with the same ID": `applyingIdentity`.
    @Test func applyingADeleteRemovesThatStageAndKeepsTheOthersIdentities() {
        let before = Self.identityLayout("desk-id")

        let after = LayoutStore.applyingIdentity(.delete(Self.idB), to: before)

        #expect(Self.stage(Self.idB, in: after) == nil)
        #expect(!after.stages.contains { $0.label == "Bravo" })
        #expect(Self.stage(Self.idA, in: after)?.label == "Alpha")
        #expect(Self.stage(Self.idA, in: after)?.color == "#FF0000")
        #expect(Self.stage(Self.idC, in: after)?.color == "#00FF00")
    }

    /// "applied to the stage with the same ID": a change for an ID the manual save does not
    /// hold changes nothing.
    @Test func applyingAChangeForAnIDNotInTheLayoutChangesNothing() {
        let before = Self.identityLayout("desk-id")
        let other = UUID()

        #expect(LayoutStore.applyingIdentity(.label(other, "Beta"), to: before).stages == before.stages)
        #expect(LayoutStore.applyingIdentity(.colour(other, "#0000FF"), to: before).stages == before.stages)
        #expect(LayoutStore.applyingIdentity(.forget(other), to: before).stages == before.stages)
        #expect(LayoutStore.applyingIdentity(.delete(other), to: before).stages == before.stages)
    }

    /// The criterion 6 fixture: desktop `d` whose working file and manual save both hold A, B
    /// and C (with different frames, so the two files differ), and a previous manual save.
    private static func identityFixture(_ roots: TemporaryRoots, _ d: String) throws -> (manual: Data, previous: Data) {
        try put(identityLayout(d, x: 0), working(roots, d))
        try put(identityLayout(d, x: 100), manual(roots, d))
        try put(layout("Older manual", desktop: d), previous(roots, d))
        return (try bytes(manual(roots, d)), try bytes(previous(roots, d)))
    }

    /// "After forgetting stage A and relabelling stage B, a Restore from the manual save brings
    /// back neither A nor B's old label", "without changing `.previous.json`".
    @Test func afterForgetAndRelabelTheManualSaveHoldsNeitherAnorBsOldLabel() throws {
        try TemporaryRoots.with("01-02-1-identity") { roots in
            let d = "desk-identity"
            let old = try Self.identityFixture(roots, d)

            try Actions.forget(Self.idA)
            try Actions.setLabel(of: Self.idB, "Beta")

            let restored = try LayoutStore.loadManual(d)
            #expect(Self.stage(Self.idA, in: restored) == nil)
            #expect(!restored.stages.contains { $0.label == "Alpha" })
            #expect(Self.stage(Self.idB, in: restored)?.label == "Beta")
            #expect(!restored.stages.contains { $0.label == "Bravo" })
            #expect(try Self.bytes(Self.previous(roots, d)) == old.previous)

            // Control: "a manual save left as it was still holds A".
            let untouched = try Self.decoder.decode(Layout.self, from: old.manual)
            #expect(Self.stage(Self.idA, in: untouched)?.label == "Alpha")
            #expect(Self.stage(Self.idB, in: untouched)?.label == "Bravo")
        }
    }

    /// "A ... colour ... change is also applied to the stage with the same ID in
    /// `<d>.saved.json`, without changing `.previous.json`." (`Actions.setColour`)
    @Test func aColourChangeReachesTheManualSaveWithoutChangingPrevious() throws {
        try TemporaryRoots.with("01-02-1-identity-colour") { roots in
            let d = "desk-colour"
            let old = try Self.identityFixture(roots, d)

            try Actions.setColour(of: Self.idC, "#0000FF")

            let restored = try LayoutStore.loadManual(d)
            #expect(Self.stage(Self.idC, in: restored)?.color == "#0000FF")
            #expect(try Self.bytes(Self.previous(roots, d)) == old.previous)
        }
    }

    // MARK: - Criterion 7: migrateManualSaves

    /// The criterion 7 fixture: M1 and M2 with only a working file, M3 with its own manual save.
    private static func migrationFixture(_ roots: TemporaryRoots) throws -> (m1: Data, m2: Data, m3Manual: Data) {
        try put(layout("M1 working", desktop: "M1"), working(roots, "M1"))
        try put(layout("M2 working", desktop: "M2"), working(roots, "M2"))
        try put(layout("M3 working", desktop: "M3"), working(roots, "M3"))
        try put(layout("M3 manual", desktop: "M3"), manual(roots, "M3"))
        return (try bytes(working(roots, "M1")), try bytes(working(roots, "M2")), try bytes(manual(roots, "M3")))
    }

    /// "For each desktop that has `<d>.json` and no `<d>.saved.json`, it copies the one to the
    /// other. ... The first two get copies; the third is unchanged." "It records that it has run
    /// in `state.json`."
    @Test func migrationCopiesWorkingFilesWithNoManualSaveAndLeavesTheThird() throws {
        try TemporaryRoots.with("01-02-1-migrate") { roots in
            let old = try Self.migrationFixture(roots)
            let state = roots.root.appendingPathComponent("state.json")
            #expect(!Self.fm.fileExists(atPath: state.path))

            LayoutStore.migrateManualSaves()

            #expect(try Self.bytes(Self.manual(roots, "M1")) == old.m1)
            #expect(try Self.bytes(Self.manual(roots, "M2")) == old.m2)
            #expect(try Self.bytes(Self.manual(roots, "M3")) == old.m3Manual)
            #expect(Self.fm.fileExists(atPath: state.path))
        }
    }

    /// "A second run, after `<d>.json` is changed, leaves the copies as they were."
    @Test func aSecondRunAfterTheWorkingFileChangesLeavesTheCopies() throws {
        try TemporaryRoots.with("01-02-1-migrate-twice") { roots in
            let old = try Self.migrationFixture(roots)
            LayoutStore.migrateManualSaves()
            try Self.put(Self.layout("M1 changed", desktop: "M1"), Self.working(roots, "M1"))
            try Self.put(Self.layout("M2 changed", desktop: "M2"), Self.working(roots, "M2"))

            LayoutStore.migrateManualSaves()

            #expect(try Self.bytes(Self.manual(roots, "M1")) == old.m1)
            #expect(try Self.bytes(Self.manual(roots, "M2")) == old.m2)
            #expect(try Self.bytes(Self.manual(roots, "M3")) == old.m3Manual)
        }
    }

    /// "runs once ... It records that it has run in `state.json`": once recorded, a later run
    /// copies nothing, even for a desktop that now has `<d>.json` and no `<d>.saved.json`.
    @Test func aRecordedRunCopiesNothingOnALaterRun() throws {
        try TemporaryRoots.with("01-02-1-migrate-marker") { roots in
            _ = try Self.migrationFixture(roots)
            LayoutStore.migrateManualSaves()
            try Self.put(Self.layout("M4 working", desktop: "M4"), Self.working(roots, "M4"))

            LayoutStore.migrateManualSaves()

            let m4Manual = try Self.manual(roots, "M4")
            #expect(!Self.fm.fileExists(atPath: m4Manual.path))
        }
    }

    /// Control: "a migration with no run marker re-copies". With `state.json` gone, so no
    /// record that it has run, the same later run copies the new desktop's working file.
    @Test func controlWithNoRunMarkerTheLaterRunCopiesAgain() throws {
        try TemporaryRoots.with("01-02-1-migrate-nomarker") { roots in
            _ = try Self.migrationFixture(roots)
            LayoutStore.migrateManualSaves()
            try Self.put(Self.layout("M4 working", desktop: "M4"), Self.working(roots, "M4"))
            let m4 = try Self.bytes(Self.working(roots, "M4"))
            try Self.fm.removeItem(at: roots.root.appendingPathComponent("state.json"))

            LayoutStore.migrateManualSaves()

            #expect(try Self.bytes(Self.manual(roots, "M4")) == m4)
        }
    }
}
