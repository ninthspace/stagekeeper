import Foundation

/// What loading a named layout does to each desktop: the active desktop is restored at once,
/// every other desktop of the layout that exists waits as a pending load until it shows, and a
/// desktop that no longer exists is skipped. A desktop that exists but is not in the layout is
/// left alone. Pure.
struct LoadPlan: Equatable {
    var layout: NamedLayout
    /// The active desktop's key, when the layout has that desktop.
    var restore: String?
    var pending: Set<String>
    var skip: Set<String>
    /// The working layout to put back on each desktop if its load is cancelled, filled in by
    /// `LayoutLoader.load`.
    var replaced: [String: Layout] = [:]

    /// The plan with its active desktop pending like the others, for when you left that desktop
    /// before it was set up.
    func deferringRestore() -> LoadPlan {
        var plan = self
        if let restore { plan.pending.insert(restore) }
        plan.restore = nil
        return plan
    }

    static func make(layout: NamedLayout, existing: Set<String>, active: String) -> LoadPlan {
        var plan = LoadPlan(layout: layout, restore: nil, pending: [], skip: [])
        for desktop in layout.desktops.keys {
            if desktop == active {
                plan.restore = desktop
            } else if existing.contains(desktop) {
                plan.pending.insert(desktop)
            } else {
                plan.skip.insert(desktop)
            }
        }
        return plan
    }
}

/// A desktop's part of a named layout, waiting to be applied when that desktop shows.
struct PendingLoad: Codable, Equatable {
    /// The named layout it came from.
    var name: String
    var layout: Layout
    /// The desktop's working layout from before it had a pending load, put back when the pending
    /// load is cancelled.
    var replaced: Layout?
}

/// `pending-loads.json`: the pending loads, keyed by desktop. Each load replaces the whole file,
/// so a desktop pending from an earlier load and not pending in this one has no entry.
enum PendingLoadStore {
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

    static var unreadableFile: URL { Paths.directory.appendingPathComponent("pending-loads.unreadable.json") }

    /// Replaces the file with the plan's pending desktops. An unreadable file is first moved
    /// aside to `pending-loads.unreadable.json`, so it is kept for the user to look at.
    static func replace(with plan: LoadPlan) throws {
        if case .unreadable = read() {
            try? FileManager.default.removeItem(at: unreadableFile)
            try FileManager.default.moveItem(at: Paths.pendingLoads, to: unreadableFile)
            Log.write("Moved the unreadable pending-loads.json to pending-loads.unreadable.json.")
        }
        var entries: [String: PendingLoad] = [:]
        for desktop in plan.pending {
            if let layout = plan.layout.desktops[desktop] {
                entries[desktop] = PendingLoad(name: plan.layout.name, layout: layout,
                                               replaced: plan.replaced[desktop])
            }
        }
        try AtomicFile.write(try encoder.encode(entries), to: Paths.pendingLoads)
    }

    /// Every pending load, by desktop; none when the file cannot be read.
    static func entries() -> [String: PendingLoad] {
        guard case .entries(let entries) = read() else { return [:] }
        return entries
    }

    /// The desktop's pending load, left in the file.
    static func entry(for desktop: String) -> PendingLoad? { entries()[desktop] }

    /// The layout that describes the stages on the desktop now. While a load waits, that is the one
    /// the load replaced, not the working layout, which is already the loaded one. A load writes
    /// the working layout without a boot time, and an edit in Settings leaves it so; a save of the
    /// stages there sets one, and the working layout describes them again.
    static func live(_ desktop: String) -> Layout? {
        let working = LayoutStore.load(desktop)
        guard working?.bootTime == nil else { return working }
        return entry(for: desktop)?.replaced ?? working
    }

    /// Drops the desktop's pending load and makes its working layout the one that describes the
    /// stages there, so they keep their labels. The entry stays when the layout cannot be written.
    static func cancel(desktop: String) throws {
        guard let entry = entry(for: desktop) else { return }
        if let live = live(desktop) { try LayoutStore.replaceWorking(live, desktop: desktop) }
        try remove(desktop: desktop)
        // Only the "Last loaded" line reads this, so a failure here does not fail the cancel.
        try? AgentState.update { $0.lastLoaded?.desktops[desktop] = nil }
        Log.write("Cancelled the layout \"\(entry.name)\" waiting for a desktop.")
    }

    /// Removes the desktop's pending load and no other.
    static func remove(desktop: String) throws {
        guard case .entries(var entries) = read(), entries.removeValue(forKey: desktop) != nil else { return }
        try AtomicFile.write(try encoder.encode(entries), to: Paths.pendingLoads)
    }

    nonisolated(unsafe) private static var loggedUnreadable: Set<String> = []
    private static let loggedLock = NSLock()

