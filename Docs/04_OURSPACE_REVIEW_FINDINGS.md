# OUR SPACE — INDEPENDENT REVIEW FINDINGS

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

## 2026-12-24 — Stage 06.37 M05 integration test recheck

On a fresh synthetic database with migrations, seed data and least-privilege runtime-role provisioning, authenticated Calendar E2E passed 38/38 (19 desktop, 19 mobile). Unit tests passed 354/354, requirements 18/18, and selected M05 PostgreSQL integration 18/18 in 274.4s. Typecheck, targeted ESLint, Python compile and diff check passed. Contract DB/E2E assertions now require the actual `special_moments.secret_surprises` table while preserving denial of unrelated schemas and no M08 reminder leakage. Tests cover commit `a37ad25ad3c8290eb25cb71d5e6be6dad564c236`, fast-forward pushed to origin/master. Exact-SHA Quality #773 passed all workflow jobs, including full E2E, full `npm run test:db`, and authenticated Calendar desktop/mobile E2E: https://github.com/MinhQuun/OurSpace/actions/runs/51520241375. `OS-0PVXTE` remains BLOCKED/AC2 open: no real M08 Time Capsule lifecycle exists to test AC-M05-61. No finding status changed; no independent review is claimed.



## 2026-12-24 — Stage 06.36 M08 Secret Surprise prerequisite evidence

- A bounded Secret Surprise reveal contract is now testable against an M05 Anniversary: private/Secret defaults, trusted PostgreSQL reveal time, idempotent reveal/cancel, no auto Opened state, source-ACL-filtered Anniversary date, and current M08 grant checks. Synthetic PostgreSQL passed 2/2; authenticated desktop/mobile E2E passed 2/2 over direct URL, list, M05 Month/Week/Day/Agenda/Upcoming/Search, reveal and revoke. Typecheck, targeted lint and build passed.
- Knowns `OS-9FD6BT` is DONE for this limited prerequisite. This is implementation evidence, not an independent security review, and no existing REV finding status changed. `OS-0PVXTE` remains BLOCKED with AC2 open because approved AC-M05-61 requires a Time Capsule before Scheduled Reveal; this slice implements Secret Surprise only. Stage 06 remains IN_PROGRESS.
- The working tree is based on `82f3406b71997da834d0e43b63b7392b3227cd58`; this source/report checkpoint is not committed and the latest Quality #772 PASS is on an earlier SHA. No Quality PASS is claimed for the new source yet.

## 2026-12-24 — Stage 06.32 M05 reminders, source schedule sync và hợp đồng liên module

- M05 bổ sung migration 0320 và UI/route cho hợp đồng lịch nguồn M03/M04 (propose/apply/keep/confirm, pending/conflict, history); `OS-MJG8JT` AC3 đạt trên kiểm thử hợp đồng PostgreSQL và E2E desktop/mobile. Các module ứng dụng M03/M04 không có trong checkout; kiểm thử dùng resource tổng hợp và xác nhận không tạo Event trùng, giữ nguyên trạng thái/phiên bản nguồn và hiển thị rõ lỗi đồng bộ.
- `OS-4GVD4C` AC2 đạt: nhắc lịch idempotent theo người nhận/config/occurrence, kiểm tra lại ACL Event/nguồn khi dispatch, payload chung không chứa nội dung nguồn và không có bề mặt M08; thu hồi/đóng băng hủy cấu hình, ẩn thông báo và không replay.
- `OS-0PVXTE` AC3 đạt: kiểm kê M06/M08/M09/M10 xác nhận không có bảng/hàm M06/M08/M09, M10 bị từ chối, chính sách M05 chỉ viewer/editor, `commenter` bị từ chối, liên kết chéo bị từ chối 42501 không để lại dấu vết, grant/revoke/replay/phiên bản cũ, đóng băng và hết hạn ân hạn hoạt động đúng trên API/UI. AC2 vẫn OPEN: không có M08 app/schema/API reveal hoặc dữ liệu Special Moment để kiểm tra trước/sau reveal và sau thu hồi.
- Recheck 2026-12-24: exact source/document checkpoint `d1523916688c37936c5e049d66451522826db2ff` is on GitHub `master`. Quality #772 passed on this exact SHA after retrying its failed Photobook E2E job; Calendar authenticated desktop/mobile passed 38/38, full `test:db` passed, and all 40 required verify steps succeeded. Quality #771 passed on previous docs SHA `8dd7fb229588a6060a7aed7a36161e435d7e5240`. REV-0037 through REV-0053 remain VERIFIED_FIXED; no finding status changed in this recheck. `OS-0PVXTE` remains BLOCKED with AC2 open because the actual M08 reveal source contract and synthetic fixture are still absent. Stage 06 remains IN_PROGRESS.

## 2026-12-23 — Rà soát lịch lặp và vòng đời sự kiện

Reviewer `lifecycle_review` chấp nhận cách xử lý AC-M05-66 đến 68 trên Event đơn sau khi sửa trường hợp Restore. PostgreSQL đạt 11/11 và Playwright đạt 20/20. OS-W9FQ84 đạt AC1.

