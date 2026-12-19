---
id: OS-DP97R3
title: Stage05.102 — preview Diary snapshots and create destination Pages
status: todo
priority: high
labels:
  - stage05
  - m01
  - p0
  - scope-audit
createdAt: '2026-12-12T23:08:30.806Z'
updatedAt: '2026-12-19T06:20:35.639Z'
timeSpent: 0
spec: Docs/01_OURSPACE_MASTER_SPEC_APPROVED.md
fulfills:
  - M01 DI-04
  - AC-48
  - AC-54
  - AC-57
---
# Stage05.102 — preview Diary snapshots and create destination Pages

## Description

<!-- SECTION:DESCRIPTION:BEGIN -->
DI04 §5.19 §§7.4–7.5 requires insertion preview, actual destination audience confirmation and new-Page destination option. Current snapshot flow selects existing Page with generic confirmation. Extend workflow while preserving source independence, media consent and current ACL at commit. Independently verified missing at99224cd by stage05_complete_review; requires source implementation, meaningful allow/deny and desktop/mobile evidence, independent review and final-source gates before completion.
<!-- SECTION:DESCRIPTION:END -->

## Acceptance Criteria
<!-- AC:BEGIN -->
- [ ] #1 Before confirmation, show the exact saved Diary content and chosen media plus every current reader of the chosen destination, including private Page overrides. Clear consent if the selection or audience changes.
- [ ] #2 Insert into an editable existing Page or atomically create a new inherited Page. Recheck source, effective edit rights, audience, versions and M02 access. Reject changed authorization without an orphan Page or new grants.
- [ ] #3 Protect source independence and provenance, return the destination, and ensure an exact retry after response loss creates no second Page, snapshot, element or media usage.
- [ ] #4 Synthetic PostgreSQL, API and authenticated desktop/mobile tests cover owner and editor success, viewer and changed-audience denial, media consent, replay and independent edits/deletion. Independent review and exact-source Quality pass.
<!-- AC:END -->

## Implementation Plan

<!-- SECTION:PLAN:BEGIN -->
DI-04, AC-48/54/55/57. Use a session-authorized snapshot preview read to project the actual owner and currently authorized readers of the specific Page (or inherited new Page), selected saved text and permitted M02 usages. Bind confirmation to source version, target Page or new-Page book version, media ids and audience. Recheck all at commit with resource locks and permission checks. Reuse create_photobook_page inside the same transaction for new Pages and the existing snapshot writer for provenance and media checks, with exact retry and rollback. Retire direct runtime access to the old unconfirmed API. In the Diary UI show content and destination audience before enabling confirmation. Clear confirmation on changed input or stale preview and offer opening the destination. Verify owner/editor allow, viewer deny, private Page isolation, grant change, inaccessible media, no orphan Page, no duplicate retry and source independence via PostgreSQL and authenticated desktop/mobile. Require independent review and final Quality before acceptance.
<!-- SECTION:PLAN:END -->

