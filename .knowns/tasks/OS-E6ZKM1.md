---
id: OS-E6ZKM1
title: Stage05.8 — M01 Page Manager structure operations
status: in-progress
priority: high
labels:
  - stage05
  - m01
  - p0
  - photobook
  - page-manager
  - mobile
createdAt: '2026-12-03T10:06:39.438Z'
updatedAt: '2026-12-03T10:07:24.505Z'
timeSpent: 0
parent: OS-P6KX1A
spec: Docs/01_OURSPACE_MASTER_SPEC_APPROVED.md
fulfills:
  - D08
  - AC-46
---
# Stage05.8 — M01 Page Manager structure operations

## Description

<!-- SECTION:DESCRIPTION:BEGIN -->
Implement remaining M01 P0 Page Manager operations from approved BRD PB-05: add blank Page, duplicate with new stable Page and element IDs, delete with explicit recovery/confirmation behavior, and reorder without changing Page IDs. Owners may manage every Book Page; Editors may manage only Pages authorized by current Book/Page grants. Private overrides must remain deny-by-default for other readers, Published snapshots remain immutable, and all actions are confirmed/versioned/idempotent where the approved behavior requires. Multi-session real-time ordering and concurrent delete recovery remain covered by the separate realtime collaboration work.
<!-- SECTION:DESCRIPTION:END -->

## Acceptance Criteria
<!-- AC:BEGIN -->
- [ ] #1 Owner and explicitly authorized Editor structure controls create a blank Page, duplicate the selected Page with a fresh Page ID and fresh element IDs, and never copy access grants; unauthorized roles cannot read or mutate these controls.
- [ ] #2 Reorder preserves all stable Page IDs, content and per-Page privacy modes, persists a valid dense order, and uses version fencing with clear conflict feedback; mobile has non-drag Move Up/Down controls and all controls are keyboard accessible.
- [ ] #3 Fresh PostgreSQL/API and desktop/mobile browser regressions cover allowed/denied roles, retries, duplicate identity/content rules, delete/restore, reorder identity/order, private-page propagation, and stale conflicts; full lint/typecheck/unit/requirements/build checks pass.
- [ ] #4 Page deletion confirms impact and provides an undo/restore path for a Page changed or deleted during another session's edit; source M02 media is never deleted. Preserve Book opening/last-page validity and immutable Published snapshots; do not invent a Page retention deadline absent an approved rule.
<!-- AC:END -->

## Implementation Plan

<!-- SECTION:PLAN:BEGIN -->
1. Read approved BRD PB-05 and current Page schema/command/authorization boundaries; inspect relevant Next.js/database guides before coding. 2. Define additive, idempotent/version-fenced server commands for add blank, duplicate, delete, and reorder without modifying published snapshots or changing stable Page IDs on reorder. 3. Add same-origin authenticated/rate-limited APIs and owner/approved-editor controls that work with keyboard/touch on desktop and mobile. 4. Add PostgreSQL/API/service regressions for permissions, command retries, stable IDs/order, content/privacy behavior, delete/recovery and stale version errors. 5. Run unit, requirements, lint, typecheck, build, and desktop/mobile E2E; inspect secrets/diff; commit and push this task; verify CI, update Build Report, reread the complete Findings document, then continue the next M01 P0 task.
<!-- SECTION:PLAN:END -->

## Implementation Notes

<!-- SECTION:NOTES:BEGIN -->
Role scope corrected after reading approved M01 BRD sections 9.1–9.3: Owner can manage all Pages; Editor can mutate only within current Page/Book grants. Page-specific overrides take precedence except Owner. PB-05 requires a recovery path when deleting a Page another person is editing; no additional retention period is assumed.
<!-- SECTION:NOTES:END -->

