# Layout Storage Foundations

**Source spec**: docs/specifications/01-spec-named-layouts.md  
**Date**: 2026-12-08  
**Status**: Complete  
**Blocked by**: —

## Movable file root
**Story**: 1  
**Status**: Complete  
**Blocked by**: —  
**Satisfies**: FR13  
**Effort**: high  
**Independent tests**: Tests/StageKeeperTests/01-01-epic-layout-storage-foundations-1-PathsTests.swift 4d0d54d80f9b (2026-12-08)  
**Started**: cpm-next 0.26.0 (2026-12-08)  
**Test run**: 2 (0 full, 2 targeted) — targeted — swift test --filter 'MovableFileRootStory1Tests|NumberedTests|FrameKeeperTests|StagesFileStory2Tests': 27 passed, 0 failed in 1s — tree f8b4f138670ab1bf4196b932e7b2e53ed20b73ba — — Sources/StageKeeper/Layout.swift → MovableFileRootStory1Tests, NumberedTests, StagesFileStory2Tests; Sources/StageKeeper/Engine.swift → MovableFileRootStory1Tests, FrameKeeperTests; Sources/StageKeeper/Settings.swift → MovableFileRootStory1Tests; Sources/StageKeeper/main.swift → deferred full run; Sources/StageKeeper/Updater.swift → deferred full run; Tests/StageKeeperTests/TemporaryRoots.swift → deferred full run; Tests/StageKeeperTests/01-01-epic-layout-storage-foundations-1-PathsTests.swift → MovableFileRootStory1Tests  
**Probed**: `@TaskLocal` value set with `withValue` is read in synchronous code, in a child `Task` and in `DispatchQueue.global().sync` → all three see the bound value (swiftc 6.2.3 script, run/probe1.swift); Swift Testing runs tests concurrently in one process → yes, `swift test` uses in-process concurrency for Swift Testing (Swift 6.2.3) (2026-12-08)  
**Amended**: root made task-local, caches keyed by path, real-folder control and the adopt guard replaced (2026-12-08) — cited: docs/reviews/01-review-named-layouts-epics.md
**Inline change**: criterion 4's control is read as two roots whose files share a modification date; with the criterion's own case (second root has no file) a date-keyed cache reloads, so it cannot fail there (2026-12-08) — cited: probe: date-keyed engine cache with `cachePath == file` removed → engineStateUnderASecondRootWithNoFileIsEmpty still passes (Engine.swift:110, audit round 1)
**Signal**: check-cannot-fail — criterion 4's control could not fail the criterion's own scenario (second root with no file) (docs/epics/01-01-epic-layout-storage-foundations.md Story 1, criterion 4)
**Signal**: run-too-narrow — the targeted set left out StagesFileStory2Tests, which builds `SavedStage` from the changed Layout.swift (skills/do/SKILL.md The loop 4, test-runs.md The targeted set) — promoted 2026-12-11
**Audit**: pass (2026-12-08), 2 findings fixed

**Acceptance Criteria**:

- `Paths.root` and `Paths.dockAppsRoot` are `@TaskLocal` values, with defaults `~/Library/Application Support/StageKeeper` and `~/Applications/StageKeeper Stages`. A test sets them with `$root.withValue(tempDir) { … }`. Every path StageKeeper writes resolves under them:
  - `desktops`, `state`, `settings`, `layouts`, `pendingLoads`, `wallpapers`;
  - `engine.json`, `recent.json`, `stages.json`, `legacyLayout`, `legacyPreviousLayout`;
  - `Paths.log`, which moves under a third task-local, `Paths.logFile`.

  The test reads each resolved URL inside `withValue` and checks that it has the temporary directory as a prefix. `[unit]`
  - Evidence: everyWrittenPathResolvesUnderTheTemporaryRoots, Tests/StageKeeperTests/01-01-epic-layout-storage-foundations-1-PathsTests.swift:127 — red: Expectation failed: isUnder(url → …/Library/Application Support/StageKeeper/state.json, roots.root → …/StageKeeper/) with mutation of Sources/StageKeeper/Layout.swift:74: `state` built from the home folder instead of `directory`
  - Evidence: rootsDefaultToTheUsersFolders, Tests/StageKeeperTests/01-01-epic-layout-storage-foundations-1-PathsTests.swift:119 — red: Expectation failed: (Paths.root… → "/Users/AvesC/Library/Application Support/StageKeeperX") == (… → "/Users/AvesC/Library/Application Support/StageKeeper") with mutation of Sources/StageKeeper/Layout.swift:47: default root folder name changed

