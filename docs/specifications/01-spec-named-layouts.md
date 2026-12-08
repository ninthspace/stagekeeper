# Spec: Named Layouts

**Date**: 2026-12-08  
**Source**: conversation (2026-12-08)
**Amended**: 2026-12-08 — after review docs/reviews/01-review-named-layouts-epics.md: FR1 blocks (start-up grace, window-count rule, baseline, blocked changes saved later); FR16 covers coloured-only stages; FR7/FR8 set up only the active desktop at load time, other desktops pending (user, 2026-12-08); FR8 pending removed after it runs and applied at start; Restore handed to the menu-bar app; identity edits reach the manual save; backups in Layouts/Backups

## Problem Summary

StageKeeper keeps two kinds of layout today. `engine.json` holds the live stages for the current boot and is thrown away after a restart. `Desktops/<desktop>.json` holds each desktop's saved stages: labels, colours, stage IDs, windows and frames. It is written only by **Save Layout**, `stagekeeper save`, and labelling or colouring a stage. After a restart it is what StageKeeper rebuilds from (`Engine.seed`), and **Restore Layout** rebuilds from it too. If you rearrange windows and forget to save, a restart loses the arrangement. And there is only one saved layout per desktop, so you cannot keep a "Work" and a "Home" arrangement and move between them.

The user asked for three things:

- StageKeeper saves the working layout itself.
- The whole setup can be saved under a name and loaded later.
- A named layout covers every desktop and keeps every setting StageKeeper has:
  - stages and their windows and frames;
  - labels, colours and stage IDs (so Dock apps keep working);
  - stage shortcuts and the palette;
  - the Fetch, radial-menu, Back and Forward shortcuts;
  - bookmarked windows.

The user chose:

- a named layout covers every desktop;
- loading opens saved apps that are not running;
- the manual **Save Layout** stays beside a new **Save Layout As…**.

## Functional Requirements

### Must Have

- **FR13**: File locations can be moved for tests. Every store this feature reads or writes takes its root directory from one place, which tests set to a temporary directory: the layout store, the named-layout store, the pending-load store, `settings.json`, `state.json` and the Dock apps folder. Nothing a test runs touches `~/Library/Application Support/StageKeeper` or `~/Applications`. — AC: with the root set to a temporary directory, saving a layout, writing settings and writing state create files only under that directory. `[unit]`
- **FR14**: Files written in one piece. Every file this feature writes goes through one helper, which writes a temporary file in the same folder and renames it into place. This covers the working and manual layout files, the previous-save copy, named layouts, pending loads, `settings.json` and `state.json`. — AC: after a write, the target holds the new content and no temporary file is left; a write that fails before the rename leaves the old content. `[unit]`
- **FR1**: Working layout saved automatically.
  - For each desktop showing, StageKeeper saves that desktop's working layout (`Desktops/<desktop>.json`) within 10 seconds of the last change to its stages, its stage labels or colours, or the frame of a window it shows.
  - A change is found by comparing a fingerprint of the desktop: its stages' window IDs from the engine state, and the frames the window server reports for the windows of its current stage.
  - It does not save:
    - within 60 seconds of the menu-bar app starting, so apps reopening at login are not saved half-arranged;
    - while the screen is locked;
    - while `SleepWake` is waiting for displays after sleep;
    - within 5 seconds of a desktop switch, wake or unlock;
    - while a load, a restore or a pending load is running;
    - for a desktop with a pending load;
    - when the window read would see fewer than half the windows the desktop's last save listed, or none when it listed some (Accessibility leaves out tab groups' background tabs and minimised windows, so a comparison with the window server would block for good).
  - The first fingerprint seen for a desktop is its starting point, not a change. A change seen while a save is blocked is saved once nothing has blocked it for 5 seconds.
  - AC: the save decision, given a clock, the fingerprints and each blocking condition, saves once 5 s after the last fingerprint change and not before. With any one blocking condition present, the same inputs give no save (control: the same inputs without it save). `[unit]`
