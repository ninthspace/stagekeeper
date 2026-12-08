# Loading Named Layouts

**Source spec**: docs/specifications/01-spec-named-layouts.md  
**Date**: 2026-12-08  
**Status**: Pending  
**Blocked by**: Epic 01-02, Epic 01-03

## Load planner and pending loads
**Story**: 1  
**Status**: Pending  
**Blocked by**: —  
**Satisfies**: FR8, FR14, NFR2  
**Effort**: high  
**Independent tests**: due  
**Amended**: only the active desktop restored at load time, others pending — user decision (2026-12-08); whole-file replacement, desktops outside the layout, two desktops with the same content, unreadable file kept (2026-12-08) — cited: docs/reviews/01-review-named-layouts-epics.md

**Acceptance Criteria**:

- `LoadPlan.make(layout:existing:active:)` is pure. Given a `NamedLayout`, the desktop keys that exist and the active desktop's key, it gives:
  - `restore` for the active desktop, when it is in the layout;
  - `pending` for each other desktop in the layout that exists, whether showing on another display or not showing;
  - `skip` for each that does not exist.

  Each desktop of the layout appears in exactly one of these. A desktop that exists but is not in the layout appears in none. The fixture has an active desktop, a desktop showing on a second display, one not showing, one gone and one not in the layout. The plan gives `restore`, `pending`, `pending`, `skip` and nothing. Control: a planner that restores every showing desktop gives the second display's desktop `restore` and fails. `[unit]`
- `PendingLoadStore.replace(with plan:)`, on a temporary root, writes `pending-loads.json` through `AtomicFile`. It replaces the whole file with exactly the plan's pending desktops, keyed by desktop, each holding its `Layout` and the named layout's name. The test does two loads: X pending in the first, and X restored directly or left out of the second. After the second, X has no entry. Control: a per-desktop merge keeps X and fails. `[unit]`
- Two pending desktops whose `Layout` content is identical are both kept, one entry each. The number of entries equals the number of pending desktops in the plan. `[unit]`
- `PendingLoadStore.entry(for:)` returns a desktop's `Layout` without removing it. `PendingLoadStore.remove(desktop:)` removes only that entry. Control: the other entries are byte-for-byte unchanged. `[unit]`
- An unreadable `pending-loads.json` gives no entries and is logged to `Paths.logFile`. The next `replace` first moves it aside to `pending-loads.unreadable.json`. `[unit]`

### Planner and store
**Task**: 1.1  
**Description**: New `Loading.swift` with `LoadPlan` and `PendingLoadStore`.  
**Status**: Pending

---

## Restore takes a layout and a desktop
**Story**: 2  
**Status**: Pending  
**Blocked by**: —  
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
- In the plan, the set of stages with a saved ID equals exactly the layout's stages that got windows, plus its closed stages. A live stage whose saved ID is not in the layout loses it. With layout stages A, B, closed C and a live stage holding old ID Z, the IDs are exactly {A, B, C}. Control: a plan that keeps old IDs still has Z and fails. `[unit]`
- `Engine.rebuild` takes the plan's stage list and frames, and does not work out the stages again. `[manual]`
- `Restorer.run(layout:desktop:)` runs every step inside `Desktops.acting(as: desktop)` and reads no layout from `LayoutStore`. `[manual]`
- In the running app, **Restore Layout** rebuilds this desktop's stages from the last manual save. `[manual]`

### Plan, rebuild, run
**Task**: 2.1  
**Description**: Separate the pure plan from opening apps, waiting and moving; make `Engine.rebuild` apply a plan.  
**Status**: Pending

---

## Applying a load to files and settings
**Story**: 3  
**Status**: Pending  
**Blocked by**: Story 1  
**Satisfies**: FR6, FR9, FR14  
**Effort**: high  
**Independent tests**: due  
**Amended**: read split into `load(name:)`, failure-ordered backup, fields compared, rotation names, desktops outside the layout, bookmark control, Dock prune before sync, state.json under one lock (2026-12-08) — cited: docs/reviews/01-review-named-layouts-epics.md

**Acceptance Criteria**:

- `LayoutLoader.load(name:plan:now:)` reads the named layout and then calls `applyFiles`. When the named layout cannot be read, it throws and no file under the root changes. Control: the same call with a readable layout changes the working files. `[unit]`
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
- When the backup write fails (the backups folder read-only), no working file, `settings.json` or `state.json` changes. `[unit]`
- Applying the newest backup brings back what was there before the first load. "Brings back" means equal on decoded values:
  - stages, with ID, label, colour, current and closed;
  - each window's app, title and frame;
  - the settings;
  - each bookmark's app, title and desktop.

  Window IDs, boot times and `savedAt` are not compared. `[unit]`

- After loads at four different times, the backups left are exactly those of loads 2, 3 and 4. `[unit]`
- Loaded bookmarks have `bootTime == .distantPast`. On a temporary root, inside `Desktops.acting(as:)`, `Pins.resolve` with no matching window keeps them. Control: a bookmark with this boot's time and no window is dropped. `[unit]`
- `DockApps.prune(keeping:)` runs before `DockApps.sync()`, with the Dock folder at a temporary path. The set kept is the labelled stage IDs in every desktop's working file after the load. The fixture has labelled stages on two desktops (labels are unique across desktops) and an old app "Work" for an ID the new layout gives to no stage, while the layout has a new "Work" with another ID. Afterwards:
  - the folder holds exactly one app per kept ID, by name;
  - "Work.app" carries the new ID.

  Control: sync without prune leaves the old ID and fails. The test runs `NSWorkspace.setIcon` on temporary files. `[unit]`

- `AgentState.update(_:)` reads, changes and writes `state.json` under one lock. `Pins`, `Wallpaper.apply` and the loader all use it. Two concurrent updates, one to `pins` and one to `originalWallpapers`, both land. Control: plain read-modify-write loses one and fails. `[unit]`

### Loader file steps
**Task**: 3.1  
**Description**: `load(name:)`, `applyFiles`, backups and rotation, bookmark boot time, `AgentState.update`.  
**Status**: Pending

### Dock apps
**Task**: 3.2  
**Description**: `DockApps.prune`, called before `sync`.  
**Status**: Pending

---

## Load report
**Story**: 4  
**Status**: Pending  
**Blocked by**: Story 1, Story 2  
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

- `LoadReport.summary` names each non-zero bucket and no zero bucket. It names pending desktops by the numbers passed in ("Desktop 3 is set up when you go there"). `[unit]`

### Report
**Task**: 4.1  
**Description**: Replace `RestoreReport`'s any-window count with per-stage buckets.  
**Status**: Pending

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
