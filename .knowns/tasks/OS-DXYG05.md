---
id: OS-DXYG05
title: REV-0008 — stream M02 export assembly and delivery with bounded memory
status: in-progress
priority: high
labels:
  - M02
  - Stage04
  - review-finding
createdAt: '2026-12-02T01:48:42.465Z'
updatedAt: '2026-12-02T02:07:36.894Z'
timeSpent: 0
parent: OS-XH806W
spec: Docs/04_OURSPACE_REVIEW_FINDINGS.md
fulfills:
  - OS-XH806W AC 1
---
# REV-0008 — stream M02 export assembly and delivery with bounded memory

## Description

<!-- SECTION:DESCRIPTION:BEGIN -->
Resolve the export worker/storage/artifact peak-memory amplification without adding a product quota. Build and deliver the existing 500 MiB technical maximum with bounded per-file/chunk memory, preserve integrity checks and authorization ordering, and verify process memory or deterministic chunk bounds.
<!-- SECTION:DESCRIPTION:END -->

## Acceptance Criteria
<!-- AC:BEGIN -->
<!-- AC:END -->

## Implementation Plan

<!-- SECTION:PLAN:BEGIN -->
1. Preserve approved M02 export semantics and the current configured byte maximum. 2. Stream ZIP assembly through bounded chunks into a private temporary artifact, hashing and counting bytes while writing. 3. Upload using a known Content-Length and stream; verify Storage by hashing/discarding rather than retaining a full readback. 4. Stream authenticated download only after a full integrity verification and fresh DB authorization recheck. 5. Add deterministic bounded-chunk/memory regression tests and run focused + full validation. 6. Update review/build report and push small commits.
<!-- SECTION:PLAN:END -->

## Implementation Notes

<!-- SECTION:NOTES:BEGIN -->
2026-12-02: committed/pushed streaming assembly, Storage upload/read-back verification, and artifact delivery as a229663820c35da749476c38067efa2264d646f1. Lint/typecheck/build, 25 Vitest files/89 tests, requirements 11/11, Storage integration 6/6, E2E 4/4 passed. Deterministic app chunks are <=64 KiB and ZIP bytes equal legacy output. Keep task in progress: worker retains source buffers up to the existing aggregate limit and maximum-size/concurrent worker RSS remains unmeasured; do not mark acceptance criteria complete. See Docs/04_OURSPACE_REVIEW_FINDINGS.md REV-0008.
<!-- SECTION:NOTES:END -->

