import AppKit

/// How each stage of one desktop's layout came out of a restore. Pure.
struct RestoreReport: Equatable {
    /// Stages set up with every saved window found.
    var full = 0
    /// Stages set up with some saved windows found and some missing.
    var partly = 0
    /// Stages, not closed, none of whose saved windows was found.
    var noWindows = 0
    /// Closed stages, kept for their label or colour with no open windows.
    var closed = 0
    /// The saved windows not found, as `App “title”`, in layout order.
    var missingWindows: [String] = []

    /// `matched` is `Matcher.match`'s result for `layout`: one row per stage, one entry per saved window.
    static func make(layout: Layout, matched: [[CGWindowID?]]) -> RestoreReport {
        var report = RestoreReport()
        for (s, stage) in layout.stages.enumerated() {
            if stage.closed == true {
                report.closed += 1
                continue
            }
            let row = s < matched.count ? matched[s] : []
            let found = stage.windows.indices.filter { $0 < row.count && row[$0] != nil }
            if !stage.windows.isEmpty && found.count == stage.windows.count {
                report.full += 1
            } else if found.isEmpty {
                report.noWindows += 1
            } else {
                report.partly += 1
            }
            for (w, window) in stage.windows.enumerated() where !found.contains(w) {
                report.missingWindows.append("\(window.appName) “\(window.title)”")
            }
        }
        return report
    }

    var summary: String {
        var parts = ["Rebuilt this desktop's stages from the save:"]
        parts.append(LoadReport.describe(full: full, partly: partly, noWindows: noWindows, closed: closed,
                                         missing: missingWindows))
        return parts.joined(separator: " ")
    }
}

/// What a load of a named layout did, counted by stage: the restored desktops' stages by how many
/// of their windows were found, every stage of a pending desktop as pending, and every stage of a
/// desktop that no longer exists as skipped. Pure.
struct LoadReport: Equatable {
    var name: String
    var full = 0
    var partly = 0
    var noWindows = 0
    var closed = 0
    var pending = 0
    var skipped = 0
    var missingWindows: [String] = []
    /// The pending desktops' numbers, in order.
    var pendingDesktops: [Int] = []

    /// `restores` holds the restore plan of each desktop restored, by desktop key; `numbers` the
    /// number the user sees for each desktop (Desktop 1, 2, …), by key. A desktop the plan
    /// restores with no plan in `restores` had none of its windows found.
    static func make(plan: LoadPlan, restores: [String: RestorePlan], numbers: [String: Int]) -> LoadReport {
        var report = LoadReport(name: plan.layout.name)
        for key in plan.layout.desktops.keys.sorted(by: { (numbers[$0] ?? .max, $0) < (numbers[$1] ?? .max, $1) }) {
            guard let layout = plan.layout.desktops[key] else { continue }
            if plan.pending.contains(key) {
                report.pending += layout.stages.count
                if let number = numbers[key] { report.pendingDesktops.append(number) }
            } else if plan.skip.contains(key) {
                report.skipped += layout.stages.count
            } else {
                let restored = RestoreReport.make(layout: layout, matched: restores[key]?.matched ?? [])
                report.full += restored.full
                report.partly += restored.partly
                report.noWindows += restored.noWindows
                report.closed += restored.closed
                report.missingWindows += restored.missingWindows
            }
        }
        return report
    }

    var total: Int { full + partly + noWindows + closed + pending + skipped }

    /// One line for the log and the notification, naming each bucket that has a stage in it.
    var summary: String {
        var parts = ["Loaded the layout “\(name)”:"]
        parts.append(Self.describe(full: full, partly: partly, noWindows: noWindows, closed: closed,
                                   missing: missingWindows, pending: pending, skipped: skipped))
        for number in pendingDesktops { parts.append("Desktop \(number) is set up when you go there.") }
        return parts.joined(separator: " ")
    }

