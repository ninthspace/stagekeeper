# Review: Named Layouts — epics

**Date**: 2026-12-08  
**Source**: docs/epics/01-01-epic-layout-storage-foundations.md, docs/epics/01-02-epic-working-layout-autosave.md, docs/epics/01-03-epic-named-layout-store.md, docs/epics/01-04-epic-loading-named-layouts.md, docs/epics/01-05-epic-layouts-menu-and-settings.md  
**Reviewers**: Jordan, Bella, Casey  
**Findings**: 52 (11 critical, 35 warnings, 6 suggestions)

## Summary

Three reviewers worked independently on the five epics, against a copy of the spec without its Challenge section and against the code. Between them they reported 172 findings; after merging duplicates and dropping those that would not change what is built, 52 remain. Most of the critical findings came from the code as it is:

- the planned test root was a shared static, which breaks when tests run in parallel;
- `LayoutStore.loadAll()` would read the new `.saved.json` files as extra desktops;
- the automatic save's "missing windows" block would never clear on a desktop with a tabbed app;
- a load's backup cannot bring back files byte for byte, because named layouts drop window IDs and boot times;
- `stagekeeper` with no arguments starts the menu-bar app.

Everything that had a clear fix within the spec's decisions has been fixed in the epics, with the spec amended where its text had the same defect (FR1, FR2, FR8, FR16). Two findings waited on the user and were settled by them on the same day. No overlays exist in this repository, so no overlay rule was applied.

## Findings

- **[Critical]** 🧪 **Casey**: one static `Paths.root` changed by a test helper races between suites that Swift Testing runs in parallel  
  → 01-01 Story 1, Task 1.2: tests would read and write each other's files or the user's.
- **[Critical]** 💻 **Bella**: Engine's and Settings' caches are keyed by modification date only, so they carry state from one root to another  
  → 01-01 Story 1: a test on a fresh root reads the previous root's (or the user's) state.
- **[Critical]** 🧪 **Casey**: the control lists the user's real support folder, which the running app rewrites every few seconds  
  → 01-01 Story 1, criterion 3: fails at random and reads the user's files.
- **[Critical]** 🧪 **Casey**: "adopt only on the default root" has no check that can fail, and engine.json already follows the root  
  → 01-01 Story 1, criterion 4.
- **[Critical]** 💻 **Bella**: `LayoutStore.loadAll()` filters only `.previous.json`, so `.saved.json` loads as a desktop  
  → 01-02 Story 1: duplicate stages in shortcuts, Dock apps, menus and stages.json.
- **[Critical]** 📋 **Jordan**: the first fingerprint after login counts as a change, so an early save overwrites the working layout with a half-arranged one  
  → 01-02 Story 3: defeats FR1's restart case.
- **[Critical]** 💻 **Bella**: Accessibility leaves out tab groups' background tabs and minimised windows, so "the read lists fewer windows than the server" blocks for good  
  → 01-02 Story 3, criterion 3.
- **[Critical]** 💻 **Bella**: a backup made as a named layout cannot bring the files back "exactly"  
  → 01-04 Story 3, criterion 2.
- **[Critical]** 💻 **Bella**: `applyFiles` takes a decoded layout, so "cannot be read → nothing changes" cannot be tested through it  
  → 01-04 Story 3, criteria 1 and 3.
- **[Critical]** 🧪 **Casey**: a stale pending entry survives a later load that restores or omits that desktop, then applies the old layout  
  → 01-04 Story 1, criterion 2: narrows FR8's "replaces the first plan's pending loads".
- **[Critical]** 📋 **Jordan**: `stagekeeper` with no arguments starts the menu-bar app; it does not print usage  
  → 01-03 Story 2, criterion 6.
- **[Warning]** 💻 **Bella**: `Restorer.plan(layout:snapshot:)` cannot keep unlisted windows' stages, and `rebuild` plans again on its own  
  → 01-04 Story 2: the tested plan and the real rebuild can disagree.
