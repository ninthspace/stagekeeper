import AppKit

/// Runs a load of a named layout, step by step (spec 01, FR6 to FR10). The steps are passed in,
/// so their order and what happens when one fails can be tested without the app.
enum LoadRunner {
    struct Steps {
        /// 1. Marks StageKeeper busy and holds off the automatic save.
        var begin: () throws -> Void
        /// 2. Saves each desktop showing, so the backup holds what is on screen now.
        var saveShowing: () throws -> Void
        /// 3. Backs up and replaces the files, and gives the plan for the desktops.
        var loadFiles: () throws -> LoadPlan
        /// 4. Keeps the loads of the desktops that are not active until each becomes active.
        var storePending: (LoadPlan) throws -> Void
        /// 5. Sets up the active desktop; its restore plan by desktop key, or none when the
        /// layout does not have that desktop. Throws `DesktopLeft` when you left it meanwhile.
        var restoreActive: (LoadPlan) throws -> [String: RestorePlan]
        /// 6. Removes and updates the Dock apps and rewrites `stages.json`.
        var syncStages: ([String: RestorePlan]) throws -> Void
        /// 7. Reads the settings again and registers the hotkeys again.
        var reloadSettings: () throws -> Void
        /// The number the user sees for each desktop, for the report.
        var numbers: () -> [String: Int]
        /// 8. Posts the report.
        var post: (LoadReport) throws -> Void
        /// 9. Undoes `begin`. Runs last whatever happens, a failed `begin` included.
        var end: () -> Void
    }

    /// Runs the steps in order. The first to throw stops the rest, except `end`. Leaving the active
    /// desktop before it is set up is not a failure: its load is kept as pending, and the load goes on.
    @discardableResult
    static func run(steps: Steps) throws -> LoadReport {
        defer { steps.end() }
        try steps.begin()
        try steps.saveShowing()
        var plan = try steps.loadFiles()
        try steps.storePending(plan)
        var restores: [String: RestorePlan] = [:]
        do { restores = try steps.restoreActive(plan) } catch is DesktopLeft {
            plan = plan.deferringRestore()
            try steps.storePending(plan)
        }
        try steps.syncStages(restores)
        try steps.reloadSettings()
        let report = LoadReport.make(plan: plan, restores: restores, numbers: steps.numbers())
        try steps.post(report)
        return report
    }
}

/// A load asked for by name, and the link that hands it to the menu-bar app.
struct LoadRequest: Equatable {
    var name: String
    /// How long to wait for the windows of apps the load opens, in seconds.
    var wait: Double = Restorer().waitSeconds

    /// What a load replaces, printed before one from the command line.
    var replaces: String {
        "Loading \"\(name)\" replaces the stages on the desktops in the layout, the palette, all shortcuts, the bookmarks and the Dock apps."
    }

    /// The arguments after `layout load`: the name's words, with `--wait N` anywhere among them.
    /// Nil with no name, or when `--wait` is not followed by a number of seconds.
    static func parse(arguments: [String]) -> LoadRequest? {
        var words = arguments
        var wait: Double?
        if let i = words.firstIndex(of: "--wait") {
            guard i + 1 < words.count, let seconds = LoadURL.seconds(words[i + 1]) else { return nil }
            wait = seconds
            words.removeSubrange(i...(i + 1))
        }
        let name = words.joined(separator: " ").trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty else { return nil }
        var request = LoadRequest(name: name)
        if let wait { request.wait = wait }
        return request
    }
}

/// `stagekeeper://load?name=<percent-encoded>&wait=N`.
enum LoadURL {
    static func make(_ request: LoadRequest) -> URL {
        // Everything but unreserved characters is encoded, so no reader takes part of a name for
        // a separator.
        let allowed = CharacterSet(charactersIn: "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-._~")
        let name = request.name.addingPercentEncoding(withAllowedCharacters: allowed) ?? ""
        return URL(string: "stagekeeper://load?name=\(name)&wait=\(request.wait)")!
    }

    /// The request in a load link, or nil for any other link or one with no name. A missing or
    /// unusable wait takes the default.
    static func parse(_ url: URL) -> LoadRequest? {
        guard url.scheme == "stagekeeper", url.host == "load",
              let items = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems,
              let name = items.first(where: { $0.name == "name" })?.value, !name.isEmpty else { return nil }
        var request = LoadRequest(name: name)
        if let wait = items.first(where: { $0.name == "wait" })?.value.flatMap(seconds) { request.wait = wait }
        return request
    }

