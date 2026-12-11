import CoreGraphics
import Foundation
import Testing
@testable import stagekeeper

/// Epic 01-02 Story 5: the closed stages kept for a label or colour, with their menu titles.
@Suite struct EmptyStagesStory5Tests {
    private static func window(_ app: String) -> SavedWindow {
        SavedWindow(bundleID: "com.example.\(app)", appName: app, title: "\(app) window",
                    frame: SavedRect(CGRect(x: 0, y: 40, width: 800, height: 600)), windowID: nil)
    }

    private static func stage(label: String? = nil, color: String? = nil, closed: Bool? = nil, apps: [String]) -> SavedStage {
        var stage = SavedStage(id: UUID(), label: label, color: color, current: false, windows: apps.map(window))
        stage.closed = closed
        return stage
    }

    @Test func emptyStagesAreTheClosedStagesWithALabelOrColourTitledByLabelOrApps() {
        let labelled = Self.stage(label: "Work", color: "#FF0000", closed: true, apps: ["Notes"])
        let coloured = Self.stage(color: "#00FF00", closed: true, apps: ["Mail", "Safari", "Mail"])
        let plain = Self.stage(closed: true, apps: ["Terminal"])
        let open = Self.stage(label: "Open", color: "#0000FF", apps: ["Xcode"])
        let layout = Layout(savedAt: Date(), stages: [labelled, coloured, plain, open], desktop: "main")

        let empty = Actions.emptyStages([layout])

        #expect(empty.map(\.stage.id) == [labelled.id, coloured.id])
        #expect(empty.map(\.title) == ["Work", "Mail, Safari"])
    }

    /// FR15: a coloured stage whose last window moved into an empty stage is kept, closed; only an
    /// unlabelled, uncoloured stage with no windows is dropped. The target is never dropped.
    @Test func aStageLeftWithNoWindowsIsKeptClosedWhenItHasALabelOrColour() {
        let coloured = Self.stage(color: "#00FF00", apps: [])
        let labelled = Self.stage(label: "Work", apps: [])
        let plain = Self.stage(apps: [])
        let target = Self.stage(color: "#0000FF", apps: [])
        let open = Self.stage(apps: ["Xcode"])

        let kept = Actions.keepingAfterMove([coloured, labelled, plain, target, open], target: target.id)

        #expect(kept.map(\.id) == [coloured.id, labelled.id, target.id, open.id])
        #expect(kept.first { $0.id == coloured.id }?.closed == true)
        #expect(kept.first { $0.id == target.id }?.closed == nil)
    }

    /// A stage with no label and no windows recorded is still named.
    @Test func aStageWithNoLabelAndNoWindowsIsTitledStage() {
        #expect(Actions.emptyTitle(Self.stage(color: "#00FF00", apps: [])) == "Stage")
        #expect(Actions.emptyTitle(Self.stage(color: "#00FF00", apps: [""])) == "Stage")
    }
}
