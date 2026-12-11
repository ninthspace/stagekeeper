import Foundation
import Testing
@testable import stagekeeper

/// 01-01 Story 3, criterion 3: the step `Actions.save` uses to decide which previous stages are
/// matched. A saved stage matched to a live stage with no windows counts as unmatched.
@Suite struct MatchedWithWindowsStory3Tests {
    @Test func aStageMatchedToAnEmptyLiveStageIsNotMatched() {
        let live = [
            LiveStage(kind: .current, windowIDs: [11, 12]),
            LiveStage(kind: .other, windowIDs: []),
            LiveStage(kind: .other, windowIDs: [13]),
            LiveStage(kind: .other, windowIDs: [14]),
        ]
        // Live 0 is saved stage 3, live 1 (empty) is saved stage 2, live 2 is saved stage 0,
        // live 3 is no saved stage.
        let matched = Actions.matchedWithWindows(live, savedIndices: [3, 2, 0, nil])
        #expect(matched == [3, 0])
    }

    @Test func emptyMatchedStageIsKeptClosedBySave() {
        let previous = (0..<4).map { SavedStage(id: UUID(), label: "S\($0)", color: nil, current: false, windows: []) }
        let live = [LiveStage(kind: .current, windowIDs: [11]), LiveStage(kind: .other, windowIDs: [])]
        let matched = Actions.matchedWithWindows(live, savedIndices: [3, 2])
        let kept = Actions.keptStages(previous: previous, matched: matched)
        #expect(Set(kept.map(\.id)) == Set([previous[0].id, previous[1].id, previous[2].id]))
        #expect(kept.allSatisfy { $0.closed == true })
    }
}
