# Named Layout Store

**Source spec**: docs/specifications/01-spec-named-layouts.md  
**Date**: 2026-12-08  
**Status**: Pending  
**Blocked by**: Epic 01-01, Epic 01-02

## Named layout type and store
**Story**: 1  
**Status**: Pending  
**Blocked by**: —  
**Satisfies**: FR3, FR14, NFR2  
**Effort**: high  
**Independent tests**: due  
**Amended**: bookmark IDs, whole-second dates, file-name rule without filesystem case folding, backups folder, version handling, atomic writes (2026-12-08) — cited: docs/reviews/01-review-named-layouts-epics.md

**Acceptance Criteria**:

- `NamedLayout` holds:
  - `version`, `name` and `savedAt`;
  - `desktops: [String: Layout]`;
  - `settings: Settings`;
  - `bookmarks: [Pin]`.

  `NamedLayout.make(name:layouts:settings:pins:now:)` clears every window's `windowID` in every stage of every desktop, and every layout's `bootTime`. It sets each bookmark's `windowID` to 0 and its `bootTime` to `Date.distantPast`. The fixture has windows in several stages on two desktops, and every one is checked. `[unit]`

- `NamedLayoutStore.write(_:)` writes `Layouts/<file name>.json` through `AtomicFile.write`, on a temporary root. `NamedLayoutStore.load(name:)` reads it back equal (`==`) to what was written. The fixture uses whole-second dates, because dates are encoded as ISO 8601 seconds, and has:
  - two desktops;
  - a labelled stage, a coloured-only stage and a `closed` stage;
  - two stages that share a colour and have windows with the same app and title;
  - a non-default palette;
  - all four global shortcuts;
  - a stage shortcut;
  - two bookmarks. `[unit]`
- In that round trip, the two stages that share a colour come back as two stages with their own `id`s. Control: a store that merges stages by colour or label fails it. `[unit]`
- `NamedLayoutStore.key(for:)` is the comparison key. It trims, normalises to NFC, replaces each `/` and `:` with `-`, removes leading dots, cuts to 200 bytes, and lowercases. `fileName(for:)` is the same, without the lowercasing.
  - `key("Work") == key("work") == key(" WORK ")` as plain string equality, not through the filesystem.
  - `"A/B"`, `"A:B"` and `"A-B"` give one key.
  - `"Work"` and `"Home"` give different keys.
  - The store finds an existing layout by key. `[unit]`
- A file in `Layouts/` that does not decode, or whose `version` is newer than the app knows, is listed by `NamedLayoutStore.list()` as unreadable, with its file name. `load` throws for it and leaves the file in place. `[unit]`
- Backups are stored in `Layouts/Backups/` and listed by `NamedLayoutStore.backups()`, newest first by `savedAt`. `list()` does not include them. `[unit]`

### Type, keys, store
**Task**: 1.1  
**Description**: New `NamedLayouts.swift`; writes through `AtomicFile`.  
**Status**: Pending

---

## Save As, list, rename and delete
**Story**: 2  
**Status**: Pending  
**Blocked by**: Story 1  
**Satisfies**: FR4, FR5  
**Independent tests**: due  
**Amended**: stored name on replace, backups not renamable, case-only rename, list floor, `help` instead of no arguments, list prints unreadable files (2026-12-08) — cited: docs/reviews/01-review-named-layouts-epics.md

**Acceptance Criteria**:

- `NamedLayoutStore.save(_:replace:)`:
  - adds one file for a new name;
  - for a name whose key exists, with `replace: true`, replaces that file, so the folder still holds one file for the key, and the stored name takes the new spelling;
  - with `replace: false`, throws `exists(storedName)` and writes nothing.

  Control: a store that writes a new file on every save fails it. `[unit]`

- An empty name, or one starting "Before load" in any case, is refused by `save` and by `rename`, and nothing is written. A name containing "Before load" later in it ("My Before load") is accepted. `[unit]`
- `rename(from:to:)` refuses to rename a backup. `[unit]`
- `list()` returns each readable layout once, sorted by name without regard to case. Given files for "gamma", "Alpha" and "beta", it returns exactly ["Alpha", "beta", "gamma"], each with `savedAt`. `[unit]`
- `rename(from:to:)` changes the stored name and the file name, removes the old file, keeps the file count, and keeps every other field equal. A rename to another layout's key in any case is refused and changes nothing. A rename that changes only case ("work" to "Work") is allowed. `[unit]`
- `delete(_:)` removes only that layout's file. Control: the other files in `Layouts/` are byte-for-byte unchanged. `[unit]`
- The command line has `stagekeeper layout save "<name>" [--replace]`, `layout list` and `layout delete "<name>"`, which call these functions. `layout save` first saves the working layout of each desktop showing, as that desktop, with `Actions.save(automatic: true)`. `stagekeeper help` prints usage listing them. Running with no arguments still starts the menu-bar app. `[manual]`
- In a terminal, run these in turn:
  1. `stagekeeper layout save Test`, then `stagekeeper layout list`: "Test" is listed with today's time.
  2. Put an unreadable file in `Layouts/`, then run `layout list`: the file is listed as unreadable.
  3. `stagekeeper layout delete Test`: "Test" is removed. `[manual]`

### Store operations and CLI
**Task**: 2.1  
**Description**: Add the operations, then the `layout` subcommands and `help` in `main.swift`.  
**Status**: Pending

---
