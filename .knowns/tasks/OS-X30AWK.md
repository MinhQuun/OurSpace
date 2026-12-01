---
id: OS-X30AWK
title: Stage04 - Metadata draft exit guard
status: done
priority: medium
labels: []
createdAt: '2026-11-27T00:00:50.174Z'
updatedAt: '2026-11-27T00:04:50.676Z'
completedAt: '2026-11-27T00:04:50.676Z'
timeSpent: 0
assignee: codex
---
# Stage04 - Metadata draft exit guard

## Description

<!-- SECTION:DESCRIPTION:BEGIN -->
Confirm before discarding unsaved/uncertain metadata on close/Escape/prev-next/browserBack; cancel preserves form. beforeunload guard for browser navigation. Explicitly warn pending write may already have committed.
<!-- SECTION:DESCRIPTION:END -->

## Acceptance Criteria
<!-- AC:BEGIN -->
- [x] #1 Dirty or uncertain draft prompts before close/Escape/navigation; cancel preserves draft; accept discards only local form and does not claim undoing committed writes.
- [x] #2 Browser Back cancel restores modal history; accepted exit returns gallery; clean form exits normally.
- [x] #3 Desktop/mobile actual backend tests cover draft close/change/back cancellation and explicit discard; lint/typecheck/build pass.
<!-- AC:END -->

## Implementation Plan

<!-- SECTION:PLAN:BEGIN -->
MetadataEditor reports dirty/pending state to Viewer via stable ref callback. Viewer central confirmation gates dismiss/move/popstate; beforeunload protects page exit. ACL denial still clears immediately. No browser storage persistence.
<!-- SECTION:PLAN:END -->

## Implementation Notes

<!-- SECTION:NOTES:BEGIN -->
69d4c539acb7e073a3d90631de6edf9ab76e37b6 pushed; remote SHA equal. Lint/typecheck/build PASS; real browser4/4PASS54.9s close/change/Back cancellation & discard plus shared revoke/freeze regression. beforeunload implemented but browser-specific prompts not verified. Hidden-document privacy cleanup still discards draft; next reconcile retention/revalidation.
<!-- SECTION:NOTES:END -->

