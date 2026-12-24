# Our Space — Build Report Index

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

Updated 2026-12-24 (Asia/Saigon). Product acceptance is tracked separately from implementation evidence.

> Đây là chỉ mục tiến độ chung. Mở báo cáo stage trong bảng để xem lịch sử triển khai và bằng chứng chi tiết.

**Stage 06.35 · recheck 2026-12-24** · `master` is `d1523916688c37936c5e049d66451522826db2ff` locally and on GitHub. Quality #772 passed on this exact SHA after its failed Photobook E2E job was retried; full `test:db` and authenticated Calendar desktop/mobile E2E passed (38/38, 19 per project). Quality #771 passed on the previous docs SHA `8dd7fb229588a6060a7aed7a36161e435d7e5240`. Knowns has 17/18 Stage 06 tasks DONE; `OS-0PVXTE` remains BLOCKED with AC2 open because the checkout has no real M08 reveal module/schema/API or Special Moment fixture for pre-reveal, post-reveal and post-revoke proof. Stage 06 remains IN_PROGRESS and is not DONE. See [Stage 06 report](BuildReports/Stage-06-Couple-Calendar.md) for run links, evidence and CI timing.

**Stage 06.36 · pushed prerequisite checkpoint** · a bounded M08 Secret Surprise reveal contract now gives M05 a real Anniversary-linked reveal/revoke fixture. Fresh synthetic PostgreSQL passed 2/2 and authenticated desktop/mobile E2E passed 2/2; typecheck, targeted lint and build passed. `OS-9FD6BT` is DONE. `OS-0PVXTE` is still BLOCKED with AC2 open because M05 AC-M05-61 specifically requires an M08 Time Capsule lifecycle, which this bounded prerequisite does not implement. Stage 06 remains IN_PROGRESS. Tests were run on implementation commit `c91e2ca03816cffe653d440389bebc3e5275d7bf`, which was fast-forward pushed to `origin/master`. A follow-up documentation checkpoint records the results. No exact-SHA Quality run has been dispatched; Quality #772 remains prior-source evidence.

**Stage 06.37 · M05 integration recheck** · unit 354/354, requirements 18/18, selected PostgreSQL M05 18/18 (274.4s), and authenticated Calendar desktop/mobile E2E 38/38 passed on a fresh migrated/seeded/provisioned synthetic database. Targeted lint, typecheck, Python compile, and diff check passed. Two contract test expectations were updated for the real `special_moments.secret_surprises` table; unrelated modules and reminder leakage remain denied. `OS-0PVXTE` remains BLOCKED/AC2 open on AC-M05-61 because no real M08 Time Capsule lifecycle exists. Tests cover commit `a37ad25ad3c8290eb25cb71d5e6be6dad564c236`, fast-forward pushed to origin/master; local HEAD and remote ref were verified equal. Exact-SHA Quality #773 passed all workflow jobs, including full E2E, `npm run test:db`, and authenticated Calendar desktop/mobile E2E: https://github.com/MinhQuun/OurSpace/actions/runs/51520241375. Stage 06 remains IN_PROGRESS.

## Workspace and authority

- Workspace: `D:/MinhQuun/Tmp/OurSpace`.
- Repository: `https://github.com/MinhQuun/OurSpace`, PUBLIC expressly approved by Product Owner.
- Current development branch: `master` (new Product Owner objective, 2026-10-23). Previous `codex/ourspace-build` preserved; base commit `ae050dfd8e8cafb0cbb4670269fef58999cb8dbe`.
- Existing uncommitted Goal V1.1 additions retained; PUBLIC amendment supersedes private-repository gates only. Application Authentication/Authorization requirements remain.
- No production, billing, cloud account secrets, force push or history rewrite authorized/performed. Fast-forward recovery into master explicitly authorized and completed.

## Stage status

