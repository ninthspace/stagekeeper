import AppKit
import Foundation
@testable import stagekeeper

/// Fixtures shared by the epic 01-04 Story 3 tests ("Applying a load to files and settings").
///
/// The files are written in the formats the code reads today:
///
/// - each desktop's working layout at `Paths.layout(for:)` (`Desktops/<desktop>.json`), a
///   `Layout` encoded as JSON with ISO 8601 dates;
/// - `settings.json` at `Paths.settings`, a `Settings` encoded as JSON;
/// - `state.json` at `Paths.state`, an `AgentState` encoded as JSON with ISO 8601 dates.
///
/// The files are written here directly, not through the stores, so the fixture does not depend on
/// the code the story changes. Every date is a whole second, so ISO 8601 round-trips it.
enum Story3Fixture {
    static let fm = FileManager.default

    /// 2026-12-08T00:00:00Z: when the files before the load were saved.
    static let before = Date(timeIntervalSince1970: 1_796_688_000)
    /// 2026-12-08T12:34:56Z: when the load runs.
    static let loadTime = Date(timeIntervalSince1970: 1_796_733_296)

    // MARK: - Desktops

    /// The active desktop: `restore`.
    static let deskActive = "11111111-3333-0000-0000-00000000000A"
    /// Exists, not active, in the layout: `pending`.
    static let deskPending = "22222222-3333-0000-0000-00000000000B"
    /// In the layout, no longer on this Mac: `skip`.
    static let deskGone = "44444444-3333-0000-0000-00000000000D"
    /// On this Mac with a working file, not in the layout.
    static let deskOutside = "55555555-3333-0000-0000-00000000000E"

    /// The desktops that exist on this Mac.
    static let existing: Set<String> = [deskActive, deskPending, deskOutside]

    /// The plan the tests load with: restore the active desktop, pending for the other desktop
    /// of the layout that exists, skip for the gone one.
    static func plan(_ layout: NamedLayout) -> LoadPlan {
        LoadPlan.make(layout: layout, existing: existing, active: deskActive)
    }

    // MARK: - Stage IDs

    static let idMail = UUID(uuidString: "A0000000-3333-0000-0000-000000000001")!
    static let idArchive = UUID(uuidString: "A0000000-3333-0000-0000-000000000002")!
    static let idWeb = UUID(uuidString: "A0000000-3333-0000-0000-000000000003")!
    static let idOutsideMusic = UUID(uuidString: "A0000000-3333-0000-0000-000000000004")!
    static let idCode = UUID(uuidString: "B0000000-3333-0000-0000-000000000001")!
    static let idColourOnly = UUID(uuidString: "B0000000-3333-0000-0000-000000000002")!
    static let idHome = UUID(uuidString: "B0000000-3333-0000-0000-000000000003")!
    static let idGone = UUID(uuidString: "B0000000-3333-0000-0000-000000000004")!

    // MARK: - Values

    static let control: UInt = NSEvent.ModifierFlags.control.rawValue
    static let option: UInt = NSEvent.ModifierFlags.option.rawValue
    static let command: UInt = NSEvent.ModifierFlags.command.rawValue

    static func window(_ app: String, title: String? = nil, id: UInt32? = nil, x: Double = 0) -> SavedWindow {
        SavedWindow(bundleID: "com.example.\(app)", appName: app, title: title ?? "\(app) window",
                    frame: SavedRect(CGRect(x: x, y: 40, width: 800, height: 600)), windowID: id)
    }

    /// A bookmark with a window ID and the boot time `boot`.
    static func pin(_ app: String, title: String, desktop: String, id: UInt32, boot: Date = before) throws -> Pin {
        let object: [String: Any] = [
            "bundleID": "com.example.\(app)", "appName": app, "title": title,
            "windowID": id, "bootTime": boot.timeIntervalSinceReferenceDate, "desktop": desktop,
        ]
        return try JSONDecoder().decode(Pin.self, from: JSONSerialization.data(withJSONObject: object))
    }

    // MARK: - What is there before the load