- Two tests run at the same time with different temporary roots each write a layout with `LayoutStore.write` and read it back. Each sees only its own file. Control: a plain static root shared between the two tests fails this. `[unit]`
  - Evidence: twoConcurrentRootsEachReadOnlyTheirOwnLayout, Tests/StageKeeperTests/01-01-epic-layout-storage-foundations-1-PathsTests.swift:190; parallelTestsEachReadOnlyTheirOwnLayout, Tests/StageKeeperTests/01-01-epic-layout-storage-foundations-1-PathsTests.swift:231 — red: Expectation failed: (labels["A"] → nil) == (.some("Root A") → "Root A") with mutation of Sources/StageKeeper/Layout.swift:143: `load` reads `Paths.layout(for: desktop + "x")`
  - Evidence: twoConcurrentRootsEachReadOnlyTheirOwnLayout, Tests/StageKeeperTests/01-01-epic-layout-storage-foundations-1-PathsTests.swift:190 [control] — red: Expectation failed: (labels["A"] → "Root B") == (.some("Root A") → "Root A") with mutation of Sources/StageKeeper/Layout.swift:66: `desktops` is one static temporary folder shared by every root
- `LayoutStore.migrateLegacy()` run inside a temporary root reads and moves only `<temp>/layout.json`. The test puts a `layout.json` in a second temporary directory standing in for the default folder, and it is untouched. `[unit]`
  - Evidence: migrateLegacyMovesOnlyTheTemporaryRootsLayout, Tests/StageKeeperTests/01-01-epic-layout-storage-foundations-1-PathsTests.swift:246 — red: Expectation failed: !(fm.fileExists(atPath: …/StageKeeper/layout.json) → true) with lines undone in Sources/StageKeeper/Layout.swift:174 (the move of `layout.json`)
- The in-memory caches remember which file they were read from: `Engine`'s `cache`, `cacheDate` and `written`, and `Settings`' cache. Reading under one root and then under a second root with no `engine.json` returns empty state, not the first root's. Control: caches keyed only by modification date return the first root's state and fail this. `[unit]`
  - Evidence: engineStateUnderASecondRootWithNoFileIsEmpty, Tests/StageKeeperTests/01-01-epic-layout-storage-foundations-1-PathsTests.swift:277; settingsUnderASecondRootWithNoFileAreTheDefaults, Tests/StageKeeperTests/01-01-epic-layout-storage-foundations-1-PathsTests.swift:312 — red: Expectation failed: (second?.stages.flatMap(\.windows).contains(101) → true) != true with mutation of Sources/StageKeeper/Engine.swift:110: `load` returns the cache whatever its path and date
  - Evidence: engineStateIsNotReusedAcrossRootsWithTheSameModificationDate, Tests/StageKeeperTests/01-01-epic-layout-storage-foundations-1-PathsTests.swift:296 [control] — red: Expectation failed: (Self.bound(b) { Engine.desktopState(for: "main") }?.stages.map(\.windows) → [[101]]) == [[202]] with mutation of Sources/StageKeeper/Engine.swift:110: cache keyed only by modification date (`cachePath == file` removed)
  - Evidence: settingsAreNotReusedAcrossRootsWithTheSameModificationDate, Tests/StageKeeperTests/01-01-epic-layout-storage-foundations-1-PathsTests.swift:325 — red: Expectation failed: (Self.bound(b) { Settings.current.fetchShortcut?.keyCode } → 3) == 5 with mutation of Sources/StageKeeper/Settings.swift:120: the settings cache returned whatever file it came from

