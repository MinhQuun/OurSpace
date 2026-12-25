---
id: OS-EB59PT
title: Stage08.02 — M04 Two-account collaboration, conflicts, revoke and network retry
status: done
priority: high
labels:
  - stage08,M04,p0
createdAt: '2026-12-25T14:49:42.265Z'
updatedAt: '2026-12-25T15:14:17.131Z'
completedAt: '2026-12-25T15:14:17.131Z'
timeSpent: 0
assignee: antigravity
spec: Docs/01_OURSPACE_MASTER_SPEC_APPROVED.md
fulfills:
  - AC-M04-23,AC-M04-24,AC-M04-58,AC-M04-61,AC-M04-67
---
# Stage08.02 — M04 Two-account collaboration, conflicts, revoke and network retry

## Description

<!-- SECTION:DESCRIPTION:BEGIN -->
P0-M04-06. D18,D21. AC-M04-23..24,58,61,67. UC-M04-20.
<!-- SECTION:DESCRIPTION:END -->

## Acceptance Criteria
<!-- AC:BEGIN -->
- [x] #1 Independent additions, field-level merge, consistent reorder convergence, and explicit 409 conflict resolution for competing same-field edits.
- [x] #2 Mid-session editor revocation blocks writes immediately; network failure retains draft and commandId with no false Saved state and safe idempotent retry.
<!-- AC:END -->

## Implementation Plan

<!-- SECTION:PLAN:BEGIN -->
08.02 · D05–07,09,10,18,21. Kiểm tra migration 0342 và hợp đồng M03/M05. Sửa ACL Place, thứ tự và xung đột khi lưu, xác minh PostgreSQL và Playwright hai phiên desktop/mobile (AC 11–20,23–24,48–49,58,61,67).
<!-- SECTION:PLAN:END -->

## Implementation Notes

<!-- SECTION:NOTES:BEGIN -->
08.02 · Migration 0342, /api/trips, itinerary/. Hai phiên Playwright A/B thêm và reorder cạnh tranh, 409 kèm đối chiếu, offline/reconnect, 403 sau revoke, mất ACK vẫn một Activity. PostgreSQL kiểm tra merge title/notes/time, cancelled và frozen. PostgreSQL chọn lọc 5/5 và bổ sung 2/2 (1 ca chạy lại), desktop/mobile M04 6/6 và M03 2/2. Tự rà soát. Review độc lập và Quality cuối thuộc OS-PNGPKG.
<!-- SECTION:NOTES:END -->

