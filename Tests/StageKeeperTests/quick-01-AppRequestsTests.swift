import Foundation
import Testing
@testable import stagekeeper

/// docs/quick/01-quick-requests-without-links.md
@Suite struct AppLinkQuick01Tests {
    @Test func settingsAndSwitchLinksAreRead() throws {
        let id = UUID()
        let settings = try #require(URL(string: "stagekeeper://settings"))
        let stage = try #require(URL(string: "stagekeeper://switch/\(id.uuidString)"))
        #expect(AppLink.parse(settings) == .settings)
        #expect(AppLink.parse(stage) == .switchTo(id))
    }

    @Test(arguments: ["stagekeeper://restore", "stagekeeper://restore?wait=1", "stagekeeper://load?name=Work",
                      "stagekeeper://load?name=Work&wait=1", "stagekeeper://switch/Work", "https://settings"])
    func anyOtherLinkIsIgnored(_ text: String) throws {
        let url = try #require(URL(string: text))
        #expect(AppLink.parse(url) == nil)
    }
}

@Suite struct AppRequestsQuick01Tests {
    private static let now = Date(timeIntervalSince1970: 1_797_440_000)

    private static func files() throws -> [String] { try FileManager.default.contentsOfDirectory(atPath: Paths.requests.path) }

    @Test func requestsArriveAsSentOldestFirst() throws {
        try TemporaryRoots.with("quick-01-round") { _ in
            let requests: [AppRequest] = [
                .load(LoadRequest(name: "A/B", wait: 20)), .restore(wait: nil), .load(LoadRequest(name: "a b?#", wait: 0)),
                .restore(wait: 2.5), .load(LoadRequest(name: "Ünï “q”")),
            ]
            for (index, request) in requests.enumerated().reversed() {
                _ = try AppRequests.write(request, sent: Self.now.addingTimeInterval(Double(index)))
            }
            #expect(AppRequests.take(now: Self.now) == requests)
        }
    }

    @Test func aRequestIsTakenOnce() throws {
        try TemporaryRoots.with("quick-01-once") { _ in
            _ = try AppRequests.write(.restore(wait: nil), sent: Self.now)
            #expect(AppRequests.take(now: Self.now) == [.restore(wait: nil)])
            #expect(try Self.files().isEmpty)
            #expect(AppRequests.take(now: Self.now).isEmpty)
        }
    }

    @Test func anOldRequestIsRemovedAndNotCarriedOut() throws {
        try TemporaryRoots.with("quick-01-old") { _ in
            _ = try AppRequests.write(.restore(wait: 1), sent: Self.now.addingTimeInterval(-30))
            #expect(AppRequests.take(now: Self.now) == [.restore(wait: 1)])
            _ = try AppRequests.write(.restore(wait: 1), sent: Self.now.addingTimeInterval(-31))
            #expect(AppRequests.take(now: Self.now).isEmpty)
            #expect(try Self.files().isEmpty)
        }
    }

    @Test func anUnreadableRequestIsRemovedAndTheOthersAreTaken() throws {
        try TemporaryRoots.with("quick-01-unreadable") { _ in
            let sent = Self.now.timeIntervalSinceReferenceDate
            for (name, text) in [("a", "not JSON"), ("b", #"{"action":"quit","sent":\#(sent)}"#),
                                 ("c", #"{"action":"load","sent":\#(sent)}"#), ("d", #"{"action":"load","name":"","sent":\#(sent)}"#)] {
                try Data(text.utf8).write(to: Paths.requests.appendingPathComponent("\(name).json"))
            }
            _ = try AppRequests.write(.load(LoadRequest(name: "Work")), sent: Self.now)
            #expect(AppRequests.take(now: Self.now) == [.load(LoadRequest(name: "Work"))])
            #expect(try Self.files().isEmpty)
        }
    }

    @Test func theAppIsToldOfRequestsBeforeAndWhileItWatches() throws {
        try TemporaryRoots.with("quick-01-watch") { _ in
            // The watcher's queue does not have this test's folders, so they are passed on.
            let root = Paths.root, log = Paths.logFile
            let arrived = DispatchSemaphore(value: 0)
            let lock = NSLock()
            nonisolated(unsafe) var taken: [AppRequest] = []
            _ = try AppRequests.write(.restore(wait: 1))
            let watcher = AppRequestWatcher(take: {
                Paths.$root.withValue(root) { Paths.$logFile.withValue(log) { AppRequests.take() } }
            }) { request in
                lock.lock(); taken.append(request); lock.unlock()
                arrived.signal()
            }
            #expect(arrived.wait(timeout: .now() + 5) == .success)
            withExtendedLifetime(watcher) {
                #expect(throws: Never.self) { try AppRequests.send(.load(LoadRequest(name: "Work", wait: 3))) }
                #expect(arrived.wait(timeout: .now() + 5) == .success)
            }
            lock.lock(); defer { lock.unlock() }
            #expect(taken == [.restore(wait: 1), .load(LoadRequest(name: "Work", wait: 3))])
        }
    }

    @Test func aRequestNoAppTakesIsRemovedAndFails() throws {
        try TemporaryRoots.with("quick-01-no-app") { _ in
            var waited = 0.0
            #expect { try AppRequests.send(.restore(wait: nil)) { waited += $0 } } throws: {
                "\($0)" == "Could not reach the menu-bar app."
            }
            #expect(abs(waited - 5) < 0.01)
            let left = try Self.files()
            #expect(left.isEmpty)
        }
    }

    /// Taken after the last look: the command reports success, since the app carries it out.
    @Test func aRequestTakenAtTheLastMomentSucceeds() throws {
        try TemporaryRoots.with("quick-01-last") { _ in
            var looks = 0
            #expect(throws: Never.self) {
                try AppRequests.send(.restore(wait: nil)) { _ in
                    looks += 1
                    if looks == 100 { #expect(AppRequests.take() == [.restore(wait: nil)]) }
                }
            }
            #expect(looks == 100)
        }
    }
}
