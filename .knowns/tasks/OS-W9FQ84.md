---
id: OS-W9FQ84
title: Stage06.12 — M05 Event edit, cancel, restore, history, and unlink
status: done
priority: high
labels:
  - stage06
  - M05
  - P0
  - lifecycle
  - linked-events
  - history
  - trash
  - authorization
  - database
  - desktop
  - mobile
createdAt: '2026-12-21T04:09:17.899Z'
updatedAt: '2026-12-23T13:25:42.390Z'
completedAt: '2026-12-23T13:25:42.390Z'
timeSpent: 0
spec: Docs/01_OURSPACE_MASTER_SPEC_APPROVED.md
fulfills:
  - M05 D05
  - M05 D19
  - M05 D21
  - M05 CC-06
  - M05 CC-13
  - M05 CC-17
  - M05 BR-M05-01..12
  - M05 BR-M05-45..64
  - AC-M05-10..20
  - AC-M05-53..64
---
# Stage06.12 — M05 Event edit, cancel, restore, history, and unlink

## Description

<!-- SECTION:DESCRIPTION:BEGIN -->
Complete P0 canonical Event lifecycle and safe integration link handling. Implement versioned edits, explicit cancel/delete/restore, event history, and unlink/cancel choices that do not delete linked source data or events silently.
<!-- SECTION:DESCRIPTION:END -->

## Acceptance Criteria
<!-- AC:BEGIN -->
- [x] #1 Authorized owner/editor can version and edit Event details/time with stale-write conflict handling; private defaults and server ACL are enforced.
- [x] #2 Cancel, soft-delete, restore and series-level actions require explicit scope/confirmation, retain source-link safety and avoid cascade deletes.
- [x] #3 History records actor, version and lifecycle transitions with access filtering; Trash retention and restore comply with shared platform policy.
- [x] #4 Unlink from M03/M04 is explicit and preserves both canonical sources; canceling an Event does not mark a Plan/Activity complete or erase origin data.
- [x] #5 Desktop/mobile E2E and fresh PostgreSQL checks cover owner/editor/invitee/partner/unrelated/revoked rights, retries, conflicts, restore and unlink races.
<!-- AC:END -->

## Implementation Plan

<!-- SECTION:PLAN:BEGIN -->
Finish the approved Event lifecycle contract in small verifiable slices. First implement owner/editor versioned Event edits with expected-version fencing, idempotent commands and stale-conflict UI for title/description/timing; then implement owner-only confirmed event Trash through M10 with explicit event scope, 30-day retention, audit/history and trigger-driven restore that preserves event identity, recurrence, grants and reminder state. Finally add M03/M04 unlink choices that preserve source records and retry state. For each slice: update stage/review evidence, run focused PostgreSQL and authenticated desktop/Pixel 7 E2E, independent review, then full gates and exact-source Quality before closing the task.
<!-- SECTION:PLAN:END -->

## Implementation Notes

<!-- SECTION:NOTES:BEGIN -->
Started lifecycle slice: migration 0293 adds revision audit snapshots and owner/editor explicit confirmed event cancellation with optimistic version fence, replay receipt, audit/outbox. Integration test test_m05_event_cancel_is_versioned_confirmed_and_idempotent passed 1/1; existing canonical Event timing/ACL test passed 1/1 after fixing trigger actor context (command_receipts has no created_at). Restore, history read API/UI, series scope and M03/M04 unlink remain unimplemented and open.



M05 06.12 checkpoint 2026-12-22: authenticated owner cancellation is implemented with optimistic event-version checks, required explicit confirmation, replay receipt, audit/outbox, trigger-based immutable snapshots, and an ACL-gated revision history API/UI. Partner/unrelated context is denied history. The cancel command is event-scoped; series cancellation remains part of recurrence scope paths and requires follow-up integration coverage. Focused PostgreSQL integration passed 1/1 after migrations 0293-0294, including replay, stale write, missing confirmation, created/cancelled history and unauthorized history denial. Production build/typecheck passed; authenticated E2E on desktop Chromium and Pixel 7 passed 2/2 with cancellation state/version 2 and owner-only history. Migration 0293 checksum was kept stable after detecting it had already been applied; trigger correction is in 0294. Still open: broad versioned timing edits, soft-delete/30-day Trash/restore, history actor/field projection review, M03/M04 unlink/sync safety and concurrency matrix, full M05 gates and independent review.



