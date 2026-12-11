import AppKit

/// Where the windows on screen were before the displays last went away, and which of them to
/// put back when the displays return.
///
/// While the displays sleep, macOS can drop them, gather every window onto the main display and
/// not move them back when the displays wake. Every tick records the frames of the windows on
/// screen while the displays are as they were. A sleep, a wake, an unlock or a display change
/// stops the recording. Once the displays match the recorded ones and have not changed for
/// `settle` seconds, each recorded window that is somewhere else is due to go back, once.
/// Recording starts again when every recorded window is back or gone, or `expiry` seconds after
/// the last interruption, so a window you move after waking is not pulled back later.
struct FrameKeeper {
    static let settle: TimeInterval = 3
    static let expiry: TimeInterval = 120

    /// The displays the frames were recorded on.
    private(set) var screens: [CGRect] = []
    private(set) var frames: [CGWindowID: CGRect] = [:]
    /// When recording stopped, or nil while recording.
    private(set) var waitingSince: Date?
    private var lastScreens: [CGRect] = []
    private var stableSince = Date.distantPast

    var waiting: Bool { waitingSince != nil }

    /// A sleep, wake, unlock or display change: stop recording, or start the wait again.
    mutating func interrupt(at date: Date) {
        waitingSince = date
    }

    /// Called every tick with the displays now, the frames of the windows on screen that no stage
    /// hides (`onScreen`), and the frame of every window the window server has (`current`).
    /// Returns the recorded windows due to go back, with their recorded frames.
    mutating func tick(screens now: [CGRect], onScreen: [CGWindowID: CGRect], current: [CGWindowID: CGRect],
                       at date: Date) -> [CGWindowID: CGRect] {
        if now != lastScreens {
            if !lastScreens.isEmpty, waitingSince == nil { waitingSince = date }
            lastScreens = now
            stableSince = date
        }
        guard let since = waitingSince else {
            record(now, onScreen)
            return [:]
        }
        if date.timeIntervalSince(since) > Self.expiry {
            record(now, onScreen)
            return [:]
        }
        guard now == screens, date.timeIntervalSince(stableSince) >= Self.settle,
              date.timeIntervalSince(since) >= Self.settle else { return [:] }
        frames = frames.filter { id, frame in
            guard let at = current[id] else { return false }
            return !Screens.sameFrame(at, frame)
        }
        let due = frames
        if due.isEmpty { record(now, onScreen) }
        return due
    }

    /// The windows from the last tick's list that were put back, or that cannot be.
    mutating func handled(_ ids: Set<CGWindowID>) {
        frames = frames.filter { !ids.contains($0.key) }
    }

    private mutating func record(_ now: [CGRect], _ onScreen: [CGWindowID: CGRect]) {
        waitingSince = nil
        screens = now
        frames = onScreen
    }
}

/// Puts windows back after the Mac wakes: windows of the stages on screen go back to where they
/// were, and windows of hidden stages that macOS brought on screen go back to the corner.
enum SleepWake {
    nonisolated(unsafe) private static var keeper = FrameKeeper()
    private static let lock = NSLock()

    static func interrupt() {
        lock.lock(); keeper.interrupt(at: Date()); lock.unlock()
        Engine.retryUnreachable()
    }

    /// Whether windows may still be put back after the displays changed.
    static var waiting: Bool {
        lock.lock(); defer { lock.unlock() }
        return keeper.waiting
    }

    /// Whether the login window covers the screen.
    static var locked: Bool {
        let session = CGSessionCopyCurrentDictionary() as? [String: Any]
        return (session?["CGSSessionScreenIsLocked"] as? NSNumber)?.boolValue ?? false
    }

    /// Records the windows on screen, or puts back the ones the displays moved. Off the main
    /// thread, one at a time.
    static func tick() {
        if locked { interrupt(); return }
        let screens = NSScreen.screens.map(\.frame)
        let server = Snapshot.serverWindows()
        let hidden = Engine.hiddenWindows()
        let hiddenIDs = hidden.here.union(hidden.elsewhere)
        let current = server.mapValues(\.frame)
        let onScreen = current.filter { !hiddenIDs.contains($0.key) && Screens.visibleFraction(of: $0.value) >= 0.1 }
        lock.lock()
        let wasWaiting = keeper.waiting
        let due = keeper.tick(screens: screens, onScreen: onScreen, current: current, at: Date())
        lock.unlock()
        guard !due.isEmpty else { return }
        let windows = Snapshot.accessibleWindows()
        var handled: Set<CGWindowID> = []
        for (id, frame) in due {
            if hiddenIDs.contains(id) { handled.insert(id); continue }
            guard let window = windows[id] else { continue }
            AX.setFrame(window.element, frame)
            handled.insert(id)
        }
        lock.lock(); keeper.handled(handled); lock.unlock()
        let moved = handled.subtracting(hiddenIDs).count
        if moved > 0 || wasWaiting {
            Log.write("The displays came back: put \(moved) windows back where they were.")
        }
        reconcileShowingDesktops()
    }

    /// Puts each desktop showing in step with its stages, so hidden windows macOS brought on
    /// screen go back to the corner.
    static func reconcileShowingDesktops() {
        let showing = Desktops.showing()
        let desktops = Desktops.all().filter { showing.contains($0.spaceID) }
        if desktops.isEmpty { Engine.reconcile(force: true); return }
        for desktop in desktops { Desktops.acting(as: desktop) { Engine.reconcile(force: true) } }
    }
}
