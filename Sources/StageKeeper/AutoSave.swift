import CoreGraphics
import Foundation

/// When to save a desktop's working layout automatically. Pure: the clock, the window lists and
/// the app's state are passed in, so every rule can be tested without a screen.
enum AutoSave {
    /// What a save would record that can change without a stage switch: each stage's windows, in
    /// order, and where the current stage's windows are. A hidden window's frame is the hiding
    /// corner, not where it goes back to, so hidden windows' frames are left out.
    struct Fingerprint: Equatable {
        var stages: [[CGWindowID]]
        var frames: [CGWindowID: CGRect]
    }

    static func fingerprint(desktop: Engine.DesktopState, server: [CGWindowID: Snapshot.ServerWindow]) -> Fingerprint {
        let current = desktop.stages.indices.contains(desktop.current) ? desktop.stages[desktop.current].windows : []
        var frames: [CGWindowID: CGRect] = [:]
        for id in current where desktop.hidden[String(id)] == nil {
            if let window = server[id] { frames[id] = window.frame }
        }
        return Fingerprint(stages: desktop.stages.map(\.windows), frames: frames)
    }

    /// How long a change must stand, and how long after a block ends, before it is saved.
    static let settle: TimeInterval = 5
    /// How long after the menu-bar app starts nothing is saved, so apps reopening at login are
    /// not saved half-arranged.
    static let startGrace: TimeInterval = 60

    /// The app's state at a tick, as times and states.
    struct Inputs {
        var appStarted: Date
        var lastDesktopSwitch: Date?
        var lastWake: Date?
        var lastUnlock: Date?
        var locked = false
        /// `SleepWake` is waiting to put windows back after the displays changed.
        var waiting = false
        var loadRunning = false
        var restoreRunning = false
        var pendingLoadRunning = false
        /// A load is waiting to be applied to this desktop.
        var pendingLoadHere = false
        /// The windows a save of this desktop would see now.
        /// The engine's count while deciding; the window read's count when a save is about to be written.
        var windowCount = 0
        /// The windows the last save of this desktop listed; nil when it has none.
        var lastSavedWindowCount: Int?

        /// A state that blocks saving while it lasts. A change seen meanwhile is saved once no
        /// such state has held for `settle` seconds.
        var stateBlocked: Bool {
            if locked || waiting || loadRunning || restoreRunning || pendingLoadRunning || pendingLoadHere { return true }
            if let saved = lastSavedWindowCount, saved > 0, windowCount == 0 || windowCount * 2 < saved { return true }
            return false
        }

        /// An event too recent to save after: the app's start, a desktop switch, a wake or an unlock.
        func timeBlocked(at now: Date) -> Bool {
            if now.timeIntervalSince(appStarted) < AutoSave.startGrace { return true }
            for event in [lastDesktopSwitch, lastWake, lastUnlock] {
                if let event, now.timeIntervalSince(event) < AutoSave.settle { return true }
            }
            return false
        }
    }

    /// Whether a save the decider asked for may be written from a window read of `readCount`
    /// windows: the half-or-none check is made on the read itself.
    static func mayWrite(_ inputs: Inputs, readCount: Int) -> Bool {
        var read = inputs
        read.windowCount = readCount
        return !read.stateBlocked
    }

    enum Decision: Equatable { case wait, save }

    /// Decides, desktop by desktop, when a changed fingerprint is saved.
    struct Decider {
        struct Desktop {
            /// The fingerprint last saved, or the first one seen.
            var baseline: Fingerprint
            var lastSeen: Fingerprint
            /// When the fingerprint last changed, while it differs from the baseline.
            var changedAt: Date?
            /// The last tick a state blocked saving.
            var lastBlocked: Date?
            /// When `tick` last gave `save` for the change, until `saved` says it was written.
            var askedAt: Date?
        }

        private(set) var desktops: [String: Desktop] = [:]

        mutating func tick(desktop key: String, fingerprint: Fingerprint, inputs: Inputs, now: Date) -> Decision {
            guard var state = desktops[key] else {
                desktops[key] = Desktop(baseline: fingerprint, lastSeen: fingerprint)
                return .wait
            }
            defer { desktops[key] = state }
            if fingerprint != state.lastSeen {
                state.lastSeen = fingerprint
                state.changedAt = fingerprint == state.baseline ? nil : now
                state.askedAt = nil
            }
            if inputs.stateBlocked {
                state.lastBlocked = now
                return .wait
            }
            guard let changedAt = state.changedAt, !inputs.timeBlocked(at: now),
                  now.timeIntervalSince(changedAt) >= AutoSave.settle,
                  state.lastBlocked.map({ now.timeIntervalSince($0) >= AutoSave.settle }) ?? true,
                  state.askedAt.map({ now.timeIntervalSince($0) >= AutoSave.settle }) ?? true
            else { return .wait }
            // The change stays pending until `saved` reports it written; a save that failed is
            // asked for again after `settle`.
            state.askedAt = now
            return .save
        }