    private enum Contents {
        case missing
        case entries([String: PendingLoad])
        case unreadable
    }

    /// `.missing` only when nothing is at the path. A file that is there but cannot be opened
    /// (no permission, a folder) is unreadable, so it is moved aside rather than written over.
    ///
    /// The menu-bar app reads the file every few seconds, so an unreadable one is logged once for
    /// each time it changes.
    private static func read() -> Contents {
        guard FileManager.default.fileExists(atPath: Paths.pendingLoads.path) else { return .missing }
        guard let data = try? Data(contentsOf: Paths.pendingLoads),
              let entries = try? decoder.decode([String: PendingLoad].self, from: data) else {
            let date = (try? FileManager.default.attributesOfItem(atPath: Paths.pendingLoads.path))?[.modificationDate] as? Date
            let file = "\(Paths.pendingLoads.path) \(date?.timeIntervalSince1970 ?? 0)"
            loggedLock.lock(); defer { loggedLock.unlock() }
            if loggedUnreadable.insert(file).inserted {
                Log.write("pending-loads.json cannot be read; no pending loads are applied. The next load moves it to pending-loads.unreadable.json.")
            }
            return .unreadable
        }
        return .entries(entries)
    }
}

/// The file steps of a load (FR6): back up what is there, then replace the working files of the
/// desktops the plan sets up, the settings and the bookmarks. Loading a backup works the same
/// way, so loading the newest backup undoes the last load.
enum LayoutLoader {
    /// Reads the named layout, makes the plan from it and applies its files. A layout that
    /// cannot be read throws before any file is written. Returns the plan, for the pending loads
    /// and the restore that follow.
    @discardableResult
    static func load(name: String, plan: (NamedLayout) throws -> LoadPlan, now: Date) throws -> LoadPlan {
        let layout = try NamedLayoutStore.load(name: name)
        var plan = try plan(layout)
        for desktop in plan.pending.union([plan.restore].compactMap { $0 }) {
            plan.replaced[desktop] = PendingLoadStore.live(desktop)
        }
        try applyFiles(layout, plan: plan, now: now)
        return plan
    }

    /// Writes, in this order, stopping at the first failure:
    /// 1. a backup of every desktop's working layout, the settings and the bookmarks, named
    ///    "Before load yyyy-MM-dd HH.mm.ss", then deletes all but the newest three backups;
    /// 2. the working file of the desktop restored and of each pending desktop, with no boot time
    ///    and no window IDs;
    /// 3. `settings.json`;
    /// 4. the bookmarks and the name loaded in `state.json`, keeping its other fields. Loaded bookmarks have no boot
    ///    time, so they match their windows by app and title.
    static func applyFiles(_ layout: NamedLayout, plan: LoadPlan, now: Date) throws {
        // Dates are stored as whole seconds.
        let now = Date(timeIntervalSince1970: now.timeIntervalSince1970.rounded(.down))
        try backUp(now: now)

        var loaded: [String: Layout] = [:]
        for desktop in ([plan.restore].compactMap { $0 } + plan.pending.sorted()) {
            guard var working = layout.desktops[desktop] else { continue }
            working.bootTime = nil
            for s in working.stages.indices {
                for w in working.stages[s].windows.indices { working.stages[s].windows[w].windowID = nil }
            }
            try LayoutStore.replaceWorking(working, desktop: desktop)
            loaded[desktop] = working
        }

        try Settings.replace(with: layout.settings)

        let bookmarks = layout.bookmarks.map { pin -> Pin in
            var pin = pin
            pin.windowID = 0
            pin.bootTime = .distantPast
            return pin
        }
        try AgentState.update {
            $0.pins = bookmarks
            $0.lastLoaded = .init(name: layout.name, desktops: loaded, bookmarks: bookmarks)
        }
        Log.write("Loaded the files of the layout \"\(layout.name)\".")
    }

    /// Saves what a load replaces as a "Before load" backup and keeps the newest three.
    private static func backUp(now: Date) throws {
        var layouts: [String: Layout] = [:]
        for working in LayoutStore.loadAll() { layouts[working.desktop ?? "main"] = working }
        let backup = NamedLayout.make(name: "Before load \(stamp(now))", layouts: layouts,
                                      settings: Settings.current, pins: Pins.load(), now: now)
        let name = try NamedLayoutStore.writeBackup(backup)
        Log.write("Saved the backup \"\(name)\".")
        try NamedLayoutStore.pruneBackups()
    }

    /// The time in a backup's name, on this Mac's clock.
    private static func stamp(_ date: Date) -> String {
        let format = DateFormatter()
        format.locale = Locale(identifier: "en_US_POSIX")
        format.dateFormat = "yyyy-MM-dd HH.mm.ss"
        return format.string(from: date)
    }
}
