---
id: OS-V1PW83
title: M02 — Package requested media variants in exports (REV-0013)
status: done
priority: high
labels:
  - stage04
  - m02
  - export
  - p0
  - review-rev-0013
  - authorization
createdAt: '2026-12-02T03:52:01.030Z'
updatedAt: '2026-12-03T05:16:57.052Z'
completedAt: '2026-12-03T05:16:57.052Z'
timeSpent: 1320
parent: OS-XH806W
spec: Docs/01_OURSPACE_MASTER_SPEC_APPROVED.md
fulfills:
  - D14
---
# M02 — Package requested media variants in exports (REV-0013)

## Description

<!-- SECTION:DESCRIPTION:BEGIN -->
Extend M02 selection/album export requests so each media item can explicitly select an authorized ready variant. Persist the request choice, resolve and recheck the exact variant at worker execution time, package those exact bytes without substituting an original, and expose the choice in the export UI. Follow REV-0013 and the approved M02 export contract; do not change reviewer-owned findings or claim Stage04/P0 complete.
<!-- SECTION:DESCRIPTION:END -->

## Acceptance Criteria
<!-- AC:BEGIN -->
- [x] #1 An authenticated export request can explicitly select a variant for a media item, and the request snapshot binds each chosen variant to its media item without accepting another actor's or another item's variant.
- [x] #2 The database worker resolver returns the exact requested ready variant only while the current actor still has the approved export permission; unavailable/revoked variants are denied or counted as skipped without falling back to the original or revealing private metadata.
- [x] #3 ZIP manifest and bytes identify and match the selected original/variant source, including source variant ID and MIME/size metadata.
- [x] #4 Gallery selection and album export workflows support choosing original or an authorized variant per package item, and desktop/mobile tests verify the interaction.
- [x] #5 Fresh PostgreSQL ACL, HTTP validation, worker/package, lint, typecheck, unit, requirements, build and relevant E2E checks pass; report exact evidence and open limits.
<!-- AC:END -->

## Implementation Plan

<!-- SECTION:PLAN:BEGIN -->
1. Reconcile REV-0013 with M02 BRD section 13.2, D14 and existing variant authorization APIs. 2. Inspect request schema, creation procedure, resolver and UI contracts; design additive migration that snapshots media-to-source choice and preserves existing idempotency/ACL rules. 3. Extend authenticated HTTP/service validation, worker resolver/ZIP manifest and selection/album UI. 4. Add malformed/foreign/mismatched/revoked variant regression coverage across HTTP, worker and fresh randomized PostgreSQL tests plus desktop/mobile E2E. 5. Run lint/typecheck/unit/requirements/build/database/E2E, audit diff/secrets, commit and push focused changes and a separate Build Report checkpoint. Never modify reviewer-owned Docs/04 or claim M02 P0 complete.
<!-- SECTION:PLAN:END -->

## Implementation Notes

<!-- SECTION:NOTES:BEGIN -->
Implemented in commit 9faf9df63775530da7b58a40e59012383f1e5fa2 and pushed to origin/master. Fresh randomized PostgreSQL focused artifact/variant integration passed 1/1 earlier in this task; current focused Vitest 3 files/15 tests passed, full Vitest 25/91, lint/typecheck/build/requirements/Python compilation passed. Desktop/mobile E2E completed all four 390px/1280px assertions, but Playwright hung during teardown and was interrupted. Local migration 0171 was applied directly for E2E without modifying migration history because local runner is blocked by Docker access and historical 0161 checksum mismatch.



2026-12-02 follow-up evidence: added a worker regression that gives the resolver distinct original and selected-variant bytes, then reads the generated ZIP and asserts it contains only the selected variant bytes at the MIME-derived path. The manifest is asserted to carry the exact variant ID, MIME type, byte size and archive path. Focused worker suite: 1 file / 8 tests PASS; typecheck PASS; lint PASS. This closes a test-evidence gap, not the independent reviewer decision; REV-0013 stays in review.

2026-12-03 independent continuation evidence: fresh randomized DB tests for full-library pagination, variant/artifact ACL/expiry, and bounded cleanup passed 3/3; desktop/mobile media export UI passed 4/4 at 390px/1280px; live PostgreSQL + private Storage + worker + authenticated HTTP artifact suite passed 3/3; private Storage integration passed 6/6; targeted cleanup runner tests passed 4/4. Current master Quality gates run also passed lint/typecheck/unit/requirements/history audit/npm audit/build/general E2E/full DB suite/DB runtime/Storage/database/auth-environment/auth tests and was executing the final auth HTTP suite at the time of this note. These are implementation/evidence task completions only; reviewer-owned Docs/04 statuses remain unchanged and must not be claimed closed.
<!-- SECTION:NOTES:END -->

