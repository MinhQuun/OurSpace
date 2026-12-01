---
id: OS-JJPG7E
title: Stage04 - Retain hidden viewer draft with authorization recheck
status: done
priority: medium
labels: []
createdAt: '2026-11-27T00:05:43.827Z'
updatedAt: '2026-11-27T00:12:24.498Z'
completedAt: '2026-11-27T00:12:24.498Z'
timeSpent: 0
assignee: codex
---
# Stage04 - Retain hidden viewer draft with authorization recheck

## Description

<!-- SECTION:DESCRIPTION:BEGIN -->
Keep in-memory draft across tab visibility changes, mask private viewer until live metadata authorization recheck succeeds, clear on lost access/session, no browser storage.
<!-- SECTION:DESCRIPTION:END -->

## Acceptance Criteria
<!-- AC:BEGIN -->
- [x] #1 Switching tab preserves in-memory draft while viewer content is masked; return requires successful live detail authorization.
- [x] #2 Recheck failure stays masked with retry; lost access/session clears viewer and gallery.
- [x] #3 Desktop/mobile tests use actual backend for return authorization and session loss; lint/typecheck/build pass.
<!-- AC:END -->

## Implementation Plan

<!-- SECTION:PLAN:BEGIN -->
Separate gallery initial load from visibility handling; open Viewer owns visibility. Keep image/editor mounted in hidden wrapper, revalidate selected media on visible/pageshow, abort superseded checks. Preserve original edit version to surface real conflicts. No browser storage.
<!-- SECTION:PLAN:END -->

## Implementation Notes

<!-- SECTION:NOTES:BEGIN -->
ef8ef10e8e65638a4f0fafb490bd751d92ae88d8 pushed, remote SHA verified. Lint/typecheck/build PASS; owner desktop/mobile2/2PASS46.3s with controlled visibility events and real backend; shared2/2passed same build. Draft retained, masked on recheck failure, revoked session clears. OS switching not physically verified.
<!-- SECTION:NOTES:END -->

