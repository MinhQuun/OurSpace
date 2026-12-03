---
id: OS-7YZ1H7
title: Stage05.6 — M01 Page privacy override command
status: in-progress
priority: high
labels:
  - stage05
  - m01
  - p0
  - photobook
  - page-acl
  - review-rev-0018
createdAt: '2026-12-03T09:25:46.348Z'
updatedAt: '2026-12-03T09:34:18.594Z'
timeSpent: 0
parent: OS-P6KX1A
spec: Docs/01_OURSPACE_MASTER_SPEC_APPROVED.md
fulfills:
  - D08
  - AC-46
---
# Stage05.6 — M01 Page privacy override command

## Description

<!-- SECTION:DESCRIPTION:BEGIN -->
Implement the server-side M01 D08 / PB-05 Page privacy override command. The authenticated Book Owner can switch a Page between inherited Book access and a private override. Preserve stable Page identity/order and immutable Published content; every Draft and Published Reader projection must recheck current Page ACL, so a private Page is omitted for non-authorized readers without exposing its title, content, thumbnail, counts, or preview. Editors may change Page content only with the required explicit Page grant. This task covers the additive database command, server service, authenticated same-origin API route, and unit/HTTP/PostgreSQL regression. Page Manager UI is a dependent task.
<!-- SECTION:DESCRIPTION:END -->

## Acceptance Criteria
<!-- AC:BEGIN -->
- [ ] #1 Only the authenticated Book Owner can set a Page to inherited or private using a confirmed versioned command; Editors and Viewers cannot mutate Page access mode.
- [ ] #2 Exact command retries are idempotent; mismatched replay and stale Page versions fail without changing Page mode, and successful changes create one audit event and one outbox event.
- [ ] #3 The existing Draft and immutable Published Reader projections recheck current Page ACL so a private Page and its metadata are omitted from unauthorized reads; restoring inherited mode restores Book access.
- [ ] #4 The command is exposed only through an authenticated same-origin, rate-limited service/API boundary with strict input validation.
- [ ] #5 Focused HTTP/service tests, fresh PostgreSQL integration, full unit suite, lint, typecheck, requirements, production build, secret/history audit, and scoped diff checks pass; commit is pushed and recorded in Build Report.
<!-- AC:END -->

## Implementation Plan

<!-- SECTION:PLAN:BEGIN -->
1. Confirm approved D08/PB-05/AC-46 and current SQL/session/resource ACL behavior. 2. Add an additive version-fenced, idempotent Page access-mode command that only the Book Owner can invoke, supports inherited/private, audits and emits outbox, and never widens beyond explicit Page ACL. 3. Add service validation and authenticated same-origin rate-limited API route. 4. Extend service/HTTP and fresh PostgreSQL regression to prove Owner can toggle, Editor/Viewer cannot change it, private Page content and metadata are filtered from Published and Draft readers using current ACL, toggling back restores inheritance, and retries/stale versions behave safely. 5. Run lint/typecheck/unit/requirements/build/fresh DB checks, inspect scoped diff/secrets, commit/push this task, verify CI/remote, update Build Report, reread all Findings before next task. Create a separate follow-up task for responsive Page Manager controls.
<!-- SECTION:PLAN:END -->

