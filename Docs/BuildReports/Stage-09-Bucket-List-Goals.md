# Stage 09 · M06 Bucket List & Goals

**IN_PROGRESS** · [Ma trận nghiệm thu](../ReviewFindings/Stage-09-P0-Gap-Audit.md) · 5/8 nhóm P0 có bằng chứng local, 6/12 task hoàn tất, chưa review độc lập. Chỉ dùng dữ liệu synthetic. Không chuyển stage.

## 09.00 · Bàn giao và phạm vi

- Ngày 26/12/2026, master sạch, HEAD và origin/master cùng `519250c127ddbc7711a7176b3347f164eafabf30`. [Quality #786](https://github.com/MinhQuun/OurSpace/actions/runs/51899962509) thành công trên `937c402cb4f5780cbe0893ca0084665c2ff9b180` của Stage 08. Workflow chạy thủ công và chưa chọn M06.
- Knowns chưa có task stage09. Đã tạo 12 task theo ma trận. OS-NT8W0E thuộc M03 Place Wishlist, OS-VZGE7G kiểm tra Expense. OS-0PVXTE, OS-MJG8JT và OS-9FD6BT chứng minh hợp đồng lịch, chưa phải kiểm thử M06.
- **BLOCKED_BY_DEPENDENCY** · OS-6B1VD9, UC-M06-14, AC-M06-45–47, EX-M06-31–32, S04 và phần Savings của S08. M07 §9.6 và UC-M07-17 đã duyệt nhưng đến 0348 chưa có nguồn Savings Goal, contribution, quyền xem confirmed balance, target, currency và trạng thái nguồn. Không triển khai Stage 10. M08 đã có Secret Surprise và Time Capsule, cần kiểm tra quyền mở thực tế cho AC-M06-53.
- Áp dụng DEC-01–07, nhất là thu hồi quyền khi đọc, không khôi phục grant cũ, không ghi chung sau disconnect, chỉ xuất theo quyền lúc giao file, ngày lịch và chống trùng. OP chưa duyệt không thành chính sách.

## 09.01 · Wish và Collections

OS-3BBTDH, OS-YGK8QN · D01–05, P0-M06-01, AC-M06-01–09,11–12,73. Kiểm tra tạo nhanh, trạng thái, quyền và membership độc lập trên PostgreSQL và hai phiên desktop/mobile. Tiếp theo là chuyển đổi và cấu hình Goal. Chưa có kết luận review hay CI M06.

- TECHNICAL_CHOICE · `0349_bucket_list_wishes.sql` dùng tài nguyên M10, khóa hàng và command receipt. Không trả vị trí tuyệt đối hoặc ghi lịch sử chung khi đổi membership. Quyền xem của Collection không cấp quyền Wish. Xóa mềm giữ ID và thu hồi grant, khôi phục về riêng tư. Chưa có purge tự động M06. Migration chạy trong transaction. Khi cần quay lui sau commit phải phục hồi từ backup đã xác minh.
- DB mới `ourspace_m06_0901a` migrate hai lượt, seed và provision (7,15 s). Thử nâng cấp từ 0348 đã seed, chạy lại hai lượt, 350 bản ghi migration và giữ nguyên ID tài khoản (9,07 s). `python scripts/integration_db.py -k test_m06 -k test_m05_cross_module_contracts` đạt 3/3 trong 60,187 s. Kiểm tra quyền runtime, retry, freeze, thứ tự theo ID, thêm đồng thời và ACL. Bài M05 kiểm kê bảng M06 thực, cấm helper SECURITY DEFINER và PUBLIC execute trong bucket_list, vẫn chặn Wish làm nguồn lịch sai loại.
- Sau khi sửa lỗi ESLint đọc ref lúc render, `npm run lint` đạt (51,03 s), `npm run typecheck` đạt (10,05 s), `npm test` 385/385 (5,27 s), `npm run test:requirements` 18/18 (1,534 s), `npm run build` đạt (41,12 s). Đã thêm bước E2E M06 vào Quality và cả hai project Playwright.
- `npx playwright test --config playwright.media.config.ts e2e/bucket-list/ --project=desktop --project=mobile --reporter=list --max-failures=1` đạt 6/6 trong 13,4 s, 3 desktop + 3 mobile, 0 fail, 0 skip. Phiên A/B độc lập, kiểm tra URL, quyền và mất mạng. Tự rà soát 09.01. OS-3BBTDH và OS-YGK8QN đủ AC, 2/12. Phần ảnh trong AC08–09 và S01 chờ OS-3601EV. Quality M06 chưa dispatch.
- Commit `a1e50c913fca6213e2aa9a63018ac05912de9f77` · đã đối chiếu D.1.2, log và 51 file. Quét theo lô bằng quy tắc scripts/audit_repository.py trên lịch sử và index, 7.314 blob, không có phát hiện, ba tệp nhị phân tham chiếu cũ không đổi. `git diff --cached --check` báo dòng trống cuối file của 12 task do Knowns sinh, không sửa tay. Phần còn lại đạt. PUSHED · git rev-parse HEAD và git ls-remote --heads origin master trùng SHA trên.

## 09.02 · Chuyển đổi, vòng đời và bốn phương pháp đo Goal

OS-AD6H59, OS-VKYNFP · D01,D06–09 · BG-06–08 · P0-M06-02,03 · AC-M06-10,13–23,35–38,62,64,74–75. Kiểm tra chuyển Wish thành Goal độc lập, cấu hình và vòng đời Goal trên PostgreSQL cùng hai phiên desktop/mobile.

- `0350_bucket_list_goal_definitions.sql` thêm `bucket_list.goals`, `bucket_list.goal_wishes`, RLS/ACL theo M10. `goal.create`/`goal.edit` giao dịch trong một lệnh có version, command receipt và lịch sử; chuyển đổi giữ Wish gốc, mặc định riêng tư, chỉ đổi Planned khi người dùng chủ động và có quyền sửa Wish; xóa/khôi phục/ngắt kết nối nguồn làm `sourceIds` biến mất theo quyền đọc. `goal.progress` hỗ trợ Numeric/Outcome; Linked không cho sửa tay; Checklist chờ Task 09.03. Thay đổi trường định nghĩa có ý nghĩa tăng `definition` kể cả ở Draft; Goal ngoài Draft yêu cầu `acceptChange`. Đổi tên/mô tả không tăng phiên bản. Pause/Resume/Cancel khóa theo trạng thái; Completion theo tiêu chí/xác nhận thuộc 09.03.
- Dữ liệu synthetic `ourspace_m06_0902e2e` migrate tới 0350, seed và provision thành công. `python -X utf8 scripts/integration_db.py -k test_m06 -k test_m05_cross_module_contracts` đạt 5/5 (94,201 s), gồm `test_m06_conversion_atomic_access` và `test_m06_goal_lifecycle_and_progress`; M05 vẫn kiểm kê schema M06 thực.
- `npm run lint` đạt (37,17 s), `npm run typecheck` đạt (5,9 s), `npm test` 388/388 (6,85 s), `npm run test:requirements` 18/18 (2,06 s), `npm run build` đạt và E2E `e2e/bucket-list` đạt 16/16 (34,5 s; 8 desktop + 8 mobile). Các ca A/B kiểm tra chuyển đổi, validation Active, Numeric vượt đích, xung đột version, pause/resume/cancel, Outcome mất mạng, Linked chỉ đọc, Checklist Draft→Active, thu hồi quyền khi đang mở form, Viewer chỉ đọc và tràn ngang mobile.
- OS-AD6H59 và OS-VKYNFP đủ bằng chứng local, 4/12 task done. OS-6B1VD9, S04, AC-M06-45–47 và phần Savings của S08 tiếp tục `BLOCKED_BY_DEPENDENCY` do chưa có nguồn M07. Quality M06 chưa dispatch; chưa review độc lập và chưa đủ điều kiện DONE.
- Commit `1b10601c0c6176775e2670502fcd0c95c230246a` · đã kiểm tra lại sau khi giữ metadata category/priority/tags khi GoalForm không gửi các trường này: lint/typecheck/test/requirements đạt, `python -X utf8 scripts/integration_db.py -k test_m06 -k test_m05_cross_module_contracts` 5/5 (98,890 s). PUSHED · `git rev-parse HEAD` và `git ls-remote --heads origin master` trùng SHA trên.

## 09.03 · Công việc, mốc, xác nhận và thành tựu

OS-GRPSDV và OS-RQG9W4 · D10–15, D21 · P0-M06-04,05 · AC-M06-25–34,55–59,61,63,65–67.

- Migration `0351_bucket_list_tasks_confirmations.sql` giữ thứ tự ID theo vị trí trong yêu cầu, khóa Goal khi hai người thêm việc và kiểm tra version khi sửa. Contributor chỉ cập nhật trạng thái việc được giao theo grant còn hiệu lực. Cấu hình thay đổi, Undo khi đang chờ và mở lại làm mất hiệu lực xác nhận cũ. Thành tựu lưu điều kiện và người xác nhận theo phiên bản. Phần ảnh bằng chứng AC60 thuộc 09.05.
- Tự rà soát đã phát hiện và sửa cột SQL không rõ bảng, thứ tự mảng khi dùng DISTINCT, quyền ghi khi ngắt kết nối và kiểm tra xác nhận cũ. Đã bổ sung ca phủ định và sửa dữ liệu chuẩn bị của ca Checklist thiếu tiêu chí Active. Hai bài PostgreSQL mới đạt 2/2 (76,928 s), Playwright mới đạt 10/10 (23,8 s).
- DB mới `ourspace_m06_0903b` chạy migrate hai lượt, seed và provision (352 migration, 5,94 s). Nâng cấp từ 0350 đã seed, chạy thêm một lượt và so sánh ID tài khoản, đạt (9,95 s). `npm run lint` đạt 40,20 s, `npm run typecheck` đạt 6,17 s, `npm test` 390/390 trong 4,47 s, `npm run test:requirements` 18/18 trong 1,092 s, `npm run build` đạt 10,80 s.
- `python -X utf8 scripts/integration_db.py -k test_m06 -k test_m05_cross_module_contracts` 7/7 (188,697 s). `npx playwright test --config playwright.media.config.ts e2e/bucket-list/ --project=desktop --project=mobile --reporter=list` đạt 26/26 (13 desktop + 13 mobile, 63,38 s cả khởi động, 0 lỗi, 0 bỏ qua). Đã đóng riêng OS-GRPSDV và OS-RQG9W4. Chưa dispatch Quality M06. Còn 6 task, gồm OS-6B1VD9 chờ M07 và OS-A6VQPF chờ review. Tiếp theo 09.04 liên kết M03, M04 và lịch M05.
