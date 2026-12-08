# Working Layout Saved Automatically

**Source spec**: docs/specifications/01-spec-named-layouts.md  
**Date**: 2026-12-08  
**Status**: Pending  
**Blocked by**: Epic 01-01

## Manual save and Restore as a checkpoint
**Story**: 1  
**Status**: Pending  
**Blocked by**: —  
**Satisfies**: FR2, FR14  
**Effort**: high  
**Independent tests**: due  
**Amended**: loadAll excludes `.saved.json`; every caller's write kind; identity edits reach the manual save; migration named; restore handed to the menu-bar app (2026-12-08) — cited: docs/reviews/01-review-named-layouts-epics.md

**Acceptance Criteria**:

- `LayoutStore.write(_:kind:)` takes `.working` or `.manual`. The fixture has both `<d>.json` and `<d>.saved.json` already present with different content.
  - A `.working` write changes only `<d>.json`. Control: `.saved.json` and `.previous.json` are byte-for-byte unchanged, and the same write as `.manual` changes both.
  - A `.manual` write makes `.previous.json` equal to the old `.saved.json` bytes, and `.saved.json` and `<d>.json` equal to the new layout.
  - A `.manual` write with no earlier `.saved.json` writes no `.previous.json`.
  - Every write goes through `AtomicFile.write`. `[unit]`
- `LayoutStore.loadAll()` on a root holding `X.json`, `X.saved.json`, `X.previous.json` and `Y.json` returns exactly two layouts, for desktops "X" and "Y". Control: today's filter, which drops only `.previous.json`, returns three and fails. `[unit]`
- `LayoutStore.loadManual(_ desktop:)` returns `<d>.saved.json`'s content, not `<d>.json`'s, for a fixture where the two differ. When there is no manual save, it throws an error that names `<d>.saved.json` and says to use **Save Layout** first. `[unit]`
- `LayoutStore.writeKind(automatic:)` returns `.working` for `true` and `.manual` for `false`. `[unit]`
- The other callers write `.working`: `editCurrent`, `labelCurrent`, `colourCurrent`, `moveWindow`, `Restorer`, `Settings.setLabel` and `setColour`. `stagekeeper save`, the **Save Layout** menu item and the radial menu's Save action (`Radial.swift`) call `Actions.save(automatic: false)`. `[manual]`
- A label, colour, forget or delete change is also applied to the stage with the same ID in `<d>.saved.json`, without changing `.previous.json`. This uses the pure step `LayoutStore.applyingIdentity(_ change:to:)`. After forgetting stage A and relabelling stage B, a Restore from the manual save brings back neither A nor B's old label. Control: a manual save left as it was still holds A. `[unit]`
- `LayoutStore.migrateManualSaves()` runs once at menu-bar app start. It records that it has run in `state.json`. For each desktop that has `<d>.json` and no `<d>.saved.json`, it copies the one to the other. The fixture has two such desktops and a third with its own `.saved.json`. The first two get copies; the third is unchanged. A second run, after `<d>.json` is changed, leaves the copies as they were. Control: a migration with no run marker re-copies and fails. `[unit]`
- When the menu-bar app is running, `stagekeeper restore` hands the restore to it (`stagekeeper://restore`), as `layout load` does in 01-04 Story 5, so the automatic save is blocked during its wait. `[manual]`

### Write kinds and migration
**Task**: 1.1  
**Description**: Add the write kinds, `loadManual`, the `loadAll` filter, identity edits on the manual save, and the one-time migration; point every caller at its kind.  
**Status**: Pending

---

## Automatic saves keep stages with a label or colour, and real frames
**Story**: 2  
**Status**: Pending  
**Blocked by**: —  
**Satisfies**: FR15, FR16, FR3  
**Effort**: high  
**Independent tests**: due  
**Amended**: accounting and repeat criteria; dropped stage in the same fixture; hidden windows' frames from the engine (2026-12-08) — cited: docs/reviews/01-review-named-layouts-epics.md

**Acceptance Criteria**:

- `Actions.keptStages(previous:matched:)` uses one fixture of unmatched previous stages: one labelled, one coloured-only and one with neither. It keeps the first two, each with the same `id`, `label` and `color`, and each with `closed: true`. It drops the third. Control: a step that keeps only labelled stages loses the coloured-only stage and fails. `[unit]`
- Two previous coloured-only stages with the same colour and the same window apps and titles are both kept, each with its own `id`. Control: keying kept stages on colour fails it. `[unit]`
- For N previous stages, the step accounts for every one: kept plus dropped plus matched equals N. A matched stage is never also kept. Control: a step that ignores `matched` keeps a matched stage twice and fails. `[unit]`
- Feeding the step's output back in as `previous`, with no live stages, gives the same stages and IDs. This is what repeated automatic saves do. Control: a step that gives a kept stage a new UUID on each run fails. `[unit]`
- `Actions.save` takes each hidden window's frame from `Engine.hiddenFrames()`, not from Accessibility, which reports the hiding corner. This uses the pure step `Actions.savedFrame(of:live:hidden:)`. For a window in the hidden map it returns the map's frame; otherwise it returns the live frame. Control: returning the live frame for a hidden window fails. `[unit]`

