---
id: OS-CWGQ09
title: Stage12.01 — M09 Source Resolver và Interaction Modes M01–M08
status: done
priority: high
labels:
  - stage12,m09,p0
createdAt: '2026-12-29T03:04:48.783Z'
updatedAt: '2026-12-29T05:48:30.796Z'
completedAt: '2026-12-29T05:48:30.796Z'
timeSpent: 0
spec: Docs/01_OURSPACE_MASTER_SPEC_APPROVED.md
fulfills:
  - P0-M09-04
  - P0-M09-05
  - D01
  - D02
  - D14
  - D15
  - CI-13
  - CI-15
---
# Stage12.01 — M09 Source Resolver và Interaction Modes M01–M08

## Description

<!-- SECTION:DESCRIPTION:BEGIN -->
P0-M09-04, P0-M09-05 · D01,D02,D14–D20 · CI-13,CI-15 · BR-M09-01,05,11,12,44–55 · Allowlist 20 target M01–M08, mode chỉ thu hẹp quyền, không suy quyền comment/react từ Viewer/Editor/Shared, cổng M08 DEC-02.A4.
<!-- SECTION:DESCRIPTION:END -->

## Acceptance Criteria
<!-- AC:BEGIN -->
- [ ] #1 Resolve đúng 20 target allowlist M01–M08 và từ chối target ngoài danh mục (layer, booking, task, settlement, capsule_item, surprise_draft)
- [ ] #2 Hỗ trợ 4 mode both/reactions_only/comments_only/read_only; mode chỉ thu hẹp quyền nguồn; Viewer/Editor thiếu capability tường minh bị từ chối
- [ ] #3 M08 Secret/Sealed/pre-Delivered/A-opened-B-unopened bị chặn đúng DEC-02.A4 và D35 Space state; M07 không lộ amount/payer/receipt
<!-- AC:END -->

