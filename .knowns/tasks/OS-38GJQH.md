---
id: OS-38GJQH
title: Stage10.01 — M07 Money Spaces, ACL và revoke
status: done
priority: high
labels:
  - stage10
  - M07
  - p0
createdAt: '2026-12-26T15:50:57.151Z'
updatedAt: '2026-12-27T06:17:31.520Z'
completedAt: '2026-12-27T06:17:31.520Z'
timeSpent: 0
---
# Stage10.01 — M07 Money Spaces, ACL và revoke

## Description

<!-- SECTION:DESCRIPTION:BEGIN -->
P0-M07-01 · AC-M07-01,44,70–75 · Docs/01 §M07, Docs/ReviewFindings/Stage-10-P0-Gap-Audit.md
<!-- SECTION:DESCRIPTION:END -->

## Acceptance Criteria
<!-- AC:BEGIN -->
- [x] #1 Giới hạn từng đối tượng, không lộ Private qua tổng, URL, chứng từ, disconnect.
- [x] #2 Bằng chứng PostgreSQL synthetic, desktop/mobile xác thực và review theo ma trận.
<!-- AC:END -->

## Implementation Plan

<!-- SECTION:PLAN:BEGIN -->
10.01 · Mở rộng schema sau 0357. Dùng quyền tài nguyên M10 và khóa phiên bản, sổ biến động M07, đọc metric M06 trực tiếp. Kiểm thử PostgreSQL và Playwright A/B, sau đó review theo ma trận.
<!-- SECTION:PLAN:END -->

## Implementation Notes

<!-- SECTION:NOTES:BEGIN -->
Stage 10.11 DONE (2026-12-27): REV-0083, M07-NEW-03 & M07-NEW-04 VERIFIED_FIXED by M07 Independent Reviewer (ACCEPT); Quality #793 PASS all 3 jobs on exact source SHA 6beba65c0dd5401a13eb6dc3b380fff042684016 (https://github.com/MinhQuun/OurSpace/actions/runs/52064710207: postgres 28m 18s, application 25m 51s, verify 3s, total 28m 28s).
<!-- SECTION:NOTES:END -->