    /// A finite number of seconds, zero or more.
    static func seconds(_ text: String) -> Double? {
        guard let value = Double(text), value.isFinite, value >= 0 else { return nil }
        return value
    }
}

/// `stagekeeper layout load`: hands the load to the menu-bar app when it is running, so one
/// process does loads, and otherwise runs it here.
enum LoadCommand {
    static let handedOver = "The menu-bar app is loading the layout. Its report will be a notification."

    /// A layout that does not exist or cannot be read throws before anything is printed or done.
    static func run(_ request: LoadRequest, agentRunning: Bool, say: (String) -> Void, open: (URL) -> Bool,
                    load: (LoadRequest) throws -> LoadReport) throws {
        var request = request
        request.name = try NamedLayoutStore.load(name: request.name).name
        say(request.replaces)
        if agentRunning {
            guard open(LoadURL.make(request)) else { throw StageError.other("Could not reach the menu-bar app.") }
            say(handedOver)
        } else {
            say(try load(request).summary)
        }
    }
}

extension LoadRunner {
    /// What the process running a load does itself.
    struct Host {
        var begin: () throws -> Void
        /// Rewrites `stages.json`, given the saved ID of the active desktop's current stage.
        var writeStages: (UUID?) -> Void
        var reloadSettings: () -> Void
        var post: (LoadReport) -> Void
        var end: () -> Void
        /// Shows how many windows have been found while the load waits for them, and stops the wait.
        var wait: WaitControl?
    }

    /// The active desktop, or nil when the space showing is not one of the desktops (a full-screen
    /// app's). `Desktops.current()` then answers "main", which would be set up with no windows.
    static func activeDesktop() -> Desktop? {
        let all = Desktops.all(), current = Desktops.current()
        return all.isEmpty || all.contains(current) ? current : nil
    }

    /// The steps of a real load. The active desktop is the one active now, so switching desktop
    /// during the load does not set up another.
    static func steps(for request: LoadRequest, host: Host) -> Steps {
        let active = activeDesktop()
        return Steps(
            begin: host.begin,
            saveShowing: { try Actions.saveShowing() },
            loadFiles: {
                let existing = Set(Desktops.all().map(\.key))
                return try LayoutLoader.load(name: request.name, plan: {
                    LoadPlan.make(layout: $0, existing: existing, active: active?.key ?? "")
                }, now: Date())
            },
            storePending: { try PendingLoadStore.replace(with: $0) },
            restoreActive: { plan in
                guard let active, plan.restore == active.key, let layout = plan.layout.desktops[active.key] else { return [:] }
                let restorer = Restorer(waitSeconds: request.wait, control: host.wait)
                return [active.key: try restorer.run(layout: layout, desktop: active).plan]
            },
            syncStages: { restores in
                DockApps.matchLayouts()
                host.writeStages(active.flatMap { restores[$0.key] }.flatMap { $0.stages[$0.current].savedID })
            },
            reloadSettings: { host.reloadSettings() },
            numbers: { Dictionary(Desktops.all().map { ($0.key, $0.number) }, uniquingKeysWith: { a, _ in a }) },
            post: { host.post($0) },
            end: host.end)
    }
}

/// Sets up a desktop from its pending load.
enum PendingLoadRunner {
    /// The steps, passed in for tests.
    struct Steps {
        var begin: () -> Void
        /// Throws `DesktopLeft` when you left the desktop before it was set up.
        var restore: (PendingLoad) throws -> RestoreReport
        var end: () -> Void
    }

    /// Restores the desktop's entry and then removes it. The entry stays when the restore fails,
    /// and when you left the desktop before it was set up: it runs again when the desktop is next
    /// active. Nil when the desktop has no entry or was left.
    static func run(desktop key: String, steps: Steps) throws -> (entry: PendingLoad, report: RestoreReport)? {
        guard let entry = PendingLoadStore.entry(for: key) else { return nil }
        steps.begin()
        defer { steps.end() }
        let report: RestoreReport
        do { report = try steps.restore(entry) } catch is DesktopLeft {
            Log.write("The desktop was left while the layout \"\(entry.name)\" was being set up; it is set up again when you go back.")
            return nil
        }
        try PendingLoadStore.remove(desktop: key)
        return (entry, report)
    }
}
