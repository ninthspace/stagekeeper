import Foundation
import Testing
@testable import stagekeeper

/// Epic 01-04 Story 5, criterion 1: the order of a load's steps, and what a failed step leaves.
@Suite struct LoadRunnerStory5Tests {
    private struct Failure: Error {}

    /// The steps that can fail, in the order the criterion gives them.
    private static let order = ["begin", "save showing", "load files", "store pending", "restore active",
                                "sync stages", "reload settings", "post"]

    /// Records the steps as they run, with the two flags `begin` sets and `end` clears.
    private final class Recorder {
        var ran: [String] = []
        var busy = false
        var blocked = false
        var posted: LoadReport?
        var synced: [String: RestorePlan]?

        /// The steps, the one named `failing` throwing after it is recorded. A failing `begin`
        /// throws with both flags already set.
        func steps(failing: String? = nil) -> LoadRunner.Steps {
            func step(_ name: String) throws {
                ran.append(name)
                if name == failing { throw Failure() }
            }
            let plan = LoadRunnerStory5Tests.plan()
            return LoadRunner.Steps(
                begin: { self.busy = true; self.blocked = true; try step("begin") },
                saveShowing: { try step("save showing") },
                loadFiles: { try step("load files"); return plan },
                storePending: { #expect($0 == plan); try step("store pending") },
                restoreActive: { #expect($0 == plan); try step("restore active"); return ["A": LoadRunnerStory5Tests.restored] },
                syncStages: { self.synced = $0; try step("sync stages") },
                reloadSettings: { try step("reload settings") },
                numbers: { ["A": 1, "B": 2] },
                post: { self.posted = $0; try step("post") },
                end: { self.ran.append("end"); self.busy = false; self.blocked = false })
        }
    }

    private static func layout(_ app: String) -> Layout {
        let window = SavedWindow(bundleID: "com.example.\(app)", appName: app, title: app,
                                 frame: SavedRect(CGRect(x: 0, y: 0, width: 800, height: 600)), windowID: nil)
        return Layout(savedAt: Date(timeIntervalSince1970: 1_796_688_000), bootTime: nil,
                      stages: [SavedStage(id: UUID(), label: app, color: nil, current: true, windows: [window])])
    }

    private static let named = NamedLayout.make(name: "Work", layouts: ["A": layout("Mail"), "B": layout("Code")],
                                                settings: Settings(), pins: [], now: Date(timeIntervalSince1970: 1_796_688_000))
    private static func plan() -> LoadPlan { LoadPlan.make(layout: named, existing: ["A", "B"], active: "A") }
    private static let restored = RestorePlan(stages: [Engine.Stage(windows: [7], savedID: nil)], current: 0, frames: [:],
                                              matched: [[7]])

    @Test func theStepsRunInOrderAndEndLast() throws {
        let recorder = Recorder()
        let report = try LoadRunner.run(steps: recorder.steps())
        #expect(recorder.ran == Self.order + ["end"])
        #expect(!recorder.busy)
        #expect(!recorder.blocked)
        #expect(recorder.synced == ["A": Self.restored])
        #expect(recorder.posted == report)
        #expect(report.name == "Work")
        #expect(report.full == 1)
        #expect(report.pending == 1)
        #expect(report.pendingDesktops == [2])
    }

    @Test(arguments: order) func aFailedStepStopsTheLoadAndClearsBusyAndTheBlock(_ failing: String) throws {
        let recorder = Recorder()
        #expect(throws: Failure.self) { try LoadRunner.run(steps: recorder.steps(failing: failing)) }
        let reached = Self.order.prefix(Self.order.firstIndex(of: failing)! + 1)
        #expect(recorder.ran == reached + ["end"])
        #expect(!recorder.busy)
        #expect(!recorder.blocked)
    }

    /// Leaving the desktop while its windows are waited for keeps its load as pending, and the rest
    /// of the load goes on.
    @Test func leavingTheActiveDesktopKeepsItsLoadPending() throws {
        let recorder = Recorder()
        var steps = recorder.steps()
        var stored: [LoadPlan] = []
        steps.storePending = { stored.append($0) }
        steps.restoreActive = { _ in throw DesktopLeft(number: 1) }
        let report = try LoadRunner.run(steps: steps)
        #expect(stored.map(\.pending) == [["B"], ["A", "B"]])
        #expect(stored.map(\.restore) == ["A", nil])
        #expect(recorder.ran == ["begin", "save showing", "load files", "sync stages", "reload settings", "post", "end"])
        #expect(recorder.synced == [:])
        #expect(report.pending == 2)
        #expect(report.noWindows == 0)
        #expect(report.pendingDesktops == [1, 2])
    }

    @Test func aDesktopShowsWhenADisplayHasItsSpace() {
        let desktop = Desktop(key: "A", number: 1, spaceID: 6)
        #expect(Desktops.isShowing(desktop, in: [1, 6]))
        #expect(!Desktops.isShowing(desktop, in: [1, 879]))
        // The private calls are unavailable.
        #expect(Desktops.isShowing(desktop, in: []))
    }

    /// The block `begin` sets reaches the state an automatic save is decided on.
    @Test func theLoadAndPendingBlocksHoldOffTheAutomaticSave() throws {
        try TemporaryRoots.with("01-04-5-blocks") { _ in
            let saver = AutoSaver()
            let state = Engine.DesktopState()
            #expect(!saver.inputs("A", state: state).loadRunning)
            saver.block(.load)
            #expect(saver.inputs("A", state: state).loadRunning)
            #expect(!saver.inputs("A", state: state).pendingLoadRunning)
            saver.unblock(.load)
            #expect(!saver.inputs("A", state: state).loadRunning)
            saver.block(.pendingLoad)
            #expect(saver.inputs("A", state: state).pendingLoadRunning)
            saver.unblock(.pendingLoad)
            #expect(!saver.inputs("A", state: state).pendingLoadRunning)

            try PendingLoadStore.replace(with: Self.plan())
            #expect(saver.inputs("B", state: state).pendingLoadHere)
            #expect(!saver.inputs("A", state: state).pendingLoadHere)
        }
    }
}

/// Criterion 2: `stagekeeper layout load`.
@Suite struct LoadCommandStory5Tests {
    private struct Failure: Error {}