        /// A save wrote `fingerprint`, automatic, manual or immediate: it is the new baseline, and
        /// the change it holds needs no automatic save. A change seen since stays pending.
        mutating func saved(desktop key: String, fingerprint: Fingerprint, now: Date) {
            var state = desktops[key] ?? Desktop(baseline: fingerprint, lastSeen: fingerprint)
            state.baseline = fingerprint
            state.askedAt = nil
            state.changedAt = state.lastSeen == fingerprint ? nil : (state.changedAt ?? now)
            desktops[key] = state
        }
    }
}

/// Runs the decider in the menu-bar app: `tick` every 3 s off the main thread, one tick at a
/// time; saves record their fingerprint through `noteSaved`. Does nothing until `start`, so a
/// save from the command line leaves it alone.
final class AutoSaver: @unchecked Sendable {
    static let shared = AutoSaver()

    enum Event { case desktopSwitch, wake, unlock }

    /// Work that rewrites the working layouts, during which nothing is saved automatically.
    enum Block { case load, pendingLoad }

    private let lock = NSLock()
    private var decider = AutoSave.Decider()
    private var appStarted: Date?
    private var lastDesktopSwitch: Date?
    private var lastWake: Date?
    private var lastUnlock: Date?
    private var blocks: Set<Block> = []
    /// Desktops whose last automatic save failed, so a failure is logged once per change.
    private var failed: Set<String> = []

    func start(at now: Date = Date()) {
        lock.lock(); defer { lock.unlock() }
        appStarted = now
    }

    func record(_ event: Event, at now: Date = Date()) {
        lock.lock(); defer { lock.unlock() }
        switch event {
        case .desktopSwitch: lastDesktopSwitch = now
        case .wake: lastWake = now
        case .unlock: lastUnlock = now
        }
    }

    func block(_ block: Block) {
        lock.lock(); defer { lock.unlock() }
        blocks.insert(block)
    }

    func unblock(_ block: Block) {
        lock.lock(); defer { lock.unlock() }
        blocks.remove(block)
    }

    /// Feeds each desktop showing to the decider, as that desktop, and saves the ones it picks.
    func tick(now: Date = Date()) {
        guard locked({ appStarted != nil }) else { return }
        let showing = Desktops.showing()
        let server = Snapshot.serverWindows()
        for desktop in Desktops.all() where showing.contains(desktop.spaceID) {
            Desktops.acting(as: desktop) { tick(desktop.key, server: server, now: now) }
        }
    }

    private func tick(_ key: String, server: [CGWindowID: Snapshot.ServerWindow], now: Date) {
        guard let state = Engine.desktopState(for: key) else { return }
        let fingerprint = AutoSave.fingerprint(desktop: state, server: server)
        let inputs = inputs(key, state: state)
        let decision = locked { decider.tick(desktop: key, fingerprint: fingerprint, inputs: inputs, now: now) }
        guard decision == .save else { return }
        do {
            // The engine's count does not drop when Accessibility misses windows (an app slow
            // after login or wake), so the half-or-none check is made again on the read itself.
            // Not writing leaves the change pending; the decider asks again after `settle`.
            let snapshot = try Snapshot.take()
            guard AutoSave.mayWrite(inputs, readCount: snapshot.windows.count) else { return }
            try Actions.save(automatic: true, snapshot: snapshot, byTimer: true)
            locked {
                decider.saved(desktop: key, fingerprint: fingerprint, now: Date())
                failed.remove(key)
            }
        } catch {
            // The decider asks again after `settle`; log only the first failure of a change.
            if locked({ failed.insert(key).inserted }) { Log.write("Automatic save of \(key) failed: \(error)") }
        }
    }

    /// The state a save of the desktop `key` is decided on. Internal for tests.
    func inputs(_ key: String, state: Engine.DesktopState) -> AutoSave.Inputs {
        let saved = LayoutStore.load(key)?.stages.filter { $0.closed != true }.reduce(0) { $0 + $1.windows.count }
        let pending = PendingLoadStore.entry(for: key) != nil
        return locked {
            // A restore never overlaps a tick: ticks skip while `busy`, and a restore waits for a
            // tick under way.
            AutoSave.Inputs(appStarted: appStarted ?? Date(), lastDesktopSwitch: lastDesktopSwitch,
                            lastWake: lastWake, lastUnlock: lastUnlock,
                            locked: SleepWake.locked, waiting: SleepWake.waiting,
                            loadRunning: blocks.contains(.load), pendingLoadRunning: blocks.contains(.pendingLoad),
                            pendingLoadHere: pending,
                            windowCount: state.stages.reduce(0) { $0 + $1.windows.count },
                            lastSavedWindowCount: saved)
        }
    }

    /// A manual save, a label or a colour wrote this desktop's layout: what it shows
    /// now needs no automatic save.
    func noteSaved(desktop key: String, now: Date = Date()) {
        guard locked({ appStarted != nil }), let state = Engine.desktopState(for: key) else { return }
        let fingerprint = AutoSave.fingerprint(desktop: state, server: Snapshot.serverWindows())
        locked {
            decider.saved(desktop: key, fingerprint: fingerprint, now: now)
            failed.remove(key)
        }
    }

    private func locked<T>(_ body: () throws -> T) rethrows -> T {
        lock.lock(); defer { lock.unlock() }
        return try body()
    }
}
