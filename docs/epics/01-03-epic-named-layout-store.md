# Named Layout Store

**Source spec**: docs/specifications/01-spec-named-layouts.md  
**Date**: 2026-12-08  
**Status**: Complete  
**Blocked by**: Epic 01-01, Epic 01-02

## Named layout type and store
**Story**: 1  
**Status**: Complete  
**Blocked by**: —  
**Started**: cpm-next 0.26.0 (2026-12-08)
**Probed**: `JSONEncoder`/`JSONDecoder` with `.iso8601` drop fractional seconds, so only a whole-second date round-trips equal → a date at .25 s encodes as "2026-12-08T00:00:00Z" and decodes unequal; a whole-second date decodes equal (swiftc script, run/probe5.swift); `precomposedStringWithCanonicalMapping` gives NFC → "Cafe\u{301}" (6 UTF-8 bytes) becomes 5 bytes and equals "Caf\u{E9}"; Swift `String ==` already treats the two spellings as equal (same script) (2026-12-08)
**Test run**: 3 (0 full, 3 targeted) — targeted — swift test --filter 'NamedLayoutStoreStory1Tests|EmptyNameStory1Tests': 23 passed, 0 failed in 7s — tree db158e73b336c022f4dacdd0e7b411a6c4082afb — — Sources/StageKeeper/NamedLayouts.swift → NamedLayoutStoreStory1Tests, EmptyNameStory1Tests; Tests/StageKeeperTests/01-03-epic-named-layout-store-1-NamedLayoutStoreTests.swift → NamedLayoutStoreStory1Tests; Tests/StageKeeperTests/01-03-epic-named-layout-store-1-EmptyNameTests.swift → EmptyNameStory1Tests
**Audit**: pass (2026-12-08), 1 findings fixed
**Inline change**: criterion 4's "removes leading dots" removes leading dots with any spaces among them, and `write` refuses a name that comes out empty (`NamedLayoutError.invalidName`) (2026-12-08)
**Signal**: control-red-missing — criterion 3 names a control but was given one red, and that red was the control's case (a store merging by colour), so the main assertion had no red of its own (docs/epics/01-03-epic-named-layout-store.md, do step 4 red pass, audit round 1) — promoted 2026-12-11
**Satisfies**: FR3, FR14, NFR2  
**Effort**: high  
**Independent tests**: Tests/StageKeeperTests/01-03-epic-named-layout-store-1-NamedLayoutStoreTests.swift 65ecb5216d11 (2026-12-08)  
**Amended**: bookmark IDs, whole-second dates, file-name rule without filesystem case folding, backups folder, version handling, atomic writes (2026-12-08) — cited: docs/reviews/01-review-named-layouts-epics.md

**Acceptance Criteria**:

- `NamedLayout` holds:
  - `version`, `name` and `savedAt`;
  - `desktops: [String: Layout]`;
  - `settings: Settings`;
  - `bookmarks: [Pin]`.

  `NamedLayout.make(name:layouts:settings:pins:now:)` clears every window's `windowID` in every stage of every desktop, and every layout's `bootTime`. It sets each bookmark's `windowID` to 0 and its `bootTime` to `Date.distantPast`. The fixture has windows in several stages on two desktops, and every one is checked. `[unit]`
  - Evidence: makeClearsEveryWindowIDAndEveryBootTime, Tests/StageKeeperTests/01-03-epic-named-layout-store-1-NamedLayoutStoreTests.swift:174; makeSetsEveryBookmarksWindowIDToZeroAndBootTimeToDistantPast, Tests/StageKeeperTests/01-03-epic-named-layout-store-1-NamedLayoutStoreTests.swift:216; makeKeepsEveryStageOtherwiseAsGiven, Tests/StageKeeperTests/01-03-epic-named-layout-store-1-NamedLayoutStoreTests.swift:201; makeHoldsTheNameTheTimeAndTheSettings, Tests/StageKeeperTests/01-03-epic-named-layout-store-1-NamedLayoutStoreTests.swift:234 (independent) — red: Expectation failed: (layout.bootTime → 2026-12-06 23:33:20 +0000) == nil with Sources/StageKeeper/NamedLayouts.swift:20 undone (`layout.bootTime = nil`); red: Expectation failed: (bookmark.windowID → 301) == 0 with Sources/StageKeeper/NamedLayouts.swift:28 undone (`pin.windowID = 0`)

