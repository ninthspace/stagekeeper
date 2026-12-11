# Overlay: do

## Layout.swift reaches every suite
**Step**: skills/do/SKILL.md → The loop 4  
**Class**: run-too-narrow  
**Added**: 2026-12-11 — cpm-next 0.27.0  
**Source**: docs/epics/01-01-epic-layout-storage-foundations.md → Story 1 → run-too-narrow, docs/epics/01-04-epic-loading-named-layouts.md → Story 3 → run-too-narrow

`Sources/StageKeeper/Layout.swift` defines `Paths` and `Log`, which `Tests/StageKeeperTests/TemporaryRoots.swift` binds for every test, as well as `LayoutStore`. When a story changes `Layout.swift`, its `**Test run**` line maps `Sources/StageKeeper/Layout.swift → deferred full run`, and its targeted set also holds every suite whose file calls `LayoutStore.` or `Paths.`, found with `grep -l "LayoutStore\.\|Paths\." Tests/StageKeeperTests/*.swift` at the time of the run.

## Every control takes its own red
**Step**: skills/do/SKILL.md → The loop 4
**Class**: control-red-missing
**Added**: 2026-12-11 — cpm-next 0.27.0
**Source**: docs/epics/01-03-epic-named-layout-store.md → Story 1 → control-red-missing, docs/epics/01-04-epic-loading-named-layouts.md → Story 3 → control-red-missing

Before the red pass, list each test-proven criterion's controls. Count as a control every clause that says something must not change, must stay unchanged, must keep its bytes, or must never happen, even when the criterion does not use the word "Control". Take one red for the criterion's main claim and a separate red, marked `[control]`, for each control, each with its own mutation. When a criterion's controls were not named, add an `**Inline change**` line that names them before the reds are written.
