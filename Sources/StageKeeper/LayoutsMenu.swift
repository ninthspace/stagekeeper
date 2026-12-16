import Foundation

/// The contents and wording of the menu's **Layouts** submenu. Pure, except for
/// `lastLoadedLabel(layouts:backups:)`, which reads what was loaded and the working layouts: the
/// menu-bar controller reads the other files, builds the menu from these items and runs their actions.
enum LayoutsMenu {
    enum Action: Equatable {
        case saveAs
        /// Loads a named layout or a backup, after asking.
        case load(String)
        /// Drops the pending load of the desktop with this key.
        case cancelPending(String)
    }

    /// Groups of items, with a line between each in the menu.
    enum Section: Equatable { case lastLoaded, saveAs, layouts, backups, pending }

    struct Item: Equatable {
        var section: Section
        var title: String
        /// Nil for a line that is only read.
        var action: Action?
        var children: [Item] = []
        var enabled: Bool { action != nil || !children.isEmpty }
    }

    /// The submenu's items in order. `lastLoaded` is the whole "Last loaded" line, nil before the first load; `pending` is
    /// each waiting desktop's key with the name of the layout it waits for; `numbers` is the number
    /// the user sees for each desktop on this Mac.
    static func items(lastLoaded: String?, layouts: [NamedLayoutStore.Entry], backups: [NamedLayout],
                      pending: [String: String], numbers: [String: Int]) -> [Item] {
        var items: [Item] = []
        if let lastLoaded { items.append(Item(section: .lastLoaded, title: lastLoaded)) }
        items.append(Item(section: .saveAs, title: "Save Layout As…", action: .saveAs))

        var names: [String] = []
        var unreadable: [String] = []
        for entry in layouts {
            switch entry {
            case .readable(let layout): names.append(layout.name)
            case .unreadable(let fileName): unreadable.append(fileName)
            }
        }
        items += names.sorted { $0.localizedCaseInsensitiveCompare($1) == .orderedAscending }
            .map { Item(section: .layouts, title: $0, action: .load($0)) }
        items += unreadable.sorted().map { Item(section: .layouts, title: "\($0) (unreadable)") }
        if layouts.isEmpty { items.append(Item(section: .layouts, title: "No saved layouts")) }

        // Two backups made in the same second differ in name: the later one has a number added.
        let newestFirst = backups.sorted { $0.savedAt != $1.savedAt ? $0.savedAt > $1.savedAt : $0.name > $1.name }
        items.append(Item(section: .backups, title: "Undo Last Load", action: newestFirst.first.map { .load($0.name) }))
        items += newestFirst.dropFirst().map { Item(section: .backups, title: $0.name, action: .load($0.name)) }

        items += pending.sorted { (numbers[$0.key] ?? .max, $0.key) < (numbers[$1.key] ?? .max, $1.key) }.map { desktop, name in
            let title = numbers[desktop].map { "Desktop \($0): \(name) applies when you go there" } ?? "Removed desktop: \(name)"
            return Item(section: .pending, title: title, children: [
                Item(section: .pending, title: "Cancel", action: .cancelPending(desktop)),
            ])
        }
        return items
    }

    /// The "Last loaded" line. Compares each of the `applied` desktops, the ones the load has set
    /// up, in the named layout and the working ones: its labelled and coloured stages by ID, with
    /// their labels, colours and how many windows of each app they have, a closed stage having
    /// none. Anything else may differ, titles too: a terminal's or a browser's changes as you work.
    ///
    /// `bookmarked` is how many windows of each app are bookmarked, by desktop. A stage switch
    /// carries them along, so that many of the app's windows may be in another stage than saved,
    /// one without a label or colour included. One that is in no other stage was opened or closed.
    static func lastLoadedLabel(name: String, named: [String: Layout], working: [String: Layout], applied: Set<String>,
                                bookmarked: [String: [String: Int]] = [:]) -> String {
        let same = applied.allSatisfy { sameStages(named[$0], working[$0], bookmarked: bookmarked[$0] ?? [:]) }
        return "Last loaded: \(name)\(same ? "" : " (changed)")"
    }

    private static func sameStages(_ named: Layout?, _ working: Layout?, bookmarked: [String: Int]) -> Bool {
        struct Stage: Hashable { var id: UUID?, label: String?, colour: String? }
        struct Windows: Hashable { var stage: Stage, app: String }
        func read(_ layout: Layout?) -> (stages: Set<Stage>, windows: [Windows: Int], elsewhere: [String: Int]) {
            var stages: Set<Stage> = [], windows: [Windows: Int] = [:], elsewhere: [String: Int] = [:]
            for saved in layout?.stages ?? [] {
                guard saved.isIdentified else {
                    for window in saved.windows { elsewhere[window.bundleID, default: 0] += 1 }
                    continue
                }
                let stage = Stage(id: saved.id, label: saved.label, colour: saved.color)
                stages.insert(stage)
                // A closed stage keeps the list of the windows it had.
                for window in saved.windows where saved.closed != true { windows[Windows(stage: stage, app: window.bundleID), default: 0] += 1 }
            }
            return (stages, windows, elsewhere)
        }
        let before = read(named), now = read(working)
        guard before.stages == now.stages else { return false }
        var extra: [String: Int] = [:], missing: [String: Int] = [:]
        for key in Set(before.windows.keys).union(now.windows.keys) {
            let change = now.windows[key, default: 0] - before.windows[key, default: 0]
            if change > 0 { extra[key.app, default: 0] += change } else { missing[key.app, default: 0] -= change }
        }
        return Set(extra.keys).union(missing.keys).allSatisfy { app in
            let extra = extra[app, default: 0], missing = missing[app, default: 0]
            guard max(extra, missing) <= bookmarked[app, default: 0] else { return false }
            // Windows carried to or from the stages without a label or colour make up the difference.
            let gone = missing - extra, elsewhere = now.elsewhere[app, default: 0] - before.elsewhere[app, default: 0]
            return gone == 0 || (gone > 0 ? elsewhere >= gone : elsewhere <= gone)
        }
    }

