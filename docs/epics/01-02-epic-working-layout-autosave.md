# Working Layout Saved Automatically

**Source spec**: docs/specifications/01-spec-named-layouts.md  
**Date**: 2026-12-08  
**Status**: Complete  
**Blocked by**: Epic 01-01

## Manual save and Restore as a checkpoint
**Story**: 1  
**Status**: Complete  
**Blocked by**: —  
**Satisfies**: FR2, FR14  
**Effort**: high  
**Independent tests**: Tests/StageKeeperTests/01-02-epic-working-layout-autosave-1-ManualCheckpointTests.swift b0482ea0ca99 (2026-12-08)  
**Started**: cpm-next 0.26.0 (2026-12-08)  
**Test run**: 2 (0 full, 2 targeted) — targeted — swift test --filter 'ManualCheckpointStory1Tests|MovableFileRootStory1Tests|FilesWrittenInOnePieceStory2Tests|ClosedStageStory3Tests|MatchedWithWindowsStory3Tests|SettingsReloadStory4Tests|NumberedTests|StagesFileStory2Tests': 75 passed, 0 failed in 7s — tree f6b82db469191026d3cb7afcec4bd98035233ad1 — — Sources/StageKeeper/Layout.swift → deferred full run; Sources/StageKeeper/Settings.swift → deferred full run; Sources/StageKeeper/Restore.swift → deferred full run; Sources/StageKeeper/MenuBar.swift → deferred full run; Sources/StageKeeper/Radial.swift → deferred full run; Sources/StageKeeper/main.swift → deferred full run; Tests/StageKeeperTests/01-02-epic-working-layout-autosave-1-ManualCheckpointTests.swift → ManualCheckpointStory1Tests  
**Audit**: pass (2026-12-08)
**Amended**: loadAll excludes `.saved.json`; every caller's write kind; identity edits reach the manual save; migration named; restore handed to the menu-bar app (2026-12-08) — cited: docs/reviews/01-review-named-layouts-epics.md  
**Amended**: `stagekeeper restore` hands the restore to the running app through a request file, not a `stagekeeper://restore` link, and the app ignores that link (2026-12-16) — cited: user decision, docs/quick/01-quick-requests-without-links.md

**Acceptance Criteria**:

- `LayoutStore.write(_:kind:)` takes `.working` or `.manual`. The fixture has both `<d>.json` and `<d>.saved.json` already present with different content.
  - A `.working` write changes only `<d>.json`. Control: `.saved.json` and `.previous.json` are byte-for-byte unchanged, and the same write as `.manual` changes both.
  - A `.manual` write makes `.previous.json` equal to the old `.saved.json` bytes, and `.saved.json` and `<d>.json` equal to the new layout.
  - A `.manual` write with no earlier `.saved.json` writes no `.previous.json`.
  - Every write goes through `AtomicFile.write`. `[unit]`
  - Evidence: aWorkingWriteChangesOnlyTheWorkingFile, Tests/StageKeeperTests/01-02-epic-working-layout-autosave-1-ManualCheckpointTests.swift:119; aManualWriteKeepsTheOldManualSaveAsPreviousAndWritesBoth, Tests/StageKeeperTests/01-02-epic-working-layout-autosave-1-ManualCheckpointTests.swift:148; aManualWriteWithNoEarlierManualSaveWritesNoPrevious, Tests/StageKeeperTests/01-02-epic-working-layout-autosave-1-ManualCheckpointTests.swift:161; aManualWriteReplacesEachFileByRenameAndLeavesNoTemporaryFile, Tests/StageKeeperTests/01-02-epic-working-layout-autosave-1-ManualCheckpointTests.swift:180; aWorkingWriteReplacesTheWorkingFileByRenameAndLeavesNoTemporaryFile, Tests/StageKeeperTests/01-02-epic-working-layout-autosave-1-ManualCheckpointTests.swift:204; aManualWriteInAReadOnlyFolderThrowsAndChangesNoFile, Tests/StageKeeperTests/01-02-epic-working-layout-autosave-1-ManualCheckpointTests.swift:224 — red: Expectation failed: try Self.bytes(f.manual) == f.oldManual with mutation of Sources/StageKeeper/Layout.swift:204: `if kind == .manual` made `if true`, so a working write also writes the manual and previous saves
  - Evidence: controlTheSameWriteAsManualChangesTheManualAndPreviousFiles, Tests/StageKeeperTests/01-02-epic-working-layout-autosave-1-ManualCheckpointTests.swift:135 [control] — red: Expectation failed: try Self.bytes(f.manual) != f.oldManual with lines undone in Sources/StageKeeper/Layout.swift:206-209 (the previous-save copy and the manual-save write)
