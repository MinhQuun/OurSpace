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
