# Stage 07 · Food & Places

## 07.01–02 · Danh mục địa điểm và phân quyền · 24/12/2026

**IN_PROGRESS**. Baseline local, origin/master và GitHub `9abb61e6cc8bd9512d7d03742f34868ebca463f1`. [Quality baseline](https://github.com/MinhQuun/OurSpace/actions/runs/51550808989) hoàn tất thành công. Không có trigger push. Chưa chạy Quality cho M03.

Đã truy vấn 322 task Knowns, không có Stage 07. OS-YA23YE chỉ kiểm tra M05. Đã lập 13 task và [ma trận yêu cầu](../ReviewFindings/Stage-07-P0-Gap-Audit.md). Mốc này xử lý OS-1GMHVK và OS-JGJEP6. Các task khác còn mở.

### Chi phí kiểm thử

Từ thời điểm bắt đầu từng bước trong [log Quality #776](https://github.com/MinhQuun/OurSpace/actions/runs/51544865055/job/159302409860), PostgreSQL toàn bộ khoảng 931 giây, Photobook 309 giây, Auth HTTP 147 giây, Calendar 144 giây, Auth 128 giây, kiểm kê Git 48 giây. npm đã dùng cache. Có thể tách test:db thành job độc lập có PostgreSQL riêng, giữ nguyên toàn bộ suite, cài đặt và gate bắt buộc. Chưa có số đo sau tối ưu. Workflow đã thêm Playwright xác thực M03 cho cả hai thiết bị.

### Phạm vi

Migration 0326, API /api/places, /places, ACL hiện hành, retry, gợi ý trùng, tám nhóm, chi nhánh, biểu mẫu, hướng dẫn đường đi, tìm theo thẻ và lưu trữ. Kiểm tra trên database mới bằng local_db.sql(CREATE DATABASE), migrate_db.migrate, seed_local.seed, provision_runtime.provision và chạy lại migrate. E2E dùng OURSPACE_E2E_DATABASE với tên riêng ngẫu nhiên. Quay lui bằng database sao lưu riêng hoặc migration đảo chiều, không sửa checksum đã áp dụng.

Reviewer directory_review xác nhận lại REV-0056–0059. Đã tách PostgreSQL thành job postgres chạy song song với application. Job verify yêu cầu cả hai thành công, kể cả khi một job bị bỏ qua. So sánh YAML bằng js-yaml với baseline giữ mọi run cũ và đúng một test:db. Chưa có kết quả hosted cho thay đổi này.

### Kiểm tra working tree sau `9abb61e6cc8bd9512d7d03742f34868ebca463f1` · Stage 07.02

- `npx eslint src/modules/food-places src/server/food-places src/app/api/places src/app/places src/server/account-platform/auth-runtime.server.ts src/app/page.tsx e2e/food-places playwright.media.config.ts --max-warnings 0`, `npm run typecheck`, `npm run build` đạt. Lần build trong sandbox bị từ chối tạo junction sharp, chạy lại ngoài sandbox thành công.
- `npx vitest run src/modules/food-places` 15/15. `python scripts/integration_db.py -k test_m03 -k test_m05_add_to_calendar -k test_m05_source_link` 4/4 trong 56,589 giây, gồm hai ca M03 và hai ca M05.
- `npx playwright test --config playwright.media.config.ts e2e/food-places/ --project=desktop --project=mobile` lần đầu 2 đạt, 4 lỗi. Chặn mở form khi đang tải, giới hạn truy vấn alert trong main, không đợi JSON của phản hồi lỗi sau khi kiểm status. Chạy lại 6/6, bổ sung ca tám nhóm rồi đạt 8/8 (4 desktop và 4 Pixel 7) trong 20,1 giây.
- OS-1GMHVK và OS-JGJEP6 đạt hai tiêu chí mỗi task. Còn 11 task trong ma trận, tiếp theo OS-NT8W0E. Chưa chạy full Quality trên M03. Tra SHA commit đầu tiên bằng `git log -1 --format=%H --fixed-strings --grep="Stage: 07.02"`.

Trước commit, REV-0060 bổ sung trường hợp hai lệnh cùng người tạo, khác tên nhưng trùng URL, địa chỉ hoặc tọa độ. Đã sửa và được directory_review chấp nhận. Cùng lệnh PostgreSQL chọn lọc đạt 5/5 trong 66,214 giây. Ca bổ sung Barrier chạy riêng 1/1. E2E chạy lại trên database mới 8/8 trong 22,2 giây. Secret scan theo danh sách staged không phát hiện bí mật. Git báo dòng trống cuối 13 file task do Knowns sinh, giữ nguyên theo quy định không sửa tay.

Source 07.02 `4217c7a1d9a7bcbc8e45da59c5d440b0ed2410a7` · đã push fast-forward, HEAD, origin/master và ls-remote cùng SHA. Không dispatch ở mốc thường.
