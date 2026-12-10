# Stage 06 — M05 Couple Calendar

**Chỉ mục:** [OurSpace Build Report](../03_OURSPACE_BUILD_REPORT.md)
**Trạng thái:** Xem bảng trạng thái trong chỉ mục.

---

## Stage 06.4 — Calendar Week View — 2026-12-09

- Task `OS-PGDY0J` adds the Monday–Sunday view at `/calendar/week`. It queries the authenticated calendar API for the visible week and shows separate all-day and timed groups in seven columns on desktop and a list on mobile. Times use each event’s stored timezone.
- The source commit `9e54d1b0fd3d1712afe0c5bf2c64b109c0ffde39` was pushed to `origin/master` and verified with `git ls-remote`.
- Local lint, typecheck, 227 unit tests, 18 requirements checks and production build passed. Playwright using the tracked `playwright.media.config.ts` and a freshly migrated synthetic database passed 2/2 on the final build. Both projects checked week navigation, private-event filtering, overlapping entries and overnight continuation.
- The pre-push heuristic scan covered 4,140 historical blobs and the staged files with zero credential-pattern findings. Binary review identified the previously approved reference video and contact sheet.
- The task is in review. Day, Agenda, Event detail and recurring occurrences still need their own implementation or acceptance evidence. Stage 05 remains open pending the M01 family checks. Stage 04 continues to await the production and independent evidence listed above.

## Stage 06.5 — Responsive Calendar Day View — 2026-12-10

- Added `/calendar/day` using the existing authenticated, ACL-filtered canonical Event endpoint. The view supports previous/next/today/date navigation; separates all-day and timed entries; uses each Event's saved timezone; identifies multi-day continuations and cancelled Events; and exposes loading, retry and authorization errors. Desktop uses a readable event row and mobile stacks details without horizontal overflow.
- Added focused data-helper tests and extended the authenticated two-account Calendar browser scenario. A fresh synthetic PostgreSQL database verified leap-day query bounds, private-event exclusion, overlapping Events, timezone display, one overnight occurrence per day, and adjacent-day navigation. The test passed on desktop Chromium and Pixel 7 mobile (2/2); the synthetic database was dropped afterward.
- Verification passed: all unit tests (47 files / 240 tests), `npm run lint`, `npm run typecheck`, `npm run test:requirements` (18/18), production `npm run build` (110 routes), and the authenticated M05 desktop/mobile E2E (2/2). Changed-file credential marker scan had no matches. Prettier CLI is not installed in this workspace; no package was installed.
- Source/task commit `46632f90731026bec19097b393444d8bd3ac5676` (`feat(m05): add responsive Day View`) was pushed to `origin/master`; `git ls-remote` returned the same SHA. Commit body: `Stage: 06.5`; `Related: M05 P0-M05-01 / OS-CTFRJY`. Knowns task OS-CTFRJY is in review.
- This completes the standalone Day View implementation slice, not Stage 06 or the full M05 P0. Agenda, Event detail, RSVP, recurrence and remaining M05 requirements still need implementation/evidence. Stage 05 and Stage 04 remain in progress as reported in the global index.

## Stage 06.6 — Responsive Calendar Agenda View — 2026-12-10

- Added `/calendar/agenda` as a real 14-day timeline over the authenticated, ACL-filtered canonical Event API. The date range moves by two weeks, supports today/date selection, groups authorized Events by local date, splits all-day/timed entries, preserves saved timezones and multi-day continuations, and provides loading/retry/auth errors. Month, Week, Day and Agenda navigation is now available from each view.
- Added unit tests for a continuous range across a DST boundary and grouping of all-day, overlapping and multi-day Events. The authenticated Calendar E2E passed on desktop Chromium and Pixel 7 mobile (2/2); it verified the leap-day range, private-event exclusion, overnight rows, range navigation and no horizontal overflow. The isolated synthetic database was dropped.
- Verification passed: `npm run lint`, `npm run typecheck`, focused Agenda data tests (2), full Vitest (48 files / 242 tests), requirements tests (18/18), production build (111 routes), and authenticated desktop/mobile M05 E2E (2/2). The first full Vitest run overlapped with `next build` and hit the 5-second timeout in an unrelated private-storage test; after build completed, the complete suite passed. The changed-file credential marker scan found no matches. Prettier CLI is not installed in the workspace.
- Source/task commit `54e5dc03ed26b2d5f65d9fd5b04de807a1575118` (`feat(m05): add responsive Agenda view`) was pushed to `origin/master`; `git ls-remote` matched the full SHA. Commit body: `Stage: 06.6`; `Related: M05 P0-M05-01 / OS-96YG6Z`. Knowns task OS-96YG6Z is in review.
- Agenda implementation is complete for this slice, not Stage 06 or overall P0-M05-01. Event detail/RSVP, recurrence, reminders, conflicts, cancellation/unlink semantics and remaining M05 P0 still need implementation/evidence.

## Stage 06.7 — Event detail and individual RSVP — 2026-12-10

- Source commit `a9d1f3020912c587be80d32bbe76d28ac4b1c45e` was pushed to `origin/master`. The local and remote SHA matched. Task `OS-59N85E` is in review under M05 D06, P0-M05-02 and AC-M05-21 through AC-M05-25.
- All four calendar views open Event Detail. Owners explicitly invite participants who can read the Event. Each invited account can change its own attendance. The page refreshes from PostgreSQL after a response and clears private detail when access is denied. Invites and responses record a transaction receipt, audit entry and outbox change.
- PostgreSQL regression passed on a fresh database, including grant revocation, regrant, reinvitation, repeat submissions and disconnect. Browser tests passed on desktop Chromium and Pixel 7 emulation (4/4 calendar and attendance scenarios). Extended attendance tests passed on both viewports (2/2), including declining an invitation without cancelling the Event or modifying the other response, and losing access while the detail page is open. Testing found an HTTP 503 on a denied RSVP. The corrected handler returns 403.
- Local lint, typecheck, build, 247 unit tests and 18 requirements checks passed. The heuristic scan of 29 staged files found no credential markers or binaries. Participant labels currently identify self, owner and partner. Showing a permitted profile display name, recurrence-specific responses and remaining Stage 06 families are open.