    /// The working layouts before the load: the active desktop has a labelled stage, an
    /// unlabelled one and a closed one; the pending desktop and the desktop outside the layout
    /// have one labelled stage each. Window IDs and a boot time are set, as a working save has.
    static func originalLayouts() -> [String: Layout] {
        [
            deskActive: Layout(savedAt: before, bootTime: before, stages: [
                SavedStage(id: idMail, label: "Mail", color: "#0090FF", current: true,
                           windows: [window("Mail", title: "Inbox", id: 101)]),
                SavedStage(id: nil, label: nil, color: nil, current: false,
                           windows: [window("Terminal", id: 102, x: 100)]),
                SavedStage(id: idArchive, label: "Archive", color: nil, current: false,
                           windows: [window("Finder", title: "Old", id: 103)], closed: true),
            ]),
            deskPending: Layout(savedAt: before, bootTime: before, stages: [
                SavedStage(id: idWeb, label: "Web", color: "#00AA00", current: true,
                           windows: [window("Safari", title: "Docs", id: 201)]),
            ]),
            deskOutside: Layout(savedAt: before, bootTime: before, stages: [
                SavedStage(id: idOutsideMusic, label: "Music", color: nil, current: true,
                           windows: [window("Music", id: 501)]),
            ]),
        ]
    }

    static func originalSettings() -> Settings {
        var settings = Settings()
        settings.palette = [.init(name: "Sea", hex: "#0090FF")]
        settings.stageShortcuts = [idMail.uuidString: Shortcut(keyCode: 46, modifiers: control | option)]
        return settings
    }

    static func originalPins() throws -> [Pin] {
        [try pin("Notes", title: "Shopping", desktop: deskActive, id: 301),
         try pin("Slack", title: "General", desktop: deskPending, id: 302)]
    }

    /// The user's own wallpapers, which a load keeps.
    static let originalWallpapers = [
        "1@\(deskActive)": "file:///Users/example/Pictures/Beach.jpg",
        "2@\(deskPending)": "file:///Users/example/Pictures/Hills.heic",
    ]

    /// Writes the working layouts, `settings.json` and `state.json` that are there before a load.
    static func seedOriginal() throws {
        for (desk, layout) in originalLayouts() { try writeWorking(layout, desk: desk) }
        try writeSettings(originalSettings())
        try writeState(pins: try originalPins(), wallpapers: originalWallpapers, migrated: true)
    }

    // MARK: - The layout loaded

    /// The named layout "Work": every stage, setting and bookmark differs from the original.
    /// The active desktop keeps the Mail stage's ID with a new colour and frame, and gains a
    /// labelled stage and a coloured-only stage; the pending desktop gets a new stage; the gone
    /// desktop has a stage of its own.
    static func loadedLayout(name: String = "Work") throws -> NamedLayout {
        let layouts: [String: Layout] = [
            deskActive: Layout(savedAt: before, bootTime: nil, stages: [
                SavedStage(id: idCode, label: "Code", color: "#FF0000", current: false,
                           windows: [window("Xcode", title: "StageKeeper")]),
                SavedStage(id: idMail, label: "Mail", color: "#00AA00", current: true,
                           windows: [window("Mail", title: "Inbox", x: 300)]),
                SavedStage(id: idColourOnly, label: nil, color: "#FFAA00", current: false,
                           windows: [window("Preview", title: "Plan.pdf")]),
            ]),
            deskPending: Layout(savedAt: before, bootTime: nil, stages: [
                SavedStage(id: idHome, label: "Home", color: nil, current: true,
                           windows: [window("Photos", title: "Album", x: 50)]),
            ]),
            deskGone: Layout(savedAt: before, bootTime: nil, stages: [
                SavedStage(id: idGone, label: "Gone", color: nil, current: true,
                           windows: [window("Notes")]),
            ]),
        ]
        var settings = Settings()
        settings.palette = [.init(name: "Rose", hex: "#FF3366"), .init(name: "Leaf", hex: "#33AA55")]
        settings.fetchShortcut = Shortcut.none
        settings.radialShortcut = Shortcut(keyCode: 15, modifiers: control | command)
        settings.backShortcut = Shortcut(keyCode: 123, modifiers: control | option | command)
        settings.forwardShortcut = Shortcut(keyCode: 124, modifiers: control | option | command)
        settings.stageShortcuts = [idCode.uuidString: .digit(5)]
        let pins = [try pin("Xcode", title: "StageKeeper", desktop: deskActive, id: 401),
                    try pin("Photos", title: "Album", desktop: deskPending, id: 402)]
        return NamedLayout.make(name: name, layouts: layouts, settings: settings, pins: pins, now: before)
    }

    // MARK: - Writing and reading files

    static var encoder: JSONEncoder {
        let e = JSONEncoder()
        e.outputFormatting = [.prettyPrinted, .sortedKeys]
        e.dateEncodingStrategy = .iso8601
        return e
    }

    static var decoder: JSONDecoder {
        let d = JSONDecoder()
        d.dateDecodingStrategy = .iso8601
        return d
    }

    static func writeWorking(_ layout: Layout, desk: String) throws {
        try encoder.encode(layout).write(to: Paths.layout(for: desk))
    }

