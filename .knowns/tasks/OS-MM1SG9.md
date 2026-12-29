---
id: OS-MM1SG9
title: Stage13.08 — M10 Hồ sơ, giao diện, múi giờ và trợ năng
status: done
priority: high
labels:
  - stage13
  - m10
  - p0
createdAt: '2026-12-29T06:30:36.591Z'
updatedAt: '2026-12-29T13:46:49.784Z'
completedAt: '2026-12-29T08:00:35.433Z'
timeSpent: 0
---
# Stage13.08 — M10 Hồ sơ, giao diện, múi giờ và trợ năng

## Description

<!-- SECTION:DESCRIPTION:BEGIN -->
P0-M10-04 / D07–08,19–24 / AC13–15,44–53 / QA04–05,16–18. Source nền 8c8b56da. Đối chiếu Docs/ReviewFindings/Stage-13-P0-Gap-Audit.md.
<!-- SECTION:DESCRIPTION:END -->

## Acceptance Criteria
<!-- AC:BEGIN -->
- [x] #1 Hồ sơ theo trường, media và Couple Theme có kiểm quyền, lịch sử, version
- [x] #2 Độc lập locale/theme, ngày gốc bất biến, keyboard, focus, reduced motion
<!-- AC:END -->

## Implementation Plan

<!-- SECTION:PLAN:BEGIN -->
Đối chiếu BRD và test hiện có. Hồ sơ theo trường, media và Couple Theme có kiểm quyền, lịch sử, version. Độc lập locale/theme, ngày gốc bất biến, keyboard, focus, reduced motion. Kiểm chứng âm/dương trên dữ liệu synthetic, review và ghi bằng chứng trước khi đóng.
<!-- SECTION:PLAN:END -->

## Implementation Notes

<!-- SECTION:NOTES:BEGIN -->
13.05 DONE: 0418 avatar/couple media & live M05 anniversary link (Feb 29 & tz preserved), profile-panel & couple-panel hardened (retryRef, 429/403, AbortController, seqRef, formKey decoupled). M10ProfileHomeTests 2/2 (27.121s), E2E 10/10 desktop+mobile (22.5s), lint/typecheck/build (174 routes, 1m27s). Stage13 Profile Home Reviewer Pass 2 ACCEPT.

Đối chiếu Quality #807, da1f0ae662ff3c6bfb6de7d1d9ef938b74ab00f0, 29/12/2026. 0418, M10ProfileHomeTests, e2e profile/couple-profile và preferences. QA-17 bổ sung phím Enter, ArrowRight với reduced motion trên 3 project, mất ACK sau commit và retry chỉ một version.
<!-- SECTION:NOTES:END -->