    /// The non-zero buckets, as one sentence ending in a full stop.
    static func describe(full: Int, partly: Int, noWindows: Int, closed: Int, missing: [String],
                         pending: Int = 0, skipped: Int = 0) -> String {
        func stages(_ n: Int) -> String { n == 1 ? "1 stage" : "\(n) stages" }
        var parts: [String] = []
        if full > 0 { parts.append("\(stages(full)) set up with every window") }
        if partly > 0 { parts.append("\(stages(partly)) set up with some windows missing") }
        if noWindows > 0 { parts.append("\(stages(noWindows)) with no windows found") }
        if closed > 0 { parts.append("\(stages(closed)) kept with no open windows") }
        if pending > 0 { parts.append("\(stages(pending)) pending") }
        if skipped > 0 { parts.append("\(stages(skipped)) skipped because the desktop is gone") }
        var sentence = parts.isEmpty ? "no stages." : parts.joined(separator: "; ") + "."
        if !missing.isEmpty { sentence += " Windows not found: \(missing.joined(separator: "; "))." }
        return sentence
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

/// The desktop was not showing once its windows had been waited for. Accessibility then lists none
/// of them, so setting up its stages would drop their labels and places.
struct DesktopLeft: Error, CustomStringConvertible {
    let number: Int
    var description: String { "Desktop \(number) was not showing, so its stages were not changed. Go to it and try again." }
}

/// Rebuilds a desktop's stages from a layout: opens saved apps that are not running, waits for
/// their windows, matches them to the saved ones by app and title, and sets the stages.
struct Restorer {
    var waitSeconds: Double = 90
    var control: WaitControl?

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
    /// during the wait does not rebuild another one. The layout comes from the caller. Returns
    /// the plan applied and its report. Throws `DesktopLeft`, with the stages and the saved layout
    /// unchanged, when the desktop is not showing after the wait.
    @discardableResult
    func run(layout: Layout, desktop: Desktop) throws -> (plan: RestorePlan, report: RestoreReport) {
        try Desktops.acting(as: desktop) {
            var layout = layout
            layout.desktop = desktop.key
            _ = try Snapshot.take()
            launchMissingApps(layout)
            let snapshot = try waitForWindows(layout)
            guard Desktops.isShowing(desktop) else { throw DesktopLeft(number: desktop.number) }
            let plan = Self.plan(layout: layout, desktop: Engine.desktopState(for: desktop.key) ?? Engine.DesktopState(),
                                 snapshot: snapshot)
            Engine.rebuild(plan, snapshot: snapshot)

            let report = RestoreReport.make(layout: layout, matched: plan.matched)
            for (s, stage) in layout.stages.enumerated() where stage.closed != true {
                for (w, id) in plan.matched[s].enumerated() {
                    if let id, let live = snapshot.windows[id] {
                        // Point the save at this boot's windows so labels follow them.
                        layout.stages[s].windows[w].windowID = id
                        layout.stages[s].windows[w].title = live.title
                    }
                }
            }
            layout.bootTime = System.bootTime
            try LayoutStore.write(layout, kind: .working)
            Log.write(report.summary)
            return (plan, report)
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
    /// count has not changed for five seconds, or the timeout passes, or `control` stops it.
    private func waitForWindows(_ layout: Layout) throws -> Snapshot {
        let snapshot = Self.wait(seconds: waitSeconds, wanted: Self.wanted(layout).windows.count, control: control) { () -> (value: Snapshot, found: Int, windows: Int)? in
            guard let snapshot = try? Snapshot.take() else { return nil }
            let found = Matcher.match(layout, snapshot, loose: true).joined().compactMap { $0 }.count
            return (snapshot, found, snapshot.windows.count)
        }
        guard let snapshot else { throw StageError.other("The windows could not be read, so the stages were not changed.") }
        return snapshot
    }

    /// The wait itself: `read` gives what is there now, how many of the wanted windows are among
    /// it and how many windows there are in all, or nil when they cannot be read. It is called
    /// once a second; a stop is looked for every 0.25 s between reads and ends the wait with the
    /// last read, which is nil when none succeeded. Nil also when the time is up and the windows
    /// cannot be read.
    static func wait<Value>(seconds: Double, wanted: Int, control: WaitControl?, now: () -> Date = Date.init,
                            sleep: (Double) -> Void = { Thread.sleep(forTimeInterval: $0) },
                            read: () -> (value: Value, found: Int, windows: Int)?) -> Value? {
        defer { control?.progress(nil) }
        let start = now()
        let deadline = start.addingTimeInterval(seconds)
        var last: (value: Value, found: Int, windows: Int)?
        var steadySince = start
        control?.progress(.init(found: 0, wanted: wanted))
        while true {
            if let current = read() {
                control?.progress(.init(found: current.found, wanted: wanted))
                if current.found == wanted { return current.value }
                if current.windows != last?.windows {
                    steadySince = now()
                } else if now().timeIntervalSince(steadySince) > 5, now().timeIntervalSince(start) > 15 {
                    return current.value
                }
                if now() > deadline { return current.value }
                last = current
            } else if now() > deadline {
                return nil
            }
            for step in 0...4 {
                if step > 0 { sleep(0.25) }
                if control?.isStopped == true {
                    Log.write("Stopped waiting for windows: \(last?.found ?? 0) of \(wanted) found.")
                    return last?.value
                }
            }
        }
    }
}

/// Follows a wait for windows and stops it, from another thread.
final class WaitControl: @unchecked Sendable {
    struct Progress: Equatable {
        var found: Int
        var wanted: Int
    }

    /// Called on the waiting thread as the wait starts, after each read, and with nil when the wait is over.
    let progress: (Progress?) -> Void
    private let lock = NSLock()
    private var stopped = false

    init(progress: @escaping (Progress?) -> Void) { self.progress = progress }

    var isStopped: Bool { lock.lock(); defer { lock.unlock() }; return stopped }
    func stop() { lock.lock(); stopped = true; lock.unlock() }
}