    @Test(arguments: ["A/B", "a b?#", "Work", "a+b&wait=1%20", "Ünï “q”"])
    func aNameComesBackFromItsLink(_ name: String) throws {
        let request = LoadRequest(name: name, wait: 20)
        let url = LoadURL.make(request)
        #expect(LoadURL.parse(url) == request)
        #expect(url.absoluteString.hasPrefix("stagekeeper://load?name="))
    }

    @Test func theLinkIsPercentEncodedAndCarriesTheWait() {
        #expect(LoadURL.make(LoadRequest(name: "a b?#/", wait: 20)).absoluteString
            == "stagekeeper://load?name=a%20b%3F%23%2F&wait=20.0")
    }

    @Test func otherLinksAreNotLoads() throws {
        for text in ["stagekeeper://restore?name=Work", "stagekeeper://load", "stagekeeper://load?name=", "https://load?name=Work"] {
            #expect(LoadURL.parse(try #require(URL(string: text))) == nil, "\(text)")
        }
    }

    @Test(arguments: ["", "&wait=", "&wait=soon", "&wait=nan", "&wait=inf", "&wait=-5"])
    func anUnusableWaitTakesTheDefault(_ wait: String) throws {
        let url = try #require(URL(string: "stagekeeper://load?name=Work\(wait)"))
        #expect(LoadURL.parse(url) == LoadRequest(name: "Work", wait: 90))
    }

    @Test func theArgumentsGiveTheNameAndTheWait() {
        #expect(LoadRequest.parse(arguments: ["Home and", "Work"]) == LoadRequest(name: "Home and Work", wait: 90))
        #expect(LoadRequest.parse(arguments: ["Work", "--wait", "5"]) == LoadRequest(name: "Work", wait: 5))
        #expect(LoadRequest.parse(arguments: ["--wait", "5", "Work"]) == LoadRequest(name: "Work", wait: 5))
        #expect(LoadRequest.parse(arguments: ["Work", "--wait"]) == nil)
        #expect(LoadRequest.parse(arguments: ["Work", "--wait", "soon"]) == nil)
        #expect(LoadRequest.parse(arguments: ["--wait", "5"]) == nil)
        #expect(LoadRequest.parse(arguments: []) == nil)
    }

    /// What one run of the command said and did, in order.
    private static func run(_ name: String, agentRunning: Bool, opens: Bool = true) throws -> (log: [String], opened: [URL]) {
        var log: [String] = []
        var opened: [URL] = []
        try LoadCommand.run(LoadRequest(name: name, wait: 20), agentRunning: agentRunning, say: { log.append($0) },
                            open: { opened.append($0); log.append("open"); return opens },
                            load: { log.append("load \($0.name)"); return LoadReport(name: $0.name, full: 2) })
        return (log, opened)
    }

    private static func saveWork() throws {
        try NamedLayoutStore.save(NamedLayout.make(name: "Work", layouts: [:], settings: Settings(), pins: [],
                                                   now: Date(timeIntervalSince1970: 1_796_688_000)), replace: false)
    }

    @Test func withTheAppRunningTheCommandHandsTheLoadOver() throws {
        try TemporaryRoots.with("01-04-5-hand-over") { _ in
            try Self.saveWork()
            let (log, opened) = try Self.run("work", agentRunning: true)
            #expect(log == [LoadRequest(name: "Work").replaces, "open", LoadCommand.handedOver])
            #expect(opened == [LoadURL.make(LoadRequest(name: "Work", wait: 20))])
        }
    }

    @Test func withoutTheAppTheCommandLoadsAndPrintsTheReport() throws {
        try TemporaryRoots.with("01-04-5-here") { _ in
            try Self.saveWork()
            let (log, opened) = try Self.run("Work", agentRunning: false)
            #expect(log == [LoadRequest(name: "Work").replaces, "load Work", LoadReport(name: "Work", full: 2).summary])
            #expect(opened.isEmpty)
        }
    }