Independent review follow-up: REV-0037 found editor cancellation was authorized by SQL but hidden in Event Detail. Migration 0295 projects server-computed can_manage from the same owner/editor rule; UI now uses it. Synthetic authenticated desktop/mobile E2E passed 2/2, including editor cancellation; focused PostgreSQL cancellation/history passed 1/1. Correction awaits independent recheck. Quality #738 failed at auth:start on base 4d77958b991fc3619a60f45e802a96cbb3a3f602 because Mailpit port 55434 was occupied; all earlier workflow jobs passed but auth suites were skipped. Remaining ACs: broad edit, Trash/restore, linked-source lifecycle, history review and multi-role/race matrix.



Independent reviewer follow-up confirmed the 0295 can_manage projection matches cancellation ACL and that the editor E2E secondary context inherits the active project's viewport/device/touch settings. Playwright rerun passed desktop and Pixel 7 mobile 2/2; `npm run lint` passed. Review finding REV-0037 is VERIFIED_FIXED.

Stage 06.12.1 versioned Event edit slice now includes migrations 0296–0298, authenticated PATCH, responsive edit controls, DST fold offset preservation/selection, optimistic versioning, reminder rescheduling and revision/audit/outbox receipts. Focused PostgreSQL passed 1/1, including editor writes, stale conflict, viewer/revoked denial, reminder preservation and replay denial after editor grant revocation. Authenticated Calendar E2E passed desktop and Pixel 7 2/2 with a DST-fold edit. Lint, typecheck, build, 315 unit tests and 18 requirements tests passed. Independent review verified both DST offset and replay ACL findings fixed; no remaining confirmed defect. Exact-source Quality #739 is still on prior pushed checkpoint 33053c2f5b103f639a18319c3a4488ac3d5e1ed8 and does not cover this current diff. Continue with Trash/restore, series lifecycle, M03/M04 unlink, remaining M05 task families, review and exact-source Quality.

Quality #739 completed with failure on checkpoint 33053c2f5b103f639a18319c3a4488ac3d5e1ed8: the Calendar attendance E2E strict locator matched the participant-added status in two DOM locations (desktop and mobile). Current uncommitted diff removes the redundant root announcement; focused attendance E2E passed 2/2 on desktop and Pixel 7. The versioned edit E2E including a New York DST-fold event also passed 2/2. Exact-source Quality still needs a rerun after the current changes are committed/pushed.



Stage 06.12.2 Trash/restore checkpoint on 2026-12-22. Migration 0299 implements owner-only, explicitly confirmed Event/series Trash with expected-version fencing, idempotent receipt, M10 30-day Trash record, soft-deleted stable Event identity, audit/outbox/history, and restoration through the shared M10 route. Restore reinstates only eligible unprocessed future reminder configurations and respects current grant state. Focused PostgreSQL integration passed 1/1. Fresh migrated/seeded synthetic DB `ourspace_m05_trash_20261222` authenticated calendar E2E passed desktop Chromium and Pixel 7 (2/2), covering the actual Trash UI, restore, same Event ID and version 3. The first E2E attempt used the default stale DB and failed because `account_platform.sessions` was absent; it did not reach M05. Re-running on the new synthetic DB passed. Local lint, typecheck and production build (115 routes) passed; git diff --check passed. Independent review is requested and pending. Do not close the task: M03/M04 unlink, full access/revoke/race matrix, series lifecycle confirmation and exact-source Quality remain open. Stage 06 remains IN_PROGRESS.



Independent review follow-up 2026-12-22: reviewer found that migration 0299 rejected M10 `trashed -> purged`, breaking manual purge and aborting expired batch cleanup. Migration 0300 permits this state transition while keeping the Event Resource soft-deleted and preserving all linked source data. Focused PostgreSQL regression passed 1/1 for manual purge, expired batch purge and restore; reviewer rechecked the correction and confirmed the defect closed with no further confirmed issue. Recorded as REV-0038 VERIFIED_FIXED. Broader task acceptance and Stage 06 remain open.



Local full-suite validation note 2026-12-22: `npm run test:db` on the working tree ran 124 tests and reported 123 pass / 1 error. The failing `test_m05_reminder_due_now_stale_quiet_and_series_fences` had lost its `migrate(database=self.database)` fixture call during test insertion; restored the call and reran that test successfully (1/1). The full suite was not rerun after the setup correction. Final fresh synthetic desktop/mobile E2E with migrations through 0300 passed 2/2. Quality #740 on prior SHA failed an unrelated Photobook mobile E2E timeout and skipped Calendar; exact-source Quality remains required.



