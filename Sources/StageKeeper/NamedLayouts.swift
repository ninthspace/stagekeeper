import Foundation

/// A named layout: every desktop's stages, the settings and the bookmarks, saved under a name to
/// load later. Window IDs and boot times mean nothing after a restart, so they are cleared.
struct NamedLayout: Codable, Equatable {
    /// The file format this app writes and the newest it reads.
    static let currentVersion = 1

    var version: Int
    var name: String
    var savedAt: Date
    /// Each desktop's layout, by desktop key.
    var desktops: [String: Layout]
    var settings: Settings
    var bookmarks: [Pin]

    static func make(name: String, layouts: [String: Layout], settings: Settings, pins: [Pin], now: Date) -> NamedLayout {
        let desktops = layouts.mapValues { layout -> Layout in
            var layout = layout
            layout.bootTime = nil
            for s in layout.stages.indices {
                for w in layout.stages[s].windows.indices { layout.stages[s].windows[w].windowID = nil }
            }
            return layout
        }
        let bookmarks = pins.map { pin -> Pin in
            var pin = pin
            pin.windowID = 0
            pin.bootTime = .distantPast
            return pin
        }
        return NamedLayout(version: currentVersion, name: name, savedAt: now, desktops: desktops,
                           settings: settings, bookmarks: bookmarks)
    }
}

enum NamedLayoutError: Error, Equatable, CustomStringConvertible {
    case notFound(String)
    /// The name has nothing left once spaces, leading dots and the rest of the file-name rule are applied.
    case invalidName(String)
    /// A layout with the same key is already stored, under this name.
    case exists(String)
    /// The file does not decode, or was written by a newer version of the app.
    case unreadable(fileName: String)

    var description: String {
        switch self {
        case .notFound(let name): return "There is no layout called \"\(name)\"."
        case .invalidName(let name): return "\"\(name)\" cannot be used as a layout name."
        case .exists(let name): return "A layout called \"\(name)\" already exists."
        case .unreadable(let fileName): return "The layout file \(fileName) cannot be read by this version of StageKeeper."
        }
    }
}

/// Named layouts, one file each in `Layouts/`, and backups in `Layouts/Backups/`. A layout is
/// found by its key, so names that differ only in case, spaces or `/` and `:` are one layout.
enum NamedLayoutStore {
    enum Entry: Equatable {
        case readable(NamedLayout)
        /// The file's name with its extension.
        case unreadable(fileName: String)
    }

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

    static var backupsFolder: URL { Paths.folder(Paths.layouts.appendingPathComponent("Backups", isDirectory: true)) }

    // MARK: - Names

    /// The name as a file name: trimmed, in NFC, each `/` and `:` replaced with `-`, leading dots
    /// removed (with any spaces between them), and cut to 200 bytes. Empty for a name of only dots
    /// and spaces, which `write` refuses.
    static func fileName(for name: String) -> String {
        var text = name.trimmingCharacters(in: .whitespacesAndNewlines).precomposedStringWithCanonicalMapping
        text = text.replacingOccurrences(of: "/", with: "-").replacingOccurrences(of: ":", with: "-")
        text = String(text.drop { $0 == "." || $0.isWhitespace })
        return cut(text, toBytes: 200)
    }

    /// The comparison key: the file name, lowercased.
    static func key(for name: String) -> String {
        cut(fileName(for: name).lowercased(), toBytes: 200)
    }

    /// `text` cut at a character boundary to at most `limit` bytes of UTF-8.
    private static func cut(_ text: String, toBytes limit: Int) -> String {
        var result = ""
        var bytes = 0
        for character in text {
            let size = character.utf8.count
            guard bytes + size <= limit else { break }
            result.append(character)
            bytes += size
        }
        return result
    }

    // MARK: - Files

    static func write(_ layout: NamedLayout) throws {
        let file = fileName(for: layout.name)
        guard !file.isEmpty else { throw NamedLayoutError.invalidName(layout.name) }
        let url = Paths.layouts.appendingPathComponent("\(file).json")
        try AtomicFile.write(try encoder.encode(layout), to: url)
    }

    /// The layout whose file name has the same key as `name`.
    static func load(name: String) throws -> NamedLayout {
        guard let url = try existing(name) else { throw NamedLayoutError.notFound(name) }
        return try read(url)
    }