- **FR15**: Automatic saves keep stages that have a label or a colour. A stage with a label or a colour and no windows in the read is kept in the saved layout with the same ID, label and colour. Only an unlabelled, uncoloured stage with no windows is dropped. The menu lists kept coloured-only stages beside the labelled stages with no open windows, named by their apps, so they can be moved into or forgotten (user, 2026-12-08). — AC: saving from a read that lacks a coloured stage's windows keeps that stage with the same ID (control: a save that drops stages with no windows fails it). `[unit]`
- **FR2**: Manual save and Restore are a checkpoint per desktop. **Save Layout** (menu, ⌘S) and `stagekeeper save` write the working layout and also the desktop's manual save, `Desktops/<desktop>.saved.json`, keeping the manual save before it in `<desktop>.previous.json`. **Restore Layout** and `stagekeeper restore` rebuild from the manual save. Automatic saves write only the working layout. A label, colour, forget or delete change is applied to the same stage in the manual save too, so Restore does not bring back a stage you deleted or a label you changed. — AC: an automatic save leaves `.saved.json` and `.previous.json` unchanged (control: the same save run as manual changes both); Restore reads `.saved.json`. `[unit]`
- **FR16**: Stages kept with no open windows are marked. A saved stage kept because it has a label or a colour but no open windows carries `closed: true`. Restore and load do not match windows to a closed stage, open no app for it, and keep it as a stage with no open windows. A stage that gets a window again loses the mark. — AC: a save marks each such stage closed and no other stage; matching a layout with a closed stage assigns no window to it, even when a window of its app is open (control: matching that ignores `closed` gives it the window). `[unit]`
- **FR3**: Named layout file. A named layout is one file under `Layouts/`, holding:
  - its name, when it was saved, and a `version`;
  - for every desktop that has a working layout, that desktop's saved stages: stage ID, label, colour, whether it was current, `closed`, and each window's app, title and frame;
  - the whole of `settings.json`: palette, Fetch, radial, Back and Forward shortcuts, and stage shortcuts;
  - the bookmarks.

  Window IDs and boot times are not kept, because macOS reuses window IDs after a restart.

  - AC: a named layout built from this fixture and read back has every field equal to the fixture:
    - two desktops;
    - a labelled stage, a coloured-only stage and a closed stage;
    - two stages that share a colour and have windows with the same app and title;
    - a non-default palette;
    - all four global shortcuts set;
    - a stage shortcut;
    - two bookmarks.

    The two stages that share a colour come back as two stages with their own IDs (control: a store keyed on colour or label fails it). `[unit]`

- **FR4**: Save Layout As.
  - **Save Layout As…** (Layouts submenu) and `stagekeeper layout save "<name>" [--replace]` first save the working layout of each desktop showing. Then they write a named layout from every desktop's working layout and the current settings and bookmarks.
  - The name is trimmed and must not be empty. Names are compared without regard to case and after making the file name, so "A/B" and "A:B" are the same name.
  - Saving under an existing name replaces that layout. The menu asks first and names the existing layout. The command line needs `--replace`.
  - A name starting "Before load" is refused.
  - AC: saving under a new name adds one file. Saving again under the same name in another case, with `--replace`, replaces that file, and the folder still holds one file for that name. Without `--replace` nothing is written (control: a store that writes a new file on every save fails it). A reserved name is refused. `[unit]`
- **FR5**: List, rename and delete.
  - `stagekeeper layout list` prints the named layouts sorted by name, each with when it was saved; unreadable files are listed as unreadable.
  - The Layouts submenu lists them, and the Settings window's Layouts tab renames and deletes them. `stagekeeper layout delete "<name>"` deletes one.
  - A rename to a name another layout has, or to a reserved name, is refused.
  - AC: list shows each readable layout once, in name order, and each unreadable file once marked unreadable. Rename changes the name in the file and keeps every other field. Delete removes only that layout's file. `[unit]`
- **FR6**: Load a named layout, with undo. A load runs these steps in order:
  1. Read the named layout. If it cannot be read, stop and change nothing.
  2. Save every desktop's working layout as a backup named "Before load <date time>". Desktops showing are saved fresh first. The newest three backups are kept and older ones are deleted.
  3. Replace each desktop's working layout file with that desktop's stages from the named layout, with no boot time and no window IDs.
  4. Replace `settings.json` with the layout's settings.
  5. Replace the bookmarks in `state.json`, keeping the rest of `state.json` (your own wallpapers). Loaded bookmarks match by app and title.

  Loading a backup works the same way, so loading the newest backup undoes the last load.

  - AC: after a load, given a fixture, each desktop's working file, `settings.json` and the bookmarks equal the named layout's. `originalWallpapers` is unchanged. A new backup holds what was there before. Loading that backup brings back the earlier files exactly. A load that finds the named layout unreadable changes no file. `[unit]`