- **[Warning]** 💻 **Bella**: `Pin.windowID` and `bootTime` are not optional, so FR3's "not kept" is undefined for bookmarks  
  → 01-03 Story 1; 01-04 Story 3 criteria 1 and 5 contradicted each other.
- **[Warning]** 💻 **Bella**: 01-01 Story 2 pinned `keepPrevious` and a `.previous.json` meaning that 01-02 Story 1 replaces  
  → 01-01 Story 2, criterion 3.
- **[Warning]** 🧪 **Casey**: `Paths.log` stays in the user's Logs folder, so tests write the user's log and "logged" cannot be checked  
  → 01-01 Story 1; 01-04 Story 1 criterion 4.
- **[Warning]** 🧪 **Casey**: the atomic-write control passes on today's code (`.atomic` already renames)  
  → 01-01 Story 2, criterion 2.
- **[Warning]** 📋 **Jordan**: settings and state writes "through AtomicFile" tagged manual; it cannot be seen in the app  
  → 01-01 Story 2, criterion 4.
- **[Warning]** 💻 **Bella**: a labelled stage matched to an empty live stage is lost by `Actions.save`  
  → 01-01 Story 3; 01-02 Story 2.
- **[Warning]** 📋 **Jordan**: whether kept coloured-only stages are `closed` was unstated  
  → 01-01 Story 3; 01-02 Story 2.
- **[Warning]** 💻 **Bella**: nothing clears `closed` when the stage gets a window again  
  → 01-01 Story 3.
- **[Warning]** 💻 **Bella**: `Restorer` opens apps for, and waits on, windows of closed stages  
  → 01-01 Story 3; 01-04 Story 2.
- **[Warning]** 🧪 **Casey**: Matcher's closed check named no `loose` mode; the loose pass matches by app alone  
  → 01-01 Story 3, criterion 4.
- **[Warning]** 💻 **Bella**: no write kind stated for `editCurrent`, `labelCurrent`, `forget`, `delete`, `moveWindow`, `setLabel`, `setColour`, Restorer; radial Save missed  
  → 01-02 Story 1.
- **[Warning]** 💻 **Bella**: Restore from `.saved.json` brings back stages deleted and labels changed since the manual save  
  → 01-02 Story 1.
- **[Warning]** 🧪 **Casey**: "Restorer reads the manual save" tagged unit, but `Restorer.run` needs Accessibility  
  → 01-02 Story 1, criterion 3.
- **[Warning]** 🧪 **Casey**: one-time migration had no control and no named entry point  
  → 01-02 Story 1, criterion 4.
- **[Warning]** 📋 **Jordan**: a command-line restore runs in another process, so the automatic save is not blocked during its wait  
  → 01-02 Story 4.
- **[Warning]** 🧪 **Casey**: kept stages lacked accounting and repeat criteria  
  → 01-02 Story 2.
- **[Warning]** 📋 **Jordan**: `Actions.save` stores the hiding-corner frame for every hidden window  
  → 01-02 Story 2: loaded windows would come back in the corner.
- **[Warning]** 🧪 **Casey**: a change seen while blocked was never shown to be saved later; event times were not inputs  
  → 01-02 Story 3, criteria 2–3.
- **[Warning]** 💻 **Bella**: the label "already saved" criterion could pass doing nothing, and the CLI cannot tell the decider  
  → 01-02 Story 3, criterion 4.
- **[Warning]** 💻 **Bella**: the 3-second timer runs on the main thread; a full window read there freezes the menu bar  
  → 01-02 Story 4.
- **[Warning]** 📋 **Jordan**: the lock check passes with no lock block, because nothing changes while locked  
  → 01-02 Story 4, criterion 3.
- **[Warning]** 💻 **Bella**: `layout save` needs 01-02's save kinds, but epic 01-03 was blocked only by 01-01  
  → 01-03 Blocked by.
