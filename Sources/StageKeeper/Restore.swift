import AppKit

struct RestoreReport {
    var stages = 0
    var missingWindows: [String] = []

    var summary: String {
        var parts = ["Rebuilt \(stages) stages from the save."]
        if !missingWindows.isEmpty { parts.append("Windows not found: \(missingWindows.joined(separator: "; ")).") }
        return parts.joined(separator: " ")
    }
}

/// What a restore does to one desktop's stages, worked out from the layout, the engine state and
/// the windows open now. `Engine.rebuild` applies it as it is.
struct RestorePlan: Equatable {
    /// The new stages: each layout stage that got windows and each closed stage, in layout order,
    /// with its saved ID when it has a label or colour (the engine keeps no other, see `Engine.adopt`); then the windows the layout does not place, in the stages they were in,
    /// with no saved ID. A closed stage has no windows.
    var stages: [Engine.Stage]
    var current: Int
    /// The saved frame of each matched window.
    var frames: [CGWindowID: CGRect]
    /// Each layout stage's windows matched to live ones, as `Matcher.match` gives them.
    var matched: [[CGWindowID?]]
}

/// Rebuilds a desktop's stages from a layout: opens saved apps that are not running, waits for
/// their windows, matches them to the saved ones by app and title, and sets the stages.
struct Restorer {
    var waitSeconds: Double = 90

    /// Pure: the stages, current stage and frames for `layout`, given the desktop's engine state
    /// and the windows open now.
    static func plan(layout: Layout, desktop: Engine.DesktopState, snapshot: Snapshot) -> RestorePlan {
        let matched = Matcher.match(layout, snapshot, loose: true)
        let placed = Set(matched.joined().compactMap { $0 })
        var stages: [Engine.Stage] = []
        var frames: [CGWindowID: CGRect] = [:]
        var current: Int?
        for (s, saved) in layout.stages.enumerated() {
            if saved.closed == true {
                stages.append(Engine.Stage(windows: [], savedID: saved.id))
                continue
            }
            let ids = matched[s].compactMap { $0 }
            guard !ids.isEmpty else { continue }
            if saved.current { current = stages.count }
            stages.append(Engine.Stage(windows: ids, savedID: saved.isIdentified ? saved.id : nil))
            for (w, id) in matched[s].enumerated() {
                if let id { frames[id] = saved.windows[w].frame.cgRect }
            }
        }
        for old in desktop.stages {
            let rest = old.windows.filter { !placed.contains($0) }
            if !rest.isEmpty { stages.append(Engine.Stage(windows: rest, savedID: nil)) }
        }
        // A closed stage is never current: with no stage holding windows, a new empty one is.
        if current == nil { current = stages.firstIndex { !$0.windows.isEmpty } }
        if current == nil {
            stages.append(Engine.Stage(windows: [], savedID: nil))
            current = stages.count - 1
        }
        return RestorePlan(stages: stages, current: current ?? 0, frames: frames, matched: matched)
    }

    /// Rebuilds `desktop` from `layout`, every step acting as that desktop, so a desktop switch
    /// during the wait does not rebuild another one. The layout comes from the caller.
    func run(layout: Layout, desktop: Desktop) throws -> RestoreReport {
        try Desktops.acting(as: desktop) {
            var layout = layout
            layout.desktop = desktop.key
            _ = try Snapshot.take()
            launchMissingApps(layout)
            let snapshot = waitForWindows(layout)
            let plan = Self.plan(layout: layout, desktop: Engine.desktopState(for: desktop.key) ?? Engine.DesktopState(),
                                 snapshot: snapshot)
            Engine.rebuild(plan, snapshot: snapshot)

            var report = RestoreReport()
            for (s, stage) in layout.stages.enumerated() where stage.closed != true {
                for (w, id) in plan.matched[s].enumerated() {
                    if let id, let live = snapshot.windows[id] {
                        // Point the save at this boot's windows so labels follow them.
                        layout.stages[s].windows[w].windowID = id
                        layout.stages[s].windows[w].title = live.title
                    } else if id == nil {
                        report.missingWindows.append("\(stage.windows[w].appName) “\(stage.windows[w].title)”")
                    }
                }
                if plan.matched[s].contains(where: { $0 != nil }) { report.stages += 1 }
            }
            layout.bootTime = System.bootTime
            try LayoutStore.write(layout, kind: .working)
            Log.write(report.summary)
            return report
        }
    }

    /// The saved windows to wait for and the apps to open: those of stages that are not closed.
    /// A closed stage keeps its label and colour but has no open windows to bring back.
    static func wanted(_ layout: Layout) -> (windows: [SavedWindow], bundleIDs: Set<String>) {
        let windows = layout.stages.filter { $0.closed != true }.flatMap(\.windows)
        return (windows, Set(windows.map(\.bundleID)))
    }

    private func launchMissingApps(_ layout: Layout) {
        let running = Set(NSWorkspace.shared.runningApplications.compactMap(\.bundleIdentifier))
        var seen = Set<String>()
        for window in Self.wanted(layout).windows where !running.contains(window.bundleID) && seen.insert(window.bundleID).inserted {
            guard let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: window.bundleID) else {
                Log.write("Cannot find app \(window.bundleID).")
                continue
            }
            let config = NSWorkspace.OpenConfiguration()
            config.activates = false
            NSWorkspace.shared.openApplication(at: url, configuration: config) { _, error in
                if let error { Log.write("Could not open \(window.appName): \(error.localizedDescription)") }
            }
            Log.write("Opening \(window.appName).")
        }
    }

    /// Waits until every saved window has a live match, or (after at least 15 s) the window
    /// count has not changed for five seconds, or the timeout passes.
    private func waitForWindows(_ layout: Layout) -> Snapshot {
        let start = Date()
        let deadline = start.addingTimeInterval(waitSeconds)
        let needed = Self.wanted(layout).windows.count
        var lastCount = -1
        var steadySince = Date()
        while true {
            if let snapshot = try? Snapshot.take() {
                let found = Matcher.match(layout, snapshot, loose: true).joined().compactMap { $0 }.count
                if found == needed { return snapshot }
                if snapshot.windows.count != lastCount {
                    lastCount = snapshot.windows.count
                    steadySince = Date()
                } else if Date().timeIntervalSince(steadySince) > 5, Date().timeIntervalSince(start) > 15 {
                    return snapshot
                }
                if Date() > deadline { return snapshot }
            }
            Thread.sleep(forTimeInterval: 1)
        }
    }
}
