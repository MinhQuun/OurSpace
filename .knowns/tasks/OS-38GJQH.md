---
id: OS-38GJQH
title: Stage10.01 — M07 Money Spaces, ACL và revoke
status: in-progress
priority: high
labels:
  - stage10
  - M07
  - p0
createdAt: '2026-12-26T15:50:57.151Z'
updatedAt: '2026-12-26T15:51:41.765Z'
timeSpent: 0
---
# Stage10.01 — M07 Money Spaces, ACL và revoke

## Description

<!-- SECTION:DESCRIPTION:BEGIN -->
P0-M07-01 · AC-M07-01,44,70–75 · Docs/01 §M07, Docs/ReviewFindings/Stage-10-P0-Gap-Audit.md
<!-- SECTION:DESCRIPTION:END -->

## Acceptance Criteria
<!-- AC:BEGIN -->
- [ ] #1 Giới hạn từng đối tượng, không lộ Private qua tổng, URL, chứng từ, disconnect.
- [ ] #2 Bằng chứng PostgreSQL synthetic, desktop/mobile xác thực và review theo ma trận.
<!-- AC:END -->

## Implementation Plan

<!-- SECTION:PLAN:BEGIN -->
10.01 · Mở rộng schema sau 0357. Dùng quyền tài nguyên M10 và khóa phiên bản, sổ biến động M07, đọc metric M06 trực tiếp. Kiểm thử PostgreSQL và Playwright A/B, sau đó review theo ma trận.
<!-- SECTION:PLAN:END -->

