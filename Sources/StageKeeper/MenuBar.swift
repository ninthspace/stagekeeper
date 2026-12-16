import AppKit

struct AgentState: Codable, Equatable {
    /// Windows that come along when StageKeeper switches stage.
    var pins: [Pin]?
    /// The user's own wallpaper per screen, put back on stages without a colour.
    var originalWallpapers: [String: String]?
    /// `LayoutStore.migrateManualSaves` has run.
    var manualSavesMigrated: Bool?
    /// The last named layout or backup loaded.
    var lastLoaded: LastLoaded?

    struct LastLoaded: Codable, Equatable {
        var name: String
        /// The layouts the load gave the desktops it replaced, by desktop key. A desktop whose
        /// pending load is cancelled is taken out.
        var desktops: [String: Layout]
        /// The bookmarks the load set.
        var bookmarks: [Pin]?
    }

    static func load() -> AgentState {
        guard let data = try? Data(contentsOf: Paths.state) else { return AgentState() }
        let d = JSONDecoder(); d.dateDecodingStrategy = .iso8601
        return (try? d.decode(AgentState.self, from: data)) ?? AgentState()
    }

    func write() {
        let e = JSONEncoder(); e.dateEncodingStrategy = .iso8601
        if let data = try? e.encode(self) { try? AtomicFile.write(data, to: Paths.state) }
    }

    private static let lock = NSLock()

    /// Reads `state.json`, applies `change` and writes the result, holding one lock from the
    /// read to the write, so two changes to different fields both land. A change that leaves the
    /// state as it was writes nothing.
    static func update(_ change: (inout AgentState) throws -> Void) throws {
        lock.lock(); defer { lock.unlock() }
        let before = load()
        var state = before
        try change(&state)
        guard state != before else { return }
        let e = JSONEncoder(); e.dateEncodingStrategy = .iso8601
        try AtomicFile.write(try e.encode(state), to: Paths.state)
    }
}

/// Menu-bar item showing the current stage's colour and label, with save, restore, label,
/// colour and switch. Handles the stage shortcuts and the stagekeeper://switch/<id> links the Dock apps
/// open. Restores the saved layout once per boot when it starts.
final class MenuBarController: NSObject, NSApplicationDelegate, NSMenuDelegate {
    private var item: NSStatusItem!
    /// A restore, a load or a pending load is running. Main thread only.
    private var busy = false
    /// What the menu says while `busy`.
    private var busyTitle = "Restoring…"
    /// The wait of the load under way, and what it has found while it waits. Main thread only.
    private var wait: (control: WaitControl, name: String, progress: WaitControl.Progress?)?
    /// The menu's lines while `busy`, changed in place while the menu is open.
    private var busyLine: NSMenuItem?
    private var stopLine: NSMenuItem?
    private var timer: Timer?
    private var followTimer: Timer?
    private var following = false
    /// The newest version origin offers, when it is newer than this one.
    private var update: (target: String, summary: String)?
    private var checkingForUpdates = false
    private var updateTimer: Timer?