    @Test func theTextNamesEachThingReplaced() {
        let text = LoadRequest(name: "Work").replaces
        for part in ["\"Work\"", "stages", "palette", "shortcuts", "bookmarks", "Dock apps"] { #expect(text.contains(part), "\(part)") }
    }

    @Test func anUnknownLayoutStopsTheCommandBeforeItPrintsOrOpens() throws {
        try TemporaryRoots.with("01-04-5-unknown") { _ in
            var did: [String] = []
            for running in [true, false] {
                #expect(throws: NamedLayoutError.self) {
                    try LoadCommand.run(LoadRequest(name: "Work"), agentRunning: running, say: { did.append($0) },
                                        open: { _ in did.append("open"); return true },
                                        load: { did.append("load"); return LoadReport(name: $0.name) })
                }
            }
            #expect(did.isEmpty)
        }
    }

    @Test func aLinkThatDoesNotOpenIsAnError() throws {
        try TemporaryRoots.with("01-04-5-no-open") { _ in
            try Self.saveWork()
            #expect(throws: StageError.self) { try Self.run("Work", agentRunning: true, opens: false) }
        }
    }

    @Test func theAppIsRunningWhenStagesJsonNamesItsProcess() throws {
        try TemporaryRoots.with("01-04-5-agent") { _ in
            #expect(!AgentCheck.agentRunning(stateFile: Paths.stages) { _ in true })
            StagesFile.write(StagesFile.encode(numbered: [], currentID: nil, stageManagerOn: false, agentPid: 4321, now: Date()),
                             to: Paths.directory)
            #expect(AgentCheck.agentRunning(stateFile: Paths.stages) { $0 == 4321 })
            #expect(!AgentCheck.agentRunning(stateFile: Paths.stages) { $0 != 4321 })
            try Data("not JSON".utf8).write(to: Paths.stages)
            #expect(!AgentCheck.agentRunning(stateFile: Paths.stages) { _ in true })
        }
    }
}

/// The part of criterion 4 that needs no screen: when a pending load's entry goes.
@Suite struct PendingLoadRunnerStory5Tests {
    private struct Failure: Error {}

    private static func withPending(_ body: () throws -> Void) throws {
        try TemporaryRoots.with("01-04-5-pending") { _ in
            let layout = Layout(savedAt: Date(timeIntervalSince1970: 1_796_688_000), bootTime: nil, stages: [])
            let named = NamedLayout.make(name: "Work", layouts: ["B": layout, "C": layout], settings: Settings(), pins: [],
                                         now: Date(timeIntervalSince1970: 1_796_688_000))
            try PendingLoadStore.replace(with: LoadPlan.make(layout: named, existing: ["A", "B", "C"], active: "A"))
            try body()
        }
    }

    private static func steps(_ did: @escaping (String) -> Void, fails: Error? = nil) -> PendingLoadRunner.Steps {
        .init(begin: { did("begin") },
              restore: { entry in
                  did("restore \(entry.name), entry \(PendingLoadStore.entry(for: "B") == nil ? "gone" : "there")")
                  if let fails { throw fails }
                  return RestoreReport(full: 1)
              },
              end: { did("end") })
    }

    @Test func theEntryGoesOnlyAfterTheRestoreAndAlone() throws {
        try Self.withPending {
            var did: [String] = []
            let done = try PendingLoadRunner.run(desktop: "B", steps: Self.steps { did.append($0) })
            #expect(did == ["begin", "restore Work, entry there", "end"])
            #expect(done?.report == RestoreReport(full: 1))
            #expect(PendingLoadStore.entry(for: "B") == nil)
            #expect(PendingLoadStore.entry(for: "C") != nil)
        }
    }

    @Test func aFailedRestoreKeepsTheEntryAndClearsTheBlock() throws {
        try Self.withPending {
            var did: [String] = []
            #expect(throws: Failure.self) { try PendingLoadRunner.run(desktop: "B", steps: Self.steps({ did.append($0) }, fails: Failure())) }
            #expect(did.last == "end")
            #expect(PendingLoadStore.entry(for: "B") != nil)
        }
    }

    @Test func aDesktopLeftDuringTheRestoreKeepsItsEntry() throws {
        try Self.withPending {
            var did: [String] = []
            let done = try PendingLoadRunner.run(desktop: "B", steps: Self.steps({ did.append($0) }, fails: DesktopLeft(number: 2)))
            #expect(done == nil)
            #expect(did.last == "end")
            #expect(PendingLoadStore.entry(for: "B") != nil)
        }
    }

    @Test func aDesktopWithNoEntryDoesNothing() throws {
        try Self.withPending {
            var did: [String] = []
            let done = try PendingLoadRunner.run(desktop: "A", steps: Self.steps { did.append($0) })
            #expect(done == nil)
            #expect(did.isEmpty)
        }
    }
}