    /// Saves `layout` under its name. A layout with the same key is replaced when `replace` is
    /// true, its file taking the new spelling; otherwise `exists` is thrown and nothing written.
    static func save(_ layout: NamedLayout, replace: Bool) throws {
        try checkSave(layout.name, replace: replace)
        var layout = layout
        layout.name = trimmed(layout.name)
        if let old = try existing(layout.name) {
            try write(layout, replacing: old)
        } else {
            try write(layout)
        }
    }

    /// Renames a layout in `Layouts/` (a backup is not found there, so it cannot be renamed). The
    /// file takes the new name; a rename to another layout's key is refused.
    static func rename(from: String, to: String) throws {
        try check(to)
        guard let old = try existing(from) else { throw NamedLayoutError.notFound(from) }
        if key(for: to) != key(for: from), let taken = try existing(to) {
            throw NamedLayoutError.exists(storedName(taken))
        }
        var layout = try read(old)
        layout.name = trimmed(to)
        try write(layout, replacing: old)
    }

    /// Removes the layout's file and nothing else.
    static func delete(_ name: String) throws {
        // `layout list` prints an unreadable file by its file name, ".json" included. A name is
        // taken as such a file name only when no layout has it and the file it names cannot be read.
        let listed = try files(in: Paths.layouts).first { $0.lastPathComponent == name && (try? read($0)) == nil }
        guard let url = try existing(name) ?? listed else { throw NamedLayoutError.notFound(name) }
        try FileManager.default.removeItem(at: url)
    }

    /// Throws what `save` would throw for `name` before anything is written: a refused name, or
    /// `exists` when a layout has its key and `replace` is false.
    static func checkSave(_ name: String, replace: Bool) throws {
        try check(name)
        if !replace, let old = try existing(name) { throw NamedLayoutError.exists(storedName(old)) }
    }