Đã xác minh HEAD và `origin/master` tại `4f4d66cb9917b65220066daa773e2d0ac3ebb344`. [Quality #770](https://github.com/MinhQuun/OurSpace/actions/runs/51348515930) đã được kích hoạt thủ công trên đúng SHA và đang chờ. [Quality #769](https://github.com/MinhQuun/OurSpace/actions/runs/51346396655) đang chạy trên đúng SHA sau khi kích hoạt thủ công.

06.31 · M05 D11 · P0-M05-04 · AC-M05-34–40. `recurrence_review` chấp nhận AC3 sau khi rà soát lại mã và bằng chứng. REV-0051 chuyển sang VERIFIED_FIXED. Thay quy tắc từ ngày gốc hoặc từ một mốc xác định giữ nguyên mã sự kiện, lịch sử trước mốc, các phản hồi, ngoại lệ và liên kết. Ngày bị loại khỏi lịch sẽ dừng nhắc. Ngoại lệ áp dụng lại khi ngày gốc trở lại, lời nhắc đã tắt không tự bật.

Stage 06 đang thực hiện. Knowns đã đóng 15/18 task. Còn `OS-4GVD4C` (quyền khi nhắc lịch), `OS-MJG8JT` (đồng bộ M03/M04) và `OS-0PVXTE` (quyền đọc nội dung liên kết). [Hồ sơ ngày 23/12](ReviewFindings/History/2026-12-23.md).

## 2026-12-23 — Stage 06.18 M02 media-reference checkpoint

- Local M05 implementation adds a current-ACL Event media projection and Event Detail link/unlink using M02's existing `event` usage contract. Focused PostgreSQL passed 1/1; the complete M05 PostgreSQL selection passed 10/10; authenticated source-links desktop/mobile E2E passed 4/4 on a fresh synthetic database. Lint, typecheck, unit (334/334), requirements (18/18) and build (122 routes) passed.
- Commit `cb75e318d239c7a144f80496d3f797006f73d9bc` is pushed; exact-source Quality #752 is running (https://github.com/MinhQuun/OurSpace/actions/runs/51228878720). This is implementation/test evidence, not independent acceptance. No finding status changes. `OS-0PVXTE` remains open for M01 Diary and M08 reveal semantics, which are not implemented or verified in this checkout. Stage 06 remains IN_PROGRESS.

## 2026-12-23 — Stage 06.19 M01 Diary-reference checkpoint

- Local migration 0306 and Event Detail projection use M01 `browse_diary` for current visibility. The UI shows only title/date, links by reference, and unlinks without deleting Diary/Event. Focused PostgreSQL passed 1/1, all M05 PostgreSQL tests passed 11/11, authenticated source-links desktop/mobile passed 6/6, unit 336/336, requirements 18/18, lint/typecheck and build 122 routes passed.
- The E2E caught and verified a date-only timezone serialization fix. `OS-0PVXTE` AC1 is checked; M08 reveal AC2 and cross-module audit AC3 remain open. Commit `66eab9a292168112101c0764435a80e5a41292f9` is pushed; exact-source Quality #753 is pending (https://github.com/MinhQuun/OurSpace/actions/runs/51231611198). This is local implementation/test evidence, not independent acceptance. No REV status changes.

## 2026-12-22 — Stage 06 review

The independent review of `fc03b5af` accepted OS-YK2W24. Later rechecks accepted Day, Agenda, conflict checks and Week. REV-0037 through REV-0043 are VERIFIED_FIXED. Remaining implementation is tracked in the [Stage 06 P0 audit](ReviewFindings/Stage-06-P0-Gap-Audit.md).

### Earlier lifecycle checkpoint

- The local, uncommitted 06.12 slice adds confirmed versioned Event cancellation and an ACL-gated append-only history projection. Focused PostgreSQL integration passed 1/1 and authenticated desktop/mobile E2E passed 2/2. History returned created/cancelled revisions to the owner and denied the unrelated account.
- Independent review identified REV-0037: SQL authorized an Event editor to cancel, while Event Detail hid the action from editors. Migration 0295 and the authenticated editor E2E now cover the mismatch; the finding is FIXED_PENDING_REVIEW until a reviewer rechecks the correction.
- Stage 06 findings and acceptance remain open; soft-delete/restore, versioned timing edits and M03/M04 unlink/sync are not complete. Quality #738 failed at auth:start because Mailpit port 55434 was occupied; auth suites were skipped.
- Source is still uncommitted on base `4d77958b991fc3619a60f45e802a96cbb3a3f602`; no exact-source Quality run is claimed.

## Review Overview

Stage 05 is **DONE**. Knowns confirms all 121 Stage 05 and related M01 tasks complete. Three independent read-only reviews accepted all 13 formerly open task scopes on source `7234373a227655bb63e678c741c4f323352237fa`. All 17 findings, including REV-0034/0035/0036, are VERIFIED_FIXED. Quality #728 passed all 38 steps on the source. CI-tested source checkpoint `5174a37d9b28b15edc6d68a84380199e0a0cedb1` was verified on local and remote master; Quality #732 passed all 39 steps on that exact SHA, including the new Calendar attendance E2E. Local results include 295/295 unit tests, 18/18 requirements, 118/118 PostgreSQL tests, 44 authenticated browser cases and 2/2 recovery checks.

## 2026-12-21 — Review of current working changes

- Reviewed the working tree at HEAD `bde3aa8e3bd4c02ae46132ecfc8cc694453a1a31`. The new source changes add ACL-filtered participant display names to Calendar Event Detail, update the corresponding service type and unit fixture, and add E2E cases for private, granted and revoked profile-name visibility. The code calls the existing M10 `read_partner_profile` projection, which returns only currently granted fields in an active or still-authorized disconnecting space. The E2E additions check the name is hidden, shown after a field grant, then hidden after revocation while retaining RSVP.
- Reviewed the new Photobook shared-library form styles against the current labels and controls. The fields have wrapped flex placement, bounded widths, and visible keyboard focus styling. The other local changes are checkpoint documentation edits. No additional confirmed defect emerged.
- Ran the non-database Calendar service unit suite, 6/6 passed. The new authenticated E2E scenarios had not yet run locally at this checkpoint.
- Pushed the Calendar attendee display and regression coverage (`a4b1752`), shared-library filter styles (`b3c8818`), and review/status checkpoint (`5174a37`). Quality #732 passed all 39 steps on `5174a37`, including the new Calendar attendance E2E. Local Docker permission prevented running that browser test locally; the exact pushed source passed it in CI.

## 2026-12-21 — Commit coverage audit from `a35a17a` to `bde3aa8`

- Counted the complete range `a35a17a5f480b4a9535dc10bf8ab9076eaac1dd5..bde3aa8e3bd4c02ae46132ecfc8cc694453a1a31`: 109 commits. The cumulative source and migration state is `7234373a227655bb63e678c741c4f323352237fa` (107 commits after the review base); the two later commits, `669886ec` and `bde3aa8e`, change only Docs and Knowns state.
- Cross-checked the cumulative source review record at `7234373a`: three independent read-only reviews accepted all 13 formerly open task scopes. The first reviewer rechecked `use-canvas-text.ts` and migrations 0272/0273 after initially missing them; another reviewer explicitly covered the text protocol, migrations and probe. The review record includes the layout retry, transform history and post-lock session-expiry regressions. Quality #728 passed all 38 steps on `7234373a`; Quality #730 passed all 38 steps on the final docs checkpoint `bde3aa8e`.
- I additionally reviewed the two post-source commits' file lists and their `Docs/04` ledger changes, then spot-checked high-risk cumulative paths for Canvas retry/collaboration, lease expiry, Diary snapshots/timeline and template-slot authorization. I found no additional confirmed defect; all 17 existing findings remain `VERIFIED_FIXED`.
- Coverage is cumulative at the integrated source SHA, not 109 isolated commit-by-commit verdicts. The review evidence covers the code changes represented by the full range; the two later commits contain no source, migration or test changes.

### PB-11 checkpoint — 2026-12-18

Quality [#718](https://github.com/MinhQuun/OurSpace/actions/runs/50267199371) passed on `49c74e89f82b09fe57e6247ea1ed3036cf873e03`. Five PB-11 task decisions are recorded in the [dated review](ReviewFindings/History/2026-12-18.md#pb-11-acceptance-by-criterion). **17 open** (13 in progress, 4 todo, 0 in review). The 114 tagged tasks plus five PB-11 tasks and two completed M01 tasks (`OS-RZCM4P`, `OS-PSYPXN`) give 121 total, 104 done. The earlier count of 119 omitted the last two. M02 integration tasks owned by Stage 04 are excluded. REV-0034/0035/0036 retain their recorded status. Stage 05 remains **IN_PROGRESS**.

### Earlier checkpoints

- Stage 05 progress (2026-12-18): Quality #716 failed at Photobook privacy/responsive E2E; the owner/partner cookie fix passed locally desktop/mobile 2/2. Quality #717 then failed only in the mobile canvas deletion assertion with HTTP 409 when the Page version changed; its desktop variant passed, with 27 tests passed, 2 skipped and 1 failed. Test commit `49c74e89f82b09fe57e6247ea1ed3036cf873e03` verifies the stale-version 409 leaves the element intact, waits for UI refresh, and retries once; focused desktop/mobile passed 2/2 on synthetic DB. Exact-source Quality [#718](https://github.com/MinhQuun/OurSpace/actions/runs/50267199371) completed **SUCCESS** on that commit, including M01, database, Auth and cleanup gates. Independent review and Stage 05 task/finding closure remain open.
- Current 2026-12-18 PB-02 template slice: canonical, orientation-compatible opening templates are selected in the create form and persisted atomically with private Book/Page creation; synthetic PostgreSQL 1/1, service unit 54/54, lint, typecheck, and build pass. With hardened migration 0276 on a fresh DB, authenticated create/Reader/PDF passed desktop 1/1 and isolated mobile 1/1; two combined fresh-DB mobile runs failed later on a separate canvas DELETE HTTP 409. `OS-5W9T7Y` AC2 is checked; cover, explicit sharing, Overview and independent review remain open. No REV finding status changed. Quality #715 (run 50250566569) completed SUCCESS on exact source `bf803459be9fb4abc8debcd548f0674a02cedbc8`.
- Local and remote `master` are docs checkpoint `45b8e5f3b9079462cf6ff227f98844248cf61673`; source/test `bf803459` is the exact commit verified by Quality #715 SUCCESS. Quality #713 and #714 also succeeded on earlier source trees. Current Known inventory is 114 tagged Stage05 tasks (97 done, 13 in progress, 4 todo) plus 5 untagged Stage05 tasks in review, for 22 open. Stage 05 remains IN_PROGRESS.
- Current-source regression follow-up: the two-session collaboration/retry/revoke E2E on `36bcf1b4` passed desktop/mobile 2/2, with AC-40 40/40 within 2s (p95 223.02ms desktop / 231.5ms mobile). Quality #713 completed SUCCESS on that exact source; current-scope independent review remains pending. No finding status changed.
- `OS-WPBWQF` current-source revalidation: synthetic PostgreSQL background/sticker allow/deny and publication test passed 1/1; authenticated desktop/mobile UI/PDF background scenario passed 4/4. AC1–3 are locally checked in Knowns; exact-source Quality #713 now passes, but AC4 remains open pending current-scope review evidence.
- `OS-5W9T7Y` local theme slice: the added supported theme selection and private create persistence passed service unit 54/54, synthetic PostgreSQL 1/1, lint, typecheck, build (111 routes), and authenticated desktop/mobile create E2E 2/2. The initial E2E attempt used an old production build and failed to find the selector; after rebuilding, both device runs passed. This is partial task evidence only; no AC/finding status changed, and exact-source CI/review for this change remain pending.
- The theme slice is committed locally as `f35c1e61260ad3945a86ee37346850048d50b5af` with this Docs/Knows checkpoint; `origin/master` remains at `ee98512567fba587d8e4d0e024662a9fc3cc29fd` until push. Exact-source CI and independent review for this source are still pending; no finding status changed.

- 2026-12-18 follow-up: Quality [#712](https://github.com/MinhQuun/OurSpace/actions/runs/50206365414) completed FAILURE on SHA `6a273dcb`; Photobook privacy E2E blocked Publish because one disconnected presence session was reported to have unsaved changes. Source/test commit `36bcf1b4` is pushed and remote verified; exact-source Quality [#713](https://github.com/MinhQuun/OurSpace/actions/runs/50225250062) completed SUCCESS on that SHA. Its verify job passed lint, typecheck, unit, requirements, repository/dependency audits, build, general E2E, full PostgreSQL integration, Photobook and Diary E2E, recovery, sharing, database/Auth tests, and cleanup. The run covers neither the later uncommitted theme source nor current-scope independent review. The 25-line CSS presentation diff remains outside the commit after automatic review flagged it as user-modified. No finding or Stage 05 task is newly closed. Current Known inventory is 119 tasks / 22 open. See the [2026-12-18 checkpoint history](ReviewFindings/History/2026-12-18.md).

- Follow-up test commit `1aed3a142db54980eed3fd7a77d2832d0c24c803` for `OS-M35RJ0` adds negative assertions for locked/deleted text and >10,000-character updates, plus fresh epoch after restore. Synthetic PostgreSQL/WebSocket passed 1/1 and lint passed. Exact-source Quality #712 is running on a docs-only checkpoint with this source/test tree; independent review remains pending. No AC/finding was closed.

- Knowns returned 114 tasks tagged `stage05` (97 done, 12 in progress, 5 todo). Searching `Stage05` also identified five untagged tasks in review (`OS-SBT0RV`, `OS-CES984`, `OS-HE7ZNY`, `OS-HXBW88`, `OS-8TFAJE`). The combined inventory has 119 tasks with 22 open. Stage 05 remains **IN_PROGRESS**.

`OS-M35RJ0` source/test commit `dea02042` over `84a6a24`: migrations 0272–0273 and the canvas-text editor integration passed PostgreSQL/WebSocket tests 2/2 and authenticated desktop/mobile E2E 2/2 on synthetic DB `ourspace_stage05_canvas_20261217_01`. The E2E covers concurrent character merge, durable save, per-session Undo/Redo and revocation denial. AC-40 was 40/40 within two seconds (p95 205.24ms desktop / 223.47ms mobile). Quality #711 subsequently passed on docs-only descendant `dd62bae`; follow-up negative-probe test `1aed3a14` is outside that run. Independent review remains pending, and `OS-M35RJ0` remains open.

- Source/test commit `8d6bb3984927303d20e8f9c5aff238dc7f92c23b` is pushed and remote verified. Exact-source Quality [#710](https://github.com/MinhQuun/OurSpace/actions/runs/50020422345) completed SUCCESS, with all setup, lint/typecheck/unit/requirements/audits/build, general E2E, PostgreSQL integration, Photobook/Diary privacy-responsive E2E, isolated recovery, sharing, database/Auth tests and cleanup steps passed. The fix waits for a secondary editor's Saved acknowledgment before closing the tab and confirms pending presence clears after close. The affected private-Book flow passed 4/4 authenticated local repeats (desktop 2/2, mobile 2/2) on isolated synthetic DB; Publish/PDF passed; local lint/typecheck/diff-check passed. Independent review and full M01 P0 remain open. Stage 05 stays IN_PROGRESS. See the [2026-12-17 checkpoint history](ReviewFindings/History/2026-12-17.md) and [P0 gap audit](ReviewFindings/Stage-05-P0-Gap-Audit.md).

- Current M01 checkpoint (2026-12-16): local HEAD and `origin/master` are `6fb2dbb9e93df3eafbce6fe66f34a14d317a9ac8` (documentation-only checkpoint); source commit `074bce0b574bc85654b5fe751e2836f8c17865dd` remains the exact code reviewed. The initial read-only reviewer found no concrete defect in the presence-selection/layout-refresh commit. A follow-up read-only review of M01 implementation from `99224cd588afa5985f491ac6f929409de18624f4` through `074bce0b574bc85654b5fe751e2836f8c17865dd` found no concrete defect in the scoped tasks `OS-0S5FV9`, `OS-1KPFX2`, `OS-AE2ZY7`, `OS-H2WRJX`, `OS-MDQ9DK`, `OS-VJZ305`, `OS-VQCVJK`, `OS-W9V7EB`, and `OS-02C158`; it relied on supplied local evidence and did not rerun tests. GitHub has no workflow run or status for `074bce0`. The Quality workflow is manually dispatched, so exact-source CI remains pending. Other Stage05 P0 capabilities remain open; this review does not close the Stage05 P0 audit.

- Current follow-up (2026-12-14): HEAD/remote `ac9d5c7c8c70590f2c3b407172fe4c0d3bbbb6dd` verified; [CI695](https://github.com/MinhQuun/OurSpace/actions/runs/49123816818) SUCCESS independently confirmed with all substantive gates. The reviewer explicitly accepted all four image-appearance ACs; OS-QHVKE9 is DONE. Copy/Paste and its personal history remain uncommitted/in progress, with scoped backend approval and focused DB/desktop/mobile evidence; final review/gates remain pending. Stage05 remains IN_PROGRESS.

- Latest committed Stage 05 source includes image appearance at9bf4c43 and transient PDF verification handling at ac9d5c7. Prior source/render/actualPDF/recovery review and exact-source CI695 now establish the image milestone. CI694's original failure cause remains unproven. The preceding 25 commits after a35a17a were independently reviewed through99224cd/CI693; cross-domain migration review is limited to M01 effects. REV-0034/0035/0036 are VERIFIED_FIXED. Of the18 capability groups identified by the full BRD audit, image appearance is accepted, Copy is in progress and16 remain todo. See [scope and commit ledger](ReviewFindings/History/2026-12-12.md) and [remaining scope](ReviewFindings/Stage-05-P0-Gap-Audit.md). The earlier whole-repository review below remains its own checkpoint.

- Last whole-repository reviewed commit: `a35a17a5f480b4a9535dc10bf8ab9076eaac1dd5` (`docs(m05): record event attendance verification`)
- Last review timestamp: 2026-12-10 (Asia/Saigon)
- Current stage: Stage 05 — M01 Photobook; M02 export reconciliation continues
- Overall assessment: REV-0034/0035/0036 are VERIFIED_FIXED after independent confirmation of exact-source CI #693 on99224cd. Four other-stage deployment findings remain pending (REV-0004/0007/0008/0015);32 findings are verified fixed. The full M01 BRD audit identified18 unfinished P0 capability groups beyond the previous acceptance map, recorded in the [P0 gap audit](ReviewFindings/Stage-05-P0-Gap-Audit.md) and canonical tasks. Stage05 remains IN_PROGRESS; passing CI and the original29 task closures do not prove those missing capabilities.
- Open Critical: 0
- Open High: 0
- Open Medium: 0
- Open Low: 0
- Fixed Pending Review: 4 (REV-0004, REV-0007, REV-0008, REV-0015)
- Verified Fixed: 32
- Unreviewed commit count at reviewed target: 0


## Review Coverage

| Review Session | Base SHA | Reviewed Through SHA | Commit Count | Tasks Reviewed | Status |
|---|---|---|---:|---|---|
| 2026-12-10 incremental review | `1768f4e18ebd7d1946acdf1a61e9840d2e6bf3af` | `a35a17a5f480b4a9535dc10bf8ab9076eaac1dd5` | 91 | OS-PSYPXN, OS-7HRAJG, OS-55GKKR, OS-9Y9J84, OS-CTCTJ8, OS-JRKR4F, OS-68K8M2, OS-0R24VX, OS-TD7CCM, OS-GJ9H88, OS-KWJK9P, OS-R6FW5Z, OS-E4R0M2, OS-VZJ8T8, OS-3W0Y2C, OS-797QGY, OS-3TJ4X5, OS-PGDY0J, OS-NMH3YD, OS-S98Z2H, OS-4C2F6D, OS-SBT0RV, OS-CES984, OS-HE7ZNY, OS-HXBW88, OS-8TFAJE, OS-G99V7D, OS-M7BWAS, OS-T5F9HB, OS-GW3T44, OS-3FTK60, OS-YBH230, OS-KSCG70, OS-860E0F, OS-JJR7JW, OS-F73FKA, OS-R5XMH6, OS-CTFRJY, OS-96YG6Z, OS-59N85E | Complete |


## Review History

- 2026-12-10, branch `master`, base `1768f4e`, target `a35a17a`. Reviewed all 91 individual commits in four chronological batches and reconciled the 218-path cumulative diff (16,164 additions / 4,042 deletions) against current Photobook and Calendar code and related Build Report stages.
- Final finding status reconciliation: REV-0033 is `VERIFIED_FIXED`; REV-0034's retry guard is corrected and its regression is awaiting CI verification.
- Reran unit tests (48 files / 247 passed) and `npm run typecheck`. Isolated Chromium harness verified REV-0033 on 1280px and 390px viewports. The same harness found the REV-0034 retry regression after a simulated 503. No DB-backed or full application E2E was run in this review.
- `git diff --check 1768f4e a35a17a` reports generated Knowns task-note EOF whitespace and one Calendar helper EOF whitespace issue. No database or migration was changed by the reviewer.


## Hồ sơ finding hiện hành

Bảng dưới đây là trạng thái tra cứu nhanh. Nội dung đầy đủ, bằng chứng và hướng xử lý được giữ trong hồ sơ stage tương ứng.

| ID | Finding | Stage | Mức độ | Trạng thái | Hồ sơ |
|---|---|---:|---|---|---|
| REV-0001 | Ambiguous finalization response can delete a completed export artifact | Stage 04 | MEDIUM | VERIFIED_FIXED | [Hồ sơ](ReviewFindings/Stage-04-Media-Library.md) |
| REV-0002 | A streamed overlength media response fails the entire export | Stage 04 | MEDIUM | VERIFIED_FIXED | [Hồ sơ](ReviewFindings/Stage-04-Media-Library.md) |
| REV-0003 | Aggregate export limit is checked after reading the next object | Stage 04 | MEDIUM | VERIFIED_FIXED | [Hồ sơ](ReviewFindings/Stage-04-Media-Library.md) |
| REV-0004 | Production export bucket provisioning is not verified | Stage 04 | MEDIUM | FIXED_PENDING_REVIEW | [Hồ sơ](ReviewFindings/Stage-04-Media-Library.md) |
| REV-0005 | Worker lease can expire during a valid export | Stage 04 | MEDIUM | VERIFIED_FIXED | [Hồ sơ](ReviewFindings/Stage-04-Media-Library.md) |
| REV-0006 | Artifact delivery lacks full execution-time ACL E2E verification | Stage 04 | MEDIUM | VERIFIED_FIXED | [Hồ sơ](ReviewFindings/Stage-04-Media-Library.md) |
| REV-0007 | Export worker runner is not wired into a managed runtime | Stage 04 | MEDIUM | FIXED_PENDING_REVIEW | [Hồ sơ](ReviewFindings/Stage-04-Media-Library.md) |
| REV-0008 | Export buffering can multiply peak memory use | Stage 04 | MEDIUM | FIXED_PENDING_REVIEW | [Hồ sơ](ReviewFindings/Stage-04-Media-Library.md) |
| REV-0009 | Export progress listing needs an additive migration | Stage 04 | HIGH | VERIFIED_FIXED | [Hồ sơ](ReviewFindings/Stage-04-Media-Library.md) |
| REV-0010 | Export cancellation path needs race verification | Stage 04 | HIGH | VERIFIED_FIXED | [Hồ sơ](ReviewFindings/Stage-04-Media-Library.md) |
| REV-0011 | Media export omits required album and media metadata | Stage 04 | HIGH | VERIFIED_FIXED | [Hồ sơ](ReviewFindings/Stage-04-Media-Library.md) |
| REV-0012 | Export cannot cover the full authorized media library | Stage 04 | HIGH | VERIFIED_FIXED | [Hồ sơ](ReviewFindings/Stage-04-Media-Library.md) |
| REV-0013 | Batch export jobs cannot include requested variants | Stage 04 | HIGH | VERIFIED_FIXED | [Hồ sơ](ReviewFindings/Stage-04-Media-Library.md) |
| REV-0014 | Expired export jobs remain marked ready | Stage 04 | HIGH | VERIFIED_FIXED | [Hồ sơ](ReviewFindings/Stage-04-Media-Library.md) |
| REV-0015 | Expired M02 export cleanup is not scheduled | Stage 04 | MEDIUM | FIXED_PENDING_REVIEW | [Hồ sơ](ReviewFindings/Stage-04-Media-Library.md) |
| REV-0016 | Photobook create UI silently limits text fields | Stage 05 | MEDIUM | VERIFIED_FIXED | [Hồ sơ](ReviewFindings/Stage-05-Photobooks-Diary.md) |
| REV-0017 | Failed library-part checkpoint can orphan an uploaded ZIP | Stage 04 | MEDIUM | VERIFIED_FIXED | [Hồ sơ](ReviewFindings/Stage-04-Media-Library.md) |
| REV-0018 | Published Photobooks are unreadable to Viewers | Stage 05 | HIGH | VERIFIED_FIXED | [Hồ sơ](ReviewFindings/Stage-05-Photobooks-Diary.md) |
| REV-0019 | Whitespace-only Photobook title has no validation feedback | Stage 05 | MEDIUM | VERIFIED_FIXED | [Hồ sơ](ReviewFindings/Stage-05-Photobooks-Diary.md) |
| REV-0020 | Photobook privacy E2E is not run in CI | Stage 05 | MEDIUM | VERIFIED_FIXED | [Hồ sơ](ReviewFindings/Stage-05-Photobooks-Diary.md) |
| REV-0021 | Soft-deleting a Page changes an existing Published snapshot | Stage 05 | MEDIUM | VERIFIED_FIXED | [Hồ sơ](ReviewFindings/Stage-05-Photobooks-Diary.md) |
| REV-0022 | A restored Page cannot be deleted a second time | Stage 05 | MEDIUM | VERIFIED_FIXED | [Hồ sơ](ReviewFindings/Stage-05-Photobooks-Diary.md) |
| REV-0023 | A disconnected Editor can still publish a Photobook | Stage 05 | HIGH | VERIFIED_FIXED | [Hồ sơ](ReviewFindings/Stage-05-Photobooks-Diary.md) |
| REV-0024 | Page reorder silently stops at 1,000 Pages | Stage 05 | MEDIUM | VERIFIED_FIXED | [Hồ sơ](ReviewFindings/Stage-05-Photobooks-Diary.md) |
| REV-0025 | Revoked collaborator continues receiving live Page updates | Stage 05 | HIGH | VERIFIED_FIXED | [Hồ sơ](ReviewFindings/Stage-05-Photobooks-Diary.md) |
| REV-0026 | Editor can show Saved while a newer update is still pending | Stage 05 | MEDIUM | VERIFIED_FIXED | [Hồ sơ](ReviewFindings/Stage-05-Photobooks-Diary.md) |
| REV-0027 | Expired media blocks the entire Trash Center purge | Stage 03 | MEDIUM | VERIFIED_FIXED | [Hồ sơ](ReviewFindings/Stage-03-Shared-Platform.md) |
| REV-0028 | Media registration SQL call has a parameter-count mismatch | Stage 04 | LOW | VERIFIED_FIXED | [Hồ sơ](ReviewFindings/Stage-04-Media-Library.md) |
| REV-0029 | Diary snapshot can link M02 images the destination audience cannot read | Stage 05 | MEDIUM | VERIFIED_FIXED | [Hồ sơ](ReviewFindings/Stage-05-Photobooks-Diary.md) |
| REV-0030 | Diary timeline silently hides entries after the first 200 | Stage 05 | MEDIUM | VERIFIED_FIXED | [Hồ sơ](ReviewFindings/Stage-05-Photobooks-Diary.md) |
| REV-0031 | PB-08 does not preview applying a template to the current Page | Stage 05 | HIGH | VERIFIED_FIXED | [Hồ sơ](ReviewFindings/Stage-05-Photobooks-Diary.md) |
| REV-0032 | HEIC decoding does not enforce the configured processing timeout | Stage 04 | MEDIUM | VERIFIED_FIXED | [Hồ sơ](ReviewFindings/Stage-04-Media-Library.md) |
| REV-0033 | Page navigation can discard an unsaved canvas draft | Stage 05 | MEDIUM | VERIFIED_FIXED | [Hồ sơ](ReviewFindings/Stage-05-Photobooks-Diary.md) |
| REV-0034 | Layout save retry is blocked by its own pending state | Stage 05 | MEDIUM | VERIFIED_FIXED | [Hồ sơ](ReviewFindings/Stage-05-Photobooks-Diary.md) |
| REV-0035 | A session can expire while waiting and still change an element lease | Stage 05 | MEDIUM | VERIFIED_FIXED | [Hồ sơ](ReviewFindings/Stage-05-Photobooks-Diary.md) |
| REV-0036 | Transform retry can corrupt local draft or rebased layer-order history | Stage 05 | MEDIUM | VERIFIED_FIXED | [Hồ sơ](ReviewFindings/Stage-05-Photobooks-Diary.md) |
| REV-0037 | Authorized Event editor cannot access the cancellation action | Stage 06 | MEDIUM | VERIFIED_FIXED | [Hồ sơ](BuildReports/Stage-06-Couple-Calendar.md) |
| REV-0038 | M10 manual and expired cleanup cannot purge a trashed M05 Event | Stage 06 | MEDIUM | VERIFIED_FIXED | [Hồ sơ](BuildReports/Stage-06-Couple-Calendar.md) |
| REV-0039 | Week grouping ignores the selected display timezone | Stage 06 | MEDIUM | VERIFIED_FIXED | [Hồ sơ](ReviewFindings/History/2026-12-22.md) |
| REV-0040 | Scoped edits disappear on continuation days and moved occurrences | Stage 06 | MEDIUM | VERIFIED_FIXED | [Hồ sơ](ReviewFindings/History/2026-12-22.md) |
| REV-0041 | Agenda cannot select seven days | Stage 06 | MEDIUM | VERIFIED_FIXED | [Hồ sơ](ReviewFindings/History/2026-12-22.md) |
| REV-0042 | Edited and recurring times skip conflict checks | Stage 06 | MEDIUM | VERIFIED_FIXED | [Hồ sơ](ReviewFindings/History/2026-12-22.md) |
| REV-0043 | Editing a timed Event can lose its end date | Stage 06 | HIGH | VERIFIED_FIXED | [Hồ sơ](ReviewFindings/History/2026-12-22.md) |
| REV-0044 | Hủy ở trang một lần lặp có thể hủy cả chuỗi mà chưa chọn phạm vi | Stage 06 | HIGH | VERIFIED_FIXED | [Hồ sơ](ReviewFindings/History/2026-12-23.md) |
| REV-0045 | Liên kết còn hoạt động sau khi xóa vĩnh viễn Event | Stage 06 | HIGH | VERIFIED_FIXED | [Hồ sơ](ReviewFindings/History/2026-12-23.md) |
| REV-0046 | Mở lại Event không tải lịch sử và thiếu tác nhân | Stage 06 | MEDIUM | VERIFIED_FIXED | [Hồ sơ](ReviewFindings/History/2026-12-23.md) |
| REV-0047 | Hủy một lần rồi hủy cả chuỗi có thể trùng khóa outbox và ghi sai tác nhân | Stage 06 | HIGH | VERIFIED_FIXED | [Hồ sơ](ReviewFindings/History/2026-12-23.md) |
| REV-0048 | Gửi lại lệnh hủy từ một mốc bị từ chối | Stage 06 | MEDIUM | VERIFIED_FIXED | [Hồ sơ](ReviewFindings/History/2026-12-23.md) |
| REV-0049 | Ngày kết thúc có thể đứng trước ngày đầu và truy vấn ngắn vẫn duyệt từ đầu chuỗi | Stage 06 | MEDIUM | VERIFIED_FIXED | [Hồ sơ](ReviewFindings/History/2026-12-23.md) |
| REV-0050 | Chuyển giờ mùa hè có thể làm mất hoặc lệch lần lặp | Stage 06 | HIGH | VERIFIED_FIXED | [Hồ sơ](ReviewFindings/History/2026-12-23.md) |
| REV-0051 | Chỉnh sửa theo phạm vi chưa áp dụng đủ ngày giờ và quy tắc | Stage 06 | MEDIUM | VERIFIED_FIXED | [Hồ sơ](ReviewFindings/History/2026-12-23.md) |
| REV-0052 | Còn quyền ghi vào sự kiện chung sau khi ngắt kết nối | Stage 06 | HIGH | VERIFIED_FIXED | [Hồ sơ](ReviewFindings/History/2026-12-23.md) |
| REV-0053 | Hàm SQL legacy có thể khôi phục occurrence đã hủy | Stage 06 | HIGH | VERIFIED_FIXED | [Hồ sơ](ReviewFindings/History/2026-12-23.md) |
| REV-0054 | Anniversary editor replay after revoke and write during disconnect | Stage 06 | HIGH | VERIFIED_FIXED | [Hồ sơ](ReviewFindings/History/2026-12-24.md) |
| REV-0055 | Separate create and link requests can leave an orphan Event | Stage 06 | HIGH | VERIFIED_FIXED | [Hồ sơ](ReviewFindings/History/2026-12-24.md) |

## Nhật ký review

Đọc nhật ký mới nhất trước khi tiếp tục; mỗi file giữ nguyên checkpoint theo ngày và bằng chứng/commit đã ghi nhận.

- [Review 2026-12-02](ReviewFindings/History/2026-12-02.md)
- [Review 2026-12-03](ReviewFindings/History/2026-12-03.md)
- [Review 2026-12-04](ReviewFindings/History/2026-12-04.md)
- [Review 2026-12-08](ReviewFindings/History/2026-12-08.md)
- [Review 2026-12-10](ReviewFindings/History/2026-12-10.md)
- [Stage 05 review 2026-12-12](ReviewFindings/History/2026-12-12.md)
- [Stage 05 review 2026-12-17](ReviewFindings/History/2026-12-17.md)
- [Stage 05 review 2026-12-18](ReviewFindings/History/2026-12-18.md)
- [Stage 05 review 2026-12-20](ReviewFindings/History/2026-12-20.md)
- [Stage 05 review 2026-12-19](ReviewFindings/History/2026-12-19.md)
- [Stage 06 M05 P0 coverage audit 2026-12-21](ReviewFindings/Stage-06-P0-Gap-Audit.md) — task/coverage inventory only; independent review remains pending.

## Cách sử dụng

- Khi tiếp tục Goal, đọc chỉ mục này và nhật ký review mới nhất. Đọc đầy đủ hồ sơ chứa finding đang `OPEN` hoặc `FIXED_PENDING_REVIEW`, rồi mở hồ sơ stage liên quan trước khi sửa.
- Khi cập nhật finding, sửa hồ sơ stage tương ứng và đồng bộ trạng thái/count/link tại chỉ mục. Ghi checkpoint mới vào file lịch sử theo ngày hiện tại; không xóa hoặc viết lại log đã ghi.
- Review Findings là bằng chứng kiểm tra, không thay thế BRD, Dxx/DEC hoặc yêu cầu nghiệp vụ đã duyệt.

## Follow-up implementation review — 2026-12-10

- Re-read the Photobook dirty-state reporting and refresh/navigation paths. Compared pending-command retry guards for layout, transform, layer state, image crop, text, typography, background, shape style and element creation. REV-0034 is specific to layout; adjacent retry handlers exempt pending state during retry.
- Cross-checked Calendar Week, Day and Agenda date ranges, overnight event selection and timezone display against the M05 BRD. Traced Event Detail invite/RSVP through authenticated HTTP handlers to attendance SQL. The visible date ranges fit the database query bound, and the RSVP write checks the actor's invitation and current event readability. No additional confirmed issue emerged from this pass.
- These extra paths received static review. The prior isolated Chromium reproduction and unit/typecheck results are listed in Review History. No full application E2E or database-backed suite was run here.


## 2026-12-23 — Stage 06.20 M05 outbox link identity regression

- Search/export E2E exposed `outbox_source_module_source_id_source_revision_event_type_key` collisions when two different linked resources belonged to one Event. Migration 0307 keys each M05 link/unlink outbox row by its reference ID; Event audit resource identity remains unchanged.
- PostgreSQL M05 passed 11/11 and authenticated desktop/mobile search/source-link E2E passed 8/8. The regression now asserts separate outbox records for two links and two unlinks on one Event. This is local verification; Stage 06 findings and task families remain open pending their actual M03/M04 source-sync contracts, M08 reveal support, independent review, and exact-source Quality.


- Push follow-up: `9892f18992755879b4ebb63e76e4f2a0500e3034` is verified on GitHub master. Exact-source Quality #754 is queued behind #753: https://github.com/MinhQuun/OurSpace/actions/runs/51234001376. Stage 06 remains open.


## 2026-12-23 — Full M05 browser regression and request-budget fixture

- The complete authenticated Calendar suite initially hit the existing 120 reads/minute per-account budget in one long combined lifecycle test. The test now assigns separate Trash/restore and editor cancel/history work to its existing second authenticated actor. Product rate limits remain unchanged. Full Calendar desktop/mobile E2E passed 18/18; full M05 PostgreSQL passed 11/11; unit 336/336, requirements 18/18, lint, typecheck and production build (122 routes) passed.
- Quality #754 is still queued on `9892f18992755879b4ebb63e76e4f2a0500e3034`; this small E2E-only adjustment will need a new exact-source run after push. Stage 06 remains open.

## 2026-12-23 — Stage 06 exact-source E2E fixture checkpoint

- Commit `8de44b2ab2a8b988f9ab1f1fbdc0cd89c59f16cb` is pushed and verified on GitHub master. Exact-source Quality #755 is pending on this SHA; GitHub has not started its jobs yet. Quality #753 remains in progress on the earlier `66eab9a…` SHA, and #754 is queued on `9892f189…`.
- Local authenticated full Calendar E2E passed 18/18 across desktop and Pixel 7 after the fixture split. The `calendar_event_read=120/60s` application policy is unchanged. This is implementation evidence only: no finding status changed, and M08 reveal, M03/M04 sync contracts, independent review, and broader M05 acceptance remain open.

Đã đẩy `a3e599581b2706586e2dd47abe6f2256d8c2a3ff` lên master và xác minh SHA đầy đủ bằng git ls-remote. [Quality #757](https://github.com/MinhQuun/OurSpace/actions/runs/51253202135) đang chờ chạy trên đúng commit.

Đã đẩy `a0cef65a09aabfccc1e6de07ebbc9ecb44368e65` lên master và xác minh SHA bằng git ls-remote. [Quality #758](https://github.com/MinhQuun/OurSpace/actions/runs/51254014575) đang chờ chạy trên commit này. GitHub đã hủy #757 khi có lượt chạy mới cùng nhánh.

Đã đẩy `3de21b9db1014cdb93fb8fbdcfec9b39655e7103` lên master và xác minh SHA bằng git ls-remote. [Quality #759](https://github.com/MinhQuun/OurSpace/actions/runs/51255084244) đang chờ chạy trên commit này. GitHub đã hủy #758 trong khi #756 vẫn chạy.