- **[Warning]** 🧪 **Casey**: case-insensitive names could pass because APFS folds case, not the code; the file-name rule was not a checkable list  
  → 01-03 Story 1, criterion 4.
- **[Warning]** 💻 **Bella**: where backups live and how `list()` treats them was undefined; renaming a backup was not refused  
  → 01-03 Stories 1–2; 01-05 Story 1.
- **[Warning]** 🧪 **Casey**: round-trip dates drop fractional seconds under ISO 8601 encoding  
  → 01-03 Story 1, criterion 2.
- **[Warning]** 💻 **Bella**: FR6's fresh save of the desktops showing is in no story; backup names can collide within a minute; rotation checked only a count  
  → 01-04 Stories 3 and 5.
- **[Warning]** 📋 **Jordan**: the files of desktops not in the layout, and of skipped desktops, were unstated  
  → 01-04 Story 3.
- **[Warning]** 📋 **Jordan**: `sync` before `prune` lets a new stage take over an old app's bundle  
  → 01-04 Story 3, criterion 7.
- **[Warning]** 💻 **Bella**: `state.json` is read, changed and written by several writers with no lock  
  → 01-04 Story 3.
- **[Warning]** 💻 **Bella**: the report buckets miss a stage with none of its windows found; all-ones fixture cannot fail  
  → 01-04 Story 4.
- **[Warning]** 📋 **Jordan**: the URL hand-off needs percent-encoding and a running check; `busy` silently drops a load; the pending entry is removed before it runs; pending loads are not applied at start  
  → 01-04 Story 5.
- **[Warning]** 💻 **Bella**: the "(changed)" label compares frames and unlabelled IDs, so it almost always reads changed  
  → 01-05 Story 4.
- **[Warning]** 📋 **Jordan**: two desktops showing on two displays: apps opened for the second display's desktop open on the active one, so its windows are never found there  
  → 01-04 Stories 2 and 5.
- **[Warning]** 📋 **Jordan**: coloured-only stages kept with no windows are invisible in the menus and cannot be forgotten, so they pile up  
  → 01-02 Story 2; FR15.
- **[Suggestion]** 📋 **Jordan**: the Settings tab's Load button is extra to the spec  
  → 01-05 Story 2.
- **[Suggestion]** 📋 **Jordan**: FR11 needs no story of its own; `perform` already refreshes the title and wallpaper  
  → 01-05 Story 5.
- **[Suggestion]** 📋 **Jordan**: cut the radial-menu story (Could Have, fixed eight-slot ring)  
  → 01-05 Story 7.
- **[Suggestion]** 💻 **Bella**: README story's Satisfies lists requirements a README cannot satisfy  
  → 01-05 Story 6.
- **[Suggestion]** 📋 **Jordan**: window titles are not in the fingerprint, so a title change alone is not saved  
  → 01-02 Story 3.
- **[Suggestion]** 💻 **Bella**: several stories in one epic edit the same files while marked as unblocked  
  → 01-01, 01-02, 01-05 Blocked by lines.

## Remediation