- **FR7**: Loading puts windows in place on the desktops showing.
  - For the active desktop, the load runs the Restore path for that desktop, given the loaded layout and run as that desktop (`Desktops.acting(as:)`):
    1. Open saved apps that are not running.
    2. Wait up to 90 seconds, or `--wait N`, for their windows.
    3. Match windows by app and title, then by app.
    4. Put each matched window in its saved stage at its saved frame, with the saved current stage showing.
  - Windows open now that the layout does not list stay together in the stages they were in.
  - AC: the matching and planning step is tested against a fixed set of windows. Each matched window gets the stage the layout gives it, and the current stage is the layout's current stage. `[unit]`
  - AC: in the running app, loading a layout puts the windows of the desktop showing into its stages. `[manual]`
- **FR8**: Other desktops. For each desktop other than the active one during a load, whether it is showing on another display or not showing, StageKeeper:
  - writes a pending load to `pending-loads.json` that holds that desktop's loaded stages;
  - applies the pending load through the FR7 path the next time that desktop becomes active, or when the menu-bar app starts with that desktop showing, then removes it.

  Other rules:

  - A newer load replaces an older pending load.
  - Pending loads are kept across a restart of StageKeeper.
  - A desktop in the named layout that no longer exists on this Mac is skipped.
  - AC: the load planner, given the layout, the desktops that exist and the active one, gives a pending load for each desktop that exists and is not active, a Restore run for the active desktop, and a skip for each that does not exist. A second plan replaces the first plan's pending loads. `[unit]`
- **FR9**: Labels, shortcuts and Dock apps follow the loaded layout.
  - After a load, the labelled stages on each desktop are those in the named layout, with their colours and shortcuts.
  - A live stage whose saved stage ID is not in the loaded layout loses that ID, and so its label.
  - The Dock apps folder ends up with exactly one app per labelled stage in all layouts. This needs a new removal of apps whose stage ID is in no layout; `DockApps.sync` only creates and renames.
  - `stages.json` is rewritten.
  - AC: after a load, the set of live stages with a saved ID equals the layout's stages that have windows. With the Dock folder at a temporary path, it holds one app per labelled stage and none for a label that only the earlier layout had (control: sync without removal fails it). `[unit]`
- **FR17**: The menu-bar app picks up settings changed by another process. `Settings.current` reads `settings.json` again when its modification date changes. When it does, the menu-bar app registers the hotkeys again and refreshes the menu. A load from the command line is handed to the menu-bar app (`stagekeeper://load/<name>`), which does the load, when the app is running.
  - AC: after `settings.json` is replaced on disk, `Settings.current` returns the new content (control: the cached value without a reload check fails it). `[unit]`
- **FR10**: Load report. A load reports, for each desktop:
  - stages set up with every window found;
  - stages set up with some windows missing, naming them;
  - labelled stages kept with no open windows;
  - stages left pending;
  - stages skipped because their desktop is gone.

  The report goes to the log and to a notification from the menu. From the command line with no menu-bar app running, it also goes to standard output.

  - AC: for a fixed fixture, each count is the expected number: one fully matched stage, one partly matched, one closed, one pending and one skipped. The counts add up to the stages in the named layout. `[unit]`
- **FR18**: Layouts submenu and load confirmation.
  - The menu gets a **Layouts** submenu, separate from **Save Layout** and **Restore Layout**, which act on this desktop. It holds:
    - **Save Layout As…**;
    - the named layouts (choosing one loads it);
    - **Undo Last Load**, which loads the newest backup, and the other backups beneath it;
    - one line per pending load ("Desktop 3: Work applies when you go there") with **Cancel**.
  - Before loading, the menu asks for confirmation. It names the layout and says that the stages on every desktop, the palette, all shortcuts, the bookmarks and the Dock apps will be replaced, and that **Undo Last Load** brings them back.
  - AC: the confirmation text built for a layout names it and names each thing replaced. `[unit]`
  - AC: the submenu shows these items in the running app. `[manual]`

### Should Have

