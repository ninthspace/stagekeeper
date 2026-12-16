import AppKit

/// A bookmarked window (called a pin in the code): every stage switch on its desktop carries it
/// into the stage switched to. Fetch Bookmarked Windows (⌃⌥0) brings one that was left in
/// another stage, by Move or before it was bookmarked, into the current stage.
struct Pin: Codable, Equatable {
    var bundleID: String
    var appName: String
    var title: String
    /// Only meaningful during the boot it was recorded in.
    var windowID: UInt32
    var bootTime: Date
    var desktop: String

    init(window: LiveWindow, desktop: String) {
        bundleID = window.bundleID
        appName = window.appName
        title = window.title
        windowID = window.id
        bootTime = System.bootTime
        self.desktop = desktop
    }
}

enum Pins {
    static func load() -> [Pin] { AgentState.load().pins ?? [] }

    /// Pinned windows on the desktop showing now, as live window IDs. A pin from an earlier boot
    /// is matched by app and title and updated to this boot's window ID. The bookmarks are read
    /// and written in one `AgentState.update`, so a bookmark added or loaded meanwhile is not
    /// written over.
    ///
    /// A pin is dropped only when the window server no longer has its window, as a window leaves
    /// its stage (`Engine.stages`). The snapshot alone does not show that a window has closed: it
    /// leaves out minimised windows, windows on another desktop, and every window of an app that
    /// did not answer Accessibility. Such a window is returned although the snapshot lacks it, so
    /// a stage switch made meanwhile still carries it. `existing` is the window server's windows,
    /// read when needed if not given; an empty set means they could not be read.
    static func resolve(_ snapshot: Snapshot, existing: Set<CGWindowID>? = nil) -> [CGWindowID] {
        let desktop = Desktops.current().key
        var ids: [CGWindowID] = []
        try? AgentState.update { state in
            ids = []
            guard let pins = state.pins, !pins.isEmpty else { return }
            lazy var open = existing ?? Set(Snapshot.serverWindows().keys)
            state.pins = pins.compactMap { pin in
                guard pin.desktop == desktop else { return pin }
                if System.sameBoot(pin.bootTime), let live = snapshot.windows[pin.windowID], live.bundleID == pin.bundleID {
                    ids.append(live.id)
                    if live.title != pin.title { return Pin(window: live, desktop: desktop) }
                    return pin
                }
                if System.sameBoot(pin.bootTime), snapshot.windows[pin.windowID] == nil, open.isEmpty || open.contains(pin.windowID) {
                    ids.append(pin.windowID)
                    return pin
                }
                if let live = snapshot.windows.values.first(where: { $0.bundleID == pin.bundleID && $0.title == pin.title && !ids.contains($0.id) }) {
                    ids.append(live.id)
                    return Pin(window: live, desktop: desktop)
                }
                if System.sameBoot(pin.bootTime) {
                    Log.write("Removed the bookmark from the closed \(pin.appName) window \"\(pin.title)\".")
                    return nil
                }
                return pin
            }
        }
        return ids
    }

    static func isPinned(_ id: CGWindowID, _ snapshot: Snapshot) -> Bool {
        resolve(snapshot).contains(id)
    }

    static func pin(_ window: LiveWindow) {
        let desktop = Desktops.current().key
        try? AgentState.update { state in
            var pins = (state.pins ?? []).filter { !($0.windowID == window.id && System.sameBoot($0.bootTime)) }
            pins.append(Pin(window: window, desktop: desktop))
            state.pins = pins
        }
        Log.write("Bookmarked the \(window.appName) window \"\(window.title)\".")
    }

    static func unpin(_ id: CGWindowID) {
        var removed: Pin?
        try? AgentState.update { state in
            let pins = state.pins ?? []
            removed = pins.first { $0.windowID == id }
            state.pins = pins.filter { !($0.windowID == id && System.sameBoot($0.bootTime)) }
        }
        if let pin = removed { Log.write("Removed the bookmark from the \(pin.appName) window \"\(pin.title)\".") }
    }

    static func unpin(at index: Int) {
        var removed: Pin?
        try? AgentState.update { state in
            var pins = state.pins ?? []
            guard pins.indices.contains(index) else { return }
            removed = pins.remove(at: index)
            state.pins = pins
        }
        if let pin = removed { Log.write("Removed the bookmark from the \(pin.appName) window \"\(pin.title)\".") }
    }
}