    /// A name as it is stored: without surrounding spaces.
    private static func trimmed(_ name: String) -> String {
        name.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    /// Refuses a name that is empty or starts "Before load", which backups are called.
    private static func check(_ name: String) throws {
        let file = fileName(for: name)
        if file.isEmpty || file.lowercased().hasPrefix("before load") {
            throw NamedLayoutError.invalidName(name)
        }
    }

    /// Writes `layout`, then deals with `old` when its file name differs, so a layout is always
    /// in a visible file. On a case-insensitive disk a name that differs only in case is the same
    /// file, which the write replaced but which keeps its old spelling: it is renamed to the new
    /// one. Otherwise the old file is removed.
    private static func write(_ layout: NamedLayout, replacing old: URL) throws {
        try write(layout)
        let new = Paths.layouts.appendingPathComponent("\(fileName(for: layout.name)).json")
        guard old.lastPathComponent != new.lastPathComponent else { return }
        if fileNumber(old) != nil, fileNumber(old) == fileNumber(new) {
            guard Foundation.rename(old.path, new.path) == 0 else {
                throw CocoaError(.fileWriteUnknown, userInfo: [NSFilePathErrorKey: new.path])
            }
        } else {
            try FileManager.default.removeItem(at: old)
        }
    }

    private static func fileNumber(_ url: URL) -> UInt64? {
        ((try? FileManager.default.attributesOfItem(atPath: url.path))?[.systemFileNumber] as? NSNumber)?.uint64Value
    }

    /// The file in `Layouts/` whose name has the same key as `name`.
    private static func existing(_ name: String) throws -> URL? {
        let wanted = key(for: name)
        return try files(in: Paths.layouts).first { key(for: $0.deletingPathExtension().lastPathComponent) == wanted }
    }

    /// The name stored in a layout file, or its file name when it cannot be read.
    private static func storedName(_ url: URL) -> String {
        (try? read(url))?.name ?? url.deletingPathExtension().lastPathComponent
    }

    /// Every file in `Layouts/`, readable ones by name without regard to case, then unreadable
    /// ones by file name. Backups are not listed.
    static func list() throws -> [Entry] {
        var readable: [NamedLayout] = []
        var unreadable: [String] = []
        for url in try files(in: Paths.layouts) {
            if let layout = try? read(url) { readable.append(layout) } else { unreadable.append(url.lastPathComponent) }
        }
        readable.sort { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
        return readable.map(Entry.readable) + unreadable.sorted().map { .unreadable(fileName: $0) }
    }

    /// The readable backups, newest first.
    static func backups() throws -> [NamedLayout] {
        try files(in: backupsFolder).compactMap { try? read($0) }.sorted { $0.savedAt > $1.savedAt }
    }

    /// How many "Before load" backups are kept.
    static let backupsKept = 3

    /// Writes `layout` to `Layouts/Backups/` under its name, or with " 2", " 3" … added when a
    /// backup has that name, and returns the name it was written under. The layout keeps the name
    /// it is given when no other backup has it.
    @discardableResult
    static func writeBackup(_ layout: NamedLayout) throws -> String {
        let taken = Set(try files(in: backupsFolder).map { key(for: $0.deletingPathExtension().lastPathComponent) })
        var layout = layout
        let base = layout.name
        var number = 1
        while taken.contains(key(for: layout.name)) {
            number += 1
            layout.name = "\(base) \(number)"
        }
        let url = backupsFolder.appendingPathComponent("\(fileName(for: layout.name)).json")
        try AtomicFile.write(try encoder.encode(layout), to: url)
        return layout.name
    }

    /// Deletes all but the newest `backupsKept` backups, by the time each was saved. A backup that
    /// cannot be read is left in place.
    static func pruneBackups() throws {
        let readable = try files(in: backupsFolder).compactMap { url in (try? read(url)).map { (url, $0.savedAt) } }
        let newestFirst = readable.sorted { $0.1 != $1.1 ? $0.1 > $1.1 : $0.0.lastPathComponent > $1.0.lastPathComponent }
        for (url, _) in newestFirst.dropFirst(backupsKept) { try FileManager.default.removeItem(at: url) }
    }

    /// The `.json` files in `folder`, leaving out folders and hidden files (a write's temporary file).
    private static func files(in folder: URL) throws -> [URL] {
        try FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: [.isRegularFileKey],
                                                    options: [.skipsHiddenFiles])
            .filter { $0.pathExtension == "json" && (try? $0.resourceValues(forKeys: [.isRegularFileKey]).isRegularFile) == true }
            .sorted { $0.lastPathComponent < $1.lastPathComponent }
    }

    private struct Version: Decodable { var version: Int }

    /// Reads a layout file, refusing one that does not decode or whose version is newer.
    private static func read(_ url: URL) throws -> NamedLayout {
        let data = try Data(contentsOf: url)
        guard let version = try? decoder.decode(Version.self, from: data), version.version <= NamedLayout.currentVersion,
              let layout = try? decoder.decode(NamedLayout.self, from: data)
        else { throw NamedLayoutError.unreadable(fileName: url.lastPathComponent) }
        return layout
    }
}

extension Actions {
    /// Saves the working layout of each desktop showing, as that desktop, then saves every
    /// desktop's working layout, the settings and the bookmarks under `name`.
    @discardableResult
    static func saveNamed(_ name: String, replace: Bool) throws -> NamedLayout {
        try NamedLayoutStore.checkSave(name, replace: replace)
        let name = name.trimmingCharacters(in: .whitespacesAndNewlines)
        let showing = Desktops.showing()
        for desktop in Desktops.all() where showing.contains(desktop.spaceID) {
            try Desktops.acting(as: desktop) { _ = try save(automatic: true) }
        }
        var layouts: [String: Layout] = [:]
        for layout in LayoutStore.loadAll() { layouts[layout.desktop ?? "main"] = layout }
        // Dates are stored as whole seconds.
        let now = Date(timeIntervalSince1970: Date().timeIntervalSince1970.rounded(.down))
        let named = NamedLayout.make(name: name, layouts: layouts, settings: Settings.current, pins: Pins.load(), now: now)
        try NamedLayoutStore.save(named, replace: replace)
        Log.write("Saved the layout \"\(name)\".")
        return named
    }

    /// The named layouts, one per line with when each was saved, then the files that cannot be read.
    static func describeNamed() throws -> String {
        let format = DateFormatter()
        format.locale = Locale(identifier: "en_US_POSIX")
        format.dateFormat = "yyyy-MM-dd HH:mm"
        let lines = try NamedLayoutStore.list().map { entry -> String in
            switch entry {
            case .readable(let layout): return "\(layout.name)    \(format.string(from: layout.savedAt))"
            case .unreadable(let fileName): return "\(fileName)    (unreadable)"
            }
        }
        return lines.isEmpty ? "No saved layouts." : lines.joined(separator: "\n")
    }
}
