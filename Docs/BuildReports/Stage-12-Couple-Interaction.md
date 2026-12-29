# Stage 12 · M09 Couple Interaction

**IN_PROGRESS** (29/12/2026) · [Ma trận P0 & 270 yêu cầu](../ReviewFindings/Stage-12-P0-Gap-Audit.md) · **0/8 task Knowns `done`, 8 task đang triển khai.** Dừng tại Stage 12, không chuyển sang Stage 13.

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

## Quyết định còn cần PO

- `OP-07` · `POLICY_BLOCKED` cho ngưỡng phút gộp reactions/mentions sau khi đã đọc, ngưỡng stale tự ẩn/hạ hiệu lực, kênh Push/Email (P1) và chính sách hiển thị lock screen. Stage 12 dùng gộp theo bản ghi chưa đọc `(recipient, target, actor)` và chống trùng theo `event_id` theo `DEC-07.A3`, không tự chốt số phút tùy tiện.
- `OP-01` / `OI-M09-08` · `POLICY_BLOCKED` kế thừa từ M08/M10 cho thời hạn xóa vĩnh viễn backup/audit dài hạn. Stage 12 giữ Trash 30 ngày và tách cấu trúc tombstone khỏi nội dung đã xóa khi purge hợp lệ.