### Kept stages and frames
**Task**: 2.1  
**Description**: Extend the step from 01-01 Story 3 to coloured stages; add `savedFrame`.  
**Status**: Pending

---

## Save decision
**Story**: 3  
**Status**: Pending  
**Blocked by**: —  
**Satisfies**: FR1, NFR1  
**Effort**: high  
**Amended**: first fingerprint is a baseline; start-up grace; blocked changes saved later; event times as inputs; missing-windows block redefined; label criterion replaced (2026-12-08) — cited: docs/reviews/01-review-named-layouts-epics.md

**Acceptance Criteria**:

- `AutoSave.Fingerprint` holds a desktop's stage window IDs, in order, and the frames of its current stage's windows. `AutoSave.fingerprint(desktop:server:)` is a pure function of a `DesktopState` and a window-server list.
  - Moving a current-stage window changes the fingerprint.
  - Moving a window between stages changes it.
  - Moving a hidden window does not. `[unit]`
- `AutoSave.Decider.tick(desktop:fingerprint:inputs:now:)` handles timing like this:
  - The first fingerprint seen for a desktop is its baseline and gives no save.
  - After a change, it gives no save at 4.9 s and `save` at the first tick at or after 5 s, and only once per change.
  - Two desktops that change at the same time each get their own save. Control: a decider with one shared timer gives only one save and fails. `[unit]`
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

- A change seen while blocked is saved once nothing has blocked it for 5 s. In the test, a change at t=0 and a lock from t=1 to t=8 give `save` at t=13 and not before. Control: a decider that drops changes seen while blocked gives no save and fails. `[unit]`
- `Decider.saved(desktop:fingerprint:now:)`, called after any manual or immediate save, makes that fingerprint the baseline. Calling it after a change, before 5 s, gives no automatic save for that change. Control: without the call, the same sequence gives `save`. `[unit]`

### Fingerprint and decider
**Task**: 3.1  
**Description**: Pure types in a new `AutoSave.swift`; the clock and inputs are passed in. Expose `SleepWake`'s locked and waiting states and a read of a desktop's engine state for Story 4.  
**Status**: Pending

---

## Automatic save in the menu-bar app
**Story**: 4  
**Status**: Pending  
**Blocked by**: Story 1, Story 2, Story 3  
**Satisfies**: FR1  
**Amended**: off the main thread; lock check made able to fail (2026-12-08) — cited: docs/reviews/01-review-named-layouts-epics.md

**Acceptance Criteria**:

- On each 3-second tick, the menu-bar app works off the main thread, one tick at a time, and not while `busy`. For each desktop showing, run as that desktop (`Desktops.acting(as:)`), it:
  1. computes the fingerprint;
  2. feeds the decider;
  3. on `save`, calls `Actions.save(automatic: true)` and then `Decider.saved`.

  Labelling, colouring and manual saves also call `Decider.saved`. App start, desktop switches, wake and unlock are recorded as times. `[manual]`

- In the running app, moving a window of the current stage and waiting 10 s changes `Desktops/<desktop>.json`, and leaves `.saved.json` unchanged. The log shows one automatic save. `[manual]`
- In the same session, after that check:
  1. Move a window.
  2. Lock the screen within 2 s.
  3. Unlock after 30 s.

  The log shows no automatic save while locked, and one save at least 5 s after the unlock. `[manual]`

### Wire the decider
**Task**: 4.1  
**Description**: Hook into `MenuBarController`'s timer and the desktop-change, wake and unlock observers; log each automatic save in one line.  
**Status**: Pending

---

## Coloured stages with no open windows in the menu
**Story**: 5
**Status**: Pending
**Blocked by**: Story 2
**Satisfies**: FR15
**Amended**: added after review — user decision to show kept coloured-only stages (2026-12-08) — cited: docs/reviews/01-review-named-layouts-epics.md

**Acceptance Criteria**:
- `Actions.emptyStages(_ layouts:)` is pure and returns every saved stage with `closed: true` that has a label or a colour. Each comes with a title: its label, or else its window apps joined ("Mail, Safari"). The fixture has a closed labelled stage, a closed coloured-only stage, an unlabelled uncoloured stage and a stage with windows. It returns exactly the first two, with titles "Work" and "Mail, Safari". `[unit]`
- In the running app, the menu lists kept coloured-only stages with the labelled stages that have no open windows, each with a dot in its colour and "(no open windows)". Choosing one forgets it. **Move Front Window To** lists it too. `[manual]`

### Menu entries
**Task**: 5.1
**Description**: Use `emptyStages` where `MenuBar.swift` lists labelled stages with no open windows; let `forget` and `moveWindow(_:toEmptyStage:)` accept a coloured-only stage.
**Status**: Pending

---