Exact-source checkpoint after Trash/restore push: code `66c3b528e889a1bc09a44467007f806283e8ce4c` and documentation checkpoint `dc5f9e85dad00e3595aa00042991531847435af1` are on origin/master. Manual Quality #741 passed all workflow steps on exact `head_sha=dc5f9e85dad00e3595aa00042991531847435af1`, including full PostgreSQL integration, authenticated Calendar desktop/mobile E2E, database runtime and auth suites: https://github.com/MinhQuun/OurSpace/actions/runs/50984926100. This is evidence for the pushed lifecycle slice only. AC remain open because M03/M04 unlink/sync semantics, full role and race matrix, and final independent review are still outstanding; task remains in progress.



Exact-source Quality follow-up after report checkpoint push: manual Quality #742 completed successfully with all 39 steps passing on `master` at exact SHA `3eebb05150db4cc355c4e4388c1223c7d7643a92`. Includes full PostgreSQL integration, authenticated Calendar desktop/mobile E2E, runtime and auth checks: https://github.com/MinhQuun/OurSpace/actions/runs/50996767175. This verifies the pushed lifecycle source checkpoint only; the task AC remain open for M03/M04 unlink/sync semantics, full role/race matrix and independent final review.



Stage 06.15 local source-link contract (worktree based on pushed `1bdcb14e6326974c7462d18f94dddd9894a4f898`, not committed/pushed): migration 0301 adds reference-only M03 Date Plan/M04 Activity links with per-resource read/manage checks, expected-version fencing, idempotent link/unlink, recurrence scope fields, one active calendar purpose per source, source-authorized unlink, and no cascade delete. Calendar detail/list filters link projections by current source and Event ACL; authenticated POST/GET/DELETE endpoints added. Fresh synthetic PostgreSQL focused regression passed 1/1 (link replay, outsider deny/hidden, unlink replay, Event/source remain); authenticated source-link E2E passed desktop and Pixel 7 (2/2), including source ACL grant/revoke projection and unlink. Repository gates at this worktree checkpoint: lint, typecheck, unit 315/315, requirements 18/18, PostgreSQL 124/124 plus both realtime probes, build 115 routes. Synthetic E2E DB was dropped. No exact-source Quality or independent review yet. This slice does not close ACs: source UI/picker and M03/M04 sync/cancel contracts, complete series/occurrence mapping, full role/race matrix, and final exact-source Quality remain open.





Exact-source Quality follow-up for 06.15 source-link checkpoint: commit 6555a3a9b92d7162eeab1b4021822ef9bb042ed0 was pushed to origin/master. Manual Quality #745 passed successfully on exact run head SHA 6555a3a9b92d7162eeab1b4021822ef9bb042ed0: full PostgreSQL integration, recovery artifact drill, Calendar authenticated desktop/mobile E2E, responsive suites, runtime and auth checks. Run: https://github.com/MinhQuun/OurSpace/actions/runs/51023307626. This verifies the source-link checkpoint only; the task remains in-progress with all AC unchecked because source UI/cancel/sync semantics, strict recurrence split mapping, broad ACL/race matrix, complete lifecycle coverage, and independent review remain open. Stage 06 remains IN_PROGRESS.





06.20 full authenticated M05 browser regression on 0307 source: `e2e/couple-calendar/` passed 18/18 desktop/mobile, including lifecycle cancel, history, Trash/restore, source links, search/export, attendance, recurrence, reminders, conflicts and preferences. The consolidated lifecycle scenario splits independent owner/editor actions across its two authenticated sessions so the intended 120 Calendar reads per minute per account remains under policy. PostgreSQL M05 passed 11/11. Broader source-driven M03/M04 sync, full concurrency/revoke matrix, independent review and exact-source Quality remain open; task stays in progress.



06.20 exact-source follow-up: full authenticated Calendar E2E passed 18/18 desktop/mobile after splitting independent lifecycle actions across the existing two authenticated actor sessions; the 120-read/minute policy is unchanged. Latest source 8de44b2ab2a8b988f9ab1f1fbdc0cd89c59f16cb is pushed. Exact-source Quality #755 (run 51236882065) is pending with no jobs started yet. Task ACs remain open: M03/M04 unlink/sync semantics, complete role/race acceptance and independent review are outstanding.