| Stage | Status | Evidence / remaining work | Detailed report |
|---|---|---|---|
| 00 | DONE | Audit and registry pushed and verified; source mappings retain explicit unresolved statuses  | [Stage 00](BuildReports/Stage-00-Workspace-Audit.md) |
| 01 | DONE | Local app/DB/Auth, seed, migrations, policy/ownership foundations and hosted CI verified  | [Stage 01](BuildReports/Stage-01-Platform-CI.md) |
| 02 | DONE (POC gate) | Real Auth/MFA/pairing/ACL/storage/realtime security evidence and full regression; see STAGE02_SECURITY_REVIEW.md. Full M10/domain P0 remains later stages  | [Stage 02](BuildReports/Stage-02-Security-Foundation.md) |
| 03 | DONE | Shared-platform/M10 journeys complete: own profile, field sharing, Couple Profile, preferences, notification center/preferences/Quiet Hours, personalized home, Privacy Inspector, Trash Center, export section artifacts, backup/restore center schemas, notification source ACL. Remaining: domain integration in Stage 13; full export/backup/restore artifact workflows depend on domain modules  | [Stage 03](BuildReports/Stage-03-Shared-Platform.md) |
| 04 | IN_PROGRESS | M02 implementation is recorded complete; formal sign-off remains open for REV-0004/0007/0008 production evidence and reviewer-owned REV-0015 recurring-schedule/monitor/retry evidence. No production schedule/service was configured  | [Stage 04](BuildReports/Stage-04-Media-Library.md) |
| 05 | DONE | Stage 05 completed all 121 Stage 05 and related M01 tasks. Three independent read-only reviewers accepted the 13 previously open task scopes on source `7234373a227655bb63e678c741c4f323352237fa`. All 17 findings are VERIFIED_FIXED, including REV-0034/0035/0036. Local gates passed lint, typecheck, build, 295 unit tests, 18 requirements, 118 PostgreSQL tests (42 M01), both WebSocket probes, 44 authenticated M01 E2E cases (22 desktop and 22 mobile, with two CI-only probes skipped), and 2/2 isolated recovery checks. Quality #728 passed 38/38 on source `7234373a`. CI-tested source checkpoint `5174a37d9b28b15edc6d68a84380199e0a0cedb1` was verified on local and remote master. Quality #732 passed all 39 steps on that exact SHA, including the new Calendar attendance E2E. See [P0 audit](ReviewFindings/Stage-05-P0-Gap-Audit.md). | [Stage 05](BuildReports/Stage-05-Photobooks-Diary.md) |
| 06 | IN_PROGRESS | [M05 Couple Calendar](BuildReports/Stage-06-Couple-Calendar.md) · 06.41 · Local PostgreSQL 138/138 and E2E 44/44. OS-JCBY15 AC5 awaits exact-source Quality. |
| 07 | NOT_STARTED | M03  | Tạo file khi bắt đầu |
| 08 | NOT_STARTED | M04  | Tạo file khi bắt đầu |
| 09 | NOT_STARTED | M06  | Tạo file khi bắt đầu |
| 10 | NOT_STARTED | M07  | Tạo file khi bắt đầu |
| 11 | NOT_STARTED | M08  | Tạo file khi bắt đầu |
| 12 | NOT_STARTED | M09  | Tạo file khi bắt đầu |
| 13 | NOT_STARTED | Cross-module M10  | Tạo file khi bắt đầu |
| 14 | NOT_STARTED | Full P0, hardening, restore  | Tạo file khi bắt đầu |
| 15 | NOT_STARTED | Deployment preparation and handoff  | Tạo file khi bắt đầu |

## Trạng thái hiện hành

- Môi trường gần nhất được ghi nhận: Windows PowerShell, Node 20.20.2, Python 3.11.1; Docker local access was granted for the synthetic Stage06.8.1 PostgreSQL run and the disposable DB suite completed successfully.
- Stage 04 còn chờ bằng chứng sign-off được nêu trong bảng; Stage 05/M01 đang hoàn thiện các nhóm P0 còn thiếu trong gap audit và kiểm tra từng mốc trên source cuối; Stage 06/M05 remains in progress. OP-01–OP-07 vẫn là đề xuất chưa duyệt.
- Checkpoint đổi tên SQL theo nghiệp vụ và kết quả kiểm kê/nâng cấp cục bộ nằm trong [báo cáo Stage 01](BuildReports/Stage-01-Platform-CI.md); xem [quy tắc SQL](06_OURSPACE_SQL_RULES.md) khi viết migration hoặc truy vấn mới.
- Current branch is `master`. Continue Stage 06 only. The stage row and linked report track the latest push and test evidence.

## Quy tắc sử dụng chỉ mục và báo cáo stage

- File này giữ trạng thái toàn cục, môi trường, Git, blocker và bước tiếp theo. Nhật ký task, bằng chứng kiểm thử và commit chi tiết nằm trong báo cáo stage được liên kết ở bảng trạng thái.
- Khi bắt đầu một stage chưa có file, tạo `Docs/BuildReports/Stage-XX-<ten-nghiep-vu>.md` theo tiêu đề stage trong Goal, ghi checkpoint đầu tiên vào đó và thêm liên kết vào bảng trên. Không tạo sẵn file rỗng.
- Sau mỗi mốc tính năng đầu-cuối, cập nhật nhật ký stage trong working tree với kiểm thử và SHA đã xác minh. Gom các thay đổi báo cáo vào commit tính năng kế tiếp; nếu stage dừng/kết thúc trước mốc sau, tạo một commit checkpoint tổng hợp. Chỉ sửa bảng/trạng thái ở chỉ mục khi trạng thái toàn cục, stage hiện hành hoặc bước tiếp theo thay đổi.
