# Overlay: do

## Every changed source file is searched for its suites
**Step**: skills/do/SKILL.md → The loop 4  
**Class**: run-too-narrow  
**Added**: 2026-12-11 — cpm-next 0.27.0  
**Source**: docs/epics/01-01-epic-layout-storage-foundations.md → Story 1 → run-too-narrow, docs/epics/01-04-epic-loading-named-layouts.md → Story 3 → run-too-narrow  
**Reworded**: 2026-12-16 — docs/epics/01-04-epic-loading-named-layouts.md → Story 5 → run-too-narrow

For every file under `Sources/StageKeeper/` that a story changes, list the types and functions in it that the story changed, and the functions in other source files that call them directly. The targeted set holds every suite whose file uses a name on either list, found with `grep -l` over `Tests/StageKeeperTests/*.swift` at the time of the run, and the `**Test run**` line maps the file to those suites. Search again when an audit fix changes a further file. A file no suite reaches is mapped `→ deferred full run`.

`Sources/StageKeeper/Layout.swift` defines `Paths` and `Log`, which `Tests/StageKeeperTests/TemporaryRoots.swift` binds for every test, as well as `LayoutStore`. When a story changes `Layout.swift`, its `**Test run**` line maps `Sources/StageKeeper/Layout.swift → deferred full run`, and its targeted set also holds every suite whose file calls `LayoutStore.` or `Paths.`, found with `grep -l "LayoutStore\.\|Paths\." Tests/StageKeeperTests/*.swift` at the time of the run.

## Every control takes its own red
**Step**: skills/do/SKILL.md → The loop 4
**Class**: control-red-missing
**Added**: 2026-12-11 — cpm-next 0.27.0
**Source**: docs/epics/01-03-epic-named-layout-store.md → Story 1 → control-red-missing, docs/epics/01-04-epic-loading-named-layouts.md → Story 3 → control-red-missing

Before the red pass, list each test-proven criterion's controls. Count as a control every clause that says something must not change, must stay unchanged, must keep its bytes, or must never happen, even when the criterion does not use the word "Control". Take one red for the criterion's main claim and a separate red, marked `[control]`, for each control, each with its own mutation. When a criterion's controls were not named, add an `**Inline change**` line that names them before the reds are written.

## Red records are copied, not retold
**Step**: skills/do/SKILL.md → The loop 4
**Class**: red-text-misquoted
**Added**: 2026-12-16 — cpm-next 0.28.0
**Source**: docs/epics/01-02-epic-working-layout-autosave.md → Story 2 → red-text-misquoted, docs/epics/01-05-epic-layouts-menu-and-settings.md → Story 3 → red-text-misquoted

Write each red's failure text by copying it from the runner's output, and describe the mutation from the diff that was applied, naming every part of it.