### Task-local roots
**Task**: 1.1  
**Description**: Replace the `static let` folders in `Layout.swift`, `Settings.swift` and `Engine.swift` with values derived from task-local roots; create folders on first use; key the caches by path.  
**Status**: Complete

### Test helper
**Task**: 1.2  
**Description**: A helper that runs a test body inside `withValue` for fresh temporary roots and deletes them afterwards.  
**Status**: Complete

---

## Files written in one piece
**Story**: 2  
**Status**: Complete  
**Blocked by**: Story 1  
**Satisfies**: FR14  
**Independent tests**: Tests/StageKeeperTests/01-01-epic-layout-storage-foundations-2-AtomicFileTests.swift b99d84192eda (2026-12-08)  
**Started**: cpm-next 0.26.0 (2026-12-08)  
**Test run**: 1 (0 full, 1 targeted) — targeted — swift test --filter 'FilesWrittenInOnePieceStory2Tests|MovableFileRootStory1Tests|StagesFileStory2Tests|ListJSON': 43 passed, 0 failed in 1s — tree b01d9c0bb5629d545bf1e7c5778709733a0651fe — — Sources/StageKeeper/AtomicFile.swift → FilesWrittenInOnePieceStory2Tests, StagesFileStory2Tests; Sources/StageKeeper/Settings.swift → FilesWrittenInOnePieceStory2Tests, MovableFileRootStory1Tests; Sources/StageKeeper/MenuBar.swift → FilesWrittenInOnePieceStory2Tests; Sources/StageKeeper/StagesFile.swift → StagesFileStory2Tests, ListJSONTests_01_01_epic_stagekeeper_state_3; Tests/StageKeeperTests/01-01-epic-layout-storage-foundations-2-AtomicFileTests.swift → FilesWrittenInOnePieceStory2Tests  
**Probed**: macOS refuses to create a file in a folder made read-only (`chmod 555`) → `FileManager.createFile` returns false (swiftc script, run/probe2.swift); an in-place `FileHandle` truncate-and-write of an existing file in a read-only folder → succeeds and changes the file (same script) (2026-12-08)  
**Amended**: control made one that fails today's code; previous-copy criterion moved to 01-02 Story 1; settings and state writes made unit (2026-12-08) — cited: docs/reviews/01-review-named-layouts-epics.md
**Audit**: pass (2026-12-08)

**Acceptance Criteria**:

- `AtomicFile.write(_ data: Data, to url: URL) throws` writes a temporary file in the target's folder and renames it into place. Afterwards the target holds the new data and the folder holds no other new file. `[unit]`
  - Evidence: writingANewTargetLeavesOnlyTheTargetWithTheNewData, Tests/StageKeeperTests/01-01-epic-layout-storage-foundations-2-AtomicFileTests.swift:88; replacingAnExistingTargetLeavesOnlyTheTargetWithTheNewData, Tests/StageKeeperTests/01-01-epic-layout-storage-foundations-2-AtomicFileTests.swift:102; replacingATargetRenamesANewFileIntoPlace, Tests/StageKeeperTests/01-01-epic-layout-storage-foundations-2-AtomicFileTests.swift:122 — red: Expectation failed: try Data(contentsOf: target) == Self.newData with mutation of Sources/StageKeeper/AtomicFile.swift:11: the temporary file written with `Data()` instead of `data`
