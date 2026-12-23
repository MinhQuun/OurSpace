---
id: OS-0PVXTE
title: Stage06.15 — M05 linked content and scheduled reveal privacy
status: todo
priority: high
labels:
  - stage06
  - M05
  - P0
createdAt: '2026-12-21T09:32:36.312Z'
updatedAt: '2026-12-23T02:24:56.631Z'
timeSpent: 0
spec: Docs/01_OURSPACE_MASTER_SPEC_APPROVED.md
fulfills:
  - M05 D20
  - AC-M05-60..63
  - M05 §23.1
---
# Stage06.15 — M05 linked content and scheduled reveal privacy

## Description

<!-- SECTION:DESCRIPTION:BEGIN -->
Complete M05-side source contracts for linked Media, Diary, Special Moments and other approved integrations with per-source authorization. Protect linked metadata across calendar, notifications, search and export.
<!-- SECTION:DESCRIPTION:END -->

## Acceptance Criteria
<!-- AC:BEGIN -->
- [ ] #1 M01/M02 references remain independent and unavailable links are hidden without deleting the Event or granting source access.
- [ ] #2 M08 unrevealed content and time metadata remain protected even on shared anniversaries. Verify before and after reveal and after revoke.
- [ ] #3 Audit M06/M09/M10 contracts and prove allow/deny paths in PostgreSQL and authenticated desktop/mobile tests.
<!-- AC:END -->

## Implementation Plan

<!-- SECTION:PLAN:BEGIN -->
Trace resource and reveal checks at source, mapping each approved contract to M05. Implement reference-only links and per-viewer projections. Exercise denial, revoke, deletion, reveal and replay on fresh PostgreSQL and both browser projects.
<!-- SECTION:PLAN:END -->

## Implementation Notes

<!-- SECTION:NOTES:BEGIN -->
Stage 06.18 audit after M05 06.17 push `7d200f2c64524dda6ec49d9fc65053f88bb9930a`: approved AC-M05-60..63 are at master spec lines 7359-7362. M05 migration 0301 and its current source API support only M03/M04 resource links; M01 Diary and M02 Media are not connected to M05 UI/API. M02 already has the M05 `event` usage contract in migration 0194 and `MediaService.linkUsage`; each media read can recheck the live source ACL. M08 BRD requires existence, metadata, content and attachment permissions to stay separate and says Secret scheduled content must not appear in Calendar before reveal. This checkout has no M08 app module or M08 domain migrations; only the schema rename/registry exists. M05 cannot verify an actual pre-reveal/post-reveal/revoke transition against an M08 source that is absent. ACs remain unchecked; do not fake the reveal state or import M08 into Stage 06. Next implementation/review should add only M05-side reference projections backed by live source authorization and record M08 integration as a precise dependency until a real M08 contract exists.



M05 06.18 local implementation on top of pushed `7d200f2c64524dda6ec49d9fc65053f88bb9930a`: migration 0305 adds a no-store M05 projection over M02's existing `event` media-usage links. It returns only live media whose Event and media ACL both allow the current actor and whose source is not deleted; it never copies the asset. Event Detail now supports M02 picker references and safe unlink under the M02 owner/usage-creator rule. Fresh synthetic PostgreSQL test `test_m05_event_media_reference_rechecks_media_acl_and_never_copies_source` passed 1/1; authenticated desktop and Pixel 7 source-links E2E passed 4/4, including link, partner deny, media grant allow, revoke hide and unlink without deleting Event or Media. Fresh runtime provisioning now explicitly grants the existing M02 usage functions and the new M05 projection. This only covers the M02 Media part: M01 Diary references remain absent, and the checkout still has no M08 app/schema/reveal transition. All three task ACs remain open pending those contracts, full search/reminder/export projection coverage and independent review.
<!-- SECTION:NOTES:END -->

