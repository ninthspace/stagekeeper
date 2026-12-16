import AppKit

let usage = """
StageKeeper — window stages for macOS, with Stage Manager off.

Usage:
  stagekeeper save              Save every stage on this desktop (labels are kept); Restore goes back to it.
  stagekeeper restore [--wait N] Open saved apps and rebuild the stages from the last save (waits up to N s,
                                default 90, for windows). The menu-bar app does it when it is running.
  stagekeeper list              Show this desktop's stages and their labels.
  stagekeeper list --json       Print stages.json (labelled stages, current stage) with agentRunning, for other tools.
  stagekeeper label "<name>"    Label the current stage ("" removes the label).
  stagekeeper colour <colour>   Colour the current stage: a name (\(Palette.colours.map(\.name).joined(separator: ", "))),
                                #RRGGBB, or none.
  stagekeeper switch <label|n>  Switch to a labelled stage by label or shortcut number (asks the menu-bar app).
  stagekeeper layout save "<name>" [--replace]
                                Save every desktop's stages, the settings and the bookmarks under a name
                                (--replace overwrites a layout of that name).
  stagekeeper layout list       Show the saved layouts, and any layout file that cannot be read.
  stagekeeper layout load "<name>" [--wait N]
                                Load a saved layout: its stages, settings, bookmarks and Dock apps replace
                                the ones in use (waits up to N s, default 90, for windows). The menu-bar
                                app does it when it is running.
  stagekeeper layout delete "<name>"
                                Delete a saved layout.
  stagekeeper agent             Run the menu-bar item.
  stagekeeper help              Show this text. With no command, StageKeeper runs the menu-bar item.
  stagekeeper reveal            Put back every window StageKeeper hid.
  stagekeeper update [--check]  Install the newest version from the checkout StageKeeper was built from
                                (--check only says whether there is one).
  stagekeeper version           Show the installed version and the checkout it came from.

Layouts:     \(Paths.desktops.path) (one file per desktop)
Named:       \(Paths.layouts.path)
Log:         \(Paths.log.path)
"""

func runCLI(_ body: () throws -> Void) -> Never {
    do {
        try body()
        exit(0)
    } catch {
        FileHandle.standardError.write("stagekeeper: \(error)\n".data(using: .utf8)!)
        exit(1)
    }
}

var args = Array(CommandLine.arguments.dropFirst())
// Launched from Finder or `open` (no arguments, or a -psn argument): run as the menu-bar agent.
args.removeAll { $0.hasPrefix("-psn") }
let command = args.first ?? "agent"

switch command {
case "save":
    runCLI { try Actions.save(automatic: false) }
case "restore":
    var restorer = Restorer()
    var wait: Double?
    if let i = args.firstIndex(of: "--wait"), i + 1 < args.count, let n = Double(args[i + 1]) { wait = n }
    let agentRunning = NSRunningApplication.runningApplications(withBundleIdentifier: "local.stagekeeper")
        .contains { $0.processIdentifier != getpid() && !$0.isTerminated }
    if agentRunning {
        // The menu-bar app restores, so its automatic save is held off while the restore waits.
        var url = "stagekeeper://restore"
        if let wait { url += "?wait=\(wait)" }
        NSWorkspace.shared.open(URL(string: url)!)
        print("The menu-bar app is restoring the layout.")
        exit(0)
    }
    if let wait { restorer.waitSeconds = wait }
    runCLI {
        let desktop = Desktops.current()
        _ = try restorer.run(layout: LayoutStore.loadManual(desktop.key), desktop: desktop)
    }
case "list":
    if args.contains("--json") {
        let result = ListJSON.render(stateFile: Paths.stages) {
            AgentCheck.isAgent(pid: $0, ownPid: getpid())
        }
        print(result.output)
        exit(result.status)
    }
    runCLI { print(try Actions.describe()) }
case "timings":
    runCLI { print(Snapshot.timings()) }
case "label":
    guard args.count >= 2 else { print(usage); exit(2) }
    runCLI { try Actions.labelCurrent(args.dropFirst().joined(separator: " ")) }
case "colour", "color":
    guard args.count == 2 else { print(usage); exit(2) }
    runCLI {
        if args[1].lowercased() == "none" { return try Actions.colourCurrent(nil) }
        guard let hex = Palette.resolve(args[1]) else { throw StageError.other("Unknown colour \(args[1]).") }
        try Actions.colourCurrent(hex)
    }
case "switch":
    guard args.count >= 2 else { print(usage); exit(2) }
    runCLI {
        let query = args.dropFirst().joined(separator: " ")
        guard let stage = Actions.find(query), let id = stage.id else {
            throw StageError.other("No labelled stage \"\(query)\".")
        }
        // The menu-bar app does the switch, so only it needs Accessibility permission.
        NSWorkspace.shared.open(URL(string: "stagekeeper://switch/\(id.uuidString)")!)
    }
case "layout":
    let rest = Array(args.dropFirst())
    let words = rest.dropFirst().filter { $0 != "--replace" }.joined(separator: " ")
    switch rest.first {
    case "save" where !words.isEmpty:
        // `saveNamed` logs "Saved the layout …", which the command line echoes.
        runCLI {
            do { try Actions.saveNamed(words, replace: rest.contains("--replace")) } catch NamedLayoutError.exists(let name) {
                throw StageError.other("\(NamedLayoutError.exists(name)) Add --replace to overwrite it.")
            }
        }
    case "list":
        runCLI { print(try Actions.describeNamed()) }
    case "load":
        guard let request = LoadRequest.parse(arguments: Array(rest.dropFirst())) else { print(usage); exit(2) }
        runCLI {
            let running = AgentCheck.agentRunning(stateFile: Paths.stages) { AgentCheck.isAgent(pid: $0, ownPid: getpid()) }
            // `Log.write` echoes to the terminal.
            try LoadCommand.run(request, agentRunning: running, say: Log.write, open: { NSWorkspace.shared.open($0) }) { request in
                try LoadRunner.run(steps: LoadRunner.steps(for: request, host: .init(
                    begin: {},
                    // No menu-bar app is running, so the file names none.
                    writeStages: { current in
                        StagesFile.write(StagesFile.encode(numbered: Actions.numbered(), currentID: current,
                                                           stageManagerOn: false, agentPid: 0, now: Date()),
                                         to: Paths.directory)
                    },
                    // The menu-bar app reads the settings when it starts.
                    reloadSettings: {}, post: { _ in }, end: {})))
            }
        }
    case "delete" where !words.isEmpty:
        runCLI {
            try NamedLayoutStore.delete(words)
            print("Deleted the layout \"\(words)\".")
        }
    default:
        print(usage)
        exit(2)
    }
case "reveal":
    runCLI { Engine.revealAll() }
case "update":
    runCLI {
        switch try Updater.check() {
        case .upToDate(let version):
            print("StageKeeper \(version) is up to date.")
        case .available(let target, let summary):
            print("Update available: \(Updater.installed()?.version ?? "?") → \(summary)")
            if args.contains("--check") { return }
            try Updater.installInForeground(target: target)
        }
    }
case "version", "--version":
    if let installed = Updater.installed() {
        print("StageKeeper \(installed.version) (\(installed.commit.prefix(7))), built from \(installed.source.path)")
    } else {
        print("StageKeeper (no build information; reinstall with scripts/install.sh)")
    }
case "agent":
    Log.echo = false
    let app = NSApplication.shared
    let controller = MenuBarController()
    app.delegate = controller
    app.setActivationPolicy(.accessory)
    app.run()
case "help", "-h", "--help":
    print(usage)
default:
    print(usage)
    exit(2)
}