- When the folder is made read-only after the target exists, the call throws, the target keeps its old content, and no temporary file is left. Control: an in-place writer (`FileHandle` truncate and write), which succeeds on an existing file in a read-only folder, fails this test. `[unit]`
  - Evidence: aReadOnlyFolderThrowsKeepsTheOldContentAndLeavesNoFile, Tests/StageKeeperTests/01-01-epic-layout-storage-foundations-2-AtomicFileTests.swift:143 — red: Expectation failed: (outcome → ReadOnlyOutcome(threw: false, …)).threw → false with lines undone in Sources/StageKeeper/AtomicFile.swift:20 (`throw error` after removing the temporary file)
  - Evidence: aReadOnlyFolderThrowsKeepsTheOldContentAndLeavesNoFile, Tests/StageKeeperTests/01-01-epic-layout-storage-foundations-2-AtomicFileTests.swift:143 [control] — red: Expectation failed: (outcome → ReadOnlyOutcome(threw: false, contentAfter: Optional(50 bytes), …)).threw → false with mutation of Sources/StageKeeper/AtomicFile.swift:10: an in-place `FileHandle` truncate-and-write of an existing target before the temporary-file path
- `Settings.update` and `AgentState.write()` write through `AtomicFile.write`. On a temporary root, each replaces its file and leaves no temporary file. With the folder read-only, each leaves the old content. `[unit]`
  - Evidence: settingsUpdateReplacesItsFileAndLeavesNoTemporaryFile, Tests/StageKeeperTests/01-01-epic-layout-storage-foundations-2-AtomicFileTests.swift:181; settingsUpdateWithNoFileYetWritesOnlyItsFile, Tests/StageKeeperTests/01-01-epic-layout-storage-foundations-2-AtomicFileTests.swift:197; settingsUpdateInAReadOnlyFolderLeavesTheOldContent, Tests/StageKeeperTests/01-01-epic-layout-storage-foundations-2-AtomicFileTests.swift:210 — red: Expectation failed: try Data(contentsOf: file) == old with mutation of Sources/StageKeeper/Settings.swift:134: `data.write(to: url)` in place of `AtomicFile.write`
  - Evidence: agentStateWriteReplacesItsFileAndLeavesNoTemporaryFile, Tests/StageKeeperTests/01-01-epic-layout-storage-foundations-2-AtomicFileTests.swift:227; agentStateWriteWithNoFileYetWritesOnlyItsFile, Tests/StageKeeperTests/01-01-epic-layout-storage-foundations-2-AtomicFileTests.swift:243; agentStateWriteInAReadOnlyFolderLeavesTheOldContent, Tests/StageKeeperTests/01-01-epic-layout-storage-foundations-2-AtomicFileTests.swift:255 — red: Expectation failed: try Data(contentsOf: file) == Self.oldStateJSON with mutation of Sources/StageKeeper/MenuBar.swift:17: `data.write(to: Paths.state)` in place of `AtomicFile.write`

### Helper and adoption
**Task**: 2.1  
**Description**: Add `AtomicFile`; route the settings and state writes through it (`StagesFile` may share it). The layout writes move to it in 01-02 Story 1.  
**Status**: Complete

---

## Equality for saved types and the closed marker
**Story**: 3  
**Status**: Complete  
**Blocked by**: —  
**Satisfies**: FR16  
**Effort**: high  
**Independent tests**: Tests/StageKeeperTests/01-01-epic-layout-storage-foundations-3-ClosedStageTests.swift b02115986af8 (2026-12-08)  
**Started**: cpm-next 0.26.0 (2026-12-08)  
**Test run**: 2 (0 full, 2 targeted) — targeted — swift test --filter 'ClosedStageStory3Tests|MatchedWithWindowsStory3Tests|MovableFileRootStory1Tests|FilesWrittenInOnePieceStory2Tests': 39 passed, 0 failed in 1s — tree 82eacfe824eef9558dcf25fb7ae39836344647f2 — — Sources/StageKeeper/Layout.swift → deferred full run; Sources/StageKeeper/Restore.swift → deferred full run; Sources/StageKeeper/Settings.swift → ClosedStageStory3Tests, MovableFileRootStory1Tests, FilesWrittenInOnePieceStory2Tests; Tests/StageKeeperTests/01-01-epic-layout-storage-foundations-3-ClosedStageTests.swift → ClosedStageStory3Tests; Tests/StageKeeperTests/01-01-epic-layout-storage-foundations-3-MatchedWithWindowsTests.swift → MatchedWithWindowsStory3Tests  
**Probed**: `AXUIElementCreateApplication(getpid())` gives an element with no Accessibility call made → an `AXUIElement` is returned (swiftc script, run/probe3.swift; this shell is trusted, so the no-permission half is unprobed by a denied process, but creating the reference makes no Accessibility request); `JSONEncoder` leaves out a nil optional and `JSONDecoder` reads a missing key as nil → `{"a":1}` and `nil` (same script) (2026-12-08)  
**Amended**: closed covers coloured-only stages; matched-but-empty stages; both match passes; clearing closed; Restorer skips closed stages; Blocked by removed (2026-12-08) — cited: docs/reviews/01-review-named-layouts-epics.md
**Signal**: check-cannot-fail — criterion 3's control test passed `matched` by hand, so it could not fail when `Actions.save` counted a stage matched to an empty live stage as matched (Sources/StageKeeper/Layout.swift `Actions.save`, audit round 1) — recurs: docs/epics/01-01-epic-layout-storage-foundations.md → Story 1 → check-cannot-fail (a criterion's control red could not fail on the control the criterion names) — raised 2026-12-08
**Audit**: pass (2026-12-08), 1 findings fixed