    /// The line for the load recorded in `state.json`, or nil before the first one. `layouts` and
    /// `backups` are the ones stored now: the loaded one is compared as it is saved now, or as it
    /// was loaded when its file is gone, as the oldest backup's is once it has been loaded.
    static func lastLoadedLabel(layouts: [NamedLayoutStore.Entry], backups: [NamedLayout]) -> String? {
        guard let last = AgentState.load().lastLoaded else { return nil }
        let stored = layouts.compactMap { if case .readable(let layout) = $0 { layout } else { nil } } + backups
        let applied = Set(last.desktops.keys).subtracting(PendingLoadStore.entries().keys)
        let working = applied.compactMap { key in LayoutStore.load(key).map { (key, $0) } }
        let key = NamedLayoutStore.key(for: last.name)
        let named = stored.first { NamedLayoutStore.key(for: $0.name) == key }
        return lastLoadedLabel(name: named?.name ?? last.name, named: named?.desktops ?? last.desktops,
                               working: Dictionary(uniqueKeysWithValues: working), applied: applied,
                               bookmarked: bookmarked([named?.bookmarks ?? last.bookmarks ?? [], Pins.load()]))
    }

    /// The most windows of each app any of the lists has bookmarked, by desktop: a bookmark added
    /// or removed since the load has been carried along too.
    private static func bookmarked(_ lists: [[Pin]]) -> [String: [String: Int]] {
        lists.reduce(into: [:]) { most, pins in
            for (desktop, pins) in Dictionary(grouping: pins, by: \.desktop) {
                let counts = Dictionary(pins.map { ($0.bundleID, 1) }, uniquingKeysWith: +)
                most[desktop, default: [:]].merge(counts, uniquingKeysWith: max)
            }
        }
    }

    /// A line of the Layouts tab in Settings.
    struct Row: Identifiable, Equatable {
        enum Kind { case layout, unreadable, backup }
        let kind: Kind
        /// The file the line was read from, which its bin and a rename act on.
        let file: URL
        /// The name as saved; an unreadable file's name with its extension.
        let saved: String
        /// The name in the text field.
        var name: String
        /// Nil for an unreadable file.
        let savedAt: Date?
        var id: URL { file }

        init(_ kind: Kind, _ file: NamedLayoutStore.File) {
            self.kind = file.layout == nil ? .unreadable : kind
            self.file = file.url
            saved = file.layout?.name ?? file.url.lastPathComponent
            name = saved
            savedAt = file.layout?.savedAt
        }
    }

    /// The Layouts tab's lines: the layouts in the store's order, then the backups, newest first.
    static func rows(layouts: [NamedLayoutStore.File], backups: [NamedLayoutStore.File]) -> [Row] {
        layouts.map { Row(.layout, $0) } + backups.map { Row(.backup, $0) }
    }

    /// The layouts the radial menu offers: the eight saved most recently, the latest first.
    static func radial(_ layouts: [NamedLayoutStore.Entry]) -> [String] {
        let readable = layouts.compactMap { if case .readable(let layout) = $0 { layout } else { nil } }
        return readable.sorted { $0.savedAt != $1.savedAt ? $0.savedAt > $1.savedAt : $0.name < $1.name }.prefix(8).map(\.name)
    }

    /// What is asked before a layout or a backup is loaded.
    static func confirmation(for name: String) -> String {
        "\(LoadRequest(name: name).replaces) Undo Last Load brings them back."
    }

    /// The menu-bar title while a layout is loaded or set up, with a long name cut as a stage's is.
    static func busyTitle(_ verb: String, name: String) -> String {
        "\(verb) \(name.count <= 32 ? name : String(name.prefix(31)))…"
    }

    /// What the menu says while a load waits for windows.
    static func progress(name: String, found: Int, wanted: Int) -> String {
        "Loading \(name): \(found) of \(wanted) windows found"
    }

    /// Why a name was not accepted, in one sentence.
    static func refusal(for error: Error) -> String {
        switch error {
        case NamedLayoutError.exists(let name):
            return "A layout called “\(name)” already exists."
        case NamedLayoutError.invalidName(let name) where NamedLayoutStore.fileName(for: name).isEmpty:
            return "A layout name cannot be empty or only dots."
        case NamedLayoutError.invalidName:
            return "Names starting “Before load” are kept for the backups made before each load."
        default:
            return "\(error)"
        }
    }
}