- `NamedLayoutStore.write(_:)` writes `Layouts/<file name>.json` through `AtomicFile.write`, on a temporary root. `NamedLayoutStore.load(name:)` reads it back equal (`==`) to what was written. The fixture uses whole-second dates, because dates are encoded as ISO 8601 seconds, and has:
  - two desktops;
  - a labelled stage, a coloured-only stage and a `closed` stage;
  - two stages that share a colour and have windows with the same app and title;
  - a non-default palette;
  - all four global shortcuts;
  - a stage shortcut;
  - two bookmarks. `[unit]`
  - Evidence: writeThenLoadReadsBackEqual, Tests/StageKeeperTests/01-03-epic-named-layout-store-1-NamedLayoutStoreTests.swift:249; writeReplacesTheFileByRenameAndLeavesNoTemporaryFile, Tests/StageKeeperTests/01-03-epic-named-layout-store-1-NamedLayoutStoreTests.swift:281; aWriteThatFailsLeavesTheOldFile, Tests/StageKeeperTests/01-03-epic-named-layout-store-1-NamedLayoutStoreTests.swift:304 (independent) — red: Expectation failed: (loaded.bookmarks → []) == (written.bookmarks → [stagekeeper.Pin(bundleID: "com.example.Notes", appName: "Notes", title: "Shopping", windowID: 0, bootTime: 0001-01-01 00:00:00 +0000, d… (runner text continues) at :274 with mutation of Sources/StageKeeper/NamedLayouts.swift:113: `write` encodes the layout with its bookmarks emptied
- In that round trip, the two stages that share a colour come back as two stages with their own `id`s. Control: a store that merges stages by colour or label fails it. `[unit]`
  - Evidence: stagesThatShareAColourComeBackAsTwoStagesWithTheirOwnIDs, Tests/StageKeeperTests/01-03-epic-named-layout-store-1-NamedLayoutStoreTests.swift:353 (independent; fixture checked by controlAStoreThatMergesByColourOrLabelFailsTheCheck, Tests/StageKeeperTests/01-03-epic-named-layout-store-1-NamedLayoutStoreTests.swift:368) — red: Expectation failed: (Self → NamedLayoutStoreStory1Tests).keepsTheTwinStages(loaded → NamedLayout(version: 1, name: "Work", savedAt: 2026-12-08 00… (runner text continues) at :359 with mutation of Sources/StageKeeper/NamedLayouts.swift:157: `read` gives the second stage of a colour the first one's `id`, keeping both stages
  - Evidence: stagesThatShareAColourComeBackAsTwoStagesWithTheirOwnIDs, Tests/StageKeeperTests/01-03-epic-named-layout-store-1-NamedLayoutStoreTests.swift:353 [control] — red: Expectation failed: (loaded.desktops[Self.deskB]?.stages.count → 2) == 3 with mutation of Sources/StageKeeper/NamedLayouts.swift:157: `read` merges stages by colour, dropping the second
- `NamedLayoutStore.key(for:)` is the comparison key. It trims, normalises to NFC, replaces each `/` and `:` with `-`, removes leading dots, cuts to 200 bytes, and lowercases. `fileName(for:)` is the same, without the lowercasing.
  - `key("Work") == key("work") == key(" WORK ")` as plain string equality, not through the filesystem.
  - `"A/B"`, `"A:B"` and `"A-B"` give one key.
  - `"Work"` and `"Home"` give different keys.
  - The store finds an existing layout by key. `[unit]`
  - Evidence: keyIgnoresCaseAndSurroundingSpaces, Tests/StageKeeperTests/01-03-epic-named-layout-store-1-NamedLayoutStoreTests.swift:380; slashColonAndHyphenGiveOneKey, Tests/StageKeeperTests/01-03-epic-named-layout-store-1-NamedLayoutStoreTests.swift:390; workAndHomeGiveDifferentKeys, Tests/StageKeeperTests/01-03-epic-named-layout-store-1-NamedLayoutStoreTests.swift:398; keyAndFileNameNormaliseToNFC, Tests/StageKeeperTests/01-03-epic-named-layout-store-1-NamedLayoutStoreTests.swift:405; keyAndFileNameRemoveLeadingDots, Tests/StageKeeperTests/01-03-epic-named-layout-store-1-NamedLayoutStoreTests.swift:414; keyAndFileNameCutTo200Bytes, Tests/StageKeeperTests/01-03-epic-named-layout-store-1-NamedLayoutStoreTests.swift:422; fileNameIsTheKeyWithoutLowercasing, Tests/StageKeeperTests/01-03-epic-named-layout-store-1-NamedLayoutStoreTests.swift:436; theStoreFindsAnExistingLayoutByKey, Tests/StageKeeperTests/01-03-epic-named-layout-store-1-NamedLayoutStoreTests.swift:448 (independent) — red: Expectation failed: (a → "Work") == (b → "work") with mutation of Sources/StageKeeper/NamedLayouts.swift:91: `key` without `.lowercased()`
- A file in `Layouts/` that does not decode, or whose `version` is newer than the app knows, is listed by `NamedLayoutStore.list()` as unreadable, with its file name. `load` throws for it and leaves the file in place. `[unit]`
  - Evidence: aFileThatDoesNotDecodeIsListedUnreadableAndLoadThrows, Tests/StageKeeperTests/01-03-epic-named-layout-store-1-NamedLayoutStoreTests.swift:468; aFileWithANewerVersionIsListedUnreadableAndLoadThrows, Tests/StageKeeperTests/01-03-epic-named-layout-store-1-NamedLayoutStoreTests.swift:488 (independent) — red: Expectation failed: (Self.unreadable(entries) → []) == ["Broken.json"] with mutation of Sources/StageKeeper/NamedLayouts.swift:130: `list` drops a file that does not read instead of listing it unreadable
- Backups are stored in `Layouts/Backups/` and listed by `NamedLayoutStore.backups()`, newest first by `savedAt`. `list()` does not include them. `[unit]`
  - Evidence: backupsAreListedNewestFirstBySavedAt, Tests/StageKeeperTests/01-03-epic-named-layout-store-1-NamedLayoutStoreTests.swift:518; listDoesNotIncludeBackups, Tests/StageKeeperTests/01-03-epic-named-layout-store-1-NamedLayoutStoreTests.swift:538 (independent) — red: Expectation failed: (backups.map(\.name) → ["Before load 1", "Before load 3", "Before load 2"]) == ["Before load 2", "Before load 3", "Before load 1"] with mutation of Sources/StageKeeper/NamedLayouts.swift:138: backups sorted oldest first

### Type, keys, store
**Task**: 1.1  
**Description**: New `NamedLayouts.swift`; writes through `AtomicFile`.  
**Status**: Complete

---

## Save As, list, rename and delete
**Story**: 2  
**Status**: Complete  
**Blocked by**: Story 1  
**Started**: cpm-next 0.26.0 (2026-12-08)
**Test run**: 8 (0 full, 8 targeted) — targeted — swift test --filter 'SaveListRenameDeleteStory2Tests|StoredNameStory2Tests|JSONSuffixStory2Tests|NamedLayoutStoreStory1Tests|EmptyNameStory1Tests': 47 passed, 0 failed in 7s — tree 99b4196984ad4f4efd3a7b153719b40b7e707cc8 — — Sources/StageKeeper/NamedLayouts.swift → SaveListRenameDeleteStory2Tests, StoredNameStory2Tests, JSONSuffixStory2Tests, NamedLayoutStoreStory1Tests, EmptyNameStory1Tests; Sources/StageKeeper/main.swift → deferred full run; Tests/StageKeeperTests/01-03-epic-named-layout-store-2-SaveListRenameDeleteTests.swift → SaveListRenameDeleteStory2Tests; Tests/StageKeeperTests/01-03-epic-named-layout-store-2-StoredNameTests.swift → StoredNameStory2Tests, JSONSuffixStory2Tests
**Audit**: pass (2026-12-08), 5 findings fixed — closed on the fourth audit's fixed Warning (a missing red, taken: aNameEndingJSONIsItsOwnLayout fails at Tests/StageKeeperTests/01-03-epic-named-layout-store-2-StoredNameTests.swift:94 with Sources/StageKeeper/NamedLayouts.swift:156 looking the name up with ".json" stripped)
**Signal**: fix-introduced-data-loss — a Suggestion fix (accept "Broken.json" in `layout delete`) stripped ".json" in the shared lookup and then in `delete`, twice letting a save or delete act on another layout (Sources/StageKeeper/NamedLayouts.swift `existing`, `delete`, audit rounds 2 and 3)
**Signal**: requirement-not-in-criteria — FR4's "the name is trimmed" had no criterion, so the store kept names with their spaces; and a rename set the old file aside in a hidden file, which a crash would have lost (Sources/StageKeeper/NamedLayouts.swift `save`, `write(_:replacing:)`, audit round 1) — promoted 2026-12-16
**Satisfies**: FR4, FR5  
**Independent tests**: Tests/StageKeeperTests/01-03-epic-named-layout-store-2-SaveListRenameDeleteTests.swift ed158488318c (2026-12-08)  
**Amended**: stored name on replace, backups not renamable, case-only rename, list floor, `help` instead of no arguments, list prints unreadable files (2026-12-08) — cited: docs/reviews/01-review-named-layouts-epics.md

**Acceptance Criteria**:

- `NamedLayoutStore.save(_:replace:)`:
  - adds one file for a new name;
  - for a name whose key exists, with `replace: true`, replaces that file, so the folder still holds one file for the key, and the stored name takes the new spelling;
  - with `replace: false`, throws `exists(storedName)` and writes nothing.

  Control: a store that writes a new file on every save fails it. `[unit]`
  - Evidence: saveWithoutReplaceThrowsExistsWithTheStoredNameAndWritesNothing, Tests/StageKeeperTests/01-03-epic-named-layout-store-2-SaveListRenameDeleteTests.swift:178; saveAddsOneFileForANewName, Tests/StageKeeperTests/01-03-epic-named-layout-store-2-SaveListRenameDeleteTests.swift:109; twoNamesWithTheSameContentAndTimeAreBothKept, Tests/StageKeeperTests/01-03-epic-named-layout-store-2-SaveListRenameDeleteTests.swift:125; saveWithReplaceReplacesTheFileAndTakesTheNewSpelling, Tests/StageKeeperTests/01-03-epic-named-layout-store-2-SaveListRenameDeleteTests.swift:139 (independent) — red: Expectation failed: an error was expected but none was thrown (at :186) with Sources/StageKeeper/NamedLayouts.swift:164 undone (the `exists` check)
  - Evidence: savingTheSameLayoutTwiceWithReplaceLeavesOneFile, Tests/StageKeeperTests/01-03-epic-named-layout-store-2-SaveListRenameDeleteTests.swift:154 [control]; fixture checked by controlASecondFileForTheSameKeyFailsTheCheck, Tests/StageKeeperTests/01-03-epic-named-layout-store-2-SaveListRenameDeleteTests.swift:166 (independent) — red: Expectation failed: try Self.jsonFiles().count == 1 with mutation of Sources/StageKeeper/NamedLayouts.swift:132: a replacing save writes a new file under a fresh name

- An empty name, or one starting "Before load" in any case, is refused by `save` and by `rename`, and nothing is written. A name containing "Before load" later in it ("My Before load") is accepted. `[unit]`
  - Evidence: saveRefusesAnEmptyOrReservedNameAndWritesNothing, Tests/StageKeeperTests/01-03-epic-named-layout-store-2-SaveListRenameDeleteTests.swift:199; renameRefusesAnEmptyOrReservedNameAndWritesNothing, Tests/StageKeeperTests/01-03-epic-named-layout-store-2-SaveListRenameDeleteTests.swift:215; aNameWithBeforeLoadLaterInItIsAccepted, Tests/StageKeeperTests/01-03-epic-named-layout-store-2-SaveListRenameDeleteTests.swift:227 (independent) — red: Expectation failed: an error was expected but none was thrown (at :205) with mutation of Sources/StageKeeper/NamedLayouts.swift:175: the "Before load" prefix check removed
- `rename(from:to:)` refuses to rename a backup. `[unit]`
  - Evidence: renameRefusesToRenameABackup, Tests/StageKeeperTests/01-03-epic-named-layout-store-2-SaveListRenameDeleteTests.swift:243 (independent) — red: Expectation failed: an error was expected but none was thrown (at :251) with mutation of Sources/StageKeeper/NamedLayouts.swift:204: the lookup also searches `Layouts/Backups/`
- `list()` returns each readable layout once, sorted by name without regard to case. Given files for "gamma", "Alpha" and "beta", it returns exactly ["Alpha", "beta", "gamma"], each with `savedAt`. `[unit]`
  - Evidence: listSortsWithoutRegardToCase, Tests/StageKeeperTests/01-03-epic-named-layout-store-2-SaveListRenameDeleteTests.swift:279; listReturnsEachLayoutOnceSortedByNameWithItsSavedAt, Tests/StageKeeperTests/01-03-epic-named-layout-store-2-SaveListRenameDeleteTests.swift:263 (independent) — red: Expectation failed: Self.readable(try NamedLayoutStore.list()).map(\.name) == ["alpha", "beta", "Delta", "Gamma"] with mutation of Sources/StageKeeper/NamedLayouts.swift:220: case-sensitive sort
- `rename(from:to:)` changes the stored name and the file name, removes the old file, keeps the file count, and keeps every other field equal. A rename to another layout's key in any case is refused and changes nothing. A rename that changes only case ("work" to "Work") is allowed. `[unit]`
  - Evidence: renameChangesTheNameAndFileAndKeepsEverythingElse, Tests/StageKeeperTests/01-03-epic-named-layout-store-2-SaveListRenameDeleteTests.swift:290; renameToAnotherLayoutsKeyInAnyCaseIsRefusedAndChangesNothing, Tests/StageKeeperTests/01-03-epic-named-layout-store-2-SaveListRenameDeleteTests.swift:310; aRenameThatChangesOnlyCaseIsAllowed, Tests/StageKeeperTests/01-03-epic-named-layout-store-2-SaveListRenameDeleteTests.swift:324 (independent) — red: Expectation failed: try Self.jsonFiles() == ["Home.json", "Office.json"] with mutation of Sources/StageKeeper/NamedLayouts.swift:148: rename writes the new file without removing the old one
- `delete(_:)` removes only that layout's file. Control: the other files in `Layouts/` are byte-for-byte unchanged. `[unit]`
  - Evidence: deleteRemovesOnlyThatLayoutsFile, Tests/StageKeeperTests/01-03-epic-named-layout-store-2-SaveListRenameDeleteTests.swift:343 (independent) — red: Expectation failed: try Self.snapshot() == expected (at :357) with Sources/StageKeeper/NamedLayouts.swift:157 undone (the removal)
  - Evidence: deleteRemovesOnlyThatLayoutsFile, Tests/StageKeeperTests/01-03-epic-named-layout-store-2-SaveListRenameDeleteTests.swift:343 [control]; fixture checked by controlAChangedOtherFileFailsTheByteCheck, Tests/StageKeeperTests/01-03-epic-named-layout-store-2-SaveListRenameDeleteTests.swift:364 (independent) — red: Expectation failed: try Self.snapshot() == expected (at :357) with mutation of Sources/StageKeeper/NamedLayouts.swift:157: delete also removes the unreadable files beside it
- The command line has `stagekeeper layout save "<name>" [--replace]`, `layout list` and `layout delete "<name>"`, which call these functions. `layout save` first saves the working layout of each desktop showing, as that desktop, with `Actions.save(automatic: true)`. `stagekeeper help` prints usage listing them. Running with no arguments still starts the menu-bar app. `[manual]`
  - Evidence (manual, 2026-12-08): `case "layout"` in Sources/StageKeeper/main.swift calls `Actions.saveNamed` (Sources/StageKeeper/NamedLayouts.swift), `Actions.describeNamed` (which uses `NamedLayoutStore.list()`) and `NamedLayoutStore.delete`; `saveNamed` checks the name, then saves each desktop in `Desktops.showing()` inside `Desktops.acting(as:)` with `Actions.save(automatic: true)` (the run printed "Saved 15 stages, 30 windows.") before saving the named layout; `.build/debug/stagekeeper help` printed the usage with `layout save`, `layout list` and `layout delete`; with no arguments `command` defaults to "agent" (main.swift, unchanged) — red: n/a — manual
- In a terminal, run these in turn:
  1. `stagekeeper layout save Test`, then `stagekeeper layout list`: "Test" is listed with today's time.
  2. Put an unreadable file in `Layouts/`, then run `layout list`: the file is listed as unreadable.
  3. `stagekeeper layout delete Test`: "Test" is removed. `[manual]`
  - Evidence (manual, 2026-12-08): with `.build/debug/stagekeeper` in a terminal: `layout save Test` then `layout list` printed "Test    2026-12-08 14:05" (run at 14:05); with `Broken-check.json` holding "{ not json" in `Layouts/`, `layout list` printed "Broken-check.json    (unreadable)" (the file was then removed); `layout delete Test` printed "Deleted the layout \"Test\"." and `layout list` printed "No saved layouts." — red: n/a — manual

### Store operations and CLI
**Task**: 2.1  
**Description**: Add the operations, then the `layout` subcommands and `help` in `main.swift`.  
**Status**: Complete

---