- **FR11**: The wallpaper and the menu-bar dot show the colour of the loaded current stage after a load. — AC: after a load, the menu-bar title shows the loaded current stage's label and colour. `[manual]`
- **FR19**: While a load waits for windows, the menu shows "Loading Work: N of M windows found", and a **Stop Waiting** item that ends the wait and sets up the windows found so far. — AC: in the running app, Stop Waiting ends the wait within 1 s and the report lists the windows not found. `[manual]`
- **FR20**: The Layouts submenu shows the last loaded layout and whether the working layout has changed since: "Last loaded: Work (changed)". — AC: the label is "changed" when any desktop's working layout differs from that desktop in the named layout, and plain otherwise. `[unit]`

### Could Have

- **FR12**: Load a named layout from the radial menu. — AC: the radial menu's Save action offers the named layouts to load. `[manual]`

### Won't Have (this iteration)

- Your own wallpaper per screen (`originalWallpapers` in `state.json`) is not in a named layout. It is the wallpaper macOS had before StageKeeper changed it, not a setting.
- Back and Forward history, which is kept only in memory.
- Moving named layouts between Macs. Desktop keys are the UUIDs macOS gives desktops on one Mac.
- Loading a layout automatically by schedule, display arrangement or network.
- An "Update 'Work'" item that saves over the last loaded layout in one step. Save Layout As with the same name does this.

## Non-Functional Requirements

- **NFR1**: The automatic save reads windows (`Snapshot.take()`) only when a desktop's fingerprint has changed, and at most once every 5 seconds per desktop. The fingerprint itself uses only the engine state and one window-server list.
- **NFR2**: A named layout or pending-load file that cannot be read is left in place, listed as unreadable, and never loaded or applied.

## Architecture Decisions

### AD1: A named layout is a bundle of the existing formats

`NamedLayout` holds these values as they are encoded today, under a `version`:

- one `Layout` per desktop (`Layout.swift`);
- a `Settings` value (`Settings.swift`);
- `[Pin]` (`Pins.swift`).

A new format with its own stage and window types was rejected, because the load writes these same values back into the files StageKeeper already reads. Using the same types avoids conversions that could drop a field. Equality for tests is added to these types.

### AD2: Restore takes a layout and a desktop; pending loads hold the layout itself

`Restorer` changes in two ways:

- It takes the `Layout` to rebuild from and the `Desktop` to rebuild, and runs inside `Desktops.acting(as:)`. Today it reads `LayoutStore.load()` for `Desktops.current()` at each step, so a desktop switch during its 90-second wait would rebuild the wrong desktop.
- A pending load stores the `Layout` in `pending-loads.json`, keyed by desktop, so nothing that rewrites the working file can lose it before it is applied.

Two alternatives were rejected:

- Dropping a non-showing desktop's engine state so that `Engine.seed` rebuilds it. The engine state holds the frames of that desktop's hidden windows, so they would be left in the corner.
- Applying pending loads from the working file. An automatic save or a label change can rewrite that file first.

### AD3: Automatic save is driven by a per-desktop fingerprint

`Engine.stateDate` was rejected as the trigger, for three reasons:

- `engine.json` is not written when a window on screen moves or resizes.
- It is shared by every desktop.
- The command line writes it too.

Instead, every 3-second tick of the menu-bar app computes each showing desktop's fingerprint (stage window IDs from the engine state, plus the window-server frames of the current stage's windows). The decision whether to save is a pure function of the clock, the fingerprints and the blocking conditions, so it can be tested. The save runs `Actions.save(automatic: true)` as that desktop.

### AD4: One process does loads

When the menu-bar app is running, `stagekeeper layout load` hands the load to it by URL, as `stagekeeper switch` does today. This keeps all of these in one process, with no lock between processes:

- the 90-second wait;
- the automatic-save block;
- the Settings reload;
- the Dock app sync;
- the pending loads.

The command line does the load itself only when the menu-bar app is not running.

## Scope

### In Scope

- Movable file root and one-piece writes (FR13, FR14).
- Automatic save of the working layout, and manual save with Restore as a checkpoint.
- The `closed` marker on labelled stages with no open windows.
- The `Layouts/` folder, the `NamedLayout` type and its store.
- Save As, list, rename, delete, load and undo, from the menu, the Settings window and the command line.
- Pending loads for desktops not showing.
- Settings reload in the menu-bar app.
- README sections for the above.

### Out of Scope

- See Won't Have.

## Testing Strategy

Test command: `swift test` (Swift Testing, `Tests/StageKeeperTests`).

`[unit]` criteria are proved by tests in that target. The tests use:

- pure functions: the save decision, the load planner, matching against a fixed set of windows, the report and the confirmation text;
- stores pointed at a temporary directory (FR13).

