---
id: OS-H7E0ZX
title: Stage04 - Networked Next upload regression
status: done
priority: medium
labels: []
createdAt: '2026-11-26T01:30:40.975Z'
updatedAt: '2026-11-26T01:31:43.083Z'
completedAt: '2026-11-26T01:31:43.083Z'
timeSpent: 0
assignee: codex
---
# Stage04 - Networked Next upload regression

## Description

<!-- SECTION:DESCRIPTION:BEGIN -->
<!-- SECTION:DESCRIPTION:END -->

## Acceptance Criteria
<!-- AC:BEGIN -->
- [x] #1 Production Next endpoint uploads actual images and owner-only status/retry work over HTTP.
- [x] #2 Foreign sessions revoked sessions malformed and oversized requests are denied; stored bytes match.
<!-- AC:END -->

## Implementation Plan

<!-- SECTION:PLAN:BEGIN -->
Dedicated Playwright config with generated short-lived local Storage credential; synthetic fixtures and exact object cleanup. Test real endpoint then commit/push.
<!-- SECTION:PLAN:END -->

## Implementation Notes

<!-- SECTION:NOTES:BEGIN -->
Pushed351add91af7db3fbd04112bc6f5856579836d1cc; remote equal. Networked production Next E2E1/1 PASS4.1s for JPEG PNG WebP; lint/typecheck PASS.
<!-- SECTION:NOTES:END -->

