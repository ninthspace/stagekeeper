import Foundation

/// What a `stagekeeper://` link asks for. Any web page or app can open a link, so a link only opens
/// the settings or switches stage; restoring and loading are asked for through `AppRequests`.
enum AppLink: Equatable {
    case settings
    case switchTo(UUID)

    static func parse(_ url: URL) -> AppLink? {
        guard url.scheme == "stagekeeper" else { return nil }
        switch url.host {
        case "settings": return .settings
        case "switch": return UUID(uuidString: url.lastPathComponent).map(AppLink.switchTo)
        default: return nil
        }
    }
}

/// Work the `stagekeeper` command hands to the running menu-bar app, so one process moves windows
/// and automatic saves are held off meanwhile.
enum AppRequest: Equatable {
    /// `wait` is how long to wait for windows, in seconds; nil for the default.
    case restore(wait: Double?)
    case load(LoadRequest)
}

/// Requests are files in `Requests/`, one each. The app takes a request by removing its file.
enum AppRequests {
    /// A request older than this was left by a command that stopped, and is not carried out.
    static let maxAge: TimeInterval = 30

    private struct File: Codable {
        enum Action: String, Codable { case restore, load }
        var action: Action
        var name: String?
        var wait: Double?
        var sent: Date

        init(_ request: AppRequest, sent: Date) {
            self.sent = sent
            switch request {
            case .restore(let wait): (action, self.wait) = (.restore, wait)
            case .load(let load): (action, name, wait) = (.load, load.name, load.wait)
            }
        }

        var request: AppRequest? {
            switch action {
            case .restore: return .restore(wait: wait)
            case .load:
                guard let name, !name.isEmpty else { return nil }
                var load = LoadRequest(name: name)
                if let wait { load.wait = wait }
                return .load(load)
            }
        }
    }

    static func write(_ request: AppRequest, sent: Date = Date()) throws -> URL {
        let file = Paths.requests.appendingPathComponent("\(UUID().uuidString).json")
        try AtomicFile.write(try JSONEncoder().encode(File(request, sent: sent)), to: file)
        return file
    }

    /// Writes the request and waits for the app to take it. Throws, with the request removed, when
    /// it has not been taken after `seconds`.
    static func send(_ request: AppRequest, seconds: Double = 5,
                     sleep: (Double) -> Void = { Thread.sleep(forTimeInterval: $0) }) throws {
        let file = try write(request)
        for _ in 0..<Int((seconds / 0.05).rounded()) {
            guard FileManager.default.fileExists(atPath: file.path) else { return }
            sleep(0.05)
        }
        // Removing it fails when the app has taken it since the last look.
        guard (try? FileManager.default.removeItem(at: file)) == nil else {
            throw StageError.other("Could not reach the menu-bar app.")
        }
    }

    /// Removes every request there and returns those to carry out, oldest first.
    static func take(now: Date = Date()) -> [AppRequest] {
        let files = (try? FileManager.default.contentsOfDirectory(at: Paths.requests, includingPropertiesForKeys: nil)) ?? []
        return files.filter { $0.pathExtension == "json" && !$0.lastPathComponent.hasPrefix(".") }
            .compactMap { url -> (sent: Date, request: AppRequest)? in
                let file = (try? Data(contentsOf: url)).flatMap { try? JSONDecoder().decode(File.self, from: $0) }
                // The command removes a request it has given up on: only one of the two can.
                guard (try? FileManager.default.removeItem(at: url)) != nil else { return nil }
                guard let file, let request = file.request, abs(now.timeIntervalSince(file.sent)) <= maxAge else {
                    Log.write("Ignored a request that was too old or could not be read.")
                    return nil
                }
                return (file.sent, request)
            }
            .sorted { $0.sent < $1.sent }.map(\.request)
    }
}

/// Takes requests as they are written. They are taken off the main thread, so the command gets its
/// answer while the app shows an alert or moves windows.
final class AppRequestWatcher {
    private let queue = DispatchQueue(label: "local.stagekeeper.requests")
    private let source: DispatchSourceFileSystemObject?

    /// `taken` is called on the watcher's own queue, also for requests already there.
    init(take: @escaping () -> [AppRequest] = { AppRequests.take() }, taken: @escaping (AppRequest) -> Void) {
        let folder = open(Paths.requests.path, O_EVTONLY)
        guard folder >= 0 else {
            Log.write("The folder for requests from the stagekeeper command could not be watched.")
            source = nil
            return
        }
        let source = DispatchSource.makeFileSystemObjectSource(fileDescriptor: folder, eventMask: .write, queue: queue)
        source.setEventHandler { take().forEach(taken) }
        source.setCancelHandler { close(folder) }
        source.resume()
        self.source = source
        queue.async { take().forEach(taken) }
    }

    deinit { source?.cancel() }
}
