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
    /// is matched by app and title and updated to this boot's window ID. A pin whose window has
    /// closed is dropped. The bookmarks are read and written in one `AgentState.update`, so a
    /// bookmark added or loaded meanwhile is not written over.
    static func resolve(_ snapshot: Snapshot) -> [CGWindowID] {
        let desktop = Desktops.current().key
        var ids: [CGWindowID] = []
        try? AgentState.update { state in
            ids = []
            guard let pins = state.pins, !pins.isEmpty else { return }
            state.pins = pins.compactMap { pin in
                guard pin.desktop == desktop else { return pin }
                if System.sameBoot(pin.bootTime), let live = snapshot.windows[pin.windowID], live.bundleID == pin.bundleID {
                    ids.append(live.id)
                    if live.title != pin.title { return Pin(window: live, desktop: desktop) }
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
