# Stage 06 — M05 P0 coverage audit

**06.41 · IN_PROGRESS** · Worktree on `a0558aebc0458f22ff45afd184dc56a27495724e` · Local gates passed. OS-JCBY15 AC5 awaits Quality on the new source. Knowns 21/22 done. REV-0037–0055 verified fixed.

## 06.41 — Add to Calendar · M05 D19 / P0-M05-07

`POST /api/calendar/events` accepts a versioned `source` with `resourceId` and `version`. Migration 0325 creates a private Event and its Calendar link in one transaction. The active source and purpose identify a single link. An unchanged command returns the original identity after checking access. A competing add or stale source cannot leave a detached Event. Playwright verifies both a Date Plan and Activity using real resource rows, a proposed time change, visibility after revoke, cancellation and an unchanged source. This covers the Calendar side. The originating M03 and M04 applications are outside Stage 06.

- `capsule_review` accepted the final lock ordering, stale-version response and competing-command tests. OS-YA23YE done, REV-0055 VERIFIED_FIXED. No review finding remains open.
- `npm run lint`, `npm run typecheck`, `npm run build` passed after correcting a possibly undefined mock argument in the new test. `npx vitest run src/modules/couple-calendar/service.test.ts src/server/couple-calendar/couple-calendar-http.test.ts` passed 42/42. `npm test` initially passed 355/356 with a 5s private-storage timeout. `npm test -- --maxWorkers=4` passed 356/356 across 58 files with unchanged timeout and coverage. `npm run test:requirements` passed 18/18.
- `python scripts/integration_db.py -k test_m05_add_to_calendar` passed 1/1 in 18.411s. `python scripts/integration_db.py -k test_m05` passed 21/21 in 356.711s. `npm run test:db` passed 138/138 in 2055.787s plus realtime probes. Earlier local runs of 137 tests predated this regression.
- `npx playwright test --config=playwright.media.config.ts e2e/couple-calendar/ e2e/special-moments/reveal.spec.ts --project=desktop --project=mobile` passed 44/44 in 3.6m on fresh migrated, seeded and provisioned `OURSPACE_E2E_DATABASE=ourspace_m05_final_0641_01`. Each project passed 21 Calendar cases and one Secret Surprise case. The focused `calendar.spec.ts -g "adds a Date Plan"` passed 2/2 on `ourspace_m05_0641_source_02`.
- [Quality #774](https://github.com/MinhQuun/OurSpace/actions/runs/51533242875) passed 39/39 steps at `ad027f76a0428ee58316dfe701f5352371e6f4d8`. [Quality #775](https://github.com/MinhQuun/OurSpace/actions/runs/51536839212) failed at `a0558aebc0458f22ff45afd184dc56a27495724e` before migrations. Docker could not bind 127.0.0.1:55432 on the runner.

## 06.40 — Anniversary write authorization · historical checkpoint

Source `a0558aebc0458f22ff45afd184dc56a27495724e`. `python scripts/integration_db.py -k test_m05` passed 20/20 in 375.573s. `npx playwright test --config=playwright.media.config.ts e2e/couple-calendar/ e2e/special-moments/reveal.spec.ts --project=desktop --project=mobile` passed 42/42 in 3.6m on fresh `OURSPACE_E2E_DATABASE=ourspace_m05_final_0640_03` (20 Calendar and 1 Secret Surprise per device). Previous run on `_02` passed 41/42 with a mobile search timeout. On `_03` search passed in 25.4s desktop and 28.6s Pixel 7 with unchanged 30s timeout.

Migration 0324 checks the current session and active editor grant before allowing an edit or returning a receipt. A retry returns the original revision. Invalid Anniversary timezones map to HTTP 400. `capsule_review` accepted the active-space and expiry corrections on recheck, subject to regression results. `npx vitest run src/modules/couple-calendar/service.test.ts src/server/couple-calendar/couple-calendar-http.test.ts` passed 41/41 after correcting the test to use AuthProviderError.kind. `npm run lint`, `npm run typecheck`, `npm run build` and `npm run test:requirements` (18/18) passed. `npm test` first passed 353/355 with two 5s timeouts (storage and HEIC during concurrent build), then passed 355/355 in isolation with unchanged settings. The original local DB run started before 0324 and is excluded from acceptance. A fresh `npm run test:db` includes the new authorization tests.

### Historical checkpoints

## 06.39 — Reviewed Calendar integration · final gates pending

06.39 on master base 1848d9f93bcc563467ba06135a3cb2c2ccc6fefd. Independent reviewer capsule_review accepted corrections. Local unit 354/354, requirements 18/18, lint, typecheck, build passed. Selected PostgreSQL M05 20/20 (313.654s), with final post-lock concurrent reminder test rerun 1/1. Fresh ourspace_m05_final_0639_03 authenticated Playwright 42/42 (Calendar 20 per project, Secret Surprise 1 per project). Full test:db and final Quality pending. OS-0PVXTE AC2, OS-BM1H60 and OS-2SETZ2 closed individually. REV-0037–0053 remain VERIFIED_FIXED. Stage 06 IN_PROGRESS. Previous Quality #773 ran on `a37ad25ad3c8290eb25cb71d5e6be6dad564c236`.

`npm run lint`, `npm run typecheck`, `npm test`, `npm run test:requirements`, `npm run build`, `python scripts/integration_db.py -k test_m05` and `npx playwright test --config=playwright.media.config.ts e2e/couple-calendar/ e2e/special-moments/reveal.spec.ts --project=desktop --project=mobile`. The selected DB run started before the final lock-order adjustment. The affected test passed separately on the final code. Migration 0322 provides the single-recipient text Capsule for AC-M05-61. Migration 0323 supports independent day-of, one-day and seven-day reminders. No broader M08 completion is claimed.

## 06.39 — Personal Anniversary reminders · local verification

Worktree based on `1848d9f93bcc563467ba06135a3cb2c2ccc6fefd`. M05 D08/D20, P0-M05-03/05, AC-M05-60/61. `npm run lint`, `npm run typecheck`, `npm run build`, `npm test` (354/354) and `npm run test:requirements` (18/18) passed. The 06.38 Playwright command passed 2/2 on `ourspace_m05_0639_capsule2` with actual generic notification delivery. `python scripts/integration_db.py -k test_m05_anniversary_reminders` passed 1/1 including simultaneous save and revocation after the lock ordering fix. `capsule_review` confirmed the first three corrections and requested that lock fix and clearing stale UI. Final review and gates pending for OS-2SETZ2, OS-BM1H60 and OS-0PVXTE. Stage 06 IN_PROGRESS. Quality #773 is prior evidence only.

## 06.38 — Calendar and sealed Capsules · implementation checkpoint

Base `1848d9f93bcc563467ba06135a3cb2c2ccc6fefd`, local changes pending. Build passed. `python scripts/integration_db.py -k test_m05_cross_module -k test_m05_reminder_dispatch -k test_m05_sealed` passed the first two cases. After fixing a non-hex synthetic session hash the isolated `-k test_m05_sealed` rerun passed 1/1. `npx playwright test --config=playwright.media.config.ts e2e/couple-calendar/capsule.spec.ts --project=desktop --project=mobile` passed 2/2 on `ourspace_m05_0638_capsule1`. Reviewer `capsule_review` requested session fencing, invalid-date validation and a real Anniversary notification. Subsequent changes need revalidation. OS-BM1H60, OS-2SETZ2 and OS-0PVXTE remain open. Stage 06 IN_PROGRESS. [Quality #773](https://github.com/MinhQuun/OurSpace/actions/runs/51520241375) covers prior source only.

## 2026-12-24 — Stage 06.37 integration verification

Unit 354/354, requirements 18/18, selected M05 PostgreSQL 18/18, and authenticated Calendar E2E 38/38 (19 desktop, 19 mobile) passed on local synthetic data. Runtime tests use the bounded M08 Secret Surprise schema, and M05 continues to reject unauthorized linked content and reminders. These tests do not exercise AC-M05-61 Time Capsule before Scheduled Reveal: no real Capsule lifecycle exists in this checkout. `OS-0PVXTE` remains BLOCKED/AC2 open; no finding status changed. Tests cover commit `a37ad25ad3c8290eb25cb71d5e6be6dad564c236`, fast-forward pushed to origin/master. Exact-SHA Quality #773 passed, including full `npm run test:db` and authenticated Calendar desktop/mobile E2E: https://github.com/MinhQuun/OurSpace/actions/runs/51520241375. Stage 06 completion remains blocked by AC-M05-61.



## 2026-12-24 — M08 Secret Surprise prerequisite recheck

The bounded M08 Secret Surprise source now supports a real M05 Anniversary reference. The link does not grant source access. Fresh PostgreSQL passed 2/2 for private/Secret default, allowlist Teaser, owner/recipient/unrelated access, replay, trusted-time reveal, cancel fencing, current Anniversary ACL, revoke and `opened=false`. Authenticated desktop/mobile E2E passed 2/2; recipient cannot see the Surprise or its reveal year through M05 Month, Week, Day, Agenda, Upcoming or Search before reveal. After reveal M08 shows the linked date only while the M05 grant is current; revoking the M08 grant denies content. Typecheck, targeted lint and build passed.

This verifies the Secret Surprise portion of M05 AC-M05-60 and the narrow OS-0PVXTE AC2 transition. It does not verify M05 AC-M05-61's Time Capsule before Scheduled Reveal case: no Capsule lifecycle exists in this dependency slice. `OS-9FD6BT` is DONE; `OS-0PVXTE` remains BLOCKED with AC2 unchecked. REV-0037–REV-0053 remain as last recorded; no new finding is marked reviewed or fixed. Stage 06 remains IN_PROGRESS. Latest local tests cover pushed source `c91e2ca03816cffe653d440389bebc3e5275d7bf`; Quality #772 is prior-source evidence only, and no exact-SHA Quality run has been dispatched.

**Ngày kiểm kê:** 2026-12-24 (Asia/Saigon)
**Approved source:** `Docs/01_OURSPACE_MASTER_SPEC_APPROVED.md`, M05 D01–D22, CC-01–CC-17, BR-M05, AC-M05-01–75, and Definition of Done.
**Baseline:** `5938a8b1d9de3469830846608a1842a0669cf6e6` (before Stage06.8.1).
Cập nhật kiểm tra 2026-12-24: source/report checkpoint `d1523916688c37936c5e049d66451522826db2ff` đã được GitHub xác nhận trên `master`. Quality #772 PASS trên đúng SHA sau retry failed job; full `test:db` và authenticated Calendar desktop/mobile 38/38 đạt. `OS-0PVXTE` BLOCKED, AC2 mở vì checkout không có M08 module/schema/API Reveal hoặc Special Moment fixture để kiểm tra pre-reveal, post-reveal và post-revoke; không có waiver. Không finding Stage 06 nào chờ review; REV-0037–REV-0053 VERIFIED_FIXED. Stage 06 vẫn IN_PROGRESS.

## 06.32 — Nhắc lịch, đồng bộ lịch nguồn và hợp đồng liên module (2026-12-24)

M05 bổ sung migration 0320 cùng route/UI cho lịch nguồn M03/M04 (`propose`/`apply`/`keep`/`confirm`, pending/conflict, history) và hoàn tất bằng chứng nhắc lịch/liên module. `test_m05_source_schedule_sync_conflicts_pending_permissions_and_replay`, `test_m05_reminder_dispatch_rechecks_acl_isolates_recipients_and_redacts_linked_sources`, `test_m05_cross_module_contracts_ownership_roles_and_disconnect` và E2E `source-links.spec.ts`/`contracts.spec.ts`/`reminders.spec.ts` xác nhận replay idempotent, ACL Event/nguồn, redaction, không bề mặt M08, M06/M08/M09/M10 bị từ chối hoặc không tồn tại, chính sách viewer/editor, `commenter` bị từ chối, grant/revoke/replay, đóng băng và hết hạn ân hạn.

Local trên nền `794bae49`: lint, typecheck, Vitest 354/354, requirements 18/18, PostgreSQL M05 18/18, build 122 route và E2E Calendar desktop/Pixel 7 38/38 trên DB tổng hợp mới `ourspace_m05_stage6_final`. `test:db` đầy đủ dừng theo yêu cầu người dùng vì thời gian chạy dài, không tính là đạt. Knowns: `OS-4GVD4C` DONE (5/5), `OS-MJG8JT` DONE (4/4), `OS-0PVXTE` in-progress (AC1, AC3 đạt; AC2 mở vì thiếu M08 app/schema/API reveal và dữ liệu Special Moment; chưa có waiver). Stage 06 vẫn IN_PROGRESS, 17/18 task đã đóng.

06.31 · M05 D11 · P0-M05-04 · AC-M05-34–40. `recurrence_review` chấp nhận AC3 sau khi rà soát lại mã và bằng chứng. REV-0051 chuyển sang VERIFIED_FIXED. Thay quy tắc từ ngày gốc hoặc từ một mốc xác định giữ nguyên mã sự kiện, lịch sử trước mốc, các phản hồi, ngoại lệ và liên kết. Ngày bị loại khỏi lịch sẽ dừng nhắc. Ngoại lệ áp dụng lại khi ngày gốc trở lại, lời nhắc đã tắt không tự bật. Trên nền `4f4d66cb`, lint, typecheck và build 122 trang đạt. Vitest 348/348, requirements 18/18, PostgreSQL M05 15/15 và Chromium có đăng nhập trên DB tổng hợp mới `ourspace_m05_lifecycle_631d` đạt 34/34 (17 desktop, 17 Pixel 7). Reviewer đọc mã và đối chiếu kết quả do tác nhân chính chạy. CI cho 0319 chưa chạy ở thời điểm chốt kiểm thử local.

**Các mốc trước đó** · 06.30 · M05 D11/D13 · P0-M05-04 · AC-M05-34–40. Đã hỗ trợ đổi giờ cho một lần, từ một mốc trở đi hoặc cả chuỗi. Giữ múi giờ, số đêm, ngày đã dời và khóa ngày gốc. Chỉ tính lại lời nhắc đang chờ cho giờ bắt đầu còn ở tương lai. REV-0051 và AC3 của OS-C009W7 còn mở cho đổi quy tắc lặp.

06.29 · M05 D11 · P0-M05-04 · AC-M05-34–39. Bản xem trước dùng ngày gốc cho cả ba phạm vi, chỉ đếm lời nhắc của người xem và liên kết mà họ có quyền đọc. REV-0051 và AC3 của OS-C009W7 còn mở cho đổi giờ, quy tắc và tính lại lời nhắc. Trên nền `0837ef15`, lint, typecheck và build 122 trang đạt. Vitest đạt 345/345, requirements 18/18, PostgreSQL M05 13/13 và Playwright có đăng nhập trên DB mới `ourspace_m05_lifecycle_629d` đạt 28/28 (14 desktop, 14 Pixel 7). Đã sửa bộ chọn thông báo 409 trùng với Next.js và thứ tự khai báo hook trước lượt cuối.

Stage 06 đang thực hiện. Knowns đã đóng 15/18 task. Còn `OS-4GVD4C` (quyền khi nhắc lịch), `OS-MJG8JT` (đồng bộ M03/M04) và `OS-0PVXTE` (quyền đọc nội dung liên kết). [Hồ sơ ngày 23/12](History/2026-12-23.md).
**Implemented checkpoints:** `600a627c7aefe59870833b8e023c9be12304a656` (Anniversary source/UI; pushed and exact-source Quality #734 passed), pushed recurrence source `f3fc73a08fb252e8dd44d5c2862820265023fcba` (exact-source Quality #735 passed), and scoped edits `8d9fd937beced325777717b22e918704baadb3d4` ([Quality #736](https://github.com/MinhQuun/OurSpace/actions/runs/50767917442) passed).
**Nature of this file:** implementation coverage/task audit, not an independent acceptance review or a formal defect finding.

## Coverage at source `ad027f76`

The 20 tasks below were the complete intersection of the stage06 and M05 lists at 06.39. All 20 had status done but OS-JCBY15 still had three unchecked criteria. The 21st task, OS-JSZ1W5, protects Anniversary writes and retries under migration 0324. See REV-0054 in [the review history](History/2026-12-24.md). The gate summary at the top supersedes historical task counts below.

| Approved scope | Evidence on the integrated source | Knowns |
|---|---|---|
| Event, private creation, Month, Week, Day, Agenda | `calendar.spec.ts` and PostgreSQL timing, access and replay checks. Account timezone, DST, overnight and multi-day projections. | OS-9EG960, OS-C5ME17, OS-D7ANC3, OS-PGDY0J, OS-CTFRJY, OS-96YG6Z |
| Detail, invitations and RSVP | `attendance.spec.ts` exercises separate sessions, personal attendance, visibility and revocation. | OS-59N85E |
| Anniversary dates, counters and reminders | 0287–0288 and 0323. Original date, leap policy, reference zone, personal offsets, quiet hours, deduplication and revocation. See `test_m05_anniversary_source_date_acl_and_date_only_counter` and `test_m05_anniversary_reminders_respect_zone_access_quiet_hours_and_replay`. | OS-JCBY15, OS-JZDZSY, OS-2SETZ2 |
| Series, exceptions, reminders, conflicts and lifecycle | `calendar.spec.ts`, `reminders.spec.ts`, `conflicts.spec.ts` and PostgreSQL occurrence, move, history, cancel, unlink, purge and restore tests. Scoped edits, DST folds, private Busy/Free and replay. | OS-C009W7, OS-4GVD4C, OS-YGK8X2, OS-W9FQ84 |
| Search, export, source schedules and protected links | `search.spec.ts`, `source-links.spec.ts`, `contracts.spec.ts`, `capsule.spec.ts` and `special-moments/reveal.spec.ts`. M01/M02 access checks, M03/M04 conflict and retry, M08 eligibility, explicit opening and withdrawal. | OS-MJG8JT, OS-0PVXTE, OS-BM1H60 |
| Upcoming, preferences and recovery | `preferences.spec.ts`, Calendar responsive tests, private settings and the isolated M05 recovery workflow step. | OS-BZ0BXX, OS-R1V96H, OS-YK2W24 |

## Historical coverage before the final integrations

| Approved P0 area | Current evidence / status | Knowns tracking |
|---|---|---|
| Month, Week, Day and Agenda views and private event create | All four views accepted. Account timezone, hour cycle and cross-week projection passed desktop and Pixel 7. REV-0039 verified fixed. | OS-C5ME17, OS-D7ANC3, OS-CTFRJY, OS-96YG6Z and OS-PGDY0J done |
| Event detail, invitations and actor-specific RSVP | Fresh authenticated desktop/mobile E2E proves display-name grant/revoke, per-account RSVP persistence and Event access revocation. Exact-source Quality #735 passed for pushed source `f3fc73a0`. | OS-59N85E done |
| Canonical Anniversary source persistence, occurrence/counter and responsive CC-09 UI | Migrations 0287–0288; authenticated create/list/detail/edit; owner/editor write ACL and viewer read ACL; date-only source, annual Feb 29 policy, counter/year math, responsive Month View, optimistic edit, audit/outbox. Exact-source Quality #734 passed on pushed source `600a627c`; local focused/full PostgreSQL and authenticated desktop/mobile evidence are recorded in the Stage report. | OS-JCBY15 done; OS-JZDZSY done |
| Recurring Series and occurrence exceptions | Pushed migration 0289 provides bounded rule persistence, stable occurrence projection, exceptions, explicit cancellation scopes, ACL and replay checks; exact-source Quality #735 passed. Pushed migration 0290 adds append-only scoped title/description edit overlays for one occurrence, following occurrences and the whole series. Fresh authenticated desktop/mobile E2E passed 2/2, covering projected scopes and preserved edit records. Broader event edit fields, reminder ACL integration and independent review remain open. | OS-C009W7 in-progress |
| Per-account in-app reminders and quiet hours | Migration 0291 and the Notification Center passed PostgreSQL and authenticated desktop/mobile E2E. Quality #743 passed all 39 steps on exact source `b4e1c0da7570226f11eaa8c31ce3af2287925871`. Grant revocation and generic body protection are covered. Linked-source permissions and unrevealed M08 integration remain open. | OS-4GVD4C in-progress |
| Conflict detection and Busy/Free | Migration 0292 covers private opt-in. The 06.11.1 worktree adds conflict warnings on timed edits, occurrence moves and bounded series previews. Independent review accepted the correction for self-overlap. Authenticated desktop and mobile passed 12/12. | OS-YGK8X2 done |
| Sửa, hủy, khôi phục, lịch sử và gỡ liên kết | `lifecycle_review` đã rà soát mã và chấp nhận AC5 của `OS-W9FQ84` khi ca mới đạt trên cả hai thiết bị. PostgreSQL M05 đạt 13/13, Calendar có đăng nhập đạt 26/26 (13 desktop Chromium, 13 Pixel 7). Hai phiên đăng nhập kiểm tra quyền trước và sau ghép đôi, lời mời, RSVP, quyền chỉnh sửa và thu hồi. Hai thay đổi độc lập cùng được lưu. Hai lệnh dời sang hai ngày khác nhau hoặc cùng gỡ liên kết cho một kết quả 200 và một 409. Gửi lại lệnh gỡ chỉ tạo tổng cộng một thông báo outbox. Khôi phục hai lần không tăng thêm phiên bản và bản nháp trước khi xóa bị từ chối. Đồng bộ hai chiều thuộc OS-MJG8JT. | OS-W9FQ84 done |
| Authorized search, structured export, M03 Date Plan and M04 Activity contracts | Migrations 0302–0304 add authorized location search/export and account calendar settings. On `7d200f2c64524dda6ec49d9fc65053f88bb9930a`, local gates passed 332 unit tests, 18 requirements, nine M05 PostgreSQL tests, build 122 routes and fresh authenticated Calendar E2E 14/14 (desktop 7, Pixel 7 7). 06.18/06.19 add M02 Media and M01 Diary references; current M01/M02 ACL, revoke and unlink tests pass locally. Search/export still needs linked-content redaction coverage for these references. AC 1, 2 and 4 are checked in Knowns. M03/M04 source-driven update, conflict and visible retry semantics remain open. | OS-MJG8JT in-progress |
| Location, My/Our Calendar and display preferences | Migration 0303/0304 persist optional location, current shared projection, versioned per-account first weekday/default view/calendar filters/counter and reminder defaults. Fresh synthetic PostgreSQL and desktop/mobile tests passed; reviewer correction ensures saved-but-disabled Event reminders do not reload defaults. OS-R1V96H is done 3/3. | OS-R1V96H done |

Additional exit criteria tracked on 2026-12-21 include isolated recovery (OS-YK2W24 done, Quality #748 attempt 2 passed), linked-source ACL and scheduled reveal (OS-0PVXTE), and Upcoming plus account timezone and cross-device parity (OS-BZ0BXX done after independent recheck and 12/12 Calendar E2E).

## 2026-12-23 dependency and remaining scope recheck

- Requeried all 18 Stage 06/M05 Knowns tasks before 06.19: 13 were done; OS-0PVXTE was todo. After local 06.19 M01/M02 references and AC1 evidence, OS-0PVXTE is in progress; OS-4GVD4C, OS-C009W7, OS-MJG8JT and OS-W9FQ84 remain in progress.
- The approved M05 AC-M05-60..63 require M08/M01/M02 source-scoped links. Migration 0305 adds M02 Event media references and migration 0306 adds M01 Diary references on the local 06.19 WIP. Both use live source ACLs; focused PostgreSQL and authenticated desktop/mobile tests pass, and Knowns OS-0PVXTE AC1 is checked. The M08 BRD is in the source archive; this checkout has no Special Moments module or M08 domain migration/API, so a real Scheduled Reveal transition/revocation cannot be exercised. M08 reveal AC remains open and is not claimed verified.
- Commit `66eab9a292168112101c0764435a80e5a41292f9` is pushed and fetched from GitHub `master`; Quality #753 is pending on that exact SHA. Quality #752 runs on the preceding `cb75e318d239c7a144f80496d3f797006f73d9bc` checkpoint, and #751 passed earlier. Local 06.18/06.19 passes lint, typecheck, 336 unit tests, 18 requirements, all 11 M05 PostgreSQL integration tests, production build (122 routes), and authenticated source-links E2E 6/6 (desktop 3, Pixel 7 3) on a fresh synthetic DB. M01/M02 references are implemented and AC1 checked in Knowns; M08 reveal and AC3 integration audit remain open. Stage 06 is still IN_PROGRESS.

## Verification for the new persistence slice

- Focused service and HTTP tests: 2 files, 17 passed.
- Full unit suite: 52 files, 298 passed.
- Requirements: 18/18; lint, typecheck, and production build (114 routes) passed.
- Fresh PostgreSQL Anniversary integration: 1/1 passed; full PostgreSQL integration: 119/119 passed, including M01 Book-presence and realtime probes.
- Exact-source GitHub Quality workflow and authenticated M05 desktop/mobile final-source E2E have not run for the Stage06.8.1 checkpoint.
- Changed-file credential-pattern scan reported 0 matches. The whole-history audit was stopped before completion and is not claimed as a pass.
- Known worker was unavailable during this checkpoint. Local review and automated evidence do not count as independent acceptance.

## Stage06.8.2 UI and edit verification (2026-12-21)

- Focused service/HTTP/date tests passed 20/20; full Vitest passed 53 files / 301 tests; requirements 18/18; lint, typecheck and production build passed.
- Fresh PostgreSQL Anniversary integration passed 1/1, including source date edit, idempotent replay, stale-version rejection, owner/outsider ACL, viewer read and editor write. Full repository PostgreSQL regression passed 119/119, including both M01 realtime probes.
- Authenticated M05 desktop/mobile E2E passed 2/2 on a fresh synthetic database, covering create, private denial, explicit viewer share, authorized detail and optimistic source-date edit. The E2E database was dropped after the run.
- No independent reviewer is available; this remains an implementation coverage audit, not formal acceptance. Recurrence, reminders, conflict/Busy-Free, lifecycle/history/unlink, search/export and M03/M04 remain open.

## Stage 06 exit status

## Stage06.9 recurrence cancellation-scope E2E refresh (2026-12-21)

- The first scope-only run passed on synthetic `ourspace_m05_scope2`, then the expanded matrix reproduced missing future occurrences when a series root predates the visible range. The service query was fixed to load the full ACL-filtered canonical Event projection and a unit regression was added.
- A fresh migrated/seeded synthetic database `ourspace_m05_scope8` then passed Calendar E2E on desktop Chromium and Pixel 7 mobile (2/2), covering weekly recurrence, monthly day-31 fallback, leap-year fallback, New York DST gap/fold, replay, all cancellation scopes and view counts. The test asserted persisted whole-series cancelled status. The synthetic database was dropped after the run.
- Latest local checks after the service fix: full Vitest 54 files / 314 tests; requirements 18/18; lint; typecheck; build 114 routes; full PostgreSQL 120/120 and both M01 realtime probes; recurrence-focused Vitest 31/31; authenticated E2E 2/2. This checkpoint does not close recurrence. Edit scopes and revoke E2E remain open; there is no exact-source Quality result for the worktree. No independent acceptance or task closure is claimed.

## Stage 06 exit status

Stage 06 is **IN_PROGRESS**. Independent review accepted recovery and verified REV-0037 through REV-0043. Additional P0 implementation remains open. Query Knowns and the findings index for current acceptance status. Final-source Quality and authenticated desktop/mobile verification remain required.

## 06.35 — Exact-source Quality and remaining M08 dependency (2026-12-24)

GitHub Quality #772 passed on `d1523916688c37936c5e049d66451522826db2ff` after the Photobook E2E failure on attempt one timed out and the failed verify job was retried. The successful attempt passed full PostgreSQL and authenticated Calendar desktop/mobile E2E (38 total). Current Knowns state remains 17/18 Stage 06 tasks DONE; `OS-0PVXTE` is BLOCKED with AC2 unchecked. No actual M08 reveal contract or fixture exists in this checkout, so pre-reveal, post-reveal, and revoke privacy cannot be accepted. REV-0037–REV-0053 are VERIFIED_FIXED and no finding awaits review. Stage 06 is not DONE.


## 2026-12-23 — 06.20 source-link outbox regression

Authenticated search/export on the 06.19 source found that multiple references to the same Event collided in the command outbox because source identity was the Event ID. Migration 0307 uses each link ID as the outbox source identity for link and unlink events. Fresh full M05 PostgreSQL passed 11/11 and authenticated desktop/mobile search/source-links passed 8/8. This closes the reproduced outbox collision only; no P0 task, finding, or Stage 06 sign-off is inferred. M08 reveal, M03/M04 source-driven sync, remaining contract coverage, independent review and exact-source Quality remain open.


## 2026-12-23 — Full Calendar E2E recheck

The long lifecycle browser scenario exhausted the existing per-account 120/minute Calendar read budget. The regression fixture now uses the second authenticated actor for independent Trash/restore and editor cancellation/history actions. The production budget remains unchanged. Full authenticated M05 Calendar E2E passed 18/18 desktop/mobile, and full PostgreSQL M05 passed 11/11. This closes only the test fixture issue; no remaining acceptance gaps are closed by this evidence.

## 2026-12-23 — Latest exact-source verification

Latest source `8de44b2ab2a8b988f9ab1f1fbdc0cd89c59f16cb` is pushed to GitHub master. Exact-source Quality #755 (`51236882065`) is pending and has no jobs started yet. #753 is still running on older SHA `66eab9a…`; #754 is queued on `9892f189…`. The full local authenticated Calendar suite passed 18/18 desktop/mobile without changing the 120-read/minute policy. This does not satisfy independent review or close remaining source-driven M03/M04, M08 reveal, broader M05 contract and task acceptance gaps. Stage 06 remains IN_PROGRESS.

## 06.21 — AC-M05-66 đến 68

OS-W9FQ84 AC1 đạt sau kiểm tra độc lập trên Event đơn. Các trường hợp sửa khác trường, trùng giờ, thu hồi quyền khi đang sửa và thay đổi sau Restore đều đã có kiểm thử. PostgreSQL M05 đạt 11/11. Playwright trên database tổng hợp mới đạt 20/20, gồm 10 desktop và 10 Pixel 7. Lint, typecheck, build và 18/18 kiểm thử yêu cầu đạt. Hai ca đọc HEIC và lưu trữ quá thời gian khi chạy nhiều lệnh đồng thời. Chạy lại toàn bộ Vitest với ba worker đạt 336/336. CI cho 0308 chưa chạy.

Đã đẩy `a3e599581b2706586e2dd47abe6f2256d8c2a3ff` lên master và xác minh SHA đầy đủ bằng git ls-remote. [Quality #757](https://github.com/MinhQuun/OurSpace/actions/runs/51253202135) đang chờ chạy trên đúng commit.

## 06.22 — Hủy lịch lặp

06.22 trên a3e599581b2706586e2dd47abe6f2256d8c2a3ff. Reviewer recurrence_review chấp nhận REV-0044, REV-0047, REV-0048 sau khi đọc lại thay đổi. Migration 0309 chặn hủy chuỗi bằng lệnh Event đơn, dùng phiên bản chuỗi cho outbox, ghi đúng editor và kiểm tra lại quyền khi nhận lệnh cũ. PostgreSQL 1/1, Calendar lifecycle desktop và Pixel 7 2/2, Vitest M05 70/70, lint, typecheck và build đạt. Lệnh hủy từ mốc được gửi lại nguyên vẹn trả 200, thay ngày hoặc mã lệnh trả 400. Sau thu hồi quyền trả 403.

REV-0045, REV-0046 và REV-0049 đến REV-0051 còn mở. Stage 06 vẫn IN_PROGRESS với 13/18 task hoàn thành. #756 đang chạy và #757 chờ chạy trên hai commit trước. CI cho 0309 chưa chạy.

Đã đẩy `a0cef65a09aabfccc1e6de07ebbc9ecb44368e65` lên master và xác minh SHA bằng git ls-remote. [Quality #758](https://github.com/MinhQuun/OurSpace/actions/runs/51254014575) đang chờ chạy trên commit này. GitHub đã hủy #757 khi có lượt chạy mới cùng nhánh.

## 06.23 — Giới hạn chuỗi và thời điểm chuyển giờ mùa hè

06.23 trên `a0cef65a09aabfccc1e6de07ebbc9ecb44368e65`. Migration 0310 và API từ chối ngày kết thúc không hợp lệ. Chuỗi mở bắt đầu tính từ khoảng cần xem. Các lần bị dời được kiểm tra bằng ngày gốc. Khi giờ bắt đầu rơi vào khoảng trống DST, tùy chọn dịch giờ giữ nguyên độ dài theo giờ địa phương. Khi hai lần lặp cùng rơi vào 01:30 ngày 01/11/2026 tại New York, lần gốc giữ 06:30 UTC, lần dời về dùng 05:30 UTC theo quy tắc. Reviewer recurrence_review đã kiểm tra lại cả danh sách và cảnh báo trùng giờ. Vitest M05 74/74, PostgreSQL lịch lặp 1/1 và calendar.spec.ts desktop/Pixel 7 2/2 đạt. Lint, typecheck và build đạt. REV-0049 và REV-0050 được xác minh. OS-C009W7 đạt AC1, AC2, AC4 và AC5. AC3 còn mở cho REV-0051.

Còn REV-0045, REV-0046 và REV-0051. Stage 06 vẫn IN_PROGRESS, 13/18 task đã đóng.

Đã đẩy `3de21b9db1014cdb93fb8fbdcfec9b39655e7103` lên master và xác minh SHA bằng git ls-remote. [Quality #759](https://github.com/MinhQuun/OurSpace/actions/runs/51255084244) đang chờ chạy trên commit này. GitHub đã hủy #758 trong khi #756 vẫn chạy.

## 06.24 — Gỡ liên kết an toàn và chặn ghi khi đóng băng

06.24 trên `3de21b9db1014cdb93fb8fbdcfec9b39655e7103`. Reviewer lifecycle_review đã kiểm tra lại REV-0045 và REV-0052. Migration 0311 giữ liên kết qua Trash và Restore, gỡ sau purge thủ công hoặc hết hạn, giải phóng tham chiếu ảnh M02 và giữ nguyên dữ liệu M01 đến M04. Migration 0312 kiểm tra đúng mã sự kiện, mã liên kết và quyền nguồn kể cả khi gửi lại. Migration 0313 khóa trạng thái không gian chung trước khi ghi. Chủ sở hữu và editor còn được đọc trong thời gian đóng băng nhưng không thể hủy hoặc gỡ liên kết. PostgreSQL M05 12/12 trên 314 migration, gồm hai giao dịch chạy đồng thời, một thông báo gỡ cho mỗi liên kết và từ chối lệnh runtime sau Trash. Playwright source-links 6/6 trên desktop và Pixel 7. Đã xác minh AC2 và AC4 của OS-W9FQ84. AC3 và AC5 chờ lịch sử, rà soát và kiểm tra cuối.

Cả bộ Playwright đạt 24/24 trên DB tổng hợp mới, gồm 12 desktop và 12 Pixel 7. Lần đầu đạt 18/20 do một tài khoản chạm giới hạn đọc 120 lượt. Sau khi tách ca, 22/24 đạt do thiếu sự kiện ngày nhuận trong dữ liệu của lịch tháng. Đã đưa sự kiện đó về nhóm cũ, giữ nguyên kỳ vọng và giới hạn. Lint, typecheck, build và Vitest M05 74/74 đạt. Quét lịch sử từ mốc 529910a7 kiểm tra 6.417 blob, không có phát hiện tự động. Ba tham chiếu ảnh/video cũ được liệt kê để kiểm tra thủ công.

Còn REV-0046 và REV-0051. Stage 06 vẫn IN_PROGRESS với 13/18 task đã đóng.
