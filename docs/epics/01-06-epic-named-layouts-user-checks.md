# Named Layouts User Checks

**Source spec**: docs/specifications/01-spec-named-layouts.md  
**Date**: 2026-12-08  
**Status**: Pending  
**Blocked by**: Epic 01-02, Epic 01-04, Epic 01-05

## Checks after install
**Story**: 1  
**Status**: Pending  
**Blocked by**: —  
**Satisfies**: FR1, FR6, FR7, FR8, FR9

**Acceptance Criteria**:

- Rearrange windows without saving, restart the Mac, and log in. Each desktop's stages come back as they were before the restart. `[user]`
- Sleep the Mac with the external displays attached, wake it, and wait 15 s. **Restore Layout** still gives the arrangement from the last manual save, and the stages are as they were before sleep. `[user]`
- Save a layout "Work" with two desktops set up. Change the stages, labels, a colour, a stage shortcut and a bookmark, then load "Work". Both of these hold:
  - the desktop showing comes back as saved, with its labels, colours, shortcut, bookmark and Dock apps;
  - the other desktop comes back as saved when you go to it. `[user]`
- After that load, **Undo Last Load** brings back the arrangement and settings from before it. `[user]`

---