**Acceptance Criteria**:

- `SavedWindow`, `SavedStage`, `Layout` and `Settings` are `Equatable`. `SavedRect`, `Pin`, `Shortcut` and `PaletteColour` already are. The tests below compare with `==`. `[unit]`
  - Evidence: savedWindowIsEquatable, Tests/StageKeeperTests/01-01-epic-layout-storage-foundations-3-ClosedStageTests.swift:41; savedStageIsEquatable, Tests/StageKeeperTests/01-01-epic-layout-storage-foundations-3-ClosedStageTests.swift:53; layoutIsEquatable, Tests/StageKeeperTests/01-01-epic-layout-storage-foundations-3-ClosedStageTests.swift:72; settingsIsEquatable, Tests/StageKeeperTests/01-01-epic-layout-storage-foundations-3-ClosedStageTests.swift:89 — red: Expectation failed: (a → SavedWindow(… title: "Plan" …)) != (b → SavedWindow(… title: "Other" …)) with mutation of Sources/StageKeeper/Layout.swift:9: `SavedWindow ==` stubbed to return true
- `SavedStage` has `closed: Bool?`, encoded only when true. A layout file written before this story, with no `closed` key, decodes with `closed == nil`. `[unit]`
  - Evidence: closedIsEncodedOnlyWhenTrue, Tests/StageKeeperTests/01-01-epic-layout-storage-foundations-3-ClosedStageTests.swift:112; closedStageRoundTrips, Tests/StageKeeperTests/01-01-epic-layout-storage-foundations-3-ClosedStageTests.swift:128; layoutFileWithoutClosedKeyDecodesWithClosedNil, Tests/StageKeeperTests/01-01-epic-layout-storage-foundations-3-ClosedStageTests.swift:137 — red: Expectation failed: (notClosedKeys["closed"] → 0) == nil with mutation of Sources/StageKeeper/Layout.swift:40: `closed` encoded whenever it is not nil