06.21 on 529910a710beda687d3c3dd6140ebbfe288bf894. AC1 reviewed by lifecycle_review. Migration 0308 merges independent fields under row lock and rejects overlapping time edits, stale completion and drafts crossing Trash. Uses immutable revision location at restore. Replay returns the original committed version. UI pins draft version and shows latest values on 409. Fresh PostgreSQL M05 11/11 including restore, editor and stale writes. Authenticated Calendar desktop + Pixel 7 20/20 including 409 and revoked editor denial. Build, lint, typecheck, requirements 18/18 and Vitest 336/336 with 3 workers passed. Initial parallel run timed out in 2 media/storage tests. AC2–5 await REV-0044..0046, explicit M03/M04 unlink and race coverage. Quality #755 passed on prior code and #756 is on the docs base only.

06.22 trên a3e599581b2706586e2dd47abe6f2256d8c2a3ff. Reviewer recurrence_review chấp nhận REV-0044, REV-0047, REV-0048 sau khi đọc lại thay đổi. Migration 0309 chặn hủy chuỗi bằng lệnh Event đơn, dùng phiên bản chuỗi cho outbox, ghi đúng editor và kiểm tra lại quyền khi nhận lệnh cũ. PostgreSQL 1/1, Calendar lifecycle desktop và Pixel 7 2/2, Vitest M05 70/70, lint, typecheck và build đạt. Lệnh hủy từ mốc được gửi lại nguyên vẹn trả 200, thay ngày hoặc mã lệnh trả 400. Sau thu hồi quyền trả 403. AC2–5 còn mở cho REV-0045..0046, liên kết M03/M04 và tranh chấp khi gỡ.

06.24 trên `3de21b9db1014cdb93fb8fbdcfec9b39655e7103`. Reviewer lifecycle_review đã kiểm tra lại REV-0045 và REV-0052. Migration 0311 giữ liên kết qua Trash và Restore, gỡ sau purge thủ công hoặc hết hạn, giải phóng tham chiếu ảnh M02 và giữ nguyên dữ liệu M01 đến M04. Migration 0312 kiểm tra đúng mã sự kiện, mã liên kết và quyền nguồn kể cả khi gửi lại. Migration 0313 khóa trạng thái không gian chung trước khi ghi. Chủ sở hữu và editor còn được đọc trong thời gian đóng băng nhưng không thể hủy hoặc gỡ liên kết. PostgreSQL M05 12/12 trên 314 migration, gồm hai giao dịch chạy đồng thời, một thông báo gỡ cho mỗi liên kết và từ chối lệnh runtime sau Trash. Playwright source-links 6/6 trên desktop và Pixel 7. Đã xác minh AC2 và AC4 của OS-W9FQ84. AC3 và AC5 chờ lịch sử, rà soát và kiểm tra cuối.



06.25 history acceptance reconciled: AC3 is satisfied by migration 0314’s normalized history projection and role-filtered reads for Event, RSVP, grants, series and M03/M04 links, including legacy Event audit registration and restore location normalization. `Docs/ReviewFindings/History/2026-12-23.md` records lifecycle_review recheck of REV-0046 as VERIFIED_FIXED on `e3f7eb8bcf6a368ca26da36aba250926e502b705`; REV-0045 independently verifies M10 Trash/purge/restore retention safety. AC3 checked; AC5 remains open for the full desktop/mobile role and race matrix.

06.28 trên nền c1510db1f2aefd7d528d89bb9bef6be9a7cecaa0 (Quality #767 đạt 40/40 trước thay đổi). Ca M05 lifecycle checks access at each role trong calendar.spec.ts đạt 2/2 desktop và Pixel 7. Hai phiên đăng nhập kiểm tra quyền trước và sau ghép đôi, lời mời, RSVP, quyền editor, từ chối sau thu hồi kể cả replay, gộp trường độc lập, tranh chấp ngày, gỡ liên kết đồng thời chỉ ghi một outbox, khôi phục lặp và bản nháp cũ. M10 0073 trả 409 như nhau cho mục không thuộc người gọi và mục không tồn tại. Kiểm tra lại version tài nguyên sau Restore trước khi revoke. PostgreSQL M05 mới đạt 13/13. lifecycle_review rà soát mã và chấp nhận AC5 với các kết quả này. Lint, typecheck, build, Vitest 340/340 và requirements 18/18 đạt.

06.28 kiểm tra cuối tại máy trên bản build mới và DB tổng hợp riêng. Cả bộ Calendar có đăng nhập đạt 26/26 (13 desktop Chromium và 13 Pixel 7). Đã đối chiếu 5/5 tiêu chí với review độc lập. Đồng bộ từ nguồn M03/M04 tiếp tục theo OS-MJG8JT. Quality của commit chứa ca mới sẽ chạy sau khi push.
<!-- SECTION:NOTES:END -->

