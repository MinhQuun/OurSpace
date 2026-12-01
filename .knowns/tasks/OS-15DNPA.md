---
id: OS-15DNPA
title: Patch Next security advisories discovered during Stage04 validation
status: done
priority: medium
labels: []
createdAt: '2026-11-25T14:10:43.692Z'
updatedAt: '2026-11-25T14:12:58.048Z'
completedAt: '2026-11-25T14:12:58.048Z'
timeSpent: 0
assignee: codex
---
# Patch Next security advisories discovered during Stage04 validation

## Description

<!-- SECTION:DESCRIPTION:BEGIN -->
<!-- SECTION:DESCRIPTION:END -->

## Acceptance Criteria
<!-- AC:BEGIN -->
- [x] #1 Pinned Next and matching lint config are patched; production audit has zero findings.
- [x] #2 Lint typecheck build and relevant unit/HTTP regression pass; commit and push verified.
<!-- AC:END -->

## Implementation Plan

<!-- SECTION:PLAN:BEGIN -->
Upgrade same release line to 16.4.6, validate dependencies and app, preserve unrelated WIP, commit push and record.
<!-- SECTION:PLAN:END -->

## Implementation Notes

<!-- SECTION:NOTES:BEGIN -->
Pushed c9118a8f7df9fa4d863b0100a4c295300d4c8892; remote SHA equal. npm audit0; lint/typecheck/build PASS; unit21/21 and HTTP4/4 PASS.
<!-- SECTION:NOTES:END -->

