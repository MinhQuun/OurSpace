---
id: OS-F73FKA
title: Stage05.69b — issue session-bound Book-presence tickets
status: done
priority: high
labels:
  - stage05
  - m01
  - p0
  - presence
  - api
  - realtime
  - authorization
createdAt: '2026-12-10T05:35:18.290Z'
updatedAt: '2026-12-10T06:23:16.967Z'
completedAt: '2026-12-10T06:22:28.099Z'
timeSpent: 0
parent: OS-860E0F
spec: Docs/01_OURSPACE_MASTER_SPEC_APPROVED.md
fulfills:
  - M01 §8.1
  - M01 §8.3
  - AC-23
  - AC-24
  - AC-36
---
# Stage05.69b — issue session-bound Book-presence tickets

## Description

<!-- SECTION:DESCRIPTION:BEGIN -->
Add a rate-limited authenticated same-origin endpoint and service method that issues an expiring Book-presence ticket for the current session. Return the raw secret once to the caller and persist only its hash through migration 0251.
<!-- SECTION:DESCRIPTION:END -->

## Acceptance Criteria
<!-- AC:BEGIN -->
- [x] #1 Authenticated same-origin API issues a short-lived raw ticket to a caller whose session currently reads the active Book; the database stores only its hash and the API response is rate-limited.
- [x] #2 The service creates a cryptographically random ticket, hashes it before calling the database issue function, and returns the raw ticket plus expiry only to its authenticated caller.
- [x] #3 The endpoint rejects anonymous, cross-site, malformed, unauthorized, missing-WebSocket-config, and rate-limited requests without leaking whether another account owns the Book; it sets private no-store response headers.
- [x] #4 Service and HTTP tests cover authorized ticket issuance, DB parameter hashing, ACL denial, same-origin/CSRF enforcement, rate limiting, invalid input and safe errors; lint/typecheck/tests pass.
<!-- AC:END -->

## Implementation Plan

<!-- SECTION:PLAN:BEGIN -->
1. Add service issuance using randomBytes and SHA-256 with migration 0251 issue function. 2. Add HTTP handler route reusing the auth/session/cross-site/rate-limit boundary and existing WebSocket URL validation. 3. Add service and HTTP tests for ticket hashing, authorization and safe failures. 4. Run focused suites plus lint/typecheck/requirements, inspect changed files for secrets, update Build Report, commit with Stage/Related and push master.
<!-- SECTION:PLAN:END -->

## Implementation Notes

<!-- SECTION:NOTES:BEGIN -->
Implemented API/service in route /api/photobooks/[bookId]/presence. Service returns a cryptographically random raw ticket once and passes only its SHA-256 digest to app_internal.issue_photobook_presence_ticket. HTTP handler uses same-origin/CSRF auth, active-session check, edit request budget and existing validated WebSocket URL; response has no-store headers. Service and HTTP tests cover denial, invalid ID/query, anonymous, cross-site, rate limit, missing transport config, DB hash parameter. Focused service and HTTP tests passed (66/66); current focused Photobook module/server suites pass 94/94. Lint, typecheck, requirements (18/18), and production build (109 routes) pass. Source commit 76de18f4ae787bd7deb2bdfc9dec1ace13ff9018 and report commit 8324c08c1db1d6a1bef664108afcfaa014eae7e2 were pushed and verified on origin/master. The Book-presence room is completed in dependent task OS-R5XMH6.
<!-- SECTION:NOTES:END -->

