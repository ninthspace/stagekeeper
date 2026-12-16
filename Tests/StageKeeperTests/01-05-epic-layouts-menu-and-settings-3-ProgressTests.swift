import Foundation
import Testing
@testable import stagekeeper

/// 01-05 Story 3: the progress a load shows while it waits for windows, and stopping the wait.
@Suite struct ProgressStory3Tests {
    @Test func theProgressLineSaysHowManyWindowsWereFound() {
        #expect(LayoutsMenu.progress(name: "Work", found: 3, wanted: 12) == "Loading Work: 3 of 12 windows found")
        #expect(LayoutsMenu.progress(name: "Before load 2026-12-16 10.04.02", found: 0, wanted: 1)
            == "Loading Before load 2026-12-16 10.04.02: 0 of 1 windows found")
    }

    @Test func theTitleEndsInOneEllipsisHoweverLongTheName() {
        #expect(LayoutsMenu.busyTitle("Loading", name: "Work") == "Loading Work…")
        let fits = String(repeating: "a", count: 32)
        #expect(LayoutsMenu.busyTitle("Loading", name: fits) == "Loading \(fits)…")
        #expect(LayoutsMenu.busyTitle("Setting up", name: fits + "b") == "Setting up \(fits.dropLast())…")
    }

    /// Runs the wait on a clock that only its own sleeps move. `windows` gives the windows there at
    /// each read, all of them wanted ones; `stopAt` is when Stop Waiting is chosen. A stopped wait is
    /// logged, so each runs with its own log.
    private static func run(seconds: Double = 90, wanted: Int, stopAt: Double? = nil,
                            windows: (_ read: Int, _ time: Double) -> Int?) throws
        -> (value: Int?, time: Double, reads: Int, progress: [WaitControl.Progress?], sleeps: Set<Double>) {
        var time = 0.0, reads = 0, sleeps: Set<Double> = []
        nonisolated(unsafe) var progress: [WaitControl.Progress?] = []
        let control = WaitControl { progress.append($0) }
        let value = try TemporaryRoots.with("progress") { _ in Restorer.wait(seconds: seconds, wanted: wanted, control: control,
                                  now: { Date(timeIntervalSince1970: time) },
                                  sleep: { time += $0; sleeps.insert($0); if time > 1_000 { control.stop() }; if let stopAt, time >= stopAt { control.stop() } },
                                  read: { () -> (value: Int, found: Int, windows: Int)? in
                                      reads += 1
                                      return windows(reads, time).map { (reads, $0, $0) }
                                  }) }
        return (value, time, reads, progress, sleeps)
    }

    @Test func eachReadIsReportedAndTheEndToo() throws {
        let result = try Self.run(wanted: 3) { read, _ in read }
        #expect(result.progress == [.init(found: 0, wanted: 3), .init(found: 1, wanted: 3), .init(found: 2, wanted: 3), .init(found: 3, wanted: 3), nil])
        #expect(result.value == 3)
        #expect(result.time == 2)
    }

    @Test func stoppingEndsTheWaitWithinAQuarterSecondWithTheLastRead() throws {
        let result = try Self.run(wanted: 9, stopAt: 2.25) { read, _ in read }
        #expect(result.time == 2.25)
        #expect(result.sleeps == [0.25])
        #expect(result.value == 3)
        #expect(result.reads == 3)
        #expect(result.progress.last == .some(nil))
    }

    /// Without a read there is nothing to set up, and the wait still ends.
    @Test func stoppingWhenNothingCouldBeReadGivesNothing() throws {
        let result = try Self.run(wanted: 2, stopAt: 4) { _, _ in nil }
        #expect(result.value == nil)
        #expect(result.time == 4)
        #expect(result.progress == [.init(found: 0, wanted: 2), nil])
    }

    @Test func theTimeoutEndsAWaitWhoseWindowsCannotBeRead() throws {
        let result = try Self.run(seconds: 10, wanted: 2) { read, _ in read == 1 ? 1 : nil }
        #expect(result.value == nil)
        #expect(result.time == 11)
    }

    @Test func unstoppedTheWaitEndsAsBefore() throws {
        // The count has not changed for five seconds, but not before 15.
        #expect(try Self.run(wanted: 9) { _, _ in 4 }.time == 16)
        #expect(try Self.run(wanted: 99) { _, time in min(Int(time), 20) }.time == 26)
        // The timeout, with the count still changing.
        #expect(try Self.run(seconds: 10, wanted: 99) { read, _ in read }.time == 11)
    }
}