    static func writeSettings(_ settings: Settings) throws {
        try encoder.encode(settings).write(to: Paths.settings)
    }

    static func writeState(pins: [Pin]?, wallpapers: [String: String]?, migrated: Bool?) throws {
        var state = AgentState()
        state.pins = pins
        state.originalWallpapers = wallpapers
        state.manualSavesMigrated = migrated
        try encoder.encode(state).write(to: Paths.state)
    }

    /// The desktop's working layout as stored, or nil when it has no working file.
    static func readWorking(_ desk: String) throws -> Layout? {
        let url = Paths.layout(for: desk)
        guard fm.fileExists(atPath: url.path) else { return nil }
        return try decoder.decode(Layout.self, from: Data(contentsOf: url))
    }

    static func readSettings() throws -> Settings {
        try JSONDecoder().decode(Settings.self, from: Data(contentsOf: Paths.settings))
    }

    static func readState() throws -> AgentState {
        try decoder.decode(AgentState.self, from: Data(contentsOf: Paths.state))
    }

    /// Every regular file under `folder`, by path relative to it, with its bytes.
    static func files(under folder: URL) throws -> [String: Data] {
        let base = folder.standardizedFileURL.resolvingSymlinksInPath().path
        var result: [String: Data] = [:]
        guard let walk = fm.enumerator(at: folder, includingPropertiesForKeys: [.isRegularFileKey]) else { return result }
        for case let url as URL in walk {
            guard (try url.resourceValues(forKeys: [.isRegularFileKey])).isRegularFile == true else { continue }
            let path = url.standardizedFileURL.resolvingSymlinksInPath().path
            result[path.hasPrefix(base) ? String(path.dropFirst(base.count)) : path] = try Data(contentsOf: url)
        }
        return result
    }

    /// The names of files under `folder` ending ".tmp", at any depth.
    static func temporaryFiles(under folder: URL) throws -> [String] {
        try files(under: folder).keys.filter { $0.hasSuffix(".tmp") }
    }

    // MARK: - Compared fields

    /// What "brings back" compares of a window: app, title and frame. Not its window ID.
    struct WindowFields: Equatable {
        var bundleID: String
        var appName: String
        var title: String
        var frame: SavedRect
    }

    /// What "brings back" compares of a stage: ID, label, colour, current and closed, and its windows.
    struct StageFields: Equatable {
        var id: UUID?
        var label: String?
        var color: String?
        var current: Bool
        var closed: Bool
        var windows: [WindowFields]
    }

    /// A layout's stages as compared: no window IDs, boot time or `savedAt`.
    static func fields(_ layout: Layout?) -> [StageFields]? {
        layout?.stages.map { stage in
            StageFields(id: stage.id, label: stage.label, color: stage.color, current: stage.current,
                        closed: stage.closed == true,
                        windows: stage.windows.map {
                            WindowFields(bundleID: $0.bundleID, appName: $0.appName, title: $0.title, frame: $0.frame)
                        })
        }
    }

    /// What "brings back" compares of a bookmark: app, title and desktop.
    struct PinFields: Equatable {
        var bundleID: String
        var appName: String
        var title: String
        var desktop: String
    }

    static func fields(_ pins: [Pin]?) -> [PinFields]? {
        pins?.map { PinFields(bundleID: $0.bundleID, appName: $0.appName, title: $0.title, desktop: $0.desktop) }
    }

    // MARK: - Backup names

    /// The backup name for a load at `date`: "Before load yyyy-MM-dd HH.mm.ss". The story does
    /// not say which time zone the time is in, so both this Mac's and UTC are accepted.
    static func backupNames(for date: Date) -> Set<String> {
        let zones = [TimeZone.current, TimeZone(identifier: "UTC")!]
        return Set(zones.map { zone in
            let format = DateFormatter()
            format.locale = Locale(identifier: "en_US_POSIX")
            format.timeZone = zone
            format.dateFormat = "yyyy-MM-dd HH.mm.ss"
            return "Before load \(format.string(from: date))"
        })
    }

    /// The `.json` files in `Layouts/Backups/`.
    static func backupFiles() throws -> [URL] {
        try fm.contentsOfDirectory(at: NamedLayoutStore.backupsFolder, includingPropertiesForKeys: nil,
                                   options: [.skipsHiddenFiles])
            .filter { $0.pathExtension == "json" }
    }

    /// A file's modification time to the nanosecond, for comparing the order of writes.
    static func modified(_ url: URL) -> (Int, Int) {
        var info = stat()
        stat(url.path, &info)
        return (info.st_mtimespec.tv_sec, info.st_mtimespec.tv_nsec)
    }
}