- `LayoutStore.loadAll()` on a root holding `X.json`, `X.saved.json`, `X.previous.json` and `Y.json` returns exactly two layouts, for desktops "X" and "Y". Control: today's filter, which drops only `.previous.json`, returns three and fails. `[unit]`
  - Evidence: loadAllReturnsOneLayoutPerDesktopAndSkipsManualAndPreviousFiles, Tests/StageKeeperTests/01-02-epic-working-layout-autosave-1-ManualCheckpointTests.swift:245 — red: Expectation failed: (layouts.count → 4) == 2 with lines undone in Sources/StageKeeper/Layout.swift:177-178 (both suffix filters)
  - Evidence: loadAllReturnsOneLayoutPerDesktopAndSkipsManualAndPreviousFiles, Tests/StageKeeperTests/01-02-epic-working-layout-autosave-1-ManualCheckpointTests.swift:245 [control] — red: Expectation failed: (layouts.count → 3) == 2 with lines undone in Sources/StageKeeper/Layout.swift:178 (the `.saved.json` filter, leaving today's filter)
- `LayoutStore.loadManual(_ desktop:)` returns `<d>.saved.json`'s content, not `<d>.json`'s, for a fixture where the two differ. When there is no manual save, it throws an error that names `<d>.saved.json` and says to use **Save Layout** first. `[unit]`
  - Evidence: loadManualReturnsTheManualSaveNotTheWorkingLayout, Tests/StageKeeperTests/01-02-epic-working-layout-autosave-1-ManualCheckpointTests.swift:283; loadManualWithNoManualSaveThrowsNamingTheFileAndSaveLayout, Tests/StageKeeperTests/01-02-epic-working-layout-autosave-1-ManualCheckpointTests.swift:300 — red: Expectation failed: (loaded.stages → [… label: Optional("Working") …]) == (manualLayout.stages → [… label: Optional("Manual") …]) with mutation of Sources/StageKeeper/Layout.swift:185: `loadManual` reads `Paths.layout(for:)`
- `LayoutStore.writeKind(automatic:)` returns `.working` for `true` and `.manual` for `false`. `[unit]`
  - Evidence: writeKindIsWorkingForAutomaticAndManualOtherwise, Tests/StageKeeperTests/01-02-epic-working-layout-autosave-1-ManualCheckpointTests.swift:321 — red: Expectation failed: (LayoutStore.writeKind(automatic: true) → .manual) == .working with mutation of Sources/StageKeeper/Layout.swift:198: always `.manual`
- The other callers write `.working`: `editCurrent`, `labelCurrent`, `colourCurrent`, `moveWindow`, `Restorer`, `Settings.setLabel` and `setColour`. `stagekeeper save`, the **Save Layout** menu item and the radial menu's Save action (`Radial.swift`) call `Actions.save(automatic: false)`. `[manual]`
  - Evidence: read in the code: `.working` writes at Sources/StageKeeper/Layout.swift:425 (`editCurrent`, which `colourCurrent` and `labelCurrent` use), Sources/StageKeeper/Layout.swift:455 (`labelCurrent` taking another stage's label), Sources/StageKeeper/Layout.swift:710 (`moveWindow`), Sources/StageKeeper/Restore.swift:41 (`Restorer`), Sources/StageKeeper/Settings.swift:251 (`setLabel`) and :262 (`setColour`), with `save(automatic: true)` before each edit at Sources/StageKeeper/Layout.swift:419, :442, :695; `save(automatic: false)` at Sources/StageKeeper/main.swift:43, Sources/StageKeeper/MenuBar.swift:559 and Sources/StageKeeper/Radial.swift:176; `grep -n "keepPrevious" Sources/` finds only the 01-01 tests' wrapper — red: n/a — static
- A label, colour, forget or delete change is also applied to the stage with the same ID in `<d>.saved.json`, without changing `.previous.json`. This uses the pure step `LayoutStore.applyingIdentity(_ change:to:)`. After forgetting stage A and relabelling stage B, a Restore from the manual save brings back neither A nor B's old label. Control: a manual save left as it was still holds A. `[unit]`
  - Evidence: applyingALabelChangesOnlyThatStagesLabel, Tests/StageKeeperTests/01-02-epic-working-layout-autosave-1-ManualCheckpointTests.swift:346; applyingAColourChangesOnlyThatStagesColour, Tests/StageKeeperTests/01-02-epic-working-layout-autosave-1-ManualCheckpointTests.swift:360; applyingAForgetRemovesOnlyThatStage, Tests/StageKeeperTests/01-02-epic-working-layout-autosave-1-ManualCheckpointTests.swift:374; applyingADeleteRemovesThatStageAndKeepsTheOthersIdentities, Tests/StageKeeperTests/01-02-epic-working-layout-autosave-1-ManualCheckpointTests.swift:385; applyingAChangeForAnIDNotInTheLayoutChangesNothing, Tests/StageKeeperTests/01-02-epic-working-layout-autosave-1-ManualCheckpointTests.swift:399; aColourChangeReachesTheManualSaveWithoutChangingPrevious, Tests/StageKeeperTests/01-02-epic-working-layout-autosave-1-ManualCheckpointTests.swift:444 — red: Expectation failed: (Self.stage(Self.idA, in: after) → SavedStage(… label: Optional("Alpha") …)) == nil with mutation of Sources/StageKeeper/Layout.swift:238-239: the forget and delete cases change nothing
  - Evidence: afterForgetAndRelabelTheManualSaveHoldsNeitherAnorBsOldLabel, Tests/StageKeeperTests/01-02-epic-working-layout-autosave-1-ManualCheckpointTests.swift:420 [control] — red: Expectation failed: (Self.stage(Self.idA, in: restored) → SavedStage(… label: Optional("Alpha") …)) == nil with lines undone in Sources/StageKeeper/Layout.swift:508 (the `applyToManual` call in `Actions.remove`, leaving the manual save as it was)
- `LayoutStore.migrateManualSaves()` runs once at menu-bar app start. It records that it has run in `state.json`. For each desktop that has `<d>.json` and no `<d>.saved.json`, it copies the one to the other. The fixture has two such desktops and a third with its own `.saved.json`. The first two get copies; the third is unchanged. A second run, after `<d>.json` is changed, leaves the copies as they were. Control: a migration with no run marker re-copies and fails. `[unit]`
  - Evidence: migrationCopiesWorkingFilesWithNoManualSaveAndLeavesTheThird, Tests/StageKeeperTests/01-02-epic-working-layout-autosave-1-ManualCheckpointTests.swift:471; aSecondRunAfterTheWorkingFileChangesLeavesTheCopies, Tests/StageKeeperTests/01-02-epic-working-layout-autosave-1-ManualCheckpointTests.swift:487; controlWithNoRunMarkerTheLaterRunCopiesAgain, Tests/StageKeeperTests/01-02-epic-working-layout-autosave-1-ManualCheckpointTests.swift:519 — red: Expectation failed: try Self.bytes(Self.manual(roots, "M1")) == old.m1 with mutation of Sources/StageKeeper/Layout.swift:264: the copy writes the working file's bytes reversed
  - Evidence: aRecordedRunCopiesNothingOnALaterRun, Tests/StageKeeperTests/01-02-epic-working-layout-autosave-1-ManualCheckpointTests.swift:504 [control] — red: Expectation failed: !(Self.fm.fileExists(atPath: m4Manual.path → ".../Desktops/M4.saved.json") → true) with lines undone in Sources/StageKeeper/Layout.swift:258 (the `manualSavesMigrated` guard)
- When the menu-bar app is running, `stagekeeper restore` hands the restore to it (`stagekeeper://restore`), as `layout load` does in 01-04 Story 5, so the automatic save is blocked during its wait. `[manual]`
  - Evidence (user, 2026-12-08): with this build installed and the app running, `stagekeeper restore` printed its message and returned at once, and the app did the restore, which took several seconds; the app's log has "Rebuilt 10 stages from the save." at 12:32:43 — red: n/a — user

### Write kinds and migration
**Task**: 1.1  
**Description**: Add the write kinds, `loadManual`, the `loadAll` filter, identity edits on the manual save, and the one-time migration; point every caller at its kind.  
**Status**: Complete

---

## Automatic saves keep stages with a label or colour, and real frames
**Story**: 2  
**Status**: Complete  
**Blocked by**: —  
**Satisfies**: FR15, FR16, FR3  
**Effort**: high  
**Independent tests**: Tests/StageKeeperTests/01-02-epic-working-layout-autosave-2-KeptStagesAndFramesTests.swift 4eb89a6241ea (2026-12-08)  
**Started**: cpm-next 0.26.0 (2026-12-08)  
**Test run**: 1 (0 full, 1 targeted) — targeted — swift test --filter 'KeptStagesAndFramesStory2Tests|ManualCheckpointStory1Tests|ClosedStageStory3Tests|MatchedWithWindowsStory3Tests|MovableFileRootStory1Tests|NumberedTests': 61 passed, 0 failed in 8s — tree 68b2d1028ebff0773c73a09fec10dbf0f428d401 — — Sources/StageKeeper/Layout.swift → deferred full run; Tests/StageKeeperTests/01-02-epic-working-layout-autosave-2-KeptStagesAndFramesTests.swift → KeptStagesAndFramesStory2Tests  
**Audit**: pass (2026-12-08), 1 findings fixed
**Signal**: red-text-misquoted — three recorded reds gave failure text in the lead's shorthand, not as the runner printed it (criterion 3's control and both criterion 4 reds; docs/epics/01-02-epic-working-layout-autosave.md, do step 4 red pass, audit round 1) — promoted 2026-12-16
**Amended**: accounting and repeat criteria; dropped stage in the same fixture; hidden windows' frames from the engine (2026-12-08) — cited: docs/reviews/01-review-named-layouts-epics.md

**Acceptance Criteria**:

- `Actions.keptStages(previous:matched:)` uses one fixture of unmatched previous stages: one labelled, one coloured-only and one with neither. It keeps the first two, each with the same `id`, `label` and `color`, and each with `closed: true`. It drops the third. Control: a step that keeps only labelled stages loses the coloured-only stage and fails. `[unit]`
  - Evidence: keepsTheLabelledAndColouredOnlyStagesClosedAndDropsTheThird, Tests/StageKeeperTests/01-02-epic-working-layout-autosave-2-KeptStagesAndFramesTests.swift:44 — red: Expectation failed: (labelled.closed → nil) == true with lines undone in Sources/StageKeeper/Layout.swift:380 (`stage.closed = true`)
  - Evidence: keepsTheLabelledAndColouredOnlyStagesClosedAndDropsTheThird, Tests/StageKeeperTests/01-02-epic-working-layout-autosave-2-KeptStagesAndFramesTests.swift:44 [control] — red: Expectation failed: (kept.count → 1) == 2 with mutation of Sources/StageKeeper/Layout.swift:376: the filter keeps only stages with a label
- Two previous coloured-only stages with the same colour and the same window apps and titles are both kept, each with its own `id`. Control: keying kept stages on colour fails it. `[unit]`
  - Evidence: twoColouredOnlyStagesAlikeInEverythingButIDAreBothKept, Tests/StageKeeperTests/01-02-epic-working-layout-autosave-2-KeptStagesAndFramesTests.swift:70; twoLabelledStagesAlikeInEverythingButIDAreBothKept, Tests/StageKeeperTests/01-02-epic-working-layout-autosave-2-KeptStagesAndFramesTests.swift:91 — red: Expectation failed: (kept.count → 1) == 2 with mutation of Sources/StageKeeper/Layout.swift:376: only the first kept stage is returned (`.prefix(1)`)
  - Evidence: twoColouredOnlyStagesAlikeInEverythingButIDAreBothKept, Tests/StageKeeperTests/01-02-epic-working-layout-autosave-2-KeptStagesAndFramesTests.swift:70 [control] — red: Expectation failed: (kept.filter { $0.id == b.id }.count → 0) == 1 with mutation of Sources/StageKeeper/Layout.swift:376: a second filter keeps only the first stage with each colour
- For N previous stages, the step accounts for every one: kept plus dropped plus matched equals N. A matched stage is never also kept. Control: a step that ignores `matched` keeps a matched stage twice and fails. `[unit]`
  - Evidence: everyPreviousStageIsKeptDroppedOrMatched(mask:), Tests/StageKeeperTests/01-02-epic-working-layout-autosave-2-KeptStagesAndFramesTests.swift:130 — red: Expectation failed: (copies → 1) == 0 with mutation of Sources/StageKeeper/Layout.swift:376: `isIdentified` dropped from the filter, so a stage with neither label nor colour is kept
  - Evidence: withEveryIdentifiedStageMatchedNothingIsKept, Tests/StageKeeperTests/01-02-epic-working-layout-autosave-2-KeptStagesAndFramesTests.swift:158 [control] — red: Expectation failed: (kept → [stagekeeper.SavedStage(…), …]).isEmpty → false with mutation of Sources/StageKeeper/Layout.swift:376: the filter ignores `matched`
- Feeding the step's output back in as `previous`, with no live stages, gives the same stages and IDs. This is what repeated automatic saves do. Control: a step that gives a kept stage a new UUID on each run fails. `[unit]`
  - Evidence: feedingTheOutputBackInGivesTheSameStagesAndIDs, Tests/StageKeeperTests/01-02-epic-working-layout-autosave-2-KeptStagesAndFramesTests.swift:169; feedingBackKeptStagesAfterAMatchedRunGivesTheSameStages, Tests/StageKeeperTests/01-02-epic-working-layout-autosave-2-KeptStagesAndFramesTests.swift:184 — red: Expectation failed: (next → [stagekeeper.SavedStage(… closed: nil), …]) == (first → [stagekeeper.SavedStage(… closed: Optional(true)), …]) at Tests/StageKeeperTests/01-02-epic-working-layout-autosave-2-KeptStagesAndFramesTests.swift:176 with mutation of Sources/StageKeeper/Layout.swift:380: `closed` flips on each run (`stage.closed == true ? nil : true`)
  - Evidence: feedingTheOutputBackInGivesTheSameStagesAndIDs, Tests/StageKeeperTests/01-02-epic-working-layout-autosave-2-KeptStagesAndFramesTests.swift:169 [control] — red: Expectation failed: (next.map(\.id) → [Optional(F2AA8DBA-24BF-4EFC-A05A-10A976AC2543), …]) == (first.map(\.id) → […]) at Tests/StageKeeperTests/01-02-epic-working-layout-autosave-2-KeptStagesAndFramesTests.swift:177 with mutation of Sources/StageKeeper/Layout.swift:379: each kept stage gets `stage.id = UUID()`
- `Actions.save` takes each hidden window's frame from `Engine.hiddenFrames()`, not from Accessibility, which reports the hiding corner. This uses the pure step `Actions.savedFrame(of:live:hidden:)`. For a window in the hidden map it returns the map's frame; otherwise it returns the live frame. Control: returning the live frame for a hidden window fails. `[unit]`
  - Evidence: aWindowNotInTheHiddenMapGetsItsLiveFrame, Tests/StageKeeperTests/01-02-epic-working-layout-autosave-2-KeptStagesAndFramesTests.swift:217; aHiddenWindowGetsTheHiddenMapsFrame, Tests/StageKeeperTests/01-02-epic-working-layout-autosave-2-KeptStagesAndFramesTests.swift:203; `Actions.save` reads `Engine.hiddenFrames()` at Sources/StageKeeper/Layout.swift:338 and saves `savedFrame(of:live:hidden:)` at Sources/StageKeeper/Layout.swift:351 (read in the code) — red: Expectation failed: (Actions.savedFrame(of: 7, live: live, hidden: hidden) → (0.0, 0.0, 0.0, 0.0)) == (live → (300.0, 200.0, 900.0, 700.0)) with mutation of Sources/StageKeeper/Layout.swift:366: `hidden[id] ?? .zero`
  - Evidence: aHiddenWindowGetsTheHiddenMapsFrame, Tests/StageKeeperTests/01-02-epic-working-layout-autosave-2-KeptStagesAndFramesTests.swift:203 [control] — red: Expectation failed: (Actions.savedFrame(of: 42, live: Self.cornerFrame, hidden: hidden) → (2559.0, 1439.0, 1200.0, 800.0)) == (Self.realFrame → (120.0, 80.0, 1200.0, 800.0)) with mutation of Sources/StageKeeper/Layout.swift:366: returns `live`

### Kept stages and frames
**Task**: 2.1  
**Description**: Extend the step from 01-01 Story 3 to coloured stages; add `savedFrame`.  
**Status**: Complete

---

## Save decision
**Story**: 3  
**Status**: Complete  
**Blocked by**: —  
**Satisfies**: FR1, NFR1  
**Effort**: high  
**Started**: cpm-next 0.26.0 (2026-12-08)  
**Test run**: 3 (0 full, 3 targeted) — targeted — swift test --filter 'SaveDecisionStory3Tests|FrameKeeperTests': 21 passed, 0 failed in 7s — tree bd54d8314e3380d6f7ebdf6c7ebb7a75ab5219dc — — Sources/StageKeeper/AutoSave.swift → SaveDecisionStory3Tests; Sources/StageKeeper/SleepWake.swift → FrameKeeperTests; Tests/StageKeeperTests/01-02-epic-working-layout-autosave-3-SaveDecisionTests.swift → SaveDecisionStory3Tests  
**Audit**: pass (2026-12-08), 1 findings fixed
**Signal**: failed-action-not-retried — the decider marked a change saved when it asked for the save, so a save that threw was never asked for again (Sources/StageKeeper/AutoSave.swift `Decider.tick`, audit round 1)
**Amended**: first fingerprint is a baseline; start-up grace; blocked changes saved later; event times as inputs; missing-windows block redefined; label criterion replaced (2026-12-08) — cited: docs/reviews/01-review-named-layouts-epics.md

**Acceptance Criteria**:

- `AutoSave.Fingerprint` holds a desktop's stage window IDs, in order, and the frames of its current stage's windows. `AutoSave.fingerprint(desktop:server:)` is a pure function of a `DesktopState` and a window-server list.
  - Moving a current-stage window changes the fingerprint.
  - Moving a window between stages changes it.
  - Moving a hidden window does not. `[unit]`
  - Evidence: movingACurrentStageWindowChangesTheFingerprint, Tests/StageKeeperTests/01-02-epic-working-layout-autosave-3-SaveDecisionTests.swift:44; movingAWindowBetweenStagesChangesTheFingerprint, Tests/StageKeeperTests/01-02-epic-working-layout-autosave-3-SaveDecisionTests.swift:53; movingAHiddenWindowLeavesTheFingerprint, Tests/StageKeeperTests/01-02-epic-working-layout-autosave-3-SaveDecisionTests.swift:60 — red: Expectation failed: (before → Fingerprint(stages: [[1, 2], [3]], frames: [:])) != (after → Fingerprint(stages: [[1, 2], [3]], frames: [:])) with mutation of Sources/StageKeeper/AutoSave.swift:19: the current stage's frames are not recorded
- `AutoSave.Decider.tick(desktop:fingerprint:inputs:now:)` handles timing like this:
  - The first fingerprint seen for a desktop is its baseline and gives no save.
  - After a change, it gives no save at 4.9 s and `save` at the first tick at or after 5 s, and only once per change.
  - Two desktops that change at the same time each get their own save. Control: a decider with one shared timer gives only one save and fails. `[unit]`
  - Evidence: theFirstFingerprintIsABaselineAndGivesNoSave, Tests/StageKeeperTests/01-02-epic-working-layout-autosave-3-SaveDecisionTests.swift:71; aChangeIsSavedAtTheFirstTickAtOrAfterFiveSecondsAndOnlyOnce, Tests/StageKeeperTests/01-02-epic-working-layout-autosave-3-SaveDecisionTests.swift:77; aSaveThatIsNotReportedIsAskedForAgainAfterFiveSeconds, Tests/StageKeeperTests/01-02-epic-working-layout-autosave-3-SaveDecisionTests.swift:91; aChangeAfterTheSaveWasAskedForStaysPending, Tests/StageKeeperTests/01-02-epic-working-layout-autosave-3-SaveDecisionTests.swift:100 — red: Expectation failed: (decider.tick(desktop: "A", fingerprint: Self.moved, inputs: Self.clear(), now: Self.at(1)) → .save) == .wait with mutation of Sources/StageKeeper/AutoSave.swift:101: the settle time is 0 s
  - Evidence: twoDesktopsThatChangeTogetherEachGetASave, Tests/StageKeeperTests/01-02-epic-working-layout-autosave-3-SaveDecisionTests.swift:109 [control] — red: Expectation failed: ([a, b] → [stagekeeper.AutoSave.Decision.save, stagekeeper.AutoSave.Decision.wait]) == ([.save, .save] → [stagekeeper.AutoSave.Decision.save, stagekeeper.AutoSave.Decision.save]) with mutation of Sources/StageKeeper/AutoSave.swift:85: every desktop shares one state (`let key = "shared"`)
- `inputs` carries times and states, not a computed flag:
  - when the menu-bar app started;
  - the last desktop switch, wake and unlock;
  - screen locked;
  - `SleepWake` waiting;
  - load running; restore running; pending load running;
  - pending load for this desktop;
  - the count of windows the read would see, and the count the last save of that desktop listed.

  Each condition alone, with the same fingerprints and times that otherwise give `save`, gives no save:

  - less than 60 s since the app started;
  - less than 5 s since a desktop switch;
  - less than 5 s since a wake;
  - less than 5 s since an unlock;
  - locked;
  - waiting;
  - load running;
  - restore running;
  - pending load running;
  - pending load for this desktop;
  - a window count under half the last save's, or zero when the last save had windows.

  A parameterised test covers each case, plus the 5 s boundary for each time (blocked at 4.9 s, allowed at 5 s). Control: the same inputs with no block give `save`. `[unit]`
  - Evidence: eachBlockAloneGivesNoSave(_:), Tests/StageKeeperTests/01-02-epic-working-layout-autosave-3-SaveDecisionTests.swift:163; eachTimeBlockEndsAtItsBoundary(_:), Tests/StageKeeperTests/01-02-epic-working-layout-autosave-3-SaveDecisionTests.swift:171 (the app start's boundary is 60 s, the others 5 s) — red: Expectation failed: (decider.tick(desktop: "A", fingerprint: Self.moved, inputs: block.inputs(now: now), now: now) → .save) == .wait, for block → fewWindows, noWindows and every other state block, with lines undone in Sources/StageKeeper/AutoSave.swift:52-53 (the state and window-count blocks)
  - Evidence: controlTheSameInputsWithNoBlockGiveSave, Tests/StageKeeperTests/01-02-epic-working-layout-autosave-3-SaveDecisionTests.swift:181 [control] — red: Expectation failed: (decider.tick(desktop: "A", fingerprint: Self.moved, inputs: Self.clear(), now: Self.at(100)) → .wait) == .save with mutation of Sources/StageKeeper/AutoSave.swift:59: the start grace is 60 000 s, so the inputs with no block are blocked

- A change seen while blocked is saved once nothing has blocked it for 5 s. In the test, a change at t=0 and a lock from t=1 to t=8 give `save` at t=13 and not before. Control: a decider that drops changes seen while blocked gives no save and fails. `[unit]`
  - Evidence: aChangeSeenWhileBlockedIsSavedFiveSecondsAfterTheBlockEnds, Tests/StageKeeperTests/01-02-epic-working-layout-autosave-3-SaveDecisionTests.swift:194 — red: Expectation failed: (0...12).allSatisfy { decisions[$0] == .wait } and Expectation failed: (decisions[13] → .wait) == .save with lines undone in Sources/StageKeeper/AutoSave.swift:102 (the 5 s wait after the last blocked tick)
  - Evidence: aChangeSeenWhileBlockedIsSavedFiveSecondsAfterTheBlockEnds, Tests/StageKeeperTests/01-02-epic-working-layout-autosave-3-SaveDecisionTests.swift:194 [control] — red: Expectation failed: (decisions[13] → .wait) == .save with mutation of Sources/StageKeeper/AutoSave.swift:97: a blocked tick drops the change (`state.changedAt = nil`)
- `Decider.saved(desktop:fingerprint:now:)`, called after any manual or immediate save, makes that fingerprint the baseline. Calling it after a change, before 5 s, gives no automatic save for that change. Control: without the call, the same sequence gives `save`. `[unit]`
  - Evidence: aManualSaveMakesItsFingerprintTheBaseline, Tests/StageKeeperTests/01-02-epic-working-layout-autosave-3-SaveDecisionTests.swift:211 — red: Expectation failed: (decider.tick(desktop: "A", fingerprint: Self.moved, inputs: Self.clear(), now: Self.at(6)) → .save) == .wait with lines undone in Sources/StageKeeper/AutoSave.swift:117 (`saved` clearing the change)
  - Evidence: controlWithoutTheSavedCallTheChangeIsSaved, Tests/StageKeeperTests/01-02-epic-working-layout-autosave-3-SaveDecisionTests.swift:219 [control] — red: Expectation failed: (decider.tick(desktop: "A", fingerprint: Self.moved, inputs: Self.clear(), now: Self.at(6)) → .wait) == .save with mutation of Sources/StageKeeper/AutoSave.swift:108: the save branch returns `.wait`

### Fingerprint and decider
**Task**: 3.1  
**Description**: Pure types in a new `AutoSave.swift`; the clock and inputs are passed in. Expose `SleepWake`'s locked and waiting states and a read of a desktop's engine state for Story 4.  
**Status**: Complete

---

## Automatic save in the menu-bar app
**Story**: 4  
**Status**: Complete  
**Blocked by**: Story 1, Story 2, Story 3  
**Started**: cpm-next 0.26.0 (2026-12-08)
**Probed**: `CGSessionCopyCurrentDictionary()` while the screen is unlocked → the dictionary is returned with no `CGSSessionScreenIsLocked` key, so `SleepWake.locked` reads false (swiftc script, run/probe4.swift); the same key reads true while the screen is locked → unprobed: a person; `com.apple.screenIsUnlocked`, `NSWorkspace.didWakeNotification` and `screensDidWakeNotification` arrive at the menu-bar app on unlock and wake → unprobed: a person (2026-12-08)
**Test run**: 2 (0 full, 2 targeted) — targeted — swift test --filter 'ShortReadStory4Tests|SaveDecisionStory3Tests|EmptyStagesStory5Tests|KeptStagesAndFramesStory2Tests|ClosedStageStory3Tests|ManualCheckpointStory1Tests|NumberedTests': 68 passed, 0 failed in 7s — tree 3f17911cb61c0ecb8525927e2d253fe08123488d — — Sources/StageKeeper/AutoSave.swift → SaveDecisionStory3Tests, ShortReadStory4Tests; Sources/StageKeeper/Layout.swift → deferred full run; Sources/StageKeeper/MenuBar.swift → deferred full run; Sources/StageKeeper/Settings.swift → deferred full run; Tests/StageKeeperTests/01-02-epic-working-layout-autosave-4-ShortReadTests.swift → ShortReadStory4Tests
**Audit**: pass (2026-12-08), 4 findings fixed
**Signal**: guard-fed-wrong-source — the half-or-none guard was fed the engine's window count, which does not drop when Accessibility misses windows, so it could not stop a save from a short read (Sources/StageKeeper/AutoSave.swift `AutoSaver.inputs`, audit round 1)
**Satisfies**: FR1  
**Amended**: off the main thread; lock check made able to fail (2026-12-08) — cited: docs/reviews/01-review-named-layouts-epics.md

**Acceptance Criteria**:

- On each 3-second tick, the menu-bar app works off the main thread, one tick at a time, and not while `busy`. For each desktop showing, run as that desktop (`Desktops.acting(as:)`), it:
  1. computes the fingerprint;
  2. feeds the decider;
  3. on `save`, calls `Actions.save(automatic: true)` and then `Decider.saved`.

  Labelling, colouring and manual saves also call `Decider.saved`. App start, desktop switches, wake and unlock are recorded as times. `[manual]`
  - Evidence (manual, 2026-12-08): read in the code — the 3 s timer calls `MenuBarController.autoSaveTick` (Sources/StageKeeper/MenuBar.swift), which returns while `busy` or a tick is running and runs `AutoSaver.tick` on a global queue; `AutoSaver.tick` (Sources/StageKeeper/AutoSave.swift) runs each desktop in `Desktops.showing()` inside `Desktops.acting(as:)`, computes the fingerprint, feeds the decider, and on `save` reads the windows, writes only when `AutoSave.mayWrite` passes on that read's count, calls `Actions.save(automatic: true, snapshot:, byTimer: true)` then `Decider.saved`; a menu restore waits for a tick under way; `Actions.save(automatic: false)`, `editCurrent` (label and colour), the label-move path, `setLabel` and `setColour` call `AutoSaver.noteSaved`, which calls `Decider.saved`; `start()` records the app start, and the space-change, wake and `com.apple.screenIsUnlocked` observers record their times — red: n/a — no test; read in the code

- In the running app, moving a window of the current stage and waiting 10 s changes `Desktops/<desktop>.json`, and leaves `.saved.json` unchanged. The log shows one automatic save. `[manual]`
  - Evidence (user, 2026-12-08): with this build installed (app started 13:40:15), the user moved a window of the current stage at 13:47 and left the Mac alone; the log has one line "13:47:57 Saved automatically: 13 stages, 32 windows.", `Desktops/main.json` changed and `Desktops/main.saved.json` stayed at 12:35:04 — red: n/a — user
- In the same session, after that check:
  1. Move a window.
  2. Lock the screen within 2 s.
  3. Unlock after 30 s.

  The log shows no automatic save while locked, and one save at least 5 s after the unlock. `[manual]`
  - Evidence (user, 2026-12-08): in the same session the user then moved a window, locked the screen (about 13:48:12, when Chrome released its wake lock) and unlocked it after about 30 s (13:48:50, the app's "Restarted the trackpad listener"); the log has no automatic save between those times and one, "13:48:57 Saved automatically: 13 stages, 32 windows.", 7 s after the unlock — red: n/a — user

### Wire the decider
**Task**: 4.1  
**Description**: Hook into `MenuBarController`'s timer and the desktop-change, wake and unlock observers; log each automatic save in one line.  
**Status**: Complete

---

## Coloured stages with no open windows in the menu
**Story**: 5
**Status**: Complete
**Blocked by**: Story 2
**Started**: cpm-next 0.26.0 (2026-12-08)
**Test run**: 2 (0 full, 2 targeted) — targeted — swift test --filter 'EmptyStagesStory5Tests|KeptStagesAndFramesStory2Tests|ClosedStageStory3Tests|ManualCheckpointStory1Tests|NumberedTests': 53 passed, 0 failed in 9s — tree 3d5f4250b9402f1616fb4baf62dcd84584ae3d89 — — Sources/StageKeeper/Layout.swift → deferred full run; Sources/StageKeeper/MenuBar.swift → deferred full run; Tests/StageKeeperTests/01-02-epic-working-layout-autosave-5-EmptyStagesTests.swift → EmptyStagesStory5Tests
**Satisfies**: FR15
**Amended**: added after review — user decision to show kept coloured-only stages (2026-12-08) — cited: docs/reviews/01-review-named-layouts-epics.md

**Acceptance Criteria**:
- `Actions.emptyStages(_ layouts:)` is pure and returns every saved stage with `closed: true` that has a label or a colour. Each comes with a title: its label, or else its window apps joined ("Mail, Safari"). The fixture has a closed labelled stage, a closed coloured-only stage, an unlabelled uncoloured stage and a stage with windows. It returns exactly the first two, with titles "Work" and "Mail, Safari". `[unit]`
  - Evidence: emptyStagesAreTheClosedStagesWithALabelOrColourTitledByLabelOrApps, Tests/StageKeeperTests/01-02-epic-working-layout-autosave-5-EmptyStagesTests.swift:19 — red: Expectation failed: (empty.map(\.title) → ["Work"]) == ["Work", "Mail, Safari"] with mutation of Sources/StageKeeper/Layout.swift:397: the filter keeps only closed stages with a label
- In the running app, the menu lists kept coloured-only stages with the labelled stages that have no open windows, each with a dot in its colour and "(no open windows)". Choosing one forgets it. **Move Front Window To** lists it too. `[manual]`
  - Evidence (user, 2026-12-08): with this build installed, a coloured, unlabelled stage with no open windows was listed in the menu by its apps with a colour dot and "(no open windows)", was listed under **Move Front Window To**, and could be forgotten, as the user reported — red: n/a — user

**Audit**: pass (2026-12-08), 1 findings fixed
**Signal**: stale-rule-not-carried — the story widened kept stages from labelled to labelled-or-coloured but `moveWindow(_:toEmptyStage:)` kept its own labelled-only prune, deleting a coloured-only stage left with no windows (Sources/StageKeeper/Layout.swift `Actions.moveWindow`, audit round 1)

### Menu entries
**Task**: 5.1
**Description**: Use `emptyStages` where `MenuBar.swift` lists labelled stages with no open windows; let `forget` and `moveWindow(_:toEmptyStage:)` accept a coloured-only stage.
**Status**: Complete

---
