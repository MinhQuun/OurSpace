---
id: OS-YRZA51
title: Stage05.19 — M01 Advanced Editor move and resize Page elements
status: todo
priority: high
labels:
  - stage05
  - m01
  - p0
  - advanced-editor
  - canvas
  - page-layout
createdAt: '2026-12-06T06:38:30.816Z'
updatedAt: '2026-12-06T06:39:49.849Z'
timeSpent: 66
---
# Stage05.19 — M01 Advanced Editor move and resize Page elements

## Description

<!-- SECTION:DESCRIPTION:BEGIN -->
Add a real Advanced Editor canvas operation for moving and resizing existing Photobook Page text/image elements. Store stable normalized geometry without changing media source references, protect writes with current Page ACL, expected Page version, idempotency/audit/outbox, and wire pointer/touch controls that work at desktop and mobile sizes. This is an incremental slice and does not claim Advanced Editor P0 complete.
<!-- SECTION:DESCRIPTION:END -->

## Acceptance Criteria
<!-- AC:BEGIN -->
<!-- AC:END -->

## Implementation Notes

<!-- SECTION:NOTES:BEGIN -->
Deferred after inspecting current Book detail: the Published Reader exposes only the first Page to read-only users, leaving the more direct M01 P0 Reader page-navigation gap ahead of Advanced Editor layout work. Return to this task after the Reader path is complete.
<!-- SECTION:NOTES:END -->

