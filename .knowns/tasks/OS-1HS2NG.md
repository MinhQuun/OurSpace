---
id: OS-1HS2NG
title: Stage04 - Decode and validate raster upload bytes
status: done
priority: medium
labels: []
createdAt: '2026-11-25T14:20:02.572Z'
updatedAt: '2026-11-25T14:21:12.478Z'
completedAt: '2026-11-25T14:21:12.478Z'
timeSpent: 0
assignee: codex
---
# Stage04 - Decode and validate raster upload bytes

## Description

<!-- SECTION:DESCRIPTION:BEGIN -->
<!-- SECTION:DESCRIPTION:END -->

## Acceptance Criteria
<!-- AC:BEGIN -->
- [x] #1 JPEG PNG WebP are fully decoded with configured byte pixel and time limits; hash and dimensions derive from bytes.
- [x] #2 Forged MIME corrupt/truncated images and unsupported content fail closed in real decoder tests.
<!-- AC:END -->

## Implementation Plan

<!-- SECTION:PLAN:BEGIN -->
Use pinned Sharp directly; signature allowlist before decoding, strict full decode and bounded output. HEIC and video decoder integration remain separate required P0 work.
<!-- SECTION:PLAN:END -->

## Implementation Notes

<!-- SECTION:NOTES:BEGIN -->
Pushed fa721f0e933b47bd599dc65b30e8762e5977989c; remote verified equal. lint/typecheck and25 unit tests PASS. HEIC/video and real upload orchestration remain required.
<!-- SECTION:NOTES:END -->

