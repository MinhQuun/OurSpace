---
id: OS-WPBWQF
title: Stage05.93 — support image pattern backgrounds and sticker replacement
status: in-progress
priority: high
labels:
  - stage05
  - m01
  - p0
  - scope-audit
createdAt: '2026-12-12T23:08:06.668Z'
updatedAt: '2026-12-17T05:33:11.151Z'
timeSpent: 0
spec: Docs/01_OURSPACE_MASTER_SPEC_APPROVED.md
fulfills:
  - M01 §6.4
  - M01 PB-07
---
# Stage05.93 — support image pattern backgrounds and sticker replacement

## Description

<!-- SECTION:DESCRIPTION:BEGIN -->
M01 §6.4/PB-07 requires color/image/pattern background choices and replacing a sticker selection. Current background only accepts color and stickers only insert/delete. Implement in-place sticker replacement and real asset-authorized background choices consistently through edit/read/export/history. Independently verified missing at99224cd by stage05_complete_review; requires source implementation, meaningful allow/deny and desktop/mobile evidence, independent review and final-source gates before completion.
<!-- SECTION:DESCRIPTION:END -->

## Acceptance Criteria
<!-- AC:BEGIN -->
- [ ] #1 Background choices accept only color, allowlisted image/pattern variants, and reset; sticker replacement updates one selected sticker in place while preserving identity and layout.
- [ ] #2 Background image reads enforce current media ACL in draft, published, PDF, publication history, and draft revision history; publish/restore reject unavailable audience assets and restore rebuilds active media usage links.
- [ ] #3 Database coverage verifies allow/deny, versioning/idempotent retry after source ACL loss, publication, history projection, and restore usage links; authenticated desktop and mobile E2E verifies saved sticker/background behavior and rendered editor/PDF backgrounds.
- [ ] #4 Task remains open until independent review and exact-source quality CI both approve the final commit.
<!-- AC:END -->

## Implementation Plan

<!-- SECTION:PLAN:BEGIN -->
1. Map current page background, asset authorization, sticker insert/delete, version history, reader/export projections, and tests against M01 §6.4/PB-07. 2. Define backward-compatible persisted contracts for color/image/pattern backgrounds and selected-sticker replacement, including authorization, optimistic concurrency, idempotency, and read/export behavior. 3. Implement DB/API/UI and migration changes in the M01 module, leaving all pre-existing M05/user files untouched. 4. Add meaningful allow/deny integration coverage and authenticated desktop/mobile E2E on synthetic data. 5. Run lint, typecheck, build and targeted DB/E2E validation; obtain independent source review and exact-source CI evidence. 6. Update the Stage05 evidence report and close this task only after all acceptance evidence is verified.
<!-- SECTION:PLAN:END -->

## Implementation Notes

<!-- SECTION:NOTES:BEGIN -->
Starting after Docker status was independently confirmed running (Engine 29.10.1; DB/Auth/Storage healthy). Initial sandbox Docker API call was permission-denied; approved read-only host check confirmed the engine is healthy.

Review follow-up: 0270 now filters image backgrounds in draft/published and draft revision projections, validates publication/restore audience access. 0271 filters historical publication reads and rebuilds active background media usage links during both publication and draft-revision restore. Synthetic PostgreSQL integration covers no-access projection, publication deny/allow, restore usage link, history filtering after media deletion, and replay after can_read_resource=false. Authenticated editor/PDF canvas desktop+mobile E2E passes 2/2. Independent review and final exact-source CI still pending.
<!-- SECTION:NOTES:END -->

