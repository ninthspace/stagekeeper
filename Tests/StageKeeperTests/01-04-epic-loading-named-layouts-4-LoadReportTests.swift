import CoreGraphics
import Foundation
import Testing
@testable import stagekeeper

/// Epic 01-04 Story 4, "Load report" (FR10): `LoadReport.make(plan:restores:numbers:)` and its
/// summary, from fixed plans. The restored desktop's windows found are given as a `RestorePlan`'s
/// `matched` rows, as `Matcher.match` returns them.
@Suite struct LoadReportStory4Tests {
    // MARK: - Fixture

    private static let now = Date(timeIntervalSince1970: 1_796_688_000)
    private static let deskActive = "11111111-0000-0000-0000-00000000000A"
    private static let deskPending = "22222222-0000-0000-0000-00000000000B"
    private static let deskPendingToo = "33333333-0000-0000-0000-00000000000C"
    private static let deskGone = "44444444-0000-0000-0000-00000000000D"

    private static func window(_ app: String, _ title: String) -> SavedWindow {
        SavedWindow(bundleID: "com.example.\(app)", appName: app, title: title,
                    frame: SavedRect(CGRect(x: 0, y: 0, width: 800, height: 600)), windowID: nil)
    }

    private static func stage(_ label: String, _ windows: [SavedWindow], closed: Bool = false) -> SavedStage {
        SavedStage(id: UUID(), label: label, color: nil, current: false, windows: windows, closed: closed ? true : nil)
    }

    private static func layout(_ stages: [SavedStage]) -> Layout {
        Layout(savedAt: now, bootTime: nil, stages: stages)
    }

    private static func restore(_ matched: [[CGWindowID?]]) -> RestorePlan {
        RestorePlan(stages: [], current: 0, frames: [:], matched: matched)
    }

    private static func loadPlan(_ desktops: [String: Layout], pending: Set<String>, skip: Set<String>) -> LoadPlan {
        let named = NamedLayout.make(name: "Work", layouts: desktops, settings: Settings(), pins: [], now: now)
        return LoadPlan(layout: named, restore: deskActive, pending: pending, skip: skip)
    }

    /// Fixture 1: one stage of each bucket. The active desktop has a stage with both windows
    /// found, one with one of two found (Notes "List" missing), one with none found (Xcode
    /// "Build" missing) and a closed one; one pending desktop and one gone desktop have a stage each.
    private static func fixture1() -> LoadReport {
        let plan = loadPlan([
            deskActive: layout([
                stage("Full", [window("Safari", "Docs"), window("Mail", "Inbox")]),
                stage("Partly", [window("Finder", "Downloads"), window("Notes", "List")]),
                stage("None", [window("Xcode", "Build")]),
                stage("Closed", [window("Terminal", "Old")], closed: true),
            ]),
            deskPending: layout([stage("Later", [window("Music", "Library")])]),
            deskGone: layout([stage("Gone", [window("Maps", "Home")])]),
        ], pending: [deskPending], skip: [deskGone])
        return LoadReport.make(plan: plan, restores: [deskActive: restore([[1, 2], [3, nil], [nil], [nil]])],
                               numbers: [deskActive: 1, deskPending: 3])
    }

    /// Fixture 2: 2 full, 0 partly, 1 no windows, 0 closed, 2 pending (one stage on each of two
    /// pending desktops, numbered 2 and 5), 1 skipped.
    private static func fixture2() -> LoadReport {
        let plan = loadPlan([
            deskActive: layout([
                stage("A", [window("Safari", "Docs")]),
                stage("B", [window("Mail", "Inbox"), window("Notes", "List")]),
                stage("C", [window("Xcode", "Build")]),
            ]),
            deskPending: layout([stage("P", [window("Music", "Library")])]),
            deskPendingToo: layout([stage("Q", [window("Photos", "All")])]),
            deskGone: layout([stage("G", [window("Maps", "Home")])]),
        ], pending: [deskPending, deskPendingToo], skip: [deskGone])
        return LoadReport.make(plan: plan, restores: [deskActive: restore([[1], [2, 3], [nil]])],
                               numbers: [deskActive: 1, deskPending: 2, deskPendingToo: 5])
    }

    // MARK: - Criterion 1: buckets

    @Test func fixtureOneCountsOneStageInEachBucket() {
        let report = Self.fixture1()
        #expect(report.full == 1)
        #expect(report.partly == 1)
        #expect(report.noWindows == 1)
        #expect(report.closed == 1)
        #expect(report.pending == 1)
        #expect(report.skipped == 1)
        #expect(report.total == 6)
    }

    @Test func fixtureOneNamesTheMissingWindows() {
        #expect(Self.fixture1().missingWindows == ["Notes “List”", "Xcode “Build”"])
    }

    @Test func fixtureTwoGivesExactlyItsCounts() {
        let report = Self.fixture2()
        let counts: [Int] = [report.full, report.partly, report.noWindows, report.closed, report.pending, report.skipped]
        #expect(counts == [2, 0, 1, 0, 2, 1])
        #expect(report.missingWindows == ["Xcode “Build”"])
    }

    // MARK: - Criterion 2: summary

    @Test func summaryNamesEachNonZeroBucketAndNoZeroBucket() {
        let summary = Self.fixture2().summary
        #expect(summary.contains("2 stages set up with every window"))
        #expect(summary.contains("1 stage with no windows found"))
        #expect(summary.contains("2 stages pending"))
        #expect(summary.contains("1 stage skipped because the desktop is gone"))
        #expect(!summary.contains("some windows missing"))
        #expect(!summary.contains("kept with no open windows"))
    }

    @Test func summaryNamesEveryBucketOfFixtureOne() {
        let summary = Self.fixture1().summary
        for phrase in ["1 stage set up with every window", "1 stage set up with some windows missing",
                       "1 stage with no windows found", "1 stage kept with no open windows",
                       "1 stage pending", "1 stage skipped because the desktop is gone",
                       "Windows not found: Notes “List”; Xcode “Build”."] {
            #expect(summary.contains(phrase), "missing: \(phrase)")
        }
    }

    @Test func summaryNamesPendingDesktopsByTheNumbersPassedIn() {
        let summary = Self.fixture2().summary
        #expect(summary.contains("Desktop 2 is set up when you go there."))
        #expect(summary.contains("Desktop 5 is set up when you go there."))
        #expect(!summary.contains("Desktop 1 is set up"))
        #expect(Self.fixture1().summary.contains("Desktop 3 is set up when you go there."))
    }
}