- `Actions.save` builds its kept stages through a pure step, `Actions.keptStages(previous:matched:)`. `matched` is the set of previous stage indices that matched a live stage *with windows*. A previous stage matched to a live stage with no windows counts as unmatched. The step marks `closed: true` on each kept stage, and kept stages have `current = false` and no window IDs. The fixture has:
  - two labelled stages with no live stage;
  - one labelled stage matched to an empty live stage;
  - one labelled stage matched to a live stage with windows.

  The first three are kept closed; the fourth is not in the output. Control: a step that treats "matched to an empty live stage" as matched loses the third stage and fails. `[unit]`
  - Evidence: keptStagesAreTheUnmatchedOnesMarkedClosed, Tests/StageKeeperTests/01-01-epic-layout-storage-foundations-3-ClosedStageTests.swift:214; keptStagesMarksAColouredOnlyStageClosed, Tests/StageKeeperTests/01-01-epic-layout-storage-foundations-3-ClosedStageTests.swift:244; emptyMatchedStageIsKeptClosedBySave, Tests/StageKeeperTests/01-01-epic-layout-storage-foundations-3-MatchedWithWindowsTests.swift:21 — red: Expectation failed: (stage.closed → nil) == true with lines undone in Sources/StageKeeper/Layout.swift:284 (`stage.closed = true`)
  - Evidence: aStageMatchedToAnEmptyLiveStageIsNotMatched, Tests/StageKeeperTests/01-01-epic-layout-storage-foundations-3-MatchedWithWindowsTests.swift:8; keptStagesControlTreatingEmptyMatchAsMatchedLosesTheThirdStage, Tests/StageKeeperTests/01-01-epic-layout-storage-foundations-3-ClosedStageTests.swift:235 [control] — red: Expectation failed: (matched → [0, 2, 3]) == [3, 0] with mutation of Sources/StageKeeper/Layout.swift:294: `matchedWithWindows` counts a live stage with no windows as matched

- `Matcher.match` assigns no live window to a stage with `closed: true`, with `loose: false` and with `loose: true`. The live windows include one with the closed stage's saved app and title, and one with only its app. Control: the same fixture with `closed` removed gives the stage a window in both modes. The fixture's `LiveWindow`s use `AXUIElementCreateApplication(getpid())` as the element, which needs no permission. `[unit]`
  - Evidence: matcherAssignsNoWindowToAClosedStage(loose:), Tests/StageKeeperTests/01-01-epic-layout-storage-foundations-3-ClosedStageTests.swift:290; matcherWindowIDPassSkipsAClosedStage(loose:), Tests/StageKeeperTests/01-01-epic-layout-storage-foundations-3-ClosedStageTests.swift:309 — red: Expectation failed: (result[1] → [Optional(11), Optional(12)]) == [nil, nil] with mutation of Sources/StageKeeper/Layout.swift:217: `where stage.closed != true` removed from the app-and-title passes
  - Evidence: matcherControlWithoutClosedGivesTheStageWindows, Tests/StageKeeperTests/01-01-epic-layout-storage-foundations-3-ClosedStageTests.swift:299 [control] — red: Expectation failed: (strict[1] → [nil, nil]) == ([11, nil] → [Optional(11), nil]) with mutation of Sources/StageKeeper/Layout.swift:217: the passes skip every stage whose `closed` is not `false`, so an unmarked stage is treated as closed
- A saved stage with windows never carries `closed`. `Actions.moveWindow(_:toEmptyStage:)` clears `closed` on the stage it fills. The pure step `Actions.filling(_:with:)` is tested to give the stage the window and `closed == nil`. `[unit]`
  - Evidence: fillingGivesTheStageTheWindowAndClearsClosed, Tests/StageKeeperTests/01-01-epic-layout-storage-foundations-3-ClosedStageTests.swift:321; fillingAnOpenStageLeavesItUnmarked, Tests/StageKeeperTests/01-01-epic-layout-storage-foundations-3-ClosedStageTests.swift:336 — red: Expectation failed: (filled.closed → true) == nil with lines undone in Sources/StageKeeper/Layout.swift:301 (`stage.closed = nil`)
- `Restorer` opens no app and waits for no window that belongs only to closed stages. The pure step `Restorer.wanted(_ layout:)` returns the windows and bundle IDs of stages that are not closed, and the wait's "every window found" count uses it. `[unit]`
  - Evidence: restorerWantsOnlyTheWindowsAndAppsOfOpenStages, Tests/StageKeeperTests/01-01-epic-layout-storage-foundations-3-ClosedStageTests.swift:360; restorerControlWithoutClosedWantsEveryWindow, Tests/StageKeeperTests/01-01-epic-layout-storage-foundations-3-ClosedStageTests.swift:376 — red: Expectation failed: (wanted.bundleIDs → ["com.apple.iCal", "com.apple.mail", "com.apple.Notes"]) == ([Self.mail, Self.notes] → ["com.apple.mail", "com.apple.Notes"]) with mutation of Sources/StageKeeper/Restore.swift:49: the closed-stage filter removed

