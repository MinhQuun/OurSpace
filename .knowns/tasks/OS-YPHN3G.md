---
id: OS-YPHN3G
title: Stage04 - Authenticated upload duplicate discovery API
status: done
priority: medium
labels: []
createdAt: '2026-11-26T10:04:42.452Z'
updatedAt: '2026-11-26T10:06:54.194Z'
completedAt: '2026-11-26T10:06:54.194Z'
timeSpent: 0
assignee: codex
---
# Stage04 - Authenticated upload duplicate discovery API

## Description

<!-- SECTION:DESCRIPTION:BEGIN -->
<!-- SECTION:DESCRIPTION:END -->

## Acceptance Criteria
<!-- AC:BEGIN -->
- [x] #1 Owner may page ACL-scoped candidates for an existing upload intent without sending digest in URL or receiving storage coordinates.
- [x] #2 Real Next HTTP tests prove own match, foreign denial, private isolation, validation and revoked-session denial.
<!-- AC:END -->

## Implementation Plan

<!-- SECTION:PLAN:BEGIN -->
GET uploadId with duplicates=true and optional after; existing read budget and origin/session checks; service loads owned intent then calls candidate SQL; explicit runtime execute grant.
<!-- SECTION:PLAN:END -->

## Implementation Notes

<!-- SECTION:NOTES:BEGIN -->
Local migration/provisioning/lint/typecheck/build PASS. Real Next HTTP1/1 PASS5.6s. Commitfe4577194fab8077f94b89e0938cd6915f5d4245 pushed; remote master verified. Next explicit duplicate resolution commands and UI.
<!-- SECTION:NOTES:END -->

