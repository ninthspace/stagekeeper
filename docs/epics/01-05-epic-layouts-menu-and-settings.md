# Layouts Menu and Settings

**Source spec**: docs/specifications/01-spec-named-layouts.md  
**Date**: 2026-12-08  
**Status**: Pending  
**Blocked by**: Epic 01-04

## Layouts submenu and load confirmation
**Story**: 1  
**Status**: Pending  
**Blocked by**: —  
**Satisfies**: FR18, FR4  
**Amended**: last-loaded line, desktop numbers, empty states, refused-name text, Save As saves first (2026-12-08) — cited: docs/reviews/01-review-named-layouts-epics.md

**Acceptance Criteria**:

- `LayoutsMenu.confirmation(for name:)` returns text that:
  - names the layout;
  - says the stages on the desktops in the layout, the palette, all shortcuts, the bookmarks and the Dock apps will be replaced;
  - says **Undo Last Load** brings them back.

  Each of these phrases is checked separately, so a text missing any one fails. The same confirmation is used for loading a backup. `[unit]`

- `LayoutsMenu.items(lastLoaded:layouts:backups:pending:numbers:)` is pure and returns, in order:
  1. the "Last loaded" line, when there is one;
  2. **Save Layout As…**;
  3. the named layouts by name, readable ones enabled and unreadable ones disabled;
  4. **Undo Last Load**, for the newest backup by `savedAt`, then the other backups;
  5. one line per pending desktop, using the desktop number passed in, with **Cancel**.

  Backups passed out of order still give the newest as **Undo Last Load**. With no backups, **Undo Last Load** is disabled. With no layouts, a disabled "No saved layouts" line shows. `[unit]`

- `LayoutsMenu.refusal(for: error)` turns the store's `exists`, empty-name and reserved-name errors into one sentence each. `[unit]`
- In the running app, the menu shows the Layouts submenu separate from **Save Layout** and **Restore Layout**. **Save Layout As…**:
  - asks for a name;
  - saves the working layouts first;
  - asks again before replacing, naming the existing layout.

  Choosing a layout asks for confirmation before loading. `[manual]`

### Submenu
**Task**: 1.1  
**Description**: Pure builders plus the `NSMenu` wiring and the name prompt in `MenuBar.swift`.  
**Status**: Pending

---

## Layouts tab in Settings
**Story**: 2  
**Status**: Pending  
**Blocked by**: Story 1  
**Satisfies**: FR5, FR17  
**Amended**: Load button removed; tab and panes refresh when settings change (2026-12-08) — cited: docs/reviews/01-review-named-layouts-epics.md

**Acceptance Criteria**:

- The Settings window has a Layouts tab listing the named layouts, each with when it was saved, and the backups beneath them. Clicking a layout's name renames it; a refused name shows the text from `LayoutsMenu.refusal`. The bin deletes a layout or a backup after asking. `[manual]`
- When `settings.json` changes on disk while the Settings window is open, its Stages, Palette and Shortcuts panes show the new values. `[manual]`

### Tab
**Task**: 2.1  
**Description**: A fourth pane in `Settings.swift` calling `NamedLayoutStore`; reload the panes on the settings change from 01-01 Story 4.  
**Status**: Pending

---

## Progress and Stop Waiting
**Story**: 3  
**Status**: Pending  
**Blocked by**: Story 1  
**Satisfies**: FR19  
**Amended**: busy menu shows progress, cancel checked every 0.25 s, progress text unit-tested (2026-12-08) — cited: docs/reviews/01-review-named-layouts-epics.md

**Acceptance Criteria**:

- `LayoutsMenu.progress(name:found:wanted:)` returns "Loading <name>: N of M windows found". `[unit]`
- While a load waits for windows, the menu-bar title reads "Loading <name>…". The busy menu shows the progress line, updated each second while the menu is open, and a **Stop Waiting** item, in place of the single "Restoring…" line. `[manual]`
- **Stop Waiting** ends the wait within 2 s. The wait loop checks a cancel flag every 0.25 s, between reads. The windows found so far are set up, and the report lists those not found. `[manual]`

### Progress
**Task**: 3.1  
**Description**: A progress callback (posted to the main thread) and a cancel flag on `Restorer`'s wait loop; the busy menu.  
**Status**: Pending

---

## Last loaded layout
**Story**: 4  
**Status**: Pending  
**Blocked by**: Story 1  
**Satisfies**: FR20  
**Amended**: comparison limited to stages, labels, colours and windows by app and title (2026-12-08) — cited: docs/reviews/01-review-named-layouts-epics.md

**Acceptance Criteria**:

- `LayoutsMenu.lastLoadedLabel(name:named:working:applied:)` compares only the desktops already applied, not pending ones. For each, it compares:
  - the labelled and coloured stages by ID, with their labels and colours;
  - for each such stage, the set of its windows by app and title.

  It ignores frames, stage order, unlabelled stage IDs, window IDs, boot times, `savedAt` and `current`. It returns "Last loaded: <name>" when they match, and "Last loaded: <name> (changed)" otherwise.

  - Working layouts that differ from the named layout only in the ignored fields give the plain label.
  - A label renamed on the second desktop gives "(changed)". `[unit]`
- The last loaded name is kept in `state.json`. After loading a backup, it reads "Last loaded: Before load <time>". `[unit]`

### Label
**Task**: 4.1  
**Description**: Pure comparison and the stored name; shown by Story 1's builder.  
**Status**: Pending

---

## README
**Story**: 5  
**Status**: Pending  
**Blocked by**: Story 1, Story 2, Story 3, Story 4  
**Satisfies**: FR2, FR4, FR5, FR6  
**Effort**: low  
**Amended**: Restore's new meaning and `.previous.json` added (2026-12-08) — cited: docs/reviews/01-review-named-layouts-epics.md

**Acceptance Criteria**:

- `README.md` describes each of the following:
  - the automatic save;
  - **Save Layout** and **Restore Layout** as a checkpoint per desktop, saying that Restore now uses the last manual save and that `.previous.json` is the manual save before it;
  - named layouts: what they keep, Save As, load, undo, backups and pending desktops;
  - the `layout` and `help` commands.

  Its Files section lists `Layouts/`, `Layouts/Backups/`, `pending-loads.json` and `<desktop>.saved.json`. `[manual]`

### Docs
**Task**: 5.1  
**Description**: Update "Saving and restarting", "Command line" and "Files".  
**Status**: Pending

---

## Load from the radial menu
**Story**: 6  
**Status**: Pending  
**Blocked by**: Story 1  
**Satisfies**: FR12

**Acceptance Criteria**:

- In the running app, the radial menu's Save action offers the named layouts, up to eight. Choosing one loads it after the confirmation. `[manual]`

### Radial
**Task**: 6.1  
**Description**: Add the choices to `Radial.swift`'s Save action.  
**Status**: Pending

---