    func applicationDidFinishLaunching(_ notification: Notification) {
        item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        item.button?.image = Self.symbol
        item.button?.imagePosition = .imageLeading
        let menu = NSMenu()
        menu.delegate = self
        item.menu = menu

        NSWorkspace.shared.notificationCenter.addObserver(
            self, selector: #selector(appActivated), name: NSWorkspace.didActivateApplicationNotification, object: nil)
        NSWorkspace.shared.notificationCenter.addObserver(
            self, selector: #selector(desktopChanged), name: NSWorkspace.activeSpaceDidChangeNotification, object: nil)
        Hotkeys.handler = { [weak self] target in
            switch target {
            case .fetch: self?.fetchPinned()
            case .radial: self?.radial?.toggle(at: NSEvent.mouseLocation, byKeyboard: true)
            case .stage(let id): self?.perform { try Actions.switchTo(id: id) }
            case .back: self?.perform { try Actions.step(.back) }
            case .forward: self?.perform { try Actions.step(.forward) }
            }
        }
        timer = Timer.scheduledTimer(withTimeInterval: 3, repeats: true) { [weak self] _ in
            self?.reloadSettingsIfChanged()
            self?.refreshTitleIfChanged()
            self?.writeStages()
            self?.applyPendingLoad()
            self?.autoSaveTick()
        }
        startUpdateChecks()

        if !AX.isTrusted(prompt: true) {
            item.button?.title = " Needs Accessibility"
            waitForTrust()
            return
        }
        start()
    }

    private func waitForTrust() {
        DispatchQueue.main.asyncAfter(deadline: .now() + 2) { [weak self] in
            if AX.isTrusted(prompt: false) { self?.start() } else { self?.waitForTrust() }
        }
    }

    func applicationWillTerminate(_ notification: Notification) {
        Wallpaper.apply(nil)
        Engine.revealAll()
    }

    /// Quitting by signal (install.sh, `kill`) skips applicationWillTerminate, which would leave
    /// hidden windows off screen.
    private var signalSources: [DispatchSourceSignal] = []
    private func revealOnSignals() {
        for number in [SIGTERM, SIGINT, SIGHUP] {
            signal(number, SIG_IGN)
            let source = DispatchSource.makeSignalSource(signal: number, queue: .main)
            source.setEventHandler { Engine.revealAll(); exit(0) }
            source.resume()
            signalSources.append(source)
        }
    }

    /// Links from the Dock apps (stagekeeper://switch/<stage id>), the settings link,
    /// `stagekeeper restore` (stagekeeper://restore, with an optional `wait` in seconds) and
    /// `stagekeeper layout load` (`LoadURL`).
    func application(_ application: NSApplication, open urls: [URL]) {
        if urls.contains(where: { $0.scheme == "stagekeeper" && $0.host == "settings" }) { showSettings() }
        if let url = urls.first(where: { $0.scheme == "stagekeeper" && $0.host == "restore" }) {
            let wait = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems?
                .first { $0.name == "wait" }?.value.flatMap(Double.init)
            restore(waitSeconds: wait)
        }
        if let request = urls.lazy.compactMap(LoadURL.parse).first { load(request) }
        for url in urls where url.scheme == "stagekeeper" && url.host == "switch" {
            guard let id = UUID(uuidString: url.lastPathComponent) else { continue }
            perform { try Actions.switchTo(id: id) }
        }
    }

    private var started = false
    private var radial: RadialMenu?

    private func start() {
        started = true
        LayoutStore.migrateManualSaves()
        AutoSaver.shared.start()
        revealOnSignals()
        if Engine.active {
            DispatchQueue.global(qos: .userInitiated).async { Engine.reconcile(force: true) }
        } else {
            Log.write("Stage Manager is on, so StageKeeper is paused until it is turned off.")
        }
        // Picking a window from an app's Dock menu or Window menu changes the focused window
        // without activating an app, so no notification comes: check the focused window often.
        followTimer = Timer.scheduledTimer(withTimeInterval: 0.4, repeats: true) { [weak self] _ in self?.engineTick() }
        NotificationCenter.default.addObserver(
            self, selector: #selector(screensChanged), name: NSApplication.didChangeScreenParametersNotification, object: nil)
        // macOS can gather every window onto the main display while the displays sleep.
        let workspace = NSWorkspace.shared.notificationCenter
        for name in [NSWorkspace.willSleepNotification, NSWorkspace.screensDidSleepNotification,
                     NSWorkspace.didWakeNotification, NSWorkspace.screensDidWakeNotification,
                     NSWorkspace.sessionDidBecomeActiveNotification] {
            workspace.addObserver(self, selector: #selector(sleptOrWoke), name: name, object: nil)
        }
        DistributedNotificationCenter.default().addObserver(
            self, selector: #selector(sleptOrWoke), name: .init("com.apple.screenIsUnlocked"), object: nil)
        for name in [NSWorkspace.didWakeNotification, NSWorkspace.screensDidWakeNotification] {
            workspace.addObserver(self, selector: #selector(woke), name: name, object: nil)
        }
        DistributedNotificationCenter.default().addObserver(
            self, selector: #selector(unlocked), name: .init("com.apple.screenIsUnlocked"), object: nil)
        startRadialMenu()
        DockApps.sync()
        refreshTitle()
        if let request = loadWhenStarted { loadWhenStarted = nil; load(request) }
        applyPendingLoad()
    }

    /// Opens the radial menu on a four-finger trackpad click or tap.
    private func startRadialMenu() {
        let menu = RadialMenu(hooks: .init(
            perform: { [weak self] body in self?.perform(body) },
            notify: { [weak self] message in self?.notify(message) },
            labelCurrent: { [weak self] in self?.labelCurrent() },
            load: { [weak self] name in self?.confirmLoad(name) },
            refresh: { [weak self] in self?.refreshTitle() }))
        radial = menu
        FourFingerClick.handler = { [weak menu] point in menu?.toggle(at: point) }
        Trackpad.onTap = { [weak menu] in menu?.toggle(at: NSEvent.mouseLocation) }
        Trackpad.onSwipeDown = { [weak menu] in menu?.toggleOverview() }
        if !Trackpad.start() { Log.write("No trackpad found, so the radial menu cannot open.") }
        if !FourFingerClick.install() { Log.write("Could not watch for four-finger clicks.") }
        // The trackpad stops sending touches to StageKeeper after sleep or a screen lock.
        let workspace = NSWorkspace.shared.notificationCenter
        for name in [NSWorkspace.didWakeNotification, NSWorkspace.screensDidWakeNotification,
                     NSWorkspace.sessionDidBecomeActiveNotification] {
            workspace.addObserver(self, selector: #selector(restartTrackpad), name: name, object: nil)
        }
        DistributedNotificationCenter.default().addObserver(
            self, selector: #selector(restartTrackpad), name: .init("com.apple.screenIsUnlocked"), object: nil)
        TrackpadWatch.onChange = { [weak self] in self?.restartTrackpad() }
        TrackpadWatch.start()
    }

    @objc private func restartTrackpad() {
        // Wait for the trackpad driver to come back before asking for its devices. Several
        // causes can arrive together (unlock and screen wake), so only the last one restarts.
        trackpadRestart?.cancel()
        let restart = DispatchWorkItem {
            if Trackpad.start() { Log.write("Restarted the trackpad listener.") }
            else { Log.write("No trackpad found, so the radial menu cannot open.") }
        }
        trackpadRestart = restart
        DispatchQueue.main.asyncAfter(deadline: .now() + 1, execute: restart)
    }

    private var trackpadRestart: DispatchWorkItem?

    @objc private func desktopChanged() {
        AutoSaver.shared.record(.desktopSwitch)
        pendingFailed = []
        applyPendingLoad()
        if !Engine.active, Engine.hasHidden { DispatchQueue.global(qos: .userInitiated).async { Engine.revealAll() } }
        appActivated()
    }

    private var ticks = 0

    /// Every 0.4 s and on each app activation, off the main thread, one at a time: adds new
    /// windows to a stage, follows focus to another stage, and every 2 s checks the screen still
    /// matches the stages.
    private func engineTick() {
        guard Engine.active, !following else { return }
        following = true
        ticks += 1
        let check = ticks % 5 == 0
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            Engine.noticeNewWindows()
            Engine.follow()
            if check {
                SleepWake.tick()
                Engine.reconcile()
            }
            DispatchQueue.main.async {
                self?.following = false
                CornerCover.shared.update()
            }
        }
    }

    /// Displays came or went, or were rearranged: hidden windows move to the new corner. Stage
    /// Manager turned back on: hidden windows on the desktop that now shows go back.
    @objc private func screensChanged() {
        SleepWake.interrupt()
        DispatchQueue.global(qos: .userInitiated).async {
            if Engine.active { Engine.reconcile(force: true) } else if Engine.hasHidden { Engine.revealAll() }
        }
    }

    @objc private func sleptOrWoke() { SleepWake.interrupt() }
    @objc private func woke() { AutoSaver.shared.record(.wake) }
    @objc private func unlocked() { AutoSaver.shared.record(.unlock) }

    private var autoSaving = false

    /// Every 3 s, off the main thread, one tick at a time and never during a restore: saves each
    /// showing desktop's working layout once its change has settled (`AutoSave.Decider`).
    private func autoSaveTick() {
        guard started, Engine.active, !busy, !autoSaving else { return }
        autoSaving = true
        DispatchQueue.global(qos: .utility).async { [weak self] in
            AutoSaver.shared.tick()
            DispatchQueue.main.async { self?.autoSaving = false }
        }
    }

    private static let symbol = NSImage(systemSymbolName: "rectangle.stack", accessibilityDescription: "StageKeeper")

    /// Reads the stages again shortly after an app comes forward, once its windows have moved.
    @objc private func appActivated() {
        engineTick()
        refreshTitle()
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) { [weak self] in self?.refreshTitle() }
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) { [weak self] in self?.refreshTitle() }
    }

    private var lastRefresh: String?
    private lazy var settingsDate: Date? = Settings.fileDate

    /// Another process (a load from the command line) replaced `settings.json`: read it again,
    /// register the shortcuts again and redraw.
    private func reloadSettingsIfChanged() {
        guard Settings.fileDate != settingsDate else { return }
        Log.write("settings.json changed; read it again.")
        reloadSettings()
    }

    private func reloadSettings() {
        settingsDate = Settings.fileDate
        Hotkeys.register(Shortcuts.wanted(fetchActive: !Pins.load().isEmpty))
        lastRefresh = nil
        refreshTitle()
    }

    /// The periodic refresh. A refresh reads every app's windows through Accessibility, so it
    /// runs only when something it shows may have changed: the windows on screen, the desktop,
    /// the stages, or the saved layout. Switches, labels and colours refresh directly.
    private func refreshTitleIfChanged() {
        let key = [Snapshot.onScreenAppWindowIDs().sorted().map(String.init).joined(separator: ","),
                   Desktops.current().key,
                   "\(Engine.stateDate?.timeIntervalSince1970 ?? 0)",
                   "\(LayoutStore.modified?.timeIntervalSince1970 ?? 0)"].joined(separator: "|")
        guard key != lastRefresh, !busy else { return }
        lastRefresh = key
        refreshTitle()
    }

    /// Updates the menu-bar title, the wallpaper and the registered shortcuts.
    @objc private func refreshTitle() {
        guard !busy, let button = item.button else { return }
        // StageKeeper pauses while Stage Manager is on, and puts its hidden windows back.
        if !Engine.active {
            if Engine.hasHidden { Engine.revealAll() }
            button.title = " Stage Manager is on"
            button.image = Self.symbol
            writeStages()
            return
        }
        let layout = LayoutStore.load()
        Hotkeys.register(Shortcuts.wanted(fetchActive: !Pins.load().isEmpty))
        guard let snapshot = try? Snapshot.take() else {
            button.title = ""
            button.image = Self.symbol
            return
        }
        FocusHistory.note(snapshot)
        let indices = Matcher.savedIndices(layout, snapshot)
        let currentIndex = snapshot.stages.firstIndex { $0.kind == .current }
        let saved = currentIndex.flatMap { indices[$0] }.flatMap { layout?.stages[$0] }
        let name = saved?.label ?? currentIndex.map { appNames(snapshot.stages[$0], snapshot) } ?? ""
        button.title = name.isEmpty ? "" : " \(Self.truncate(name))"
        button.image = saved?.color.map { Palette.dot($0) } ?? Self.symbol
        Wallpaper.apply(saved?.color)
        currentStageID = saved?.id
        writeStages()
    }

    /// The labelled stage the last refresh found showing, for `stages.json`.
    private var currentStageID: UUID?

    /// Writes `stages.json` for other tools, from the saved layouts and the stage the last refresh
    /// found showing. Cheap: it reads only the layout files, and writes only when the content changed.
    private func writeStages() {
        StagesFile.write(
            StagesFile.encode(numbered: Actions.numbered(), currentID: currentStageID, stageManagerOn: !Engine.active,
                              agentPid: ProcessInfo.processInfo.processIdentifier, now: Date()),
            to: Paths.directory)
    }

    private func appNames(_ stage: LiveStage, _ snapshot: Snapshot) -> String {
        let apps = stage.windowIDs.compactMap { snapshot.windows[$0]?.appName }
        return apps.reduce(into: [String]()) { if !$0.contains($1) { $0.append($1) } }.joined(separator: ", ")
    }

    private static func truncate(_ text: String, to limit: Int = 32) -> String {
        text.count <= limit ? text : String(text.prefix(limit - 1)) + "…"
    }

    func menuNeedsUpdate(_ menu: NSMenu) {
        menu.removeAllItems()
        if busy {
            busyLine = menu.addItem(withTitle: "", action: nil, keyEquivalent: "")
            stopLine = menu.addItem(withTitle: "Stop Waiting", action: #selector(stopWaiting), keyEquivalent: "")
            stopLine?.target = self
            showProgress()
            return
        }
        (busyLine, stopLine) = (nil, nil)
        let layout = LayoutStore.load()
        let shortcuts = Shortcuts.stages()
        let desktops = Desktops.all()
        let desktop = Desktops.current()
        if desktops.count > 1 {
            menu.addItem(withTitle: "Desktop \(desktop.number)", action: nil, keyEquivalent: "")
        }
        var currentColour: String?
        let moveMenu = NSMenu()
        switch Result(catching: { try Snapshot.take() }) {
        case .success(let snapshot):
            let indices = Matcher.savedIndices(layout, snapshot)
            // Labelled stages no live stage is, and the closed stages kept for a label or colour.
            let unmatched = (layout?.stages ?? []).enumerated()
                .filter { $0.element.label != nil && $0.element.id != nil && $0.element.closed != true && !indices.contains($0.offset) }
                .map { ($0.element, $0.element.label!) }
            missingStages = unmatched + Actions.emptyStages(layout.map { [$0] } ?? []).filter { $0.stage.id != nil }
            for (index, stage) in snapshot.stages.enumerated() {
                let saved = indices[index].flatMap { layout?.stages[$0] }
                let apps = appNames(stage, snapshot)
                let entry = NSMenuItem(title: saved?.label ?? apps, action: #selector(switchStage(_:)), keyEquivalent: "")
                entry.target = self
                entry.representedObject = stage.windowIDs.first.map { NSNumber(value: $0) }
                entry.toolTip = apps
                if let id = saved?.id { entry.show(shortcuts[id]) }
                if let colour = saved?.color { entry.image = Palette.dot(colour) }
                if stage.kind == .current {
                    entry.state = .on
                    currentColour = saved?.color
                } else if let first = stage.windowIDs.first {
                    let move = NSMenuItem(title: saved?.label ?? apps, action: #selector(moveFrontWindow(_:)), keyEquivalent: "")
                    move.target = self
                    move.representedObject = NSNumber(value: first)
                    if let colour = saved?.color { move.image = Palette.dot(colour) }
                    moveMenu.addItem(move)
                }
                menu.addItem(entry)
            }
        case .failure(let error):
            missingStages = []
            menu.addItem(withTitle: "\(error)", action: nil, keyEquivalent: "")
        }
        // Stages on this desktop with a label or colour whose windows are not open here (closed,
        // or moved to another desktop). Choosing one offers to forget it.
        for (stage, title) in missingStages {
            let entry = NSMenuItem(title: "\(title) (no open windows)", action: #selector(forgetStage(_:)), keyEquivalent: "")
            entry.target = self
            entry.representedObject = stage.id!.uuidString
            entry.toolTip = "None of this stage's windows are open on this desktop. Choose to forget it."
            entry.show(shortcuts[stage.id!])
            if let colour = stage.color { entry.image = Palette.dot(colour) }
            menu.addItem(entry)
            let move = NSMenuItem(title: "\(title) (no open windows)", action: #selector(moveToEmptyStage(_:)), keyEquivalent: "")
            move.target = self
            move.representedObject = stage.id!.uuidString
            if let colour = stage.color { move.image = Palette.dot(colour) }
            moveMenu.addItem(move)
        }
        // Labelled stages on other desktops.
        for other in LayoutStore.loadAll() where other.desktop != desktop.key {
            let stages = other.stages.filter { $0.label != nil && $0.id != nil }
            guard !stages.isEmpty else { continue }
            menu.addItem(.separator())
            let number = desktops.first { $0.key == other.desktop }?.number
            menu.addItem(withTitle: number.map { "Desktop \($0)" } ?? "Removed desktop", action: nil, keyEquivalent: "")
            for stage in stages {
                let entry = NSMenuItem(title: stage.label!, action: #selector(switchSaved(_:)), keyEquivalent: "")
                entry.target = self
                entry.representedObject = stage.id!.uuidString
                entry.show(shortcuts[stage.id!])
                if let colour = stage.color { entry.image = Palette.dot(colour) }
                menu.addItem(entry)
            }
        }
        menu.addItem(.separator())
        add(menu, "Label Current Stage…", #selector(labelCurrent), "l")
        if let snapshot = try? Snapshot.take(), let front = Actions.frontWindow(snapshot), let window = snapshot.windows[front] {
            let pinned = Pins.isPinned(front, snapshot)
            let pinItem = NSMenuItem(title: "\(pinned ? "Remove Bookmark from" : "Bookmark") \(window.appName) Window", action: #selector(togglePin(_:)), keyEquivalent: "")
            pinItem.target = self
            pinItem.representedObject = NSNumber(value: front)
            pinItem.toolTip = "A bookmarked window moves with you when you switch stages."
            menu.addItem(pinItem)
        }
        let pins = Pins.load()
        if !pins.isEmpty {
            let fetch = NSMenuItem(title: "Fetch Bookmarked Windows", action: #selector(fetchPinned), keyEquivalent: "")
            fetch.show(Shortcuts.fetch)
            fetch.target = self
            menu.addItem(fetch)
            let pinsMenu = NSMenu()
            for (index, pin) in pins.enumerated() {
                let entry = NSMenuItem(title: "\(pin.appName) — \(pin.title.isEmpty ? "untitled" : pin.title)", action: #selector(unpinListed(_:)), keyEquivalent: "")
                entry.target = self
                entry.representedObject = NSNumber(value: index)
                entry.toolTip = "Choose to remove the bookmark."
                pinsMenu.addItem(entry)
            }
            let pinsItem = NSMenuItem(title: "Bookmarked Windows", action: nil, keyEquivalent: "")
            pinsItem.submenu = pinsMenu
            menu.addItem(pinsItem)
        }
        if !moveMenu.items.isEmpty {
            let moveItem = NSMenuItem(title: "Move Front Window To", action: nil, keyEquivalent: "")
            moveItem.submenu = moveMenu
            menu.addItem(moveItem)
        }
        let colours = NSMenu()
        for (name, hex) in Palette.colours {
            let entry = NSMenuItem(title: name, action: #selector(colourCurrent(_:)), keyEquivalent: "")
            entry.target = self
            entry.representedObject = hex
            entry.image = Palette.dot(hex)
            entry.state = currentColour == hex ? .on : .off
            colours.addItem(entry)
        }
        colours.addItem(.separator())
        let none = NSMenuItem(title: "None", action: #selector(colourCurrent(_:)), keyEquivalent: "")
        none.target = self
        none.state = currentColour == nil ? .on : .off
        colours.addItem(none)
        let colourItem = NSMenuItem(title: "Colour Current Stage", action: nil, keyEquivalent: "")
        colourItem.submenu = colours
        menu.addItem(colourItem)
        add(menu, "Save Layout", #selector(saveLayout), "s")
        add(menu, "Restore Layout", #selector(restoreLayout), "r")
        if let layout {
            let saved = DateFormatter.localizedString(from: layout.savedAt, dateStyle: .medium, timeStyle: .short)
            menu.addItem(withTitle: "Saved \(saved)", action: nil, keyEquivalent: "")
        }
        let layouts = NSMenuItem(title: "Layouts", action: nil, keyEquivalent: "")
        layouts.submenu = layoutsMenu(desktops)
        menu.addItem(layouts)
        add(menu, "Show Layout File", #selector(showFile), "")
        add(menu, "Settings…", #selector(showSettings), ",")
        add(menu, "Show Dock Apps", #selector(showDockApps), "")
        menu.addItem(.separator())
        // The same items, in the same order and words, as Claude Monitor's menu.
        if let update { add(menu, "Update Available: Install \(update.summary)…", #selector(installUpdate), "") }
        if checkingForUpdates {
            menu.addItem(withTitle: "Checking for Updates…", action: nil, keyEquivalent: "")
        } else {
            add(menu, "Check for Updates…", #selector(checkForUpdatesNow), "")
        }
        if let installed = Updater.installed() {
            menu.addItem(withTitle: "Version \(installed.version)", action: nil, keyEquivalent: "")
        }
        add(menu, "Quit StageKeeper", #selector(NSApplication.terminate(_:)), "q", target: NSApp)
    }

    /// The **Layouts** submenu (`LayoutsMenu`): named layouts, which cover every desktop.
    private func layoutsMenu(_ desktops: [Desktop]) -> NSMenu {
        let menu = NSMenu()
        do {
            let layouts = try NamedLayoutStore.list(), backups = try NamedLayoutStore.backups()
            let items = LayoutsMenu.items(
                lastLoaded: LayoutsMenu.lastLoadedLabel(layouts: layouts, backups: backups), layouts: layouts, backups: backups,
                pending: PendingLoadStore.entries().mapValues(\.name),
                numbers: Dictionary(desktops.map { ($0.key, $0.number) }, uniquingKeysWith: { a, _ in a }))
            for (index, item) in items.enumerated() {
                if index > 0, items[index - 1].section != item.section { menu.addItem(.separator()) }
                menu.addItem(entry(for: item))
            }
        } catch {
            menu.addItem(withTitle: "\(error)", action: nil, keyEquivalent: "")
        }
        return menu
    }

    private func entry(for item: LayoutsMenu.Item) -> NSMenuItem {
        let entry = NSMenuItem(title: item.title, action: item.action == nil ? nil : #selector(chooseLayout(_:)), keyEquivalent: "")
        entry.target = self
        entry.representedObject = item.action
        if !item.children.isEmpty {
            let menu = NSMenu()
            item.children.forEach { menu.addItem(self.entry(for: $0)) }
            entry.submenu = menu
        }
        return entry
    }

    private func add(_ menu: NSMenu, _ title: String, _ action: Selector, _ key: String, target: AnyObject? = nil) {
        let entry = NSMenuItem(title: title, action: action, keyEquivalent: key)
        entry.target = target ?? self
        menu.addItem(entry)
    }

    @objc private func switchStage(_ sender: NSMenuItem) {
        guard let id = (sender.representedObject as? NSNumber)?.uint32Value else { return }
        perform {
            let snapshot = try Snapshot.take()
            guard let stage = snapshot.stages.first(where: { $0.windowIDs.contains(id) }) else { return }
            try Actions.switchTo(stage, in: snapshot)
        }
    }

    @objc private func togglePin(_ sender: NSMenuItem) {
        guard let id = (sender.representedObject as? NSNumber)?.uint32Value, let snapshot = try? Snapshot.take(),
              let window = snapshot.windows[id] else { return }
        if Pins.isPinned(id, snapshot) {
            Pins.unpin(id)
            notify("Removed the bookmark from the \(window.appName) window.")
        } else {
            Pins.pin(window)
            notify("Bookmarked the \(window.appName) window. It moves with you when you switch stages.")
        }
    }

    private var missingStages: [(stage: SavedStage, title: String)] = []

    @objc private func forgetStage(_ sender: NSMenuItem) {
        guard let raw = sender.representedObject as? String, let id = UUID(uuidString: raw),
              let stage = LayoutStore.load()?.stages.first(where: { $0.id == id }) else { return }
        let alert = NSAlert()
        alert.messageText = "Forget \(Actions.emptyTitle(stage))?"
        alert.informativeText = "None of its windows are open on this desktop. Forgetting it removes its label, colour, shortcut and Dock app. Your windows are not affected."
        alert.addButton(withTitle: "Forget")
        alert.addButton(withTitle: "Cancel")
        alert.window.level = .modalPanel
        NSApp.activate()
        guard alert.runModal() == .alertFirstButtonReturn else { return }
        guard !busy else { return notify(Self.busyMessage) }
        do { try Actions.forget(id); refreshTitle() } catch { notify("\(error)") }
    }

    @objc private func fetchPinned() {
        perform { try Actions.fetchPinned() }
    }

    @objc private func unpinListed(_ sender: NSMenuItem) {
        guard let index = (sender.representedObject as? NSNumber)?.intValue else { return }
        Pins.unpin(at: index)
    }

    @objc private func moveFrontWindow(_ sender: NSMenuItem) {
        guard let target = (sender.representedObject as? NSNumber)?.uint32Value else { return }
        perform { try Actions.moveFrontWindow(toStageWith: target) }
    }

    @objc private func moveToEmptyStage(_ sender: NSMenuItem) {
        guard let raw = sender.representedObject as? String, let id = UUID(uuidString: raw) else { return }
        perform { try Actions.moveWindow(nil, toEmptyStage: id) }
    }

    @objc private func showSettings() {
        SettingsWindow.show { [weak self] in self?.refreshTitle() }
    }

    @objc private func switchSaved(_ sender: NSMenuItem) {
        guard let raw = sender.representedObject as? String, let id = UUID(uuidString: raw) else { return }
        perform { try Actions.switchTo(id: id) }
    }

    /// Runs a switch off the main thread (window moves wait on apps), then
    /// refreshes the title and reports any error.
    private func perform(_ body: @escaping () throws -> Void) {
        guard !busy else { return }
        DispatchQueue.global(qos: .userInitiated).async {
            var failure: Error?
            do { try body() } catch { failure = error }
            DispatchQueue.main.async {
                if let failure { self.notify("\(failure)") }
                self.appActivated()
            }
        }
    }

    @objc private func colourCurrent(_ sender: NSMenuItem) {
        do { try Actions.colourCurrent(sender.representedObject as? String); refreshTitle() } catch { notify("\(error)") }
    }

    @objc private func showDockApps() {
        DockApps.sync()
        NSWorkspace.shared.open(Paths.dockApps)
    }

    @objc private func saveLayout() {
        do { try Actions.save(automatic: false); notify("Layout saved.") } catch { notify("\(error)") }
    }

    @objc private func restoreLayout() { restore() }

    @objc private func chooseLayout(_ sender: NSMenuItem) {
        switch sender.representedObject as? LayoutsMenu.Action {
        case .saveAs: saveLayoutAs()
        case .load(let name): confirmLoad(name)
        case .cancelPending(let desktop): cancelPending(desktop)
        case nil: break
        }
    }

    /// Loads a layout or a backup after asking.
    private func confirmLoad(_ name: String) {
        guard alert("Load “\(name)”?", LayoutsMenu.confirmation(for: name), button: "Load", cancel: "Cancel") else { return }
        load(LoadRequest(name: name))
    }

    /// Asks for a name until one is saved or the user cancels. A refused name is asked for again,
    /// with the reason; an existing layout is replaced only after asking.
    private func saveLayoutAs() {
        let purpose = "Keeps every desktop's stages, the palette, all shortcuts and the bookmarks, to load later."
        var text = purpose
        var name = ""
        while let typed = ask("Save the layout as", text, value: name) {
            name = typed
            text = purpose
            do {
                var replace = false
                do { try NamedLayoutStore.checkSave(name, replace: false) } catch NamedLayoutError.exists(let existing) {
                    guard alert("Replace “\(existing)”?", "\(LayoutsMenu.refusal(for: NamedLayoutError.exists(existing))) Replacing it cannot be undone.",
                                button: "Replace", cancel: "Cancel") else { continue }
                    replace = true
                }
                // A load can have started while the questions were open.
                guard !busy else { return notify(Self.busyMessage) }
                notify("Saved the layout “\(try Actions.saveNamed(name, replace: replace).name)”.")
                return
            } catch NamedLayoutError.invalidName(let refused) {
                text = LayoutsMenu.refusal(for: NamedLayoutError.invalidName(refused))
            } catch { return notify("\(error)") }
        }
    }

    private func cancelPending(_ desktop: String) {
        guard !busy else { return notify(Self.busyMessage) }
        do {
            try PendingLoadStore.cancel(desktop: desktop)
            DockApps.matchLayouts()
            refreshTitle()
        } catch { notify("\(error)") }
    }

    private static let busyMessage = "StageKeeper is busy; try again when it has finished"

    private func restore(waitSeconds: Double? = nil) {
        guard !busy else { return }
        let desktop = Desktops.current()
        runBusy("Restoring…") {
            let message: String
            var restorer = Restorer()
            if let waitSeconds { restorer.waitSeconds = waitSeconds }
            do {
                message = try restorer.run(layout: LayoutStore.loadManual(desktop.key), desktop: desktop).report.summary
            } catch { message = "\(error)" }
            DispatchQueue.main.async {
                self.busy = false
                self.refreshTitle()
                self.notify(message)
            }
        }
    }

    /// The control of a load's wait for windows, which shows its progress in the menu.
    private func waitControl(_ name: String) -> WaitControl {
        let control = WaitControl { progress in
            DispatchQueue.main.async {
                self.wait?.progress = progress
                self.showProgress()
            }
        }
        wait = (control, name, nil)
        return control
    }

    private func showProgress() {
        let line = wait.flatMap { wait in
            wait.progress.map { LayoutsMenu.progress(name: wait.name, found: $0.found, wanted: $0.wanted) }
        }
        busyLine?.title = line ?? (busy ? busyTitle : "Finished")
        stopLine?.isHidden = line == nil
    }

    @objc private func stopWaiting() { wait?.control.stop() }

    /// Marks the app busy and runs `body` off the main thread, once an automatic save already
    /// under way has finished; `busy` stops new ones. `body` clears `busy` when it is done.
    private func runBusy(_ title: String, _ body: @escaping () -> Void) {
        busy = true
        busyTitle = title
        item.button?.title = " \(title)"
        showProgress()
        func start() {
            if autoSaving {
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.2) { start() }
                return
            }
            DispatchQueue.global(qos: .userInitiated).async(execute: body)
        }
        start()
    }

    // MARK: Loads

    /// A load link that came before the app had started, as when the link itself opened the app.
    private var loadWhenStarted: LoadRequest?

    /// Loads a named layout (`LoadRunner`) and posts its report.
    private func load(_ request: LoadRequest) {
        guard started else {
            // No menu-bar item yet: the app is still starting. With one, it waits for Accessibility.
            if item == nil { loadWhenStarted = request } else { notify("StageKeeper needs Accessibility permission to load a layout.") }
            return
        }
        guard !busy else { return notify(Self.busyMessage) }
        let asked = Date(timeIntervalSince1970: Date().timeIntervalSince1970.rounded(.down))
        let wait = waitControl(request.name)
        runBusy(LayoutsMenu.busyTitle("Loading", name: request.name)) { [self] in
            let steps = LoadRunner.steps(for: request, host: .init(
                begin: {
                    AutoSaver.shared.block(.load)
                    DispatchQueue.main.sync { self.busy = true }
                },
                writeStages: { current in
                    DispatchQueue.main.sync {
                        self.currentStageID = current
                        self.writeStages()
                    }
                },
                reloadSettings: { DispatchQueue.main.sync { self.reloadSettings() } },
                post: { report in DispatchQueue.main.async { self.notify(report.summary) } },
                end: {
                    AutoSaver.shared.unblock(.load)
                    DispatchQueue.main.sync { self.endBusy() }
                },
                wait: wait))
            do { try LoadRunner.run(steps: steps) } catch {
                var message = "Could not finish loading \"\(request.name)\": \(error)"
                // The backup is written before any file is replaced.
                if let backup = try? NamedLayoutStore.backups().first, backup.savedAt >= asked {
                    message += " What was there before is kept in the backup \"\(backup.name)\"."
                }
                DispatchQueue.main.async { self.notify(message) }
            }
        }
    }

    private func endBusy() {
        busy = false
        wait = nil
        showProgress()
        lastRefresh = nil
        refreshTitle()
    }

    /// Desktops whose pending load failed since the last desktop switch, so it is not tried again
    /// every three seconds.
    private var pendingFailed: Set<String> = []

    /// Sets up the active desktop when a load is waiting for it. Called at start, when a desktop
    /// becomes active, and every 3 s: focus moving to another display sends no notification, and
    /// the first call can come while another load is running. Not while the screen is locked,
    /// when the active desktop is the login window's.
    private func applyPendingLoad() {
        guard started, !busy, Engine.active, !SleepWake.locked, let desktop = LoadRunner.activeDesktop() else { return }
        // Leaving a desktop clears its failure, also when focus moves to another display.
        pendingFailed.formIntersection([desktop.key])
        guard !pendingFailed.contains(desktop.key), let name = PendingLoadStore.entry(for: desktop.key)?.name else { return }
        let wait = waitControl(name)
        runBusy(LayoutsMenu.busyTitle("Setting up", name: name)) { [self] in
            let steps = PendingLoadRunner.Steps(
                begin: { AutoSaver.shared.block(.pendingLoad) },
                restore: { try Restorer(control: wait).run(layout: $0.layout, desktop: desktop).report },
                end: { AutoSaver.shared.unblock(.pendingLoad) })
            let result = Result { try PendingLoadRunner.run(desktop: desktop.key, steps: steps) }
            DispatchQueue.main.async {
                if case .failure = result { self.pendingFailed.insert(desktop.key) }
                self.endBusy()
                switch result {
                case .success(let done?):
                    let report = done.report
                    self.notify("Set up Desktop \(desktop.number) from the layout “\(done.entry.name)”: " + LoadReport.describe(
                        full: report.full, partly: report.partly, noWindows: report.noWindows, closed: report.closed,
                        missing: report.missingWindows))
                case .success(nil): break
                case .failure(let error):
                    self.notify("Could not set up Desktop \(desktop.number) from the layout \"\(name)\": \(error) It is tried again when you next switch to it.")
                }
            }
        }
    }

    @objc private func labelCurrent() {
        let existing: String = {
            guard let snapshot = try? Snapshot.take() else { return "" }
            let labels = Matcher.labels(LayoutStore.load(), snapshot)
            return snapshot.stages.firstIndex { $0.kind == .current }.flatMap { labels[$0] } ?? ""
        }()
        guard let label = ask("Label the current stage", "Leave empty to remove the label.", value: existing) else { return }
        guard !busy else { return notify(Self.busyMessage) }
        do { try Actions.labelCurrent(label); refreshTitle() } catch { notify("\(error)") }
    }

    /// Asks for a line of text; nil when cancelled.
    private func ask(_ title: String, _ text: String, value: String) -> String? {
        let alert = NSAlert()
        alert.messageText = title
        alert.informativeText = text
        alert.addButton(withTitle: "Save")
        alert.addButton(withTitle: "Cancel")
        let field = NSTextField(frame: NSRect(x: 0, y: 0, width: 240, height: 24))
        field.stringValue = value
        alert.accessoryView = field
        alert.layout()
        // A panel above normal window level is not treated as a stage of its own.
        alert.window.level = .modalPanel
        alert.window.initialFirstResponder = field
        NSApp.activate()
        return alert.runModal() == .alertFirstButtonReturn ? field.stringValue : nil
    }

    @objc private func showFile() {
        let file = Paths.layout
        NSWorkspace.shared.activateFileViewerSelecting([FileManager.default.fileExists(atPath: file.path) ? file : Paths.desktops])
    }

    private func notify(_ message: String) {
        Log.write(message)
        guard let button = item.button else { return }
        let popover = NSPopover()
        let label = NSTextField(wrappingLabelWithString: message)
        label.preferredMaxLayoutWidth = 300
        let controller = NSViewController()
        let container = NSView()
        label.translatesAutoresizingMaskIntoConstraints = false
        container.addSubview(label)
        NSLayoutConstraint.activate([
            label.leadingAnchor.constraint(equalTo: container.leadingAnchor, constant: 12),
            label.trailingAnchor.constraint(equalTo: container.trailingAnchor, constant: -12),
            label.topAnchor.constraint(equalTo: container.topAnchor, constant: 10),
            label.bottomAnchor.constraint(equalTo: container.bottomAnchor, constant: -10),
            label.widthAnchor.constraint(lessThanOrEqualToConstant: 300),
        ])
        // NSPopover takes its size from the view's frame, so size it to the text.
        let text = label.fittingSize
        container.frame = NSRect(x: 0, y: 0, width: min(text.width, 300) + 24, height: text.height + 20)
        controller.view = container
        popover.contentViewController = controller
        popover.contentSize = container.frame.size
        popover.behavior = .transient
        popover.show(relativeTo: button.bounds, of: button, preferredEdge: .minY)
        DispatchQueue.main.asyncAfter(deadline: .now() + 6) { popover.close() }
    }
}

// MARK: - Updates

extension MenuBarController {
    private static let lastCheckKey = "LastUpdateCheck"

    /// Checks shortly after launch and then once a day. The timer fires hourly so a Mac that slept
    /// through the day still checks soon after it wakes.
    fileprivate func startUpdateChecks() {
        DispatchQueue.main.asyncAfter(deadline: .now() + 60) { [weak self] in self?.checkIfDue() }
        updateTimer = Timer.scheduledTimer(withTimeInterval: 3600, repeats: true) { [weak self] _ in self?.checkIfDue() }
    }

    private func checkIfDue() {
        let last = UserDefaults.standard.object(forKey: Self.lastCheckKey) as? Date ?? .distantPast
        guard Date().timeIntervalSince(last) > 24 * 3600 else { return }
        checkForUpdates(reportResult: false)
    }

    @objc fileprivate func checkForUpdatesNow() { checkForUpdates(reportResult: true) }

    /// A daily check only updates the menu. A check from the menu answers with an alert, worded as
    /// Claude Monitor's are, and offers to install what it finds.
    private func checkForUpdates(reportResult: Bool) {
        guard !checkingForUpdates else { return }
        checkingForUpdates = true
        DispatchQueue.global(qos: .utility).async {
            let result = Result { try Updater.check() }
            DispatchQueue.main.async { [self] in
                checkingForUpdates = false
                switch result {
                case .success(.upToDate(let version)):
                    UserDefaults.standard.set(Date(), forKey: Self.lastCheckKey)
                    update = nil
                    if reportResult { alert("StageKeeper is up to date", "You have \(version), the newest version.") }
                case .success(.available(let target, let summary)):
                    UserDefaults.standard.set(Date(), forKey: Self.lastCheckKey)
                    update = (target, summary)
                    if reportResult { installUpdate() }
                case .failure(let error):
                    if reportResult { alert("Couldn't check for updates", "\(error)") } else { Log.write("Update check failed: \(error)") }
                }
            }
        }
    }

    private static let restartNote = "Installing pulls the checkout, rebuilds the app and restarts it, which takes about a minute. Hidden windows come back on screen for a moment and are hidden again."

    /// Shows an alert; with `button`, also `cancel`, returning whether `button` was chosen.
    @discardableResult
    private func alert(_ title: String, _ text: String, button: String? = nil, cancel: String = "Later") -> Bool {
        let alert = NSAlert()
        alert.messageText = title
        alert.informativeText = text
        if let button {
            alert.addButton(withTitle: button)
            alert.addButton(withTitle: cancel)
        }
        alert.window.level = .modalPanel
        NSApp.activate()
        return alert.runModal() == .alertFirstButtonReturn
    }

    /// Reports a failed install. A successful one quits this app before the deadline.
    private func watchInstall(until deadline: Date) {
        DispatchQueue.main.asyncAfter(deadline: .now() + 3) { [weak self] in
            if let code = Updater.installFailure() {
                self?.notify("The update failed (exit \(code)). StageKeeper was not changed. See \(Updater.log.path).")
            } else if Date() < deadline {
                self?.watchInstall(until: deadline)
            }
        }
    }

    @objc fileprivate func installUpdate() {
        guard let update else { return }
        let version = Updater.installed()?.version ?? "an older version"
        guard alert("Update available", "\(update.summary) is available; you have \(version).\n\n\(Self.restartNote)", button: "Install") else { return }
        do {
            try Updater.installInBackground(target: update.target)
            notify("Building the update. StageKeeper restarts when it is ready.")
            watchInstall(until: Date().addingTimeInterval(15 * 60))
        } catch {
            notify("Could not install the update. \(error)")
        }
    }
}
