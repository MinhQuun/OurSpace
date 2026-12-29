# Stage 12 · M09 Couple Interaction

**DONE** (29/12/2026) · [Ma trận P0 & 270 yêu cầu](../ReviewFindings/Stage-12-P0-Gap-Audit.md) · [Hồ sơ review 29/12](../ReviewFindings/History/2026-12-29.md) · **8/8 task Knowns `done`, 8/8 P0, 25/25 QA PASS.** `REV-0091..0099` **`VERIFIED_FIXED`**, `M09 Independent Reviewer` **`ACCEPT`**, **[Quality #801](https://github.com/MinhQuun/OurSpace/actions/runs/52455323207)** PASS cả 3 job trên SHA nguồn cuối `8c8b56daf575257800d85824c5bdafadb414ada2` (`application` 26m 57s / 45 bước, `postgres` 23m 03s / 16 bước, `verify` 3s, tổng 27m 05s). Dừng tại Stage 12, không chuyển sang Stage 13.

## 12.00 · Kiểm kê ban đầu

- **Điểm bàn giao Stage 11:** Local `master` và `origin/master` trùng tại `35cf3061841a060dc86ac58b2202191d9f37388c` (`docs(m08): finalize stage 11 audit, review and quality evidence`), working tree sạch. Stage 11 (M08) đã `DONE` trên source `33fbf17cf6dcf53887a021344e45337817500c94` với [Quality #798](https://github.com/MinhQuun/OurSpace/actions/runs/52432153019) PASS cả 3 job (`postgres` 29m 43s, `application` 20m 32s, `verify` 2s, tổng 29m 51s).
- **Trạng thái M08 → M09:** Phía M08 đã có migration `0405_m08_interaction_source.sql` (`app_internal.m08_interaction_source_visible(h, target)`) đáp ứng phần cổng đọc nguồn của `BR-M08-78`, `AC-M08-72` và `OS-03C1EG`. Schema PostgreSQL `couple_interaction` đã tồn tại (từ `0001` → đổi tên ở `0256`), chưa có bảng/hàm/module/route/E2E cho M09 (`src/modules/couple-interaction/` chưa tồn tại).
- **Knowns:** Đã truy vấn `M09`, `Stage 12`, `stage12`, `Couple Interaction`, `Reaction`, `Comment`, `Mention`, `Feed` và tạo 8 task P0 mới không trùng: `OS-CWGQ09` (12.01), `OS-1NMWCX` (12.02), `OS-HNH2MY` (12.03), `OS-J38DC6` (12.04), `OS-37NHGF` (12.05), `OS-4FFT4B` (12.06), `OS-7F21X1` (12.07), `OS-4XK0ZX` (12.08).
- **Kiểm kê hợp đồng & chính sách:** Đã đọc toàn bộ BRD M09 (`Docs/01_OURSPACE_MASTER_SPEC_APPROVED.md` dòng 12083–13834), `DEC-02.A4`, `DEC-05`, `DEC-07`, `M10 D35`, `OP-07` và `OI-M09-01..14`. `OP-07` (ngưỡng phút gộp reaction/mention, ngưỡng stale, kênh Push/Email, quy tắc lock screen) được giữ rõ `POLICY_BLOCKED` chờ PO; Stage 12 chỉ triển khai phần P0 `APPROVED`.
- **Kiểm tra `.github/workflows/quality.yml`:** Hiện có 3 job `postgres`, `application`, `verify`. Sẽ bổ sung `scripts/m09_interaction_integration.py` vào `postgres`, `npm run test:m09:recovery` và `scripts/m09_browser_tests.py` (desktop + mobile) vào `application` ở mốc tích hợp `12.06`.
- **Kế hoạch các mốc:** `12.01` SQL core + resolver + modes + reactions → `12.02` Comments + replies 2 cấp + mentions + feed + search → `12.03` Notifications + Trash 30 ngày + history + export + backup/restore → `12.04` Shared UI `CI-01..15` + `/interactions` hub → `12.05` Nhúng `InteractionPanel` vào M01–M08 → `12.06` E2E `QA-01..25` desktop/mobile + Quality CI → `12.07` Review độc lập, sửa lỗi, Quality final gate & chốt `DONE`.

## 12.01 · Lược đồ lõi, bộ phân giải nguồn M01–M08, chế độ tương tác và cảm xúc

Source `60626ef7fe7a8797c1a55d8af375a1ff94a46451` · Đã push fast-forward và xác minh `git rev-parse HEAD` trùng `git ls-remote --heads origin master`.

- `OS-CWGQ09`, `OS-1NMWCX` · Migrations `0406_m09_couple_interaction_core.sql`, `0407_m09_source_resolver_and_modes.sql`, `0408_m09_reactions.sql`.
- Đủ 12 bảng trong schema `couple_interaction` (`ENABLE` + `FORCE ROW LEVEL SECURITY`, `REVOKE ALL FROM PUBLIC`), 6 loại cảm xúc bất biến (`love`, `adore`, `haha`, `touched`, `celebrate`, `special`), policy giới hạn tốc độ riêng `couple_interaction_read`/`couple_interaction_write`.
- Đã kiểm tra bắt buộc `resources.kind = 'diary_entry'` cho M01 Diary và `outbox.source_id = v_event_id` tránh đụng khóa duy nhất khi A/B cùng thả cảm xúc revision 1.
- Cổng kiểm tra local: `npm run lint` PASS (0 warning), `npm run typecheck` PASS, `npm test -- --maxWorkers=4` **70/70 tệp, 409/409 test PASS (11,24 s)**, `npm run test:requirements` **18/18 PASS (1,200 s)**, `python scripts/m09_interaction_integration.py` **4/4 PASS (37,722 s)** trên DB synthetic mới (đã chạy `provision_runtime.py`).
- Tiếp theo: `12.02` (comments, replies 2 cấp, edit revisions, soft delete, mentions, activity feed, comment search).

## 12.02 · Bình luận, phản hồi 2 cấp, revision, xóa mềm, mentions, Feed và Search ACL

Source `218cbc1c32f0e3017f29b090ee49971e8bada797` · Đã push fast-forward và xác minh `git rev-parse HEAD` trùng `git ls-remote --heads origin master`.

- `OS-HNH2MY`, `OS-J38DC6` · Migrations `0409_m09_comments_and_replies.sql`, `0410_m09_feed_and_search.sql`, mở rộng `types.ts`, `service.server.ts`, `couple-interaction-http.server.ts`, 4 route tĩnh `/api/couple-interaction/{comments,mentions,feed,search}`.
- Đã sửa lỗi thật phát hiện từ PostgreSQL: `btrim()` không loại `\t`/`\n` nên chuyển sang kiểm regex `[^[:space:]]`; sửa cột `profile_field_grants` (`profile_id`, `field`); ghi `command_receipts` trước `outbox` để thỏa khóa ngoại.
- Cổng kiểm tra local: `npm run lint` PASS (0 warning), `npm run typecheck` PASS, `npm test -- --maxWorkers=4` **70/70 tệp, 409/409 test PASS (10,89 s)**, `npm run test:requirements` **18/18 PASS (1,232 s)**, `python scripts/m09_interaction_integration.py` **7/7 PASS** (`test_a..test_f` 6/6 trong lượt 52,485 s, sửa assertion `response='going'` rồi chạy `test_g` **1/1 PASS 11,574 s**).
- Tiếp theo: `12.03` (Notifications M10/DEC-07/OP-07, History, Trash 30 ngày đồng bộ M09/M10, Export recheck, Backup/Restore + diễn tập `m09_recovery_drill.mjs`).

## 12.03 · Thông báo M10/DEC-07, Trash 30 ngày, History, Export và diễn tập Recovery

Source `1a36dcebdde5ceb1dc68e20bbcc58d2ccb15b387` · Đã push fast-forward và xác minh `git rev-parse HEAD` trùng `git ls-remote --heads origin master`.

- `OS-37NHGF`, `OS-4FFT4B` · Migrations `0411_m09_notifications_integration.sql`, `0412_m09_history_trash_export_backup.sql`, mở rộng `notifications-panel.tsx` (4 loại `m09_comment`, `m09_reply`, `m09_mention`, `m09_reaction`), 5 route tĩnh `/api/couple-interaction/{open,history,trash,export,backup}`, `scripts/m09_recovery_drill.mjs` và script `test:m09:recovery`.
- Đảm bảo `0395`'s exact M08 `m08_capsule_ready` branch không đổi; lỗi `m09_dispatch_notifications` được cô lập trong `try/catch` sau commit nên không rollback Comment/Reaction (`BR-M09-42`); không tự chốt ngưỡng phút `OP-07`.
- Đã sửa hỗ trợ `m09` (prefix `ourspace_m09_recovery` và điều kiện `storageKeys.length`) trong `local_recovery_drill.mjs`/`local_recovery_artifact.mjs`, lọc đúng `source_id` và `p_enabled=true` trong `test_h`.
- Cổng kiểm tra local: `npm run lint` PASS (0 warning), `npm run typecheck` PASS, `npm test -- --maxWorkers=4` **70/70 tệp, 409/409 test PASS (10,57 s)**, `npm run test:recovery:artifact` **5/5 PASS (130,5812 ms)**, `npm run test:m09:recovery` **PASS (196 bảng, 0 asset, 413 migration, 8,453 s)**, `python scripts/m09_interaction_integration.py` **9/9 PASS** (`test_h` xác minh lại **1/1 PASS 13,996 s**), `python scripts/integration_db.py -k test_notification_list_and_count_hide_unreadable_sources -k test_m05_event_trash_restore` **2/2 PASS (25,588 s)**.
- Tiếp theo: `12.04` (Shared UI `CI-01..15`, `/interactions` hub, `/interactions/open/[notificationId]`, liên kết trang chủ, unit test cô lập lỗi thông báo).

## 12.04 · Giao diện dùng chung `CI-01..15`, trung tâm `/interactions` và deep-link an toàn

Source `d338bbbd33a80067faf70459e34795c126baefa8` · Đã push fast-forward và xác minh `git rev-parse HEAD` trùng `git ls-remote --heads origin master`.

- `OS-7F21X1` · Bộ component dùng chung tại `src/modules/couple-interaction/features/panel/` (`InteractionPanel`, `ReactionPicker`, `CommentComposer`, `CommentThread`, `InteractionPermissions`) và `features/hub/` (`InteractionsHub`, `NotificationOpen`), CSS Module co-located, zero `dangerouslySetInnerHTML`, touch target `>= 44px`, keyboard + ARIA, giữ nháp `sessionStorage` theo `(module, type, id, reply)` và tái dùng `commandId` khi retry mạng lỗi.
- Route tĩnh `/interactions` (hỗ trợ `?sourceModule&targetType&targetId` mở trực tiếp đích), `/interactions/open/[notificationId]` (recheck ACL khi mở, không đánh dấu M08 Letter/Capsule Opened), liên kết từ trang chủ `src/app/page.tsx`.
- Unit test mới `src/modules/couple-interaction/service.test.ts` chứng minh lỗi `m09_dispatch_notifications` không rollback hay làm lỗi `mutateComment` (`BR-M09-42`).
- Đã sửa 2 lỗi `react-hooks/set-state-in-effect` trong `interactions-hub.tsx` / `interaction-panel.tsx` và mock `server-only` + `ConstructorParameters` trong `service.test.ts`.
- Cổng kiểm tra local: `npm run lint` PASS (0 warning), `npm run typecheck` PASS, `npm test -- --maxWorkers=4` **71/71 tệp, 410/410 test PASS**, `npm run build` PASS.
- Tiếp theo: `12.05` (nhúng `<InteractionPanel defaultExpanded={false} />` vào các bề mặt M01–M08 và kiểm thử hồi quy M08 desktop/mobile).

## 12.05 · Nhúng `InteractionPanel` dùng chung vào 20 bề mặt M01–M08

Commit `5c4c9939b9b95cedebe1f26a6341e3da36294f0b` · Đã push fast-forward và xác minh `git rev-parse HEAD` trùng `git ls-remote --heads origin master`.

- `OS-7F21X1` · Nhúng duy nhất `<InteractionPanel defaultExpanded={false} />` (mặc định thu gọn để không tạo fetch sớm và không ảnh hưởng E2E hiện có) vào cả 20 target allowlist:
  - M01: `photobooks/features/books/editor/detail.tsx` (`photobook`, `page` theo `displayPage.id`), `photobooks/features/diary/diary-reader.tsx` (`diary`, ẩn khi `trashed`).
  - M02: `media-library/features/media/viewer/viewer.tsx` (`media`), `media-library/features/media/albums/editor.tsx` (`album`).
  - M03: `food-places/places.tsx` (`place`), `visits/visits.tsx` (`visit` + ghi chú không tạo Review/chấm sao), `plans/plans.tsx` (`date_plan` + ghi chú không tạo Visit/RSVP).
  - M04: `travel-planner/trip/trip-workspace.tsx` (`trip`), `itinerary/itinerary-planner.tsx` (`activity`).
  - M05: `couple-calendar/features/event-detail/event-detail.tsx` (`event` + ghi chú không đổi RSVP), `anniversary/anniversary-panel.tsx` (`anniversary`).
  - M06: `bucket-list/goals/goals.tsx` (`goal`, `achievement` + ghi chú không đổi tiến độ/xác nhận), `bucket-list/workspace.tsx` (`wish`).
  - M07: `budget-savings/expenses/expenses-panel.tsx` (`expense`), `planning/planning-panel.tsx` (`budget`), `workspace.tsx` (`fund`) — kèm ghi chú rõ bình luận không phải phê duyệt chi tiêu/đối soát/giao dịch quỹ.
  - M08: `special-moments/features/workspace/stories.tsx` (`moment` & `milestone` khi `published`), `letter-reader.tsx` (`letter` CHỈ sau khi mở thư `item !== null`), `surprise-detail.tsx` (`surprise` CHỈ khi `state === "revealed"`), `capsule-detail.tsx` (`time_capsule` CHỈ sau khi người xem mở thành công `letter !== null`).
- Cổng kiểm tra local: `npm run lint` PASS (0 warning), `npm run typecheck` PASS, `npm test -- --maxWorkers=4` **71/71 tệp, 410/410 test PASS (9,10 s)**, `npm run build` PASS (tổng chuỗi 1m35s), `python scripts/m08_browser_tests.py` **12/12 PASS (desktop + mobile, 1m20s)**.
- Tiếp theo: `12.06` (E2E M09 desktop/mobile `QA-01..25`, gắn gate vào `quality.yml` và chạy checkpoint tích hợp lớn).

## 12.06 · Bộ E2E M09 desktop/mobile (`QA-01..25`) và gắn cổng Quality CI

Commit `3087bb3f99bab537ad657d2b4e8d86b0fa70c616` · Đã push fast-forward và xác minh `git rev-parse HEAD` trùng `git ls-remote --heads origin master`.

- `OS-4XK0ZX` · Tạo bộ E2E xác thực hai tài khoản A/B trên DB synthetic mới cho cả `Desktop Chrome` và `Pixel 7` mobile tại `e2e/couple-interaction/` (`fixture.ts`, `reactions-comments.spec.ts`, `modes-mentions-feed.spec.ts`, `domain-integrations.spec.ts`, `recovery-portability.spec.ts`), bao phủ `QA-01..25` gồm retry mất mạng sau khi server đã ghi (`commandId` dùng lại không tạo trùng), 2 cấp reply, edit/delete đồng thời, 4 mode, mention ACL, reaction coalescing, không mở thư khi đọc thông báo, thu hồi quyền giữa trang Feed, `DEC-02.A4` A-opened/B-unopened, không đột biến M03/M05/M06/M07, Trash 30 ngày, Export fail-closed và Backup/Restore.
- Tạo `scripts/m09_browser_tests.py`, đăng ký `"couple-interaction/**/*.spec.ts"` trong cả `desktop` và `mobile` của `playwright.media.config.ts`.
- Gắn gate M09 vào `.github/workflows/quality.yml` (không chạy trùng spec): `postgres` chạy `python scripts/m09_interaction_integration.py`; `application` chạy `npm run test:m09:recovery` và `python scripts/m09_browser_tests.py`.
- Cổng kiểm tra local: `python scripts/m09_browser_tests.py` **8/8 PASS (desktop + mobile, 20,9 s)**, `python scripts/m08_browser_tests.py` **12/12 PASS (desktop + mobile, 1,2 m)**.
- Checkpoint DB/recovery liên phân hệ: `m08_workspace_integration.py` **20/20 PASS (254,751 s)**, `m08_reveal_integration.py` **4/4 PASS (37,719 s)**, `test:m08:recovery` **PASS (196 bảng, 2 asset, 414 migration, 9,939 s)**, `integration_db.py` (`test_notification_list_and_count_hide_unreadable_sources`, `test_m05_event_trash_restore`) **2/2 PASS (26,675 s)**.
- Tiếp theo: `12.07` (migration hardening `0413`, sửa `REV-0091..0099` theo review độc lập `ACCEPT`, chạy Quality CI trên SHA nguồn cuối).

## 12.07 · Siết bảo mật ACL, đồng bộ deep link, phân trang keyset và vá `REV-0091..0099`

Commit `983749fe0bc17bab135f4603d709afa8c3edc79d` · Đã push fast-forward và xác minh `git rev-parse HEAD` trùng `git ls-remote --heads origin master`.

- Migration `db/migrations/0413_m09_acl_and_links_hardening.sql`:
  - `REV-0091`: kiểm tra trực tiếp `M07/fund.space_id` và `M07/budget.space_id` + `budget.trip_id` bên trong `app_internal.m09_resolve_target_for_account`.
  - `REV-0092`: đồng bộ `v_href` với đúng query param/hash thực tế của trang M01–M08 (`/photobooks/{id}#page={id}`, `/diary/read?entry={id}`, `/places?id={id}`, `/places/visits?id={id}`, `/places/plans?id={id}`, `/bucket-list?id={id}`, `/special-moments?moment={id}`).
  - `REV-0094`: trả `viewerAccountId` trong `m09_read_target_policy`.
  - `REV-0095`: bỏ `LIMIT` toàn cục trước ACL trong `m09_activity_feed`, `m09_search_comments`, `m09_read_history`; đưa điều kiện keyset cursor vào `WHERE` của `m09_search_comments`.
  - `REV-0096`: kiểm `request_hash` theo `snapshot_id` khi replay `m09_restore_backup`.
  - `REV-0098`: kiểm tra lại `m09_resolve_target` khi replay `m09_delete_comment` và giữ guard `p_expected_version IS NULL OR p_expected_version < 1`.
  - `REV-0099`: kiểm tra active membership của `p_actor` trong `v_space` và kiểm regex UUID an toàn trong `m09_m08_capsule_visible_for_account`.
- TS/UI (`REV-0094`, `REV-0097`): `types.ts`, `comment-composer.tsx`, `comment-thread.tsx`, `interaction-panel.tsx` (cô lập nháp `sessionStorage` theo `viewerAccountId` cả gốc lẫn reply, xóa `m09_draft:*` khi `401`, hiển thị lỗi khi xóa thất bại) và `interactions-hub.tsx` (guard `loadSeqRef` chống race khi đổi tab).
- Tests: bổ sung `test_j_hardening_fund_budget_links_pagination_and_replay` trong `scripts/m09_interaction_integration.py` (lọc `source_id='{letter}'` trong `test_h`).
- Review độc lập: **`M09 Independent Reviewer` kết luận `ACCEPT`** (`0 CRITICAL`, `0 HIGH`, `0 MEDIUM`).
- Cổng kiểm tra local: `npm run lint` PASS (0 warning), `npm run typecheck` PASS, `npm test -- --maxWorkers=4` **71/71 tệp, 410/410 test PASS (12,09 s)**, `npm run test:requirements` **18/18 PASS (1,488 s)**, `npm run test:recovery:artifact` **5/5 PASS (144,5676 ms)**, `npm run build` PASS, `python scripts/m09_interaction_integration.py` **10/10 PASS (89,053 s)**, `npm run test:m09:recovery` **PASS (196 bảng, 0 asset, 414 migration, 8,438 s)**, `python scripts/m09_browser_tests.py` **8/8 PASS (desktop + mobile, 20,9 s)**, `python scripts/m08_browser_tests.py` **12/12 PASS (desktop + mobile, 1,2 m)**.
- **Quality [#799](https://github.com/MinhQuun/OurSpace/actions/runs/52445443022)** (`attempt 1`, `head_sha = 983749fe0bc17bab135f4603d709afa8c3edc79d`): không có lỗi sản phẩm; cả 2 lỗi đều là allowlist cũ của M05 kỳ vọng `couple_interaction` có `0` bảng (`application` step 29 `40/42 PASS`, `postgres` step 9 `220/221 PASS` sau 1702,140 s).

## 12.08 · Cập nhật allowlist bảng `couple_interaction` trong kiểm thử hợp đồng M05

Commit `d2b8e01ac6b61f71f119053327f9cc65e344b182` · Đã push fast-forward và xác minh `git rev-parse HEAD` trùng `git ls-remote --heads origin master`.

- Cập nhật tường minh 12 bảng M09 đã duyệt (`reaction_types`, `target_settings`, `source_capabilities`, `reactions`, `comments`, `comment_revisions`, `comment_mentions`, `activity_events`, `notification_refs`, `audit_events`, `export_requests`, `backup_snapshots`) trong `e2e/couple-calendar/contracts.spec.ts` (dòng 64) và `scripts/integration_cases/calendar_sources.py` (dòng 417 và 570).
- Xác minh local: `test_m05_cross_module_contracts_ownership_roles_and_disconnect` **1/1 PASS (39,852 s)**, `e2e/couple-calendar/contracts.spec.ts` **2/2 PASS (desktop + mobile, 11,6 s)**.
- **Quality [#800](https://github.com/MinhQuun/OurSpace/actions/runs/52450785179)** (`attempt 1`, `head_sha = d2b8e01ac6b61f71f119053327f9cc65e344b182`):
  - **`postgres`: `SUCCESS`** (16/16 bước, gồm `npm run test:db` đầy đủ, M08 scripts và `python scripts/m09_interaction_integration.py` 10/10).
  - **`application`: `FAILURE`** ở bước 32 (`Bucket List + Budget Savings E2E`, 66/72 PASS; các bước 1–31 gồm `test:m09:recovery`, Photobook sharing, Calendar & Special Moments E2E, Food & Places E2E, Travel & Trip Planner E2E đều `SUCCESS`). Cả 6 ca lỗi đều ở `e2e/budget-savings/savings.spec.ts` (dòng 93, 142, 186 desktop/mobile) do selector `article section` đếm luôn `<section data-m09-target="...">` của `InteractionPanel` (`+1`).

## 12.09 · Loại trừ `InteractionPanel` khỏi bộ đếm movement `<section>` trong E2E M07

Commit `8c8b56daf575257800d85824c5bdafadb414ada2` (**FINAL SOURCE/CI SHA**) · Đã push fast-forward và xác minh `git rev-parse HEAD` trùng `git ls-remote --heads origin master`.

- Cập nhật 3 selector `article section` → `article section:not([data-m09-target])` trong `e2e/budget-savings/savings.spec.ts` (dòng 93, 142, 186) — đã quét toàn bộ `e2e/**/*.spec.ts` xác nhận không còn tệp nào khác dùng `article section`.
- Xác minh local: `e2e/budget-savings/savings.spec.ts` desktop `4/4 PASS`, mobile `3/4` lượt đầu + chạy lại ca `M06 S04` **`1/1 PASS (10,4 s)`**.
- **[Quality #801](https://github.com/MinhQuun/OurSpace/actions/runs/52455323207)** (`workflow_dispatch`, `master`, attempt `1`, `head_sha = 8c8b56daf575257800d85824c5bdafadb414ada2`): **PASS cả 3/3 job** (tổng **`27m 05s / 1625 s`**):
  - [`application`](https://github.com/MinhQuun/OurSpace/actions/runs/52455323207/job/162271014926): **`SUCCESS`** (`26m 57s / 1617 s`, 45/45 bước — gồm `lint`, `typecheck`, `vitest`, `test:requirements`, `test:recovery:artifact`, `audit_repository.py`, `npm audit`, `build`, `test:e2e`, `test:m05/m01/m08/m09:recovery`, Photobooks, Diary, Calendar & Special Moments, Food & Places, Travel, Bucket List & Budget Savings, M09 Couple Interaction desktop+mobile, `test:database`, `auth`, `auth-http`).
  - [`postgres`](https://github.com/MinhQuun/OurSpace/actions/runs/52455323207/job/162271015277): **`SUCCESS`** (`23m 03s / 1383 s`, 16/16 bước — gồm `npm run test:db` 221/221, M08 scripts và `m09_interaction_integration.py` 10/10).
  - [`verify`](https://github.com/MinhQuun/OurSpace/actions/runs/52455323207/job/162282519997): **`SUCCESS`** (`3 s`, 3/3 bước).
- **Knowns:** Đã đóng `8/8` task (`OS-CWGQ09`, `OS-1NMWCX`, `OS-HNH2MY`, `OS-J38DC6`, `OS-37NHGF`, `OS-4FFT4B`, `OS-7F21X1`, `OS-4XK0ZX` = `done`).
- **Stage 12 (M09 Couple Interaction) = `DONE`**, dừng tại Stage 12.

## Quyết định còn cần PO

- `OP-07` · `POLICY_BLOCKED` cho ngưỡng phút gộp reactions/mentions sau khi đã đọc, ngưỡng stale tự ẩn/hạ hiệu lực, kênh Push/Email (P1) và chính sách hiển thị lock screen. Stage 12 dùng gộp theo bản ghi chưa đọc `(recipient, target, actor)` và chống trùng theo `event_id` theo `DEC-07.A3`, không tự chốt số phút tùy tiện.
- `OP-01` / `OI-M09-08` · `POLICY_BLOCKED` kế thừa từ M08/M10 cho thời hạn xóa vĩnh viễn backup/audit dài hạn. Stage 12 giữ Trash 30 ngày và tách cấu trúc tombstone khỏi nội dung đã xóa khi purge hợp lệ.
