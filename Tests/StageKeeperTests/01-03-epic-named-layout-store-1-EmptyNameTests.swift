import Foundation
import Testing
@testable import stagekeeper

/// Epic 01-03 Story 1, audit round 1: a name with nothing left after the file-name rule is
/// refused, so no layout is written to a hidden `.json` file that `list()` and `load` cannot see.
@Suite struct EmptyNameStory1Tests {
    private static func layout(_ name: String) -> NamedLayout {
        NamedLayout.make(name: name, layouts: [:], settings: Settings(), pins: [], now: Date(timeIntervalSince1970: 1_796_688_000))
    }

    @Test func aNameOfOnlyDotsAndSpacesIsRefusedAndNothingIsWritten() throws {
        try TemporaryRoots.with("01-03-1-empty-name") { _ in
            for name in ["...", ". ", " . . "] {
                #expect(throws: NamedLayoutError.invalidName(name)) { try NamedLayoutStore.write(Self.layout(name)) }
            }
            let files = try FileManager.default.contentsOfDirectory(atPath: Paths.layouts.path)
            #expect(files.isEmpty)
        }
    }

    @Test func spacesAfterLeadingDotsAreTrimmed() {
        #expect(NamedLayoutStore.fileName(for: " . Work") == "Work")
        #expect(NamedLayoutStore.key(for: " . Work") == NamedLayoutStore.key(for: "Work"))
    }
}