- Fixed: shared static root → 01-01 Story 1 uses `@TaskLocal` roots and a concurrent-roots test with a control.
- Fixed: caches keyed by date only → 01-01 Story 1 keys Engine and Settings caches by path, with a control.
- Fixed: real-folder control → replaced by checking resolved URLs and a stand-in default folder for `migrateLegacy`.
- Fixed: adopt guard → removed; engine.json follows the root.
- Fixed: `.saved.json` read as a desktop → 01-02 Story 1 criterion on `loadAll` with a control.
- Fixed: early save after login → 01-02 Story 3 baseline rule and 60 s start-up grace; spec FR1 amended.
- Fixed: missing-windows block never clearing → redefined as under half the last save's window count, or zero; spec FR1 amended.
- Fixed: backup "exactly" → 01-04 Story 3 compares named decoded fields.
- Fixed: unreadable read untestable → `LayoutLoader.load(name:)` reads, with a control.
- Fixed: stale pending entries → `PendingLoadStore.replace` replaces the whole file, with a control; entries removed only after the run.
- Fixed: no-arguments usage → `stagekeeper help`; no arguments still starts the app.
- Fixed: plan and rebuild disagreeing → `Restorer.plan` takes the engine state; `Engine.rebuild` applies the plan; saved-ID set comparison added.
- Fixed: bookmark IDs → `make` sets `windowID` 0 and `bootTime` distantPast; the loader criterion matches.
- Fixed: `.previous.json` meaning pinned early → criterion moved into 01-02 Story 1.
- Fixed: log in the user's folder → `Paths.logFile` task-local.
- Fixed: atomic control → in-place writer control; settings and state writes made unit.
- Fixed: matched-but-empty, coloured closed, clearing closed, closed launches, loose mode → 01-01 Story 3 and 01-02 Story 2 criteria; spec FR16 amended.
- Fixed: write kinds per caller and radial Save → listed in 01-02 Story 1.
- Fixed: Restore bringing back deleted stages → identity edits also applied to the manual save; spec FR2 amended.
- Fixed: Restorer unit tag, migration control → `loadManual` unit criterion; `migrateManualSaves` with run marker and control.
- Fixed: CLI restore not blocking → restore handed to the menu-bar app.
- Fixed: kept-stage accounting and repeat → 01-02 Story 2 criteria with controls.
- Fixed: hidden windows' corner frames → `Actions.savedFrame` uses `Engine.hiddenFrames()`, with a control.
- Fixed: blocked changes and event times → 01-02 Story 3 criteria with boundaries and controls.
- Fixed: label criterion → `Decider.saved` after any manual or immediate save, with a control.
- Fixed: main-thread save → 01-02 Story 4 runs off the main thread, not while busy.
- Fixed: lock check → move, lock, unlock sequence after the positive check.
- Fixed: 01-03 dependency → epic blocked by 01-02.
- Fixed: case folding and file-name rule → plain-string key equality and a stated rule.
- Fixed: backups → `Layouts/Backups/`, `backups()` separate, rename refused.
- Fixed: dates → whole-second fixtures.
- Fixed: fresh save, backup names, rotation → in `LoadRunner` steps; seconds in the name with suffixes; rotation names the remaining backups.
- Fixed: desktops outside the layout and skipped → stated in 01-04 Story 3 criterion 2.
- Fixed: prune order → prune before sync, with the hijack case as a control.
- Fixed: state.json writers → `AgentState.update` under one lock, with a control.
- Fixed: report buckets → no-windows bucket and a second fixture; desktop numbers as input.
- Fixed: URL, busy, pending at start → `LoadURL`, running check, busy notification, apply at start and remove after.
- Fixed: "(changed)" label → compares labelled stages, labels, colours and window app and title only.
- Fixed: two desktops showing on two displays → user chose (2026-12-08): only the active desktop is set up at load time, others pending; spec FR7/FR8 and 01-04 Stories 1 and 5 amended.
- Fixed: invisible coloured-only stages → user chose (2026-12-08) to show them in the menu; spec FR15 amended; 01-02 Story 5 added.
- Fixed: Load button → removed from 01-05 Story 2.
- Fixed: FR11 story → folded into 01-04 Story 5 as a manual check; 01-05 renumbered.
- Not acted on: cut the radial story → it is a Could Have, built last, and the user can drop it then.
- Not acted on: README Satisfies → the contract requires a Satisfies line outside `00-` epics; it names the requirements whose behaviour it documents.
- Not acted on: titles in the fingerprint → title changes are frequent (browser tabs) and each save costs a window read; titles are saved with the next save.
- Not acted on: shared files within an epic → `do` builds stories in order within an epic unless they are independent; adding Blocked by for file overlap alone would serialise more than needed. 01-01 Story 4 and 01-05 Stories 2–4 now carry the dependencies that are real.
