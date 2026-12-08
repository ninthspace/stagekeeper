# Layout Storage Foundations

**Source spec**: docs/specifications/01-spec-named-layouts.md  
**Date**: 2026-12-08  
**Status**: Pending  
**Blocked by**: —

## Movable file root
**Story**: 1  
**Status**: Pending  
**Blocked by**: —  
**Satisfies**: FR13  
**Effort**: high  
**Independent tests**: due  
**Amended**: root made task-local, caches keyed by path, real-folder control and the adopt guard replaced (2026-12-08) — cited: docs/reviews/01-review-named-layouts-epics.md

**Acceptance Criteria**:

- `Paths.root` and `Paths.dockAppsRoot` are `@TaskLocal` values, with defaults `~/Library/Application Support/StageKeeper` and `~/Applications/StageKeeper Stages`. A test sets them with `$root.withValue(tempDir) { … }`. Every path StageKeeper writes resolves under them:
  - `desktops`, `state`, `settings`, `layouts`, `pendingLoads`, `wallpapers`;
  - `engine.json`, `recent.json`, `stages.json`, `legacyLayout`, `legacyPreviousLayout`;
  - `Paths.log`, which moves under a third task-local, `Paths.logFile`.

  The test reads each resolved URL inside `withValue` and checks that it has the temporary directory as a prefix. `[unit]`

- Two tests run at the same time with different temporary roots each write a layout with `LayoutStore.write` and read it back. Each sees only its own file. Control: a plain static root shared between the two tests fails this. `[unit]`
- `LayoutStore.migrateLegacy()` run inside a temporary root reads and moves only `<temp>/layout.json`. The test puts a `layout.json` in a second temporary directory standing in for the default folder, and it is untouched. `[unit]`
- The in-memory caches remember which file they were read from: `Engine`'s `cache`, `cacheDate` and `written`, and `Settings`' cache. Reading under one root and then under a second root with no `engine.json` returns empty state, not the first root's. Control: caches keyed only by modification date return the first root's state and fail this. `[unit]`

### Task-local roots
**Task**: 1.1  
**Description**: Replace the `static let` folders in `Layout.swift`, `Settings.swift` and `Engine.swift` with values derived from task-local roots; create folders on first use; key the caches by path.  
**Status**: Pending

### Test helper
**Task**: 1.2  
**Description**: A helper that runs a test body inside `withValue` for fresh temporary roots and deletes them afterwards.  
**Status**: Pending

---

## Files written in one piece
**Story**: 2  
**Status**: Pending  
**Blocked by**: Story 1  
**Satisfies**: FR14  
**Independent tests**: due  
**Amended**: control made one that fails today's code; previous-copy criterion moved to 01-02 Story 1; settings and state writes made unit (2026-12-08) — cited: docs/reviews/01-review-named-layouts-epics.md

**Acceptance Criteria**:

- `AtomicFile.write(_ data: Data, to url: URL) throws` writes a temporary file in the target's folder and renames it into place. Afterwards the target holds the new data and the folder holds no other new file. `[unit]`
- When the folder is made read-only after the target exists, the call throws, the target keeps its old content, and no temporary file is left. Control: an in-place writer (`FileHandle` truncate and write), which succeeds on an existing file in a read-only folder, fails this test. `[unit]`
- `Settings.update` and `AgentState.write()` write through `AtomicFile.write`. On a temporary root, each replaces its file and leaves no temporary file. With the folder read-only, each leaves the old content. `[unit]`

### Helper and adoption
**Task**: 2.1  
**Description**: Add `AtomicFile`; route the settings and state writes through it (`StagesFile` may share it). The layout writes move to it in 01-02 Story 1.  
**Status**: Pending

---

## Equality for saved types and the closed marker
**Story**: 3  
**Status**: Pending  
**Blocked by**: —  
**Satisfies**: FR16  
**Effort**: high  
**Independent tests**: due  
**Amended**: closed covers coloured-only stages; matched-but-empty stages; both match passes; clearing closed; Restorer skips closed stages; Blocked by removed (2026-12-08) — cited: docs/reviews/01-review-named-layouts-epics.md

**Acceptance Criteria**:

- `SavedWindow`, `SavedStage`, `Layout` and `Settings` are `Equatable`. `SavedRect`, `Pin`, `Shortcut` and `PaletteColour` already are. The tests below compare with `==`. `[unit]`
- `SavedStage` has `closed: Bool?`, encoded only when true. A layout file written before this story, with no `closed` key, decodes with `closed == nil`. `[unit]`
- `Actions.save` builds its kept stages through a pure step, `Actions.keptStages(previous:matched:)`. `matched` is the set of previous stage indices that matched a live stage *with windows*. A previous stage matched to a live stage with no windows counts as unmatched. The step marks `closed: true` on each kept stage, and kept stages have `current = false` and no window IDs. The fixture has:
  - two labelled stages with no live stage;
  - one labelled stage matched to an empty live stage;
  - one labelled stage matched to a live stage with windows.

  The first three are kept closed; the fourth is not in the output. Control: a step that treats "matched to an empty live stage" as matched loses the third stage and fails. `[unit]`

- `Matcher.match` assigns no live window to a stage with `closed: true`, with `loose: false` and with `loose: true`. The live windows include one with the closed stage's saved app and title, and one with only its app. Control: the same fixture with `closed` removed gives the stage a window in both modes. The fixture's `LiveWindow`s use `AXUIElementCreateApplication(getpid())` as the element, which needs no permission. `[unit]`
- A saved stage with windows never carries `closed`. `Actions.moveWindow(_:toEmptyStage:)` clears `closed` on the stage it fills. The pure step `Actions.filling(_:with:)` is tested to give the stage the window and `closed == nil`. `[unit]`
- `Restorer` opens no app and waits for no window that belongs only to closed stages. The pure step `Restorer.wanted(_ layout:)` returns the windows and bundle IDs of stages that are not closed, and the wait's "every window found" count uses it. `[unit]`

### Equatable conformances
**Task**: 3.1  
**Description**: Add the four conformances.  
**Status**: Pending

### Closed marker
**Task**: 3.2  
**Description**: Extract `keptStages`, `filling` and `wanted`; mark closed; skip closed stages in both `Matcher` passes and in `Restorer`'s launch and wait.  
**Status**: Pending

---

## Settings read again when the file changes
**Story**: 4  
**Status**: Pending  
**Blocked by**: Story 1, Story 2  
**Satisfies**: FR17  
**Amended**: read order stated, own-write date stored (2026-12-08) — cited: docs/reviews/01-review-named-layouts-epics.md

**Acceptance Criteria**:

- On a temporary root, the test does the following:
  1. Read `Settings.current`, which fills the cache.
  2. Replace `settings.json` with a different palette and shortcuts, with a later modification date.
  3. Read again.

  The second read returns the new content. Control: the cache without a modification-date check returns the old content and fails. `[unit]`

- After `Settings.update` writes, the cache holds the new file's modification date, so the next read does not read the file again. The test counts reads through a hook. `[unit]`
- When the menu-bar app's 3-second timer sees the `settings.json` modification date change, it registers the hotkeys again (`Hotkeys`) and refreshes the menu title. `[manual]`

### Reload on modification date
**Task**: 4.1  
**Description**: Keep the date and path with the cache in `Settings`; compare on read; hook the timer in `MenuBarController`.  
**Status**: Pending

---