They never use the user's files, Accessibility, `NSScreen` or private desktop calls. Code that needs those (the window read, window moves, opening apps) sits behind the pure step and is checked by `[manual]` criteria.

`[manual]` criteria are checked by `do` in the running app. They move windows on the user's live desktop, so `do` asks for a hands-off slot and waits for the go-ahead before any such check. `[user]` criteria are the user's checks after install.

## Assumptions

- The undo is the newest three "Before load …" backups, not a single slot. A wrong load followed by the right one can then still go back to the original. They are listed under **Undo Last Load**, can be loaded or deleted, and cannot be renamed.
- **Restore Layout** changes meaning. It now rebuilds from the last manual **Save Layout** (`.saved.json`), because the working file is at most a few seconds old and restoring it would change nothing. On the first run after this change, the existing `<desktop>.json` is copied to `.saved.json`, so Restore keeps working.
- Labelling or colouring a stage still saves at once, as it does today. The automatic save covers every other change, and does not save a second time for a label change.
- Two saved windows with the same app and title can swap stages on a load, as they can on Restore today. Matching has no other way to tell them apart.
- A named layout's file name is made from its name, with unsafe characters replaced. The name inside the file is the one shown.
- `stagekeeper layout load` asks for no confirmation. Typing the command is the confirmation. It prints what will be replaced.

## Challenge
**Personas**: architect, qa, ux (2026-12-08)

- architect: A command-line load leaves the menu-bar app's cached Settings in place, and its next settings write undoes the load → Folded in: FR17, AD4
- architect: The pending load read the working file and ran with `Desktops.current()` during a 90 s wait → Folded in: AD2, FR8
- architect / qa: `engine.json` is not written when a window on screen moves, its date is shared by desktops, and `Actions.save` covers only the current desktop → Folded in: AD3, FR1
- architect: An automatic save from an incomplete window read drops unlabelled and coloured stages and changes their IDs → Folded in: FR1 (blocking conditions), FR15
- architect: A labelled stage with no open windows cannot be told apart, and Restore gives it another window of the same app → Folded in: FR16
- architect: The boot time written by a load was unspecified, and either choice broke pins or matching → Folded in: FR3, FR6 (no window IDs or boot time; bookmarks match by app and title)
- architect: `DockApps.sync` never removes apps → Folded in: FR9
- architect: The undo covered only desktops showing, and the command line and menu-bar app write the same files with no lock → Folded in: FR6 (every desktop backed up), AD4
- qa: The ACs tagged unit reused code that needs Accessibility, `NSScreen` and private calls → Folded in: Testing Strategy, FR1, FR7, FR8, FR10 (pure seams); FR7 and FR18 window placement tagged manual
- qa: Every store is fixed to the user's real folders → Folded in: FR13
- qa: An automatic save during a load, restore or pending load overwrites what was just written → Folded in: FR1 blocking conditions
- qa: Loading the backup destroyed it, and the reserved name could be taken by rename → Folded in: FR6 (read before backing up), FR4, FR5, Assumptions (three backups)
- qa: The round-trip AC could pass with default settings → Folded in: FR3 fixture; equality added in AD1
- qa: The report sum held by construction → Folded in: FR10 (expected count per bucket from a fixed fixture)
- qa: Matching of duplicate app and title is undefined → Folded in: Assumptions; FR7 states the matching order
- qa: `Actions.save` hard-codes the previous-save copy, and the copy is not written in one piece → Folded in: FR2, FR14
- ux: The load confirmation did not say what is replaced, and one undo slot is lost by a second load → Folded in: FR18, Assumptions (three backups)
- ux: After loading Work, Save Layout does not update Work, and nothing shows which layout is loaded → Folded in: FR20; an Update item is in Won't Have
- ux: With automatic save, Restore Layout rebuilds what is already on screen → Folded in: FR2, Assumptions (Restore uses the manual save)
- ux: Desktops left pending are invisible and then open apps by surprise → Folded in: FR18 pending lines with Cancel, FR10
- ux: The 90 s wait shows no progress and cannot be stopped → Folded in: FR19 (Should Have)
- ux: Before last load could be overwritten within minutes by a second load; keep it for a time window → Rejected: three dated backups cover the same case without timing rules — confirmed by the user (2026-12-08)
- ux: Load, Restore and the two saves are not separated in the menu → Folded in: FR18