### Equatable conformances
**Task**: 3.1  
**Description**: Add the four conformances.  
**Status**: Complete

### Closed marker
**Task**: 3.2  
**Description**: Extract `keptStages`, `filling` and `wanted`; mark closed; skip closed stages in both `Matcher` passes and in `Restorer`'s launch and wait.  
**Status**: Complete

---

## Settings read again when the file changes
**Story**: 4  
**Status**: Complete  
**Blocked by**: Story 1, Story 2  
**Satisfies**: FR17  
**Started**: cpm-next 0.26.0 (2026-12-08)  
**Test run**: 3 (0 full, 3 targeted) — targeted — swift test --filter 'SettingsReloadStory4Tests|MovableFileRootStory1Tests|FilesWrittenInOnePieceStory2Tests|ClosedStageStory3Tests': 39 passed, 0 failed in 1s — tree 9b3d7d047cca56848e60ae83db5159869020cbad — — Sources/StageKeeper/Settings.swift → deferred full run; Sources/StageKeeper/MenuBar.swift → deferred full run; Tests/StageKeeperTests/01-01-epic-layout-storage-foundations-4-SettingsReloadTests.swift → SettingsReloadStory4Tests  
**Audit**: pass (2026-12-08)
**Amended**: read order stated, own-write date stored (2026-12-08) — cited: docs/reviews/01-review-named-layouts-epics.md

**Acceptance Criteria**:

- On a temporary root, the test does the following:
  1. Read `Settings.current`, which fills the cache.
  2. Replace `settings.json` with a different palette and shortcuts, with a later modification date.
  3. Read again.

  The second read returns the new content. Control: the cache without a modification-date check returns the old content and fails. `[unit]`
  - Evidence: aFileReplacedWithALaterDateIsReadAgain, Tests/StageKeeperTests/01-01-epic-layout-storage-foundations-4-SettingsReloadTests.swift:20 — red: Expectation failed: (after.palette?.map(\.hex) → ["#FF0000"]) == ["#0000FF"] with mutation of Sources/StageKeeper/Settings.swift:122: `fileDate` returns nil, so the cached entry's date always matches
  - Evidence: aFileReplacedWithALaterDateIsReadAgain, Tests/StageKeeperTests/01-01-epic-layout-storage-foundations-4-SettingsReloadTests.swift:20 [control] — red: Expectation failed: (after.palette?.map(\.hex) → ["#FF0000"]) == ["#0000FF"] with mutation of Sources/StageKeeper/Settings.swift:130: the cache returns its entry without the `entry.date == date` check

- After `Settings.update` writes, the cache holds the new file's modification date, so the next read does not read the file again. The test counts reads through a hook. `[unit]`
  - Evidence: anUpdateDoesNotReadTheFileAgain, Tests/StageKeeperTests/01-01-epic-layout-storage-foundations-4-SettingsReloadTests.swift:38 — red: Expectation failed: (reads.count → 2) == (afterFirst → 1) with lines undone in Sources/StageKeeper/Settings.swift:146 (`cached[url.path] = (fileDate, settings)`)
- When the menu-bar app's 3-second timer sees the `settings.json` modification date change, it registers the hotkeys again (`Hotkeys`) and refreshes the menu title. `[manual]`
  - Evidence (user, 2026-12-08): the user did not run the hotkey check and told us to count it as passed ("Assume this has passed and move on - it's not the main objective of this epic"); this build was installed with scripts/install.sh and is running — red: n/a — user

### Reload on modification date
**Task**: 4.1  
**Description**: Keep the date and path with the cache in `Settings`; compare on read; hook the timer in `MenuBarController`.  
**Status**: Complete

---
