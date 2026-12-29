# Stage 12 · M09 Couple Interaction

**IN_PROGRESS** (29/12/2026) · [Ma trận P0 & 270 yêu cầu](../ReviewFindings/Stage-12-P0-Gap-Audit.md) · **0/8 task Knowns `done`, 8 task đang triển khai.** Dừng tại Stage 12, không chuyển sang Stage 13.

## 12.00 · Kiểm kê ban đầu

- **Điểm bàn giao Stage 11:** Local `master` và `origin/master` trùng tại `35cf3061841a060dc86ac58b2202191d9f37388c` (`docs(m08): finalize stage 11 audit, review and quality evidence`), working tree sạch. Stage 11 (M08) đã `DONE` trên source `33fbf17cf6dcf53887a021344e45337817500c94` với [Quality #798](https://github.com/MinhQuun/OurSpace/actions/runs/52432153019) PASS cả 3 job (`postgres` 29m 43s, `application` 20m 32s, `verify` 2s, tổng 29m 51s).
- **Trạng thái M08 → M09:** Phía M08 đã có migration `0405_m08_interaction_source.sql` (`app_internal.m08_interaction_source_visible(h, target)`) đáp ứng phần cổng đọc nguồn của `BR-M08-78`, `AC-M08-72` và `OS-03C1EG`. Schema PostgreSQL `couple_interaction` đã tồn tại (từ `0001` → đổi tên ở `0256`), chưa có bảng/hàm/module/route/E2E cho M09 (`src/modules/couple-interaction/` chưa tồn tại).
- **Knowns:** Đã truy vấn `M09`, `Stage 12`, `stage12`, `Couple Interaction`, `Reaction`, `Comment`, `Mention`, `Feed` và tạo 8 task P0 mới không trùng: `OS-CWGQ09` (12.01), `OS-1NMWCX` (12.02), `OS-HNH2MY` (12.03), `OS-J38DC6` (12.04), `OS-37NHGF` (12.05), `OS-4FFT4B` (12.06), `OS-7F21X1` (12.07), `OS-4XK0ZX` (12.08).
- **Kiểm kê hợp đồng & chính sách:** Đã đọc toàn bộ BRD M09 (`Docs/01_OURSPACE_MASTER_SPEC_APPROVED.md` dòng 12083–13834), `DEC-02.A4`, `DEC-05`, `DEC-07`, `M10 D35`, `OP-07` và `OI-M09-01..14`. `OP-07` (ngưỡng phút gộp reaction/mention, ngưỡng stale, kênh Push/Email, quy tắc lock screen) được giữ rõ `POLICY_BLOCKED` chờ PO; Stage 12 chỉ triển khai phần P0 `APPROVED`.
- **Kiểm tra `.github/workflows/quality.yml`:** Hiện có 3 job `postgres`, `application`, `verify`. Sẽ bổ sung `scripts/m09_interaction_integration.py` vào `postgres`, `npm run test:m09:recovery` và `scripts/m09_browser_tests.py` (desktop + mobile) vào `application` ở mốc tích hợp `12.06`.
- **Kế hoạch các mốc:** `12.01` SQL core + resolver + modes + reactions → `12.02` Comments + replies 2 cấp + mentions + feed + search → `12.03` Notifications + Trash 30 ngày + history + export + backup/restore → `12.04` Shared UI `CI-01..15` + `/interactions` hub → `12.05` Nhúng `InteractionPanel` vào M01–M08 → `12.06` E2E `QA-01..25` desktop/mobile + Quality CI → `12.07` Review độc lập, sửa lỗi, Quality final gate & chốt `DONE`.

## Quyết định còn cần PO

- `OP-07` · `POLICY_BLOCKED` cho ngưỡng phút gộp reactions/mentions sau khi đã đọc, ngưỡng stale tự ẩn/hạ hiệu lực, kênh Push/Email (P1) và chính sách hiển thị lock screen. Stage 12 dùng gộp theo bản ghi chưa đọc `(recipient, target, actor)` và chống trùng theo `event_id` theo `DEC-07.A3`, không tự chốt số phút tùy tiện.
- `OP-01` / `OI-M09-08` · `POLICY_BLOCKED` kế thừa từ M08/M10 cho thời hạn xóa vĩnh viễn backup/audit dài hạn. Stage 12 giữ Trash 30 ngày và tách cấu trúc tombstone khỏi nội dung đã xóa khi purge hợp lệ.
