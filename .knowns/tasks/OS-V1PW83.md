---
id: OS-V1PW83
title: M02 — Package requested media variants in exports (REV-0013)
status: in-progress
priority: high
labels:
  - stage04
  - m02
  - export
  - p0
  - review-rev-0013
  - authorization
createdAt: '2026-12-02T03:52:01.030Z'
updatedAt: '2026-12-02T03:52:01.030Z'
timeSpent: 0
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
- [ ] #1 An authenticated export request can explicitly select a variant for a media item, and the request snapshot binds each chosen variant to its media item without accepting another actor's or another item's variant.
- [ ] #2 The database worker resolver returns the exact requested ready variant only while the current actor still has the approved export permission; unavailable/revoked variants are denied or counted as skipped without falling back to the original or revealing private metadata.
- [ ] #3 ZIP manifest and bytes identify and match the selected original/variant source, including source variant ID and MIME/size metadata.
- [ ] #4 Gallery selection and album export workflows support choosing original or an authorized variant per package item, and desktop/mobile tests verify the interaction.
- [ ] #5 Fresh PostgreSQL ACL, HTTP validation, worker/package, lint, typecheck, unit, requirements, build and relevant E2E checks pass; report exact evidence and open limits.
<!-- AC:END -->

## Implementation Plan

<!-- SECTION:PLAN:BEGIN -->
1. Reconcile REV-0013 with M02 BRD section 13.2, D14 and existing variant authorization APIs. 2. Inspect request schema, creation procedure, resolver and UI contracts; design additive migration that snapshots media-to-source choice and preserves existing idempotency/ACL rules. 3. Extend authenticated HTTP/service validation, worker resolver/ZIP manifest and selection/album UI. 4. Add malformed/foreign/mismatched/revoked variant regression coverage across HTTP, worker and fresh randomized PostgreSQL tests plus desktop/mobile E2E. 5. Run lint/typecheck/unit/requirements/build/database/E2E, audit diff/secrets, commit and push focused changes and a separate Build Report checkpoint. Never modify reviewer-owned Docs/04 or claim M02 P0 complete.
<!-- SECTION:PLAN:END -->

