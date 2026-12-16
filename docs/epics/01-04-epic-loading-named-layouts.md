# Loading Named Layouts

**Source spec**: docs/specifications/01-spec-named-layouts.md  
**Date**: 2026-12-08  
**Status**: In Progress  
**Blocked by**: Epic 01-02, Epic 01-03

## Load planner and pending loads
**Story**: 1  
**Status**: Complete  
**Blocked by**: —  
**Started**: cpm-next 0.26.0 (2026-12-08)  
**Test run**: 4 (0 full, 4 targeted) — targeted — swift test --filter 'LoadPlanAndPendingLoadsStory1Tests|UnopenablePendingFileStory1Tests': 15 passed, 0 failed in 2s — tree 2374744374b0ac748afe59ddb2f35e06154be355 — — Sources/StageKeeper/Loading.swift → LoadPlanAndPendingLoadsStory1Tests, UnopenablePendingFileStory1Tests; Tests/StageKeeperTests/01-04-epic-loading-named-layouts-1-LoadPlanAndPendingLoadsTests.swift → LoadPlanAndPendingLoadsStory1Tests; Tests/StageKeeperTests/01-04-epic-loading-named-layouts-1-UnopenablePendingFileTests.swift → UnopenablePendingFileStory1Tests  
**Audit**: pass (2026-12-08), 1 findings fixed  
**Satisfies**: FR8, FR14, NFR2  
**Effort**: high  
**Independent tests**: Tests/StageKeeperTests/01-04-epic-loading-named-layouts-1-LoadPlanAndPendingLoadsTests.swift 415d37aa3f7f (2026-12-08)  
**Amended**: only the active desktop restored at load time, others pending — user decision (2026-12-08); whole-file replacement, desktops outside the layout, two desktops with the same content, unreadable file kept (2026-12-08) — cited: docs/reviews/01-review-named-layouts-epics.md

**Acceptance Criteria**:

