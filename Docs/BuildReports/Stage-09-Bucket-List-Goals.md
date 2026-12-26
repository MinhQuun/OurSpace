# Stage 09 · M06 Bucket List & Goals

**IN_PROGRESS** · [Ma trận nghiệm thu](../ReviewFindings/Stage-09-P0-Gap-Audit.md) · 0/8 P0 xác minh đầy đủ. Chỉ dùng dữ liệu synthetic. Không chuyển stage.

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