- `LoadPlan.make(layout:existing:active:)` is pure. Given a `NamedLayout`, the desktop keys that exist and the active desktop's key, it gives:
  - `restore` for the active desktop, when it is in the layout;
  - `pending` for each other desktop in the layout that exists, whether showing on another display or not showing;
  - `skip` for each that does not exist.

  Each desktop of the layout appears in exactly one of these. A desktop that exists but is not in the layout appears in none. The fixture has an active desktop, a desktop showing on a second display, one not showing, one gone and one not in the layout. The plan gives `restore`, `pending`, `pending`, `skip` and nothing. Control: a planner that restores every showing desktop gives the second display's desktop `restore` and fails. `[unit]`

  - Evidence: planGivesRestorePendingPendingSkipAndNothing, Tests/StageKeeperTests/01-04-epic-loading-named-layouts-1-LoadPlanAndPendingLoadsTests.swift:113; eachLayoutDesktopIsInExactlyOneGroup, Tests/StageKeeperTests/01-04-epic-loading-named-layouts-1-LoadPlanAndPendingLoadsTests.swift:130; activeDesktopNotInLayoutIsNotRestored, Tests/StageKeeperTests/01-04-epic-loading-named-layouts-1-LoadPlanAndPendingLoadsTests.swift:142; makeIsPure, Tests/StageKeeperTests/01-04-epic-loading-named-layouts-1-LoadPlanAndPendingLoadsTests.swift:154 (independent) — red: Expectation failed: (plan.pending → []) == ([Self.deskSecondDisplay, Self.deskNotShowing] → ["22222222-0000-0000-0000-00000000000B", "33333333-0000-… (runner text continues) at :117 with mutation of Sources/StageKeeper/Loading.swift:19: no existing desktop is made pending
  - Evidence: planGivesRestorePendingPendingSkipAndNothing, Tests/StageKeeperTests/01-04-epic-loading-named-layouts-1-LoadPlanAndPendingLoadsTests.swift:113 [control] — red: Expectation failed: (plan.restore → "22222222-0000-0000-0000-00000000000B") == (Self.deskActive → "11111111-0000-0000-0000-00000000000A") with mutation of Sources/StageKeeper/Loading.swift:17: the second display's desktop is restored too
- `PendingLoadStore.replace(with plan:)`, on a temporary root, writes `pending-loads.json` through `AtomicFile`. It replaces the whole file with exactly the plan's pending desktops, keyed by desktop, each holding its `Layout` and the named layout's name. The test does two loads: X pending in the first, and X restored directly or left out of the second. After the second, X has no entry. Control: a per-desktop merge keeps X and fails. `[unit]`
  - Evidence: replaceWritesExactlyThePendingDesktopsWithLayoutAndName, Tests/StageKeeperTests/01-04-epic-loading-named-layouts-1-LoadPlanAndPendingLoadsTests.swift:175; secondLoadThatLeavesXOutRemovesXsEntry, Tests/StageKeeperTests/01-04-epic-loading-named-layouts-1-LoadPlanAndPendingLoadsTests.swift:230; replacingWithTheSamePlanTwiceChangesNothing, Tests/StageKeeperTests/01-04-epic-loading-named-layouts-1-LoadPlanAndPendingLoadsTests.swift:255 (independent) — red: Expectation failed: (entry.name → "") == "Work" at :189 with mutation of Sources/StageKeeper/Loading.swift:64: entries written without the named layout's name
  - Evidence: secondLoadThatRestoresXRemovesXsEntry, Tests/StageKeeperTests/01-04-epic-loading-named-layouts-1-LoadPlanAndPendingLoadsTests.swift:201 [control] — red: Expectation failed: (PendingLoadStore.entry(for: x) → PendingLoad(name: "Work", layout: stagekeeper.Layout(version: 1, savedAt: 2026-12-08 00:00:00 +0000,… (runner text continues) at :217 with mutation of Sources/StageKeeper/Loading.swift:62: replace starts from the entries already in the file (a per-desktop merge)
- Two pending desktops whose `Layout` content is identical are both kept, one entry each. The number of entries equals the number of pending desktops in the plan. `[unit]`
  - Evidence: pendingDesktopsWithIdenticalLayoutsAreBothKept, Tests/StageKeeperTests/01-04-epic-loading-named-layouts-1-LoadPlanAndPendingLoadsTests.swift:271 (independent) — red: Expectation failed: try Self.rawEntries().count == plan.pending.count at :285 with mutation of Sources/StageKeeper/Loading.swift:64: a desktop whose stages equal an earlier entry's is not written
- `PendingLoadStore.entry(for:)` returns a desktop's `Layout` without removing it. `PendingLoadStore.remove(desktop:)` removes only that entry. Control: the other entries are byte-for-byte unchanged. `[unit]`
  - Evidence: entryReturnsTheLayoutWithoutRemovingIt, Tests/StageKeeperTests/01-04-epic-loading-named-layouts-1-LoadPlanAndPendingLoadsTests.swift:311 (independent) — red: Expectation failed: PendingLoadStore.entry(for: Self.deskNotShowing → "33333333-0000-0000-0000-00000000000C") → nil at :319 with mutation of Sources/StageKeeper/Loading.swift:72: `entry(for:)` rewrites the file without the entry it returns
  - Evidence: removeTakesOutOnlyThatEntry, Tests/StageKeeperTests/01-04-epic-loading-named-layouts-1-LoadPlanAndPendingLoadsTests.swift:327 [control] — red: Expectation failed: (after[desk] → 525 bytes) == (before[desk] → 525 bytes) at :340 with mutation of Sources/StageKeeper/Loading.swift:78: `remove` also changes the other entries' `savedAt`
- An unreadable `pending-loads.json` gives no entries and is logged to `Paths.logFile`. The next `replace` first moves it aside to `pending-loads.unreadable.json`. `[unit]`
  - Evidence: unreadableFileGivesNoEntriesAndIsLogged, Tests/StageKeeperTests/01-04-epic-loading-named-layouts-1-LoadPlanAndPendingLoadsTests.swift:353; nextReplaceMovesTheUnreadableFileAside, Tests/StageKeeperTests/01-04-epic-loading-named-layouts-1-LoadPlanAndPendingLoadsTests.swift:375 (independent) — red: Expectation failed: (logAfter.count → 0) > (logBefore.count → 0) at :368 with Sources/StageKeeper/Loading.swift:93 undone (the log line)
  - Evidence: fileWithNoReadPermissionIsLoggedAndMovedAsideNotWrittenOver, Tests/StageKeeperTests/01-04-epic-loading-named-layouts-1-UnopenablePendingFileTests.swift:22; folderAtThePathIsMovedAsideNotLeftInTheWay, Tests/StageKeeperTests/01-04-epic-loading-named-layouts-1-UnopenablePendingFileTests.swift:41 — a file that is there but cannot be opened is unreadable, not missing (audit round 1) — red: Expectation failed: (logAfter.count → 0) > (logBefore.count → 0) at :32 with mutation of Sources/StageKeeper/Loading.swift:90: a file that cannot be opened is read as missing; the folder test under the same mutation: Expectation failed: an error was thrown when none was expected at :46

### Planner and store
**Task**: 1.1  
**Description**: New `Loading.swift` with `LoadPlan` and `PendingLoadStore`.  
**Status**: Complete

---

## Restore takes a layout and a desktop
**Story**: 2  
**Status**: Complete  
**Blocked by**: —  
**Started**: cpm-next 0.26.0 (2026-12-08)  
**Probed**: `AXUIElementCreateApplication(getpid())` gives an element with no Accessibility call made → an `AXUIElement` is returned (swiftc script, run/probe3.swift, taken for 01-01 Story 3 in this session) (2026-12-08)  
**Inline change**: criterion 2's "stages that got windows" counts the layout stages with a label or colour, the only ones whose saved ID the engine keeps (`Engine.adopt`, run by the working write after a restore, clears any other); closed stages always have one (2026-12-08)  
**Test run**: 4 (0 full, 4 targeted) — targeted — swift test --filter 'RestorePlanStory2Tests|RestorePlanUnidentifiedStory2Tests|ClosedStageStory3Tests': 25 passed, 0 failed in 3s — tree beeb6330d67a06969dc7fc1b6af2d899e572cff2 — — Sources/StageKeeper/Restore.swift → RestorePlanStory2Tests, RestorePlanUnidentifiedStory2Tests, ClosedStageStory3Tests; Tests/StageKeeperTests/01-04-epic-loading-named-layouts-2-RestorePlanTests.swift → RestorePlanStory2Tests, RestorePlanUnidentifiedStory2Tests; Sources/StageKeeper/Engine.swift → deferred full run; Sources/StageKeeper/MenuBar.swift → deferred full run; Sources/StageKeeper/main.swift → deferred full run  
**Audit**: pass (2026-12-11)  
**Satisfies**: FR7, FR9  
**Effort**: high  
**Amended**: plan takes the engine state, rebuild consumes the plan, frames in the plan, saved-ID result, proofs split (2026-12-08) — cited: docs/reviews/01-review-named-layouts-epics.md

**Acceptance Criteria**:

- `Restorer.plan(layout:desktop:snapshot:)` is pure. It takes the desktop's engine state (`DesktopState`) and a `Snapshot` built from fixed `LiveWindow` values (elements from `AXUIElementCreateApplication(getpid())`). It gives:
  - the new stage list, each stage with its saved ID;
  - the current stage index;
  - the saved frame of each matched window.

  The fixture has:

  - two stages;
  - one closed stage, with a live window that has its app and title and one that has only its app;
  - one live window the layout does not list;
  - one engine stage window that Accessibility does not list.

  Results:

  - each matched window is in its saved stage, with its saved frame;
  - the layout's current stage is current;
  - the closed stage has no window;
  - the unlisted and unmatched windows stay together in the stages they were in. `[unit]`
  - Evidence: matchedWindowsAreInTheirSavedStagesWithSavedFrames, Tests/StageKeeperTests/01-04-epic-loading-named-layouts-2-RestorePlanTests.swift:71; theLayoutsCurrentStageIsCurrent, Tests/StageKeeperTests/01-04-epic-loading-named-layouts-2-RestorePlanTests.swift:79; theClosedStageHasNoWindow, Tests/StageKeeperTests/01-04-epic-loading-named-layouts-2-RestorePlanTests.swift:85; unlistedAndUnmatchedWindowsStayTogetherInTheirStages, Tests/StageKeeperTests/01-04-epic-loading-named-layouts-2-RestorePlanTests.swift:93; planIsPure, Tests/StageKeeperTests/01-04-epic-loading-named-layouts-2-RestorePlanTests.swift:99 — red: Expectation failed: (plan.frames → [2: (0.0, 0.0, 100.0… (runner text continues) at :76 with mutation of Sources/StageKeeper/Restore.swift:51: matched windows get their live frame, not the saved one; also: current stage not taken from the layout (Sources/StageKeeper/Restore.swift:48 undone) → Expectation failed: (plan.stages[plan.current].savedID → AAAAAAAA-…) == (Self.b → BBBBBB…) at :82; closed stage left out (Sources/StageKeeper/Restore.swift:43 undone) → Expectation failed: (closed.count → 0) == 1 at :88; leftover windows merged into one stage (Sources/StageKeeper/Restore.swift:56 mutated) → Expectation failed: (rest → [[4, 5, 6, 7]]) == [[4], [5, 6, 7]] at :96; the closed stage made current when nothing has windows (Sources/StageKeeper/Restore.swift:60-63 undone) → aClosedStageIsNeverCurrent, Tests/StageKeeperTests/01-04-epic-loading-named-layouts-2-RestorePlanTests.swift:132: Expectation failed: (plan.stages[plan.current].savedID → FFFFFFFF-0000-0000-0000-000000000006) == nil at :140
- In the plan, the set of stages with a saved ID equals exactly the layout's stages that got windows, plus its closed stages. A live stage whose saved ID is not in the layout loses it. With layout stages A, B, closed C and a live stage holding old ID Z, the IDs are exactly {A, B, C}. Control: a plan that keeps old IDs still has Z and fails. `[unit]`
  - Evidence: savedIDsAreExactlyTheLayoutStagesWithWindowsPlusClosedOnes, Tests/StageKeeperTests/01-04-epic-loading-named-layouts-2-RestorePlanTests.swift:105; aStageWithNoLabelOrColourGetsNoSavedID, Tests/StageKeeperTests/01-04-epic-loading-named-layouts-2-RestorePlanTests.swift:114 (the Inline change) — red: Expectation failed: (ids → [AAAAAAAA-0000-0000… (runner text continues) at :107 with mutation of Sources/StageKeeper/Restore.swift:43: the closed stage gets no saved ID; the unidentified-stage test: Expectation failed: (plan.stages.compactMap(\.savedID) → [EEEEEEEE-0000-0000-0000-000000000005]).isEmpty at :127 with mutation of Sources/StageKeeper/Restore.swift:49: every stage with windows keeps its ID
  - Evidence: savedIDsAreExactlyTheLayoutStagesWithWindowsPlusClosedOnes, Tests/StageKeeperTests/01-04-epic-loading-named-layouts-2-RestorePlanTests.swift:105 [control] — red: Expectation failed: (ids → [DDDDDDDD-0000-0000… (runner text continues) at :107 with mutation of Sources/StageKeeper/Restore.swift:56: leftover stages keep their old saved ID (Z)
- `Engine.rebuild` takes the plan's stage list and frames, and does not work out the stages again. `[manual]`
  - Evidence: read in the code: `Engine.rebuild(_ plan: RestorePlan, snapshot:)` at Sources/StageKeeper/Engine.swift:196 sets `desktop.stages = plan.stages` and `desktop.current = plan.current`, and moves windows from `plan.frames` only; it no longer calls `Matcher` or reads the layout, and it edits the state with a plain `edit`, so it never seeds from the layout; its only caller is `Restorer.run` (Sources/StageKeeper/Restore.swift) — red: n/a — static
- `Restorer.run(layout:desktop:)` runs every step inside `Desktops.acting(as: desktop)` and reads no layout from `LayoutStore`. `[manual]`
  - Evidence: read in the code: the whole body of `Restorer.run(layout:desktop:)` (Sources/StageKeeper/Restore.swift:64) is one `Desktops.acting(as: desktop)` closure; its only `LayoutStore` call is `LayoutStore.write(layout, kind: .working)` at :89; the callers load the manual save and pass it in (`LayoutStore.loadManual` in Sources/StageKeeper/MenuBar.swift `runRestore` and Sources/StageKeeper/main.swift `restore`) — red: n/a — static
- In the running app, **Restore Layout** rebuilds this desktop's stages from the last manual save. `[manual]`
  - Evidence (user, 2026-12-11): with the build of 7092e6b installed, the user did Save Layout, moved the front Ghostty window to another stage, then Restore Layout; the window went back to its saved stage, and the log shows "Saved 12 stages, 19 windows." (09:59:31), the move (09:59:53) and "Rebuilt this desktop's stages from the save." (10:00:00) — red: n/a — user

### Plan, rebuild, run
**Task**: 2.1  
**Description**: Separate the pure plan from opening apps, waiting and moving; make `Engine.rebuild` apply a plan.  
**Status**: Complete

---

## Applying a load to files and settings
**Story**: 3  
**Status**: Complete  
**Blocked by**: Story 1  
**Started**: cpm-next 0.26.0 (2026-12-08)  
**Probed**: `NSWorkspace.setIcon` on a folder under a temporary path → returns true and writes its `Icon\r` file (swiftc script, run/probe7/probe7.swift); a write into a folder made read-only (`chmod 555`) fails → `FileManager.createFile` returns false (run/probe2.swift, taken for 01-01 Story 2 in this session) (2026-12-08)  
**Test run**: 3 (0 full, 3 targeted) — targeted — swift test --filter 'LayoutLoaderStory3Tests|DockAppsPruneStory3Tests|AgentStateUpdateStory3Tests|FilesWrittenInOnePieceStory2Tests|MovableFileRootStory1Tests|SettingsReloadStory4Tests|ManualCheckpointStory1Tests|EmptyNameStory1Tests|NamedLayoutStoreStory1Tests|SaveListRenameDeleteStory2Tests|StoredNameStory2Tests|JSONSuffixStory2Tests|LoadPlanAndPendingLoadsStory1Tests|UnopenablePendingFileStory1Tests|PinsUnderLockStory3Tests|ClosedStageStory3Tests|KeptStagesAndFramesStory2Tests|MatchedWithWindowsStory3Tests|EmptyStagesStory5Tests|NumberedTests': 156 passed, 0 failed in 3s — tree 4914279a267f5368e0d6d234a9362fcd7bb4fcb3 — — Sources/StageKeeper/Loading.swift → LayoutLoaderStory3Tests, DockAppsPruneStory3Tests, LoadPlanAndPendingLoadsStory1Tests, UnopenablePendingFileStory1Tests; Sources/StageKeeper/NamedLayouts.swift → LayoutLoaderStory3Tests, NamedLayoutStoreStory1Tests, EmptyNameStory1Tests, SaveListRenameDeleteStory2Tests, StoredNameStory2Tests, JSONSuffixStory2Tests; Sources/StageKeeper/MenuBar.swift → AgentStateUpdateStory3Tests, PinsUnderLockStory3Tests, FilesWrittenInOnePieceStory2Tests, LayoutLoaderStory3Tests; Sources/StageKeeper/Pins.swift → LayoutLoaderStory3Tests, PinsUnderLockStory3Tests; Sources/StageKeeper/Layout.swift → ManualCheckpointStory1Tests, LayoutLoaderStory3Tests, ClosedStageStory3Tests, KeptStagesAndFramesStory2Tests, MatchedWithWindowsStory3Tests, EmptyStagesStory5Tests, NumberedTests, DockAppsPruneStory3Tests, MovableFileRootStory1Tests, NamedLayoutStoreStory1Tests, EmptyNameStory1Tests, SaveListRenameDeleteStory2Tests, StoredNameStory2Tests, JSONSuffixStory2Tests; Sources/StageKeeper/Settings.swift → SettingsReloadStory4Tests, MovableFileRootStory1Tests, FilesWrittenInOnePieceStory2Tests, LayoutLoaderStory3Tests; Sources/StageKeeper/DockApps.swift → DockAppsPruneStory3Tests, ManualCheckpointStory1Tests; Sources/StageKeeper/Colours.swift → deferred full run; Tests/StageKeeperTests/01-04-epic-loading-named-layouts-3-LayoutLoaderTests.swift → LayoutLoaderStory3Tests; Tests/StageKeeperTests/01-04-epic-loading-named-layouts-3-DockAppsPruneTests.swift → DockAppsPruneStory3Tests; Tests/StageKeeperTests/01-04-epic-loading-named-layouts-3-AgentStateUpdateTests.swift → AgentStateUpdateStory3Tests; Tests/StageKeeperTests/01-04-epic-loading-named-layouts-3-Fixtures.swift → LayoutLoaderStory3Tests, DockAppsPruneStory3Tests, AgentStateUpdateStory3Tests  ; Tests/StageKeeperTests/01-04-epic-loading-named-layouts-3-PinsUnderLockTests.swift → PinsUnderLockStory3Tests  
**Audit**: pass (2026-12-11), 3 findings fixed  
**Satisfies**: FR6, FR9, FR14  
**Effort**: high  
**Independent tests**: Tests/StageKeeperTests/01-04-epic-loading-named-layouts-3-AgentStateUpdateTests.swift 0b222d2c1a35, Tests/StageKeeperTests/01-04-epic-loading-named-layouts-3-DockAppsPruneTests.swift 7c607f5d7bba, Tests/StageKeeperTests/01-04-epic-loading-named-layouts-3-Fixtures.swift c0f845d309f8, Tests/StageKeeperTests/01-04-epic-loading-named-layouts-3-LayoutLoaderTests.swift c28be8c15657 (2026-12-11)  
**Signal**: shared-state-collision — `Pins` read `state.json` outside `AgentState.update`'s lock and wrote the list back through it, so bookmarks written meanwhile (a load, a new bookmark) could be lost (Sources/StageKeeper/Pins.swift, audit round 1)  
**Signal**: run-too-narrow — the targeted set left out ClosedStageStory3Tests, KeptStagesAndFramesStory2Tests, MatchedWithWindowsStory3Tests, EmptyStagesStory5Tests and NumberedTests, which call the changed Layout.swift (skills/do/SKILL.md The loop 4, test-runs.md The targeted set, audit round 1) — recurs: docs/epics/01-01-epic-layout-storage-foundations.md → Story 1 → run-too-narrow (both left out suites that reach the changed Layout.swift) — raised 2026-12-11 — promoted 2026-12-11  
**Signal**: control-red-missing — criteria 2 and 3 hold must-not-change clauses that named no control, and neither took a control red (skills/do/SKILL.md The loop 4 red pass, audit round 1) — recurs: docs/epics/01-03-epic-named-layout-store.md → Story 1 → control-red-missing (a criterion's control had no red of its own) — raised 2026-12-11 — promoted 2026-12-11  
**Inline change**: criteria 2 and 3 are must-not-change criteria that name no control; their control is a write the criterion forbids: for criterion 2, a working file written for a `skip` desktop or a desktop outside the plan; for criterion 3, a file written before the backup (audit round 1) (2026-12-11)  
**Amended**: read split into `load(name:)`, failure-ordered backup, fields compared, rotation names, desktops outside the layout, bookmark control, Dock prune before sync, state.json under one lock (2026-12-08) — cited: docs/reviews/01-review-named-layouts-epics.md

**Acceptance Criteria**:

- `LayoutLoader.load(name:plan:now:)` reads the named layout and then calls `applyFiles`. When the named layout cannot be read, it throws and no file under the root changes. Control: the same call with a readable layout changes the working files. `[unit]`
  - Evidence: loadOfAnUnreadableLayoutThrowsAndChangesNoFile, Tests/StageKeeperTests/01-04-epic-loading-named-layouts-3-LayoutLoaderTests.swift:48; loadOfAMissingLayoutThrowsAndChangesNoFile, Tests/StageKeeperTests/01-04-epic-loading-named-layouts-3-LayoutLoaderTests.swift:63 (independent) — red: Expectation failed: an error was expected but none was thrown at :55 with mutation of Sources/StageKeeper/Loading.swift:109: an unreadable layout is replaced by an empty one and its files applied
  - Evidence: loadOfAReadableLayoutChangesTheWorkingFiles, Tests/StageKeeperTests/01-04-epic-loading-named-layouts-3-LayoutLoaderTests.swift:76 [control] (independent) — red: Expectation failed: try F.files(under: Paths.desktops) != workingBefore at :85 with Sources/StageKeeper/Loading.swift:111 undone (the `applyFiles` call)
- `LayoutLoader.applyFiles(_:plan:now:)`, on temporary roots, writes in this order:
  1. a backup in `Layouts/Backups/`, named "Before load yyyy-MM-dd HH.mm.ss" (with " 2", " 3" added when the name exists), holding every desktop's working layout, the settings and the bookmarks;
  2. the working file of each `restore` and `pending` desktop, from the layout;
  3. `settings.json`;
  4. `pins` in `state.json`.

  Afterwards:

  - each file holds the layout's values;
  - `originalWallpapers` is unchanged;
  - `skip` desktops get no working file;
  - desktops not in the layout keep their working files byte-for-byte. `[unit]`
  - Evidence: applyFilesLeavesEachFileHoldingTheLayoutsValues, Tests/StageKeeperTests/01-04-epic-loading-named-layouts-3-LayoutLoaderTests.swift:99; applyFilesBacksUpEveryDesktopTheSettingsAndTheBookmarks, Tests/StageKeeperTests/01-04-epic-loading-named-layouts-3-LayoutLoaderTests.swift:133; applyFilesWritesBackupThenWorkingFilesThenSettingsThenState, Tests/StageKeeperTests/01-04-epic-loading-named-layouts-3-LayoutLoaderTests.swift:157; backupNamesTakeASuffixWhenTheNameExists, Tests/StageKeeperTests/01-04-epic-loading-named-layouts-3-LayoutLoaderTests.swift:178 (independent) — red: Expectation failed: (F.fields(working) → [… label: Optional("Web") …]) == (F.fields(layout.desktops[desk]) → …) at :113 with mutation of Sources/StageKeeper/Loading.swift:128: only the restored desktop's working file is written, not the pending ones
  - Evidence: applyFilesLeavesEachFileHoldingTheLayoutsValues, Tests/StageKeeperTests/01-04-epic-loading-named-layouts-3-LayoutLoaderTests.swift:99 [control] (independent; the Inline change) — red: Expectation failed: !((F.fm → <NSFileManager: 0x104999760>).fileExists(atPath: Paths.layout(for: F.deskGone).path → … (runner text continues) at :124 with mutation of Sources/StageKeeper/Loading.swift:128: the `skip` desktops' working files are written too
- When the backup write fails (the backups folder read-only), no working file, `settings.json` or `state.json` changes. `[unit]`
  - Evidence: aFailedBackupWriteChangesNoOtherFile, Tests/StageKeeperTests/01-04-epic-loading-named-layouts-3-LayoutLoaderTests.swift:199 (independent) — red: Expectation failed: (after[path] → 1339 bytes) == (before[path] → 1384 bytes) at :214 with mutation of Sources/StageKeeper/Loading.swift:126: a failed backup is ignored (`try?`) and the load goes on
  - Evidence: aFailedBackupWriteChangesNoOtherFile, Tests/StageKeeperTests/01-04-epic-loading-named-layouts-3-LayoutLoaderTests.swift:199 [control] (independent; the Inline change) — red: Expectation failed: (after["/settings.json"] → 565 bytes) == (before["/settings.json"] → 211 bytes) at :216 with mutation of Sources/StageKeeper/Loading.swift:126: `settings.json` is written before the backup
- Applying the newest backup brings back what was there before the first load. "Brings back" means equal on decoded values:
  - stages, with ID, label, colour, current and closed;
  - each window's app, title and frame;
  - the settings;
  - each bookmark's app, title and desktop.

  Window IDs, boot times and `savedAt` are not compared. `[unit]`

  - Evidence: applyingTheNewestBackupBringsBackWhatWasThere, Tests/StageKeeperTests/01-04-epic-loading-named-layouts-3-LayoutLoaderTests.swift:228 (independent) — red: Expectation failed: try F.readSettings() == F.originalSettings() at :244 with mutation of Sources/StageKeeper/Loading.swift:154: the backup holds default settings instead of the current ones

- After loads at four different times, the backups left are exactly those of loads 2, 3 and 4. `[unit]`
  - Evidence: afterFourLoadsTheBackupsOfLoadsTwoToFourAreLeft, Tests/StageKeeperTests/01-04-epic-loading-named-layouts-3-LayoutLoaderTests.swift:255 (independent) — red: Expectation failed: (names.count → 4) == 3 at :263 with mutation of Sources/StageKeeper/NamedLayouts.swift:230: four backups kept
- Loaded bookmarks have `bootTime == .distantPast`. On a temporary root, inside `Desktops.acting(as:)`, `Pins.resolve` with no matching window keeps them. Control: a bookmark with this boot's time and no window is dropped. `[unit]`
  - Evidence: loadedBookmarksHaveNoBootTimeAndAreKeptWithNoWindow, Tests/StageKeeperTests/01-04-epic-loading-named-layouts-3-LayoutLoaderTests.swift:279 (independent) — red: Expectation failed: loaded.allSatisfy { $0.bootTime == .distantPast } at :287 with mutation of Sources/StageKeeper/Loading.swift:142: loaded bookmarks take this boot's time
  - Evidence: aBookmarkFromThisBootWithNoWindowIsDropped, Tests/StageKeeperTests/01-04-epic-loading-named-layouts-3-LayoutLoaderTests.swift:304 [control] (independent) — red: Expectation failed: try F.readState().pins ?? [] == [] at :313 with mutation of Sources/StageKeeper/Pins.swift:49: a bookmark from this boot with no window is kept (`if false`)
- `DockApps.prune(keeping:)` runs before `DockApps.sync()`, with the Dock folder at a temporary path. The set kept is the labelled stage IDs in every desktop's working file after the load. The fixture has labelled stages on two desktops (labels are unique across desktops) and an old app "Work" for an ID the new layout gives to no stage, while the layout has a new "Work" with another ID. Afterwards:
  - the folder holds exactly one app per kept ID, by name;
  - "Work.app" carries the new ID.

  Control: sync without prune leaves the old ID and fails. The test runs `NSWorkspace.setIcon` on temporary files. `[unit]`

  - Evidence: theFolderHoldsExactlyOneAppPerKeptIDAndWorkCarriesTheNewID, Tests/StageKeeperTests/01-04-epic-loading-named-layouts-3-DockAppsPruneTests.swift:101; theNewWorkStageDoesNotTakeOverTheOldWorkBundle, Tests/StageKeeperTests/01-04-epic-loading-named-layouts-3-DockAppsPruneTests.swift:117 (independent) — red: Expectation failed: (apps → ["Notes.app": …, "Home.app": …, "Work.app": …, "Archive.app": Optional(C0000000-… (runner text continues) at :106 with mutation of Sources/StageKeeper/DockApps.swift:40: prune skips the apps of stages with no colour
  - Evidence: theFolderHoldsExactlyOneAppPerKeptIDAndWorkCarriesTheNewID, Tests/StageKeeperTests/01-04-epic-loading-named-layouts-3-DockAppsPruneTests.swift:101 [control] (independent) — red: Expectation failed: (apps → ["Notes.app": …, "Archive.app": Optional(C0000000-3333-0000-0000-000000000002), … (runner text continues) at :106 with mutation of Sources/StageKeeper/DockApps.swift:40: prune removes nothing, so only sync runs

- `AgentState.update(_:)` reads, changes and writes `state.json` under one lock. `Pins`, `Wallpaper.apply` and the loader all use it. Two concurrent updates, one to `pins` and one to `originalWallpapers`, both land. Control: plain read-modify-write loses one and fails. `[unit]`
  - Evidence: anUpdateKeepsTheFieldsItDoesNotChange, Tests/StageKeeperTests/01-04-epic-loading-named-layouts-3-AgentStateUpdateTests.swift:66 (independent); resolveDoesNotWriteOverBookmarksLoadedMeanwhile, Tests/StageKeeperTests/01-04-epic-loading-named-layouts-3-PinsUnderLockTests.swift:16 (audit round 1); callers read in the code: every read-modify-write of `state.json` runs inside `AgentState.update`: `Pins.resolve`, `pin`, `unpin` and `unpin(at:)` (Sources/StageKeeper/Pins.swift:35-91), `Wallpaper.apply` (Sources/StageKeeper/Colours.swift:97), `LayoutLoader.applyFiles` (Sources/StageKeeper/Loading.swift:145) and `LayoutStore.migrateManualSaves` (Sources/StageKeeper/Layout.swift:278) — red: Expectation failed: (state.originalWallpapers → nil) == (F.originalWallpapers → ["1@11111111-3333-0000-0000-00000000000A": "file:///Users/example/Pictures/Beach.jpg", … (runner text continues) at :76 with mutation of Sources/StageKeeper/MenuBar.swift:29: the update starts from an empty state instead of the file; the Pins test: Expectation failed: (state.pins → []) == ([loaded] → [stagekeeper.Pin(bundleID: "com.example.Photos", … (runner text continues) at :46 with mutation of Sources/StageKeeper/Pins.swift:37: `resolve` reads the bookmarks before the update, outside its lock
  - Evidence: twoConcurrentUpdatesBothLand, Tests/StageKeeperTests/01-04-epic-loading-named-layouts-3-AgentStateUpdateTests.swift:37 [control] (independent) — red: Expectation failed: (state.originalWallpapers → nil) == (wallpapers → ["1@11111111-3333-0000-0000-00000000000A": "file:///Users/example/Pictures/Beach.jpg"]) at :60 with Sources/StageKeeper/MenuBar.swift:28 undone (the lock)

### Loader file steps
**Task**: 3.1  
**Description**: `load(name:)`, `applyFiles`, backups and rotation, bookmark boot time, `AgentState.update`.  
**Status**: Complete

### Dock apps
**Task**: 3.2  
**Description**: `DockApps.prune`, called before `sync`.  
**Status**: Complete

---

## Load report
**Story**: 4  
**Status**: Complete  
**Blocked by**: Story 1, Story 2  
**Started**: cpm-next 0.27.0 (2026-12-11)  
**Test run**: 1 (0 full, 1 targeted) — targeted — swift test --filter 'LoadReportStory4Tests|RestorePlanStory2Tests|RestorePlanUnidentifiedStory2Tests|ClosedStageStory3Tests': 31 passed, 0 failed in 2s — tree 6617d30103825bcc8eed44929d5b4e4656a58512 — Sources/StageKeeper/Restore.swift → LoadReportStory4Tests, RestorePlanStory2Tests, RestorePlanUnidentifiedStory2Tests, ClosedStageStory3Tests; Tests/StageKeeperTests/01-04-epic-loading-named-layouts-4-LoadReportTests.swift → LoadReportStory4Tests  
**Audit**: pass (2026-12-11)  
**Satisfies**: FR10  
**Amended**: no-windows bucket, second fixture, desktop numbers as input (2026-12-08) — cited: docs/reviews/01-review-named-layouts-epics.md

**Acceptance Criteria**:

- `LoadReport.make(plan:restores:numbers:)` is pure. Its buckets are:
  - fully matched;
  - partly matched;
  - no windows found (not closed);
  - closed;
  - pending;
  - skipped.

  Fixture 1 has one stage of each. It counts 1 in each bucket, names the missing windows, and the counts add up to the 6 stages. Fixture 2 has 2 full, 0 partly, 1 no windows, 0 closed, 2 pending and 1 skipped. It gives exactly those counts. `[unit]`
  - Evidence: fixtureOneCountsOneStageInEachBucket, Tests/StageKeeperTests/01-04-epic-loading-named-layouts-4-LoadReportTests.swift:77; fixtureOneNamesTheMissingWindows, Tests/StageKeeperTests/01-04-epic-loading-named-layouts-4-LoadReportTests.swift:88; fixtureTwoGivesExactlyItsCounts, Tests/StageKeeperTests/01-04-epic-loading-named-layouts-4-LoadReportTests.swift:92 — red: Expectation failed: (report.full → 2) == 1 at :79 with mutation of Sources/StageKeeper/Restore.swift:26: a stage with any window found counts as fully matched (`found.count == stage.windows.count` → `!found.isEmpty`)

- `LoadReport.summary` names each non-zero bucket and no zero bucket. It names pending desktops by the numbers passed in ("Desktop 3 is set up when you go there"). `[unit]`
  - Evidence: summaryNamesEachNonZeroBucketAndNoZeroBucket, Tests/StageKeeperTests/01-04-epic-loading-named-layouts-4-LoadReportTests.swift:101; summaryNamesEveryBucketOfFixtureOne, Tests/StageKeeperTests/01-04-epic-loading-named-layouts-4-LoadReportTests.swift:111; summaryNamesPendingDesktopsByTheNumbersPassedIn, Tests/StageKeeperTests/01-04-epic-loading-named-layouts-4-LoadReportTests.swift:121 — red: Expectation failed: (summary → "Loaded the layout “Work”: 2 stages set up with every window; 1 stage with no windows found; …").contains("2 stages pending") at :105 with mutation of Sources/StageKeeper/Restore.swift:107: the pending bucket is left out of the summary (`pending > 0` → `pending > 99`)
  - Evidence: summaryNamesEachNonZeroBucketAndNoZeroBucket, Tests/StageKeeperTests/01-04-epic-loading-named-layouts-4-LoadReportTests.swift:107 [control] — red: Expectation failed: !((summary → "… 0 stages set up with some windows missing; …").contains("some windows missing")) at :107 with mutation of Sources/StageKeeper/Restore.swift:104: the partly-matched bucket is named when empty (`partly > 0` → `partly >= 0`)

### Report
**Task**: 4.1  
**Description**: Replace `RestoreReport`'s any-window count with per-stage buckets.  
**Status**: Complete

---

## Loads in the menu-bar app
**Story**: 5  
**Status**: Pending  
**Blocked by**: Story 1, Story 2, Story 3, Story 4  
**Satisfies**: FR6, FR7, FR8, FR11, FR17  
**Effort**: high  
**Amended**: only the active desktop restored — user decision (2026-12-08); fresh save first, runner with injected steps, URL encoding and running check, busy handling, pending removed after success and applied at start, FR11 folded in (2026-12-08) — cited: docs/reviews/01-review-named-layouts-epics.md

**Acceptance Criteria**:

- `LoadRunner.run(steps:)` runs the load steps in this order:
  1. Set `busy` and the load-running block.
  2. Save each desktop showing with `Actions.save(automatic: true)`, as that desktop.
  3. `LayoutLoader.load`.
  4. `PendingLoadStore.replace`.
  5. `Restorer.run` for the active desktop.
  6. Prune and sync the Dock apps, and rewrite `stages.json`.
  7. Read the settings again and register the hotkeys again.
  8. Post the report.
  9. Clear the block and `busy`.

  With injected steps, the test checks the order. For each step made to throw, it checks that the block and `busy` are cleared and that no later step ran. `[unit]`

- `stagekeeper layout load "<name>" [--wait N]` checks whether the menu-bar app is running, through `stages.json`'s `agentPid` and `AgentCheck.isAgent`. If it is, the command opens `stagekeeper://load?name=<percent-encoded>&wait=N` and prints that the menu-bar app is loading and the report will be a notification. Otherwise it runs the load itself and prints the report. Either way, it first prints what will be replaced. `LoadURL.make` and `LoadURL.parse` round-trip the names "A/B", "a b?#" and "Work". `[unit]`
- A load asked for while `busy` is refused with a notification: "StageKeeper is busy; try again when it has finished". `[manual]`
- At start-up, and when a desktop becomes active, the menu-bar app checks `PendingLoadStore` for that desktop. If there is an entry, it runs `Restorer.run(layout:desktop:)` with the pending-load block set, and removes the entry only after the run finishes. `[manual]`
- In the running app, loading a layout saved earlier does all of these:
  - sets up the stages of the desktop showing;
  - shows the layout's labels in the menu;
  - shows the loaded current stage's label and colour dot in the menu-bar title;
  - gives the wallpaper that colour;
  - writes the report to the log. `[manual]`
- In the running app, with a second desktop holding a pending load, switching to it sets up its stages and removes its entry from `pending-loads.json`. With two displays, the other display's desktop is set up when it becomes active. `[manual]`

### Load runner and URL
**Task**: 5.1  
**Description**: `LoadRunner` in `MenuBarController`, the `stagekeeper://load` handler, and the CLI hand-off.  
**Status**: Pending

### Pending loads
**Task**: 5.2  
**Description**: Apply pending loads at start and on desktop change.  
**Status**: Pending

---
