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

## Kiểm tra lại AC09 sau migration 0327

REV-0069 VERIFIED_FIXED · `coordinate_review` đã kiểm tra độc lập migration 0327 trên `90c6df315f8bd11b66668286d714d1b4094db809`. `python scripts/integration_db.py -k test_m03_concurrent_duplicate_signals` đạt 1/1 trong 10,884 giây. Cặp số tương đương vẫn yêu cầu xác nhận chi nhánh.

[Quality 51594195300](https://github.com/MinhQuun/OurSpace/actions/runs/51594195300) đạt 58/58 bước trên `90c6df315f8bd11b66668286d714d1b4094db809`, khớp master local và remote. PostgreSQL 143/143, Places 8/8 (4 desktop, 4 mobile). Hai job bắt đầu cùng lúc. application mất 19 phút 57 giây, postgres mất 13 phút 48 giây. Suite database mất 791 giây so với khoảng 931 giây ở #776. Khác nguồn và runner nên chưa thể quy toàn bộ chênh lệch cho việc tách job. Stage 07 còn 11 task.

## 07.03 · Wishlist, bộ sưu tập và quyền độc lập · 24/12/2026

**IN_PROGRESS**. Migration 0328, `/places/collections`, API view `collections`, liên kết từ Place Detail. Danh sách là resource M03 riêng với ACL riêng; quyền thành viên giao với quyền Place. Ghi chú, ưu tiên, sắp xếp dùng revision; thêm đồng thời khóa resource; xóa mềm 30 ngày không đụng Place hay thành viên ẩn. Không ghi M06.

- `npx eslint src/modules/food-places src/server/food-places src/app/api/places src/app/places src/server/account-platform/auth-runtime.server.ts src/app/page.tsx e2e/food-places playwright.media.config.ts --max-warnings 0` đạt 0 cảnh báo. `npm run typecheck`, `npm run build` đạt.
- `npx vitest run src/modules/food-places` 15/15. `python scripts/integration_db.py -k test_m03_collection_acl_and_order` đạt 1/1: ACL riêng, ẩn thành viên khi thiếu quyền Place, hai editor thêm đồng thời, retry, xung đột revision khi đổi thứ tự, ghi chú/ưu tiên, gỡ không đụng danh sách khác, lưu trữ, thùng rác/khôi phục không hồi sinh chia sẻ, danh sách rỗng.
- `npx playwright test --config playwright.media.config.ts e2e/food-places/collections.spec.ts --project=desktop --project=mobile` đạt 2/2 trên database tổng hợp mới: tạo danh sách riêng, empty state, thêm Place, viewer không thấy Place riêng tư, cấp/thu hồi quyền, editor thêm/đổi thứ tự/ghi chú, xóa/khôi phục và quyền bị thu hồi không trở lại.
- AC-M03-15–19,21–24 và phần Collections của AC79 có bằng chứng PostgreSQL/UI hai thiết bị. AC-M03-20 chờ Visit thật từ 07.06 rồi kiểm lại Place đã ghé vẫn thêm được vào Wishlist mà Visit không đổi. OS-NT8W0E giữ in-progress đến khi đóng AC20.

## 07.04 · Date Plan và lịch M05 chuẩn · 25/12/2026

**IN_PROGRESS**. Migration 0329 thêm `date_plans`, người tham gia và resource ACL M03 (`date_plan`) với mặc định Riêng tư, consent rõ ràng khi chia sẻ và người đồng hành chỉ ở trạng thái đề xuất. M03 sở hữu tên, trạng thái, Place chính, ghi chú, ngân sách dự kiến và Collection liên quan; M05 sở hữu thời gian Event, lịch lặp, nhắc lịch và trạng thái Event. Chuyển đổi ngày giờ/múi giờ dùng chung tại `src/domain/calendar-time.ts`; `plan.schedule` gọi API nguồn M05 trong cùng giao dịch M03, không thêm nguồn giờ thứ hai. Giao diện `/places/plans` có danh sách, biểu mẫu tạo từ Place Detail (điền sẵn Place và Collection), chi tiết, lập/dời lịch, hiển thị giờ từ Event nguồn, Pending Sync/Conflict với xác nhận-giữ-áp dụng đề xuất, quyền chia sẻ và trạng thái frozen.

- `npx eslint src/modules/food-places src/domain/calendar-time.ts src/modules/couple-calendar/time.ts src/app/places/plans e2e/food-places/plans.spec.ts --max-warnings=0` đạt 0 cảnh báo. `npm run typecheck`, `npm run build` đạt.
- `npx vitest run src/modules/food-places src/modules/couple-calendar/time.test.ts` 20/20. `python scripts/integration_db.py -k test_m03_plan` đạt 4/4 trong 38,073 giây: Idea/riêng tư/consent/ACL, schedule và reschedule cùng một Event, sửa trực tiếp M05 rồi pending sync/apply/confirm/keep, lỗi M05 rollback sạch và retry idempotent, hai lệnh cạnh tranh chỉ một Event, viewer/frozen. Các kiểm tra 07.01–03 không hồi quy.
- `npx playwright test --config playwright.media.config.ts e2e/food-places/ --project=desktop --project=mobile` đạt 14/14 trên database tổng hợp mới `ourspace_e2e_f3bf157471`: 6 ca cũ cùng 2 ca Date Plan nhân hai thiết bị. Luồng Place Detail → Plan Date, Idea không có Event, đặt lịch qua M05, dời lịch giữ một Event, lỗi mạng tạm thời rồi retry, sửa trực tiếp M05 hiển thị giờ mới + Pending Sync và xác nhận, thiếu consent bị chặn, Place riêng không lộ qua Plan chia sẻ, partner chỉ chỉnh được sau khi có quyền Place, thu hồi quyền có hiệu lực.
- AC-M03-25–29,34 đạt trên PostgreSQL và desktop/Pixel 7. AC-M03-30–33 và lựa chọn DEC-05 tiếp tục ở OS-JBE1ZV. Chưa chạy full Quality ở mốc này.

## 07.05 · Vòng đời Plan và DEC-05 · 25/12/2026

**IN_PROGRESS**. Migration 0330 thêm `last_transition` và các hàm vòng đời `plan.postpone`, `plan.complete`, `plan.cancel`. Postpone từ Idea/Scheduled/Postponed ghi nhận hoãn, giữ nguyên Place, ghi chú, ngân sách, Collection, người tham gia và Event M05 hiện có; dời lịch lại vẫn dùng một Event. Complete chỉ từ Scheduled, cần xác nhận rõ ràng, không tự tạo Visit/Review và giữ Event; giao diện hiển thị CTA `Thêm Visit riêng` tới Place. Thời gian hạn đã qua không tự chuyển Completed. Cancel cần xác nhận và lựa chọn DEC-05 khi có Event: `cancel_source_keep_event` (mặc định hiển thị, hủy kế hoạch, giữ Event độc lập, gỡ liên kết và cảnh báo Event còn trên Calendar), `cancel_source_cancel_event` (hủy kế hoạch và gọi API hủy Event M05, báo riêng trạng thái hai bên; một bên lỗi không báo cả hai thành công), `keep_source_cancel_event` (chỉ khi có quyền quản lý Event; giữ kế hoạch, hủy Event và gỡ liên kết). Không tự xóa Event/Booking/Place/Wishlist. Event riêng tư hoặc không đọc được chỉ được đánh dấu liên kết `unavailable` ở phía nguồn, Event giữ nguyên. `plan_card` trả `lastTransition` và `canCancel` để giao diện và retry hiển thị chính xác.

- `npx eslint src/modules/food-places src/domain/calendar-time.ts src/modules/couple-calendar/time.ts src/app/places/plans e2e/food-places --max-warnings=0` đạt 0 cảnh báo. `npm run typecheck`, `npm run build` đạt.
- `npx vitest run src/modules/food-places src/modules/couple-calendar/time.test.ts` 20/20. `python scripts/integration_db.py -k test_m03_plan` đạt 7/7 trong 77,628 giây, thêm 3 ca vòng đời: postpone giữ trường và Event rồi dời lịch cùng Event; quá hạn không tự Completed, complete cần xác nhận, không tạo Visit/Review, chặn sửa sau complete; ba lựa chọn DEC-05, giữ Event khi hủy nguồn, hủy cả hai, chỉ hủy Event rồi lập lịch Event mới, replay idempotent; Event riêng tư không lộ/không đổi, thiếu quyền hủy Event báo denied nhưng vẫn gỡ liên kết, viewer/frozen bị chặn.
- `npx playwright test --config playwright.media.config.ts e2e/food-places/ --project=desktop --project=mobile` đạt 20/20 trên database tổng hợp mới `ourspace_e2e_7e288dfcf7`: 10 ca nhân hai thiết bị, gồm 3 ca vòng đời mới `lifecycle.spec.ts` kiểm Postpone/Complete/CTA Visit riêng, ba lựa chọn DEC-05 và đặt lịch lại sau khi chỉ hủy Event, Event riêng tư không lộ hoặc bị thay đổi khi hủy nguồn.
- AC-M03-30–33 đạt trên PostgreSQL, desktop và Pixel 7. Phần tạo Plan và thao tác vòng đời bằng cảm ứng của AC-M03-78 đã kiểm trên Pixel 7; phần Visit/Review thuộc 07.06 và Random Picker thuộc 07.09, sẽ đối chiếu đủ ở 07.13. Chưa chạy full Quality ở mốc này.

## 07.06 · Visit và người tham gia

Source nền `19aa702755b0f4aa0f1504b5cdab50c1175036d0` cùng thay đổi mốc 07.06 trong working tree. Migration 0331 lưu từng Visit độc lập, trạng thái người tham gia, liên kết Place/Plan và phạm vi chia sẻ riêng. Giao diện hỗ trợ tạo, sửa, xóa, xác nhận, gợi ý lần ghé cùng ngày, lọc và phân trang lịch sử. AC20 được kiểm tra với Place đã có Visit khi thêm vào Wishlist.

- `python scripts/integration_db.py -k test_m03_visits_history_and_participants` đạt 1/1 trên migration mới.
- `npx eslint src/modules/food-places src/app/places e2e/food-places --max-warnings 0`, `npm run typecheck`, `npm run build` đạt.
- Checkpoint tích hợp `npm test` 375/375, `npm run test:requirements` 18/18, `python scripts/integration_db.py -k test_m03 -k test_m05_add_to_calendar -k test_m05_source_link` 14/14.
- `npx playwright test --config playwright.media.config.ts e2e/food-places/ --project=desktop --project=mobile` 22/22 trên database tổng hợp `ourspace_m03_6aaf98bc9cad4d48843257a1e6826a71`.
- OS-RFCENF và OS-NT8W0E đã đóng qua Knowns. SHA sau push và Quality của checkpoint được ghi khi xác minh.

07.06 đã push và xác minh local/remote `761d9725dde301b940d6c207a806e63d161e3114`. [Quality 51711748809](https://github.com/MinhQuun/OurSpace/actions/runs/51711748809) được dispatch trên đúng SHA, đang chạy tại thời điểm ghi nhận.

## 07.07 · Đánh giá riêng theo người

Source nền `761d9725dde301b940d6c207a806e63d161e3114` và thay đổi mốc 07.07. Migration 0332 lưu một Review hiện hành cho mỗi người và Visit, lưu lịch sử sửa, điểm 1–5 bước 0,5 và tiêu chí tùy chọn. Review riêng chỉ hiển thị theo quyền của cả Visit và Review. Điểm trung bình cùng số mẫu được tính từ tập Review được xem. Trang Visit hỗ trợ viết, sửa, chia sẻ, thu hồi và xem lịch sử của mình. Trang Place hiển thị tổng hợp theo phạm vi được xem.

- `python scripts/integration_db.py -k test_m03_review_attribution_and_visible_averages` đạt 1/1, gồm điểm sai, hai tác giả, quyền sửa, lịch sử, thu hồi và xóa Visit không tính Review.
- `npx eslint src/modules/food-places src/app/places e2e/food-places --max-warnings 0`, `npm run typecheck`, `npm run build` đạt.
- `npx playwright test --config playwright.media.config.ts e2e/food-places/reviews.spec.ts --project=desktop --project=mobile` đạt 2/2 trên database tổng hợp mới `ourspace_m03_99439581f73f44b1bf0cac5f8fe6eab7`.
- OS-V8APHV đóng qua Knowns. SHA sau push sẽ ghi ở mốc tiếp theo.

07.07 đã push và xác minh local/remote `deb17c4181c0b4abf3adff5bd5ba677af6740327`.

## 07.08 · Thực đơn và tùy chọn

Source nền `deb17c4181c0b4abf3adff5bd5ba677af6740327` cùng thay đổi mốc 07.08. Migration 0333 lưu món tùy chọn, ý định muốn thử và Favorite món theo từng người, tên và giá quan sát theo từng Visit. Favorite Place và Revisit được lưu độc lập theo tài khoản, riêng tư khi tạo và có thể chia sẻ rõ ràng. Đánh giá món thuộc người đã xác nhận tham gia. Giá món không được tính thành chi phí M07.

- `python scripts/integration_db.py -k test_m03_menu_snapshots_and_preferences` đạt 1/1, gồm hai lần ghé có giá khác nhau, sửa và lưu trữ món, quyền riêng từng người.
- `npx eslint src/modules/food-places src/app/places e2e/food-places --max-warnings 0`, `npm run typecheck`, `npm run build` đạt.
- `npx playwright test --config playwright.media.config.ts e2e/food-places/menu.spec.ts --project=desktop --project=mobile` đạt 2/2 trên database tổng hợp mới `ourspace_m03_ef1954bde1be4489b48bd795c5c3e1cb`.
- OS-W7M3R6 đóng qua Knowns. SHA sau push sẽ ghi ở mốc tiếp theo.

07.08 đã push và xác minh local/remote `12e412a4908145ecad1823ef65eabbcda6ac9de4`.

Quality #779 [51711748809](https://github.com/MinhQuun/OurSpace/actions/runs/51711748809) hoàn tất thành công trên đúng `761d9725dde301b940d6c207a806e63d161e3114`, 58/58 bước gồm application 40, PostgreSQL 15, verify 3. Log theo khoảng giữa các nhóm bước cho thấy test:db khoảng 773 giây, Photobook E2E 323 giây, Calendar E2E 164 giây, Auth HTTP 150 giây, Auth 132 giây. Baseline #776 ghi test:db khoảng 931 giây, Photobook 309 giây, Auth HTTP 147 giây, Calendar 144 giây. PostgreSQL đã chạy song song trong #779. Số liệu hai lượt chạy khác source nên chưa thể quy toàn bộ chênh lệch cho thay đổi workflow. Gate cuối sẽ dispatch trên SHA cuối.

## 07.09 · Tìm kiếm, Picker và thống kê

Source nền `12e412a4908145ecad1823ef65eabbcda6ac9de4` cùng thay đổi mốc 07.09. Migration 0334 lọc theo giao tập Place được phép xem, danh sách, nhóm, khu vực, thẻ, người thêm, giá, trạng thái ghé và kế hoạch, điểm và tùy chọn. Bộ lọc cả hai yêu thích chỉ dùng dấu đã chia sẻ hợp lệ. Picker chọn trong tập được tính lại; mở form Plan cần xác nhận. Thống kê đếm Place duy nhất và Visit riêng, theo ngày thực tế; điểm và lượt ghé riêng không tham gia số liệu người không có quyền.

- `python scripts/integration_db.py -k test_m03_discovery_and_visible_insights` đạt 1/1.
- Checkpoint tích hợp `npm test` 375/375, `npm run test:requirements` 18/18, `python scripts/integration_db.py -k test_m03 -k test_m05_add_to_calendar -k test_m05_source_link` 17/17.
- `npx playwright test --config playwright.media.config.ts e2e/food-places/ --project=desktop --project=mobile` 28/28 trên database tổng hợp mới `ourspace_m03_144b9ff8059a4af1907c5cb088a2e32e`.
- `npx eslint src/modules/food-places src/app/places e2e/food-places --max-warnings 0`, `npm run typecheck`, `npm run build` đạt.
- OS-P2MZTS đóng qua Knowns. Dispatch Quality trên SHA sau push tại checkpoint chuyển nhóm tích hợp.

07.09 đã push và xác minh local/remote `7775e94e6cd2cb69f2edb18e745d0bde326a43eb`. [Quality #780](https://github.com/MinhQuun/OurSpace/actions/runs/51715186875) thành công trên đúng SHA tại checkpoint chuyển nhóm tích hợp.

## 07.10 · Media và Nhật ký

Quality #780 đã thành công trên `7775e94e6cd2cb69f2edb18e745d0bde326a43eb` ở cả ba job. Migration 0335 dùng liên kết Media M02 và Nhật ký M01, hỗ trợ ảnh bìa Place, gỡ liên kết không xóa nguồn. Nhật ký chỉ được tạo sau xác nhận của người dùng. Khi quyền Media thay đổi, giao diện hiển thị nội dung không khả dụng.

- `python scripts/integration_db.py -k test_m03_media_and_diary_references` đạt 1/1, gồm từ chối nguồn riêng, thu hồi, retry, gỡ liên kết và giữ Nhật ký.
- `npm run typecheck`, lint phạm vi M03 và `npm run build` đạt.
- `npx playwright test --config playwright.media.config.ts e2e/food-places/references.spec.ts --project=desktop --project=mobile` đạt 2/2 trên database tổng hợp ` ourspace_m03_1798173999953 `.
- OS-R3PBVK hoàn tất qua Knowns. SHA sau push ghi tại mốc tiếp theo.

07.10 đã push và xác minh local/remote `a3d83e4b9f8ed8d5e7d16a893f82500764610bf9`.

## 07.11 · Trip Stop và chi phí Visit

Migration 0336 thêm hợp đồng tích hợp giới hạn ở Trip Stop M04 và Expense M07. Stop dùng Place ID hiện có và không tạo Visit. M07 giữ Expense, Payment, Allocation và nguồn liên kết. Luồng tạo xác nhận khoản cá nhân do chính người dùng thanh toán; khoản khác cần quy trình xác nhận của M07. Visit chỉ hiển thị khoản confirmed được xem và tổng riêng theo tiền tệ. Gỡ liên kết giữ Expense.

- `python scripts/integration_db.py -k test_m03_trip_and_expense_references` đạt 1/1, gồm lỗi khi ghi Expense, giữ Visit, thử lại và giới hạn hiển thị.
- Checkpoint chuyển nhóm `npm test` 375/375, `npm run test:requirements` 18/18, `python scripts/integration_db.py -k test_m03 -k test_m05_add_to_calendar -k test_m05_source_link` 19/19.
- `npx playwright test --config playwright.media.config.ts e2e/food-places/ --project=desktop --project=mobile` 32/32 trên database tổng hợp `ourspace_m03_1798174810220`. Kiểm tra mất phản hồi sau khi M07 lưu rồi thử lại.
- Lint phạm vi M03, `npm run typecheck` và `npm run build` đạt. OS-4X0Z0A đóng qua Knowns. SHA sau push ghi tại mốc tiếp theo.

07.11 đã push và xác minh local/remote `4939117298bc786585b8f2f74157089ad782a622`.

## 07.12 · Thùng rác và dữ liệu di chuyển

Migration 0337 đưa Place, Visit và Collection vào Thùng rác chung 30 ngày. Xem tác động theo liên kết được phép xem trước khi xác nhận. Khôi phục giữ ID và liên kết còn hợp lệ, giữ nguyên quyền hiện tại. Xóa vĩnh viễn giữ định danh tham chiếu đã vô hiệu hóa và dọn nội dung thuộc M03, không xóa nguồn độc lập.

Migration 0338 thêm bản sao lưu và xuất M03 theo phạm vi cá nhân hoặc chia sẻ vào các bảng job chung M10. Bản tải kiểm tra quyền hiện tại. Phục hồi chỉ bổ sung dữ liệu M03 còn thiếu của người sở hữu, giữ dữ liệu và quyền hiện tại, báo Media thiếu và quyền cũ chưa cấp lại. Nguồn M02/M01/M05/M04/M07 không được tạo bản sao.

- `python scripts/integration_db.py -k test_m03 -k test_m05_add_to_calendar -k test_m05_source_link` đạt 21/21. Kiểm tra `test_m03_portability_isolated_restore` dùng database bản sao biệt lập, phục hồi ID và quan hệ, giữ quyền còn hiệu lực, không cấp lại quyền đã thu hồi, báo Media thiếu. `test_m03_trash_restore_and_missing_media` kiểm tra 30 ngày và xóa không dây chuyền.
- `npx playwright test --config playwright.media.config.ts e2e/food-places/ --project=desktop --project=mobile` đạt 34/34 trên database tổng hợp mới `ourspace_m03_1798176689702`.
- Lint phạm vi M03, `npm run typecheck`, `npm run build` đạt. OS-V5F2EN đóng qua Knowns. SHA sau push ghi tại mốc tiếp theo.

07.12 đã push và xác minh local/remote `25cd117c1d4c5636a2360f4d93a75fa2500cdeb9`.

## 07.13 · Đối chiếu cuối và chi tiêu theo phạm vi xem

**IN_PROGRESS**. Reviewer độc lập `final_functional_review` đối chiếu tám nhóm P0 và phát hiện FP-16 còn thiếu Spending. Migration 0339 tổng hợp Expense M07 confirmed được xem trong tập Place đã lọc và Visit được xem. Mỗi Expense chỉ tính một lần dù liên kết nhiều Visit, tách theo tiền tệ. UI hiển thị tổng hoặc trạng thái trống. Reviewer đã kiểm tra lại và chấp nhận bản sửa. Xem [REV-0071](../04_OURSPACE_REVIEW_FINDINGS.md#rev-0071).

- `python scripts/integration_db.py -k test_m03 -k test_m05_add_to_calendar -k test_m05_source_link` đạt 22/22 trong 276,756 giây. Ca phục hồi biệt lập kiểm thêm liên kết Diary và Event M05 giữ ID, không nhân bản Event. Ca Spending kiểm tra khoản riêng, quyền được cấp, bộ lọc rỗng, nhiều tiền tệ và liên kết trùng.
- `npx playwright test --config playwright.media.config.ts e2e/food-places/ --project=desktop --project=mobile` đạt 34/34 trên database tổng hợp mới `ourspace_m03_1798179033034`, gồm 17 desktop và 17 Pixel 7 có xác thực.
- `npm run lint`, `npm run typecheck`, `npm test` 375/375, `npm run test:requirements` 18/18 và `npm run build` đạt. Full `npm run test:db` đang chạy trên source này. Quality gần nhất [#780](https://github.com/MinhQuun/OurSpace/actions/runs/51715186875) đạt trên `7775e94e6cd2cb69f2edb18e745d0bde326a43eb`. Quality cuối cần xác minh trên đúng SHA đã push trước khi ghi DONE.
- SHA của bản sửa lấy bằng `git log -1 --format=%H --fixed-strings --grep="Stage: 07.13"`.

07.13 đã push và xác minh local/remote `b3bfe3f458af555979c84a115c9befd2157122f9`. [Quality #781](https://github.com/MinhQuun/OurSpace/actions/runs/51738112241) thành công cả ba job trên đúng SHA này. PostgreSQL 160/160 trong 1.025,6 giây, M03 desktop/mobile 34/34. Hai job application và postgres chạy song song, từ khoảng 06:16:30 đến 06:34:16 UTC. Thời gian PostgreSQL #776 khoảng 931 giây, #780 khoảng 791 giây, #781 khoảng 1.026 giây. Runner và source khác nhau nên chưa thể quy chênh lệch cho tối ưu.

## 07.14 · Tổng quan FP-01 và gate tích hợp cuối

HEAD `c5b909e0eea8553ae4feb0d3a087093e9f932f03` tách bộ kiểm thử PostgreSQL theo miền nghiệp vụ. So sánh AST với `b3bfe3f4` xác nhận 160/160 tên và thân test giữ nguyên, cả 160 được unittest khám phá.

Migration 0340 bổ sung `food_places.overview(h)` và giao diện `PlacesOverview` cho FP-01 (Kế hoạch sắp tới từ Event M05 chuẩn, Muốn đến từ Wishlist được xem, Lần ghé gần đây, Địa điểm chung), chỉ hiển thị dữ liệu trong phạm vi ACL hiện hành.

- `npm run lint`, `npm run typecheck`, `npm test` (375/375), `npm run test:requirements` (18/18) và `npm run build` (131 routes) đạt.
- `python scripts/integration_db.py -k test_m03 -k test_m05_add_to_calendar -k test_m05_source_link` đạt 23/23 trong 269,504 giây (gồm ca mới `test_m03_overview_visible_previews`).
- `npx playwright test --config playwright.media.config.ts e2e/food-places/ --project=desktop --project=mobile` đạt 36/36 trong 1,1 phút trên database tổng hợp mới `ourspace_m03_20261225141828` (18 desktop và 18 Pixel 7, gồm `overview.spec.ts`).
- Đã commit và push fast-forward lên `origin/master` tại `75f0c2c40e1292afb726a2264b665793b09948eb`.
- [Quality #782](https://github.com/MinhQuun/OurSpace/actions/runs/51751070536) thành công cả ba job trên đúng `75f0c2c40e1292afb726a2264b665793b09948eb`: `application` (07:55:55Z–08:11:40Z), `postgres` (07:55:55Z–08:14:00Z), `verify` (08:14:03Z–08:14:06Z).

## 07.15 · Kết luận Stage 07 — DONE

- **Stage 07 DONE** trên source cuối `75f0c2c40e1292afb726a2264b665793b09948eb`.
- Knowns: 13/13 task Stage 07 (`OS-1GMHVK`, `OS-JGJEP6`, `OS-NT8W0E`, `OS-HFZW97`, `OS-JBE1ZV`, `OS-RFCENF`, `OS-V8APHV`, `OS-W7M3R6`, `OS-P2MZTS`, `OS-R3PBVK`, `OS-4X0Z0A`, `OS-V5F2EN`, `OS-787P8V`) đã đóng `done`.
- Findings Stage 07: `REV-0056–0060`, `REV-0069`, `REV-0071` đều `VERIFIED_FIXED`; không còn finding `OPEN` hoặc `FIXED_PENDING_REVIEW` của Stage 07.
- Đủ 8 nhóm `P0-M03-01..08`, visible-scope analytics/insights, và Date Plan → canonical M05 Event retry-safe.

## 07.16 · Hoàn chỉnh lối mở Favorites

**IN_PROGRESS**. Rà lại FP-01 sau `a1b135e5fff9d2052dafd9e403e0596476096024` phát hiện thiếu shortcut Favorites. Reviewer `final_functional_review` xác nhận các preview FP-01 đúng phạm vi và thời gian M05. Bản sửa thêm link mở Discover với `favorite=mine`, khởi tạo bộ lọc từ URL và xóa tham số khi chọn Xóa bộ lọc. Reviewer đã chấp nhận sau khi bổ sung kiểm tra reload. OS-787P8V mở lại tiêu chí gate cuối.

- Lệnh tĩnh sau sửa: `npm run lint`, `npm run typecheck`, `npm test` 375/375, `npm run test:requirements` 18/18; build chuẩn `npm run build` đạt 131 route. `npm run build -- --webpack` không dùng làm gate vì Webpack gặp selector CSS global có sẵn ngoài M03; standard Next/Turbopack build đã đạt khi chạy riêng.
- E2E tập trung `npx playwright test --config playwright.media.config.ts e2e/food-places/overview.spec.ts --project=desktop --project=mobile` đạt 2/2 trên synthetic `ourspace_m03_1798187251942`, gồm deep-link Favorite, clear, reload và visibility hai tài khoản.
- Full `npm run test:db` đạt 161/161 trong 2.046,964 giây trên local synthetic PostgreSQL. Full authenticated Places E2E đạt 36/36 trong 76 giây trên `ourspace_m03_1798187251942`: desktop 18/18 và Pixel 7 mobile 18/18.
- Review REV-0072 chuyển `VERIFIED_FIXED` theo xác nhận độc lập và regression 2/2. Các local gate đạt trên commit `56c3059519edf9dfc444572909e78345f7f3da25`. Report checkpoint `d8abca29219997bae850383a235e4c3510966c31` đã fast-forward push và khớp `origin/master`; Quality #782 là checkpoint trước trên `75f0c2c40e1292afb726a2264b665793b09948eb`. Final Quality dispatch trên SHA remote mới còn chờ. OS-787P8V chưa đóng.

Quality #782 đã chạy đầy đủ `npm run test:db` 161/161 trong 1.040,041 giây. Các lượt cục bộ bị dừng khi source thay đổi chỉ là kết quả chưa hoàn tất. PostgreSQL chọn lọc trên source FP-01 đạt 23/23. Bản sửa shortcut chỉ thay UI và không đổi schema, truy vấn hoặc hợp đồng dữ liệu.

Từ log #782, các bước lâu nhất là PostgreSQL 1.040 giây, Photobook E2E 273 giây, Calendar E2E 134 giây, Auth HTTP 126 giây và Auth 119 giây. Hai job vẫn chạy song song, gate verify yêu cầu cả hai thành công. Giữ nguyên toàn bộ bộ kiểm thử. Có thể tách Auth thành job riêng tại một mốc tối ưu sau khi đo thêm thời gian cài dịch vụ.

## 07.17 · Xác minh push checkpoint

`git push origin master` fast-forward từ `a1b135e5fff9d2052dafd9e403e0596476096024` tới `d8abca29219997bae850383a235e4c3510966c31`. `git ls-remote origin refs/heads/master` trả đúng `d8abca29219997bae850383a235e4c3510966c31`; working tree sạch sau push. Code source M03 vẫn là `56c3059519edf9dfc444572909e78345f7f3da25`, chứa local full gate 161/161 và E2E 36/36. Quality #782 chỉ áp dụng source trước `75f0c2c40e1292afb726a2264b665793b09948eb`; final Quality trên `d8abca29219997bae850383a235e4c3510966c31` cần dispatch thủ công. Stage 07 vẫn IN_PROGRESS, OS-787P8V còn mở.

## 07.18 · Push báo cáo và chờ Quality

Đã push tiếp report checkpoint `9eab128b1cd001df3629e6d45acee97c90c09b27` fast-forward từ `d8abca29219997bae850383a235e4c3510966c31`; `git rev-parse HEAD` và `git ls-remote origin refs/heads/master` đều trả `9eab128b1cd001df3629e6d45acee97c90c09b27`. Source code được test vẫn `56c3059519edf9dfc444572909e78345f7f3da25`; không có source thay đổi sau full local gates. Quality final sẽ dispatch thủ công trên exact remote checkpoint `9eab128b1cd001df3629e6d45acee97c90c09b27`. Stage 07 IN_PROGRESS, OS-787P8V AC2 mở.

## 07.19 · Quality exact-SHA và nghiệm thu cuối

GitHub Quality [#783](https://github.com/MinhQuun/OurSpace/actions/runs/51762533670) chạy trên `master` tại đúng SHA `9eab128b1cd001df3629e6d45acee97c90c09b27`. Lượt đầu thất bại do mail service không bind được host port `55434` và một probe Presence M01 flake; `application` đã qua unit 375/375, requirements, build và authenticated Places desktop/mobile E2E trước lỗi `auth:start`, còn PostgreSQL chạy 161 test và chỉ báo một lỗi `test_m01_book_presence_tickets_and_private_projection`. Đã rerun riêng các job lỗi trong cùng run. Attempt 2 thành công: `postgres` 21m06s (bước full PostgreSQL integration 20m20s), `application` 21m01s, `verify` 3s. Tất cả step lint, typecheck, unit, requirements, build, E2E và auth đều PASS; lỗi port và probe M01 không lặp lại. SHA trong run summary vẫn là `9eab128b1cd001df3629e6d45acee97c90c09b27`.

Attempt 2 chạy M03 authenticated desktop/mobile E2E thành công trong 1m11s. Local trên source code `56c3059519edf9dfc444572909e78345f7f3da25` đã đạt `npm run lint`, `npm run typecheck`, `npm test` 375/375, `npm run test:requirements` 18/18, standard `npm run build` 131 routes, `npm run test:db` 161/161 và Places E2E 36/36 (desktop 18/18, Pixel 7 mobile 18/18), tất cả trên dữ liệu synthetic.

Quality không tự chạy theo push; workflow dùng `workflow_dispatch`. Quality #782 hoàn tất trong 18m16s; attempt 2 của #783 có hai job chính chạy song song, lần lượt 21m01s và 21m06s. Bước lâu nhất là full PostgreSQL 20m20s; application có Photobook privacy E2E 6m11s, Calendar E2E 3m07s, Auth HTTP 2m42s và Auth 2m18s. Số đo runner khác nhau và #783 chậm hơn #782 nên chưa có bằng chứng tối ưu thời gian; giữ nguyên mọi test và gate bắt buộc.

Knowns query cuối xác nhận 13/13 task Stage 07 DONE, gồm OS-787P8V với AC2 đã đóng. Findings Stage 07 REV-0056–0060, REV-0069, REV-0071 và REV-0072 đều VERIFIED_FIXED; không còn finding OPEN hoặc FIXED_PENDING_REVIEW. Quality #783 attempt 2 PASS cả ba job trên exact source checkpoint `9eab128b1cd001df3629e6d45acee97c90c09b27`. Đủ 8 P0 families, visible-scope insights, retry-safe Date Plan → canonical M05 Event và authenticated desktop/mobile E2E. **Stage 07 DONE. Stage 08 chưa bắt đầu.**

## 07.20 · Sửa sau nghiệm thu

29/12/2026 · `OS-JNGNWX` · [REV-0112](../ReviewFindings/Stage-07-P0-Gap-Audit.md#rev-0112) và [REV-0113](../ReviewFindings/Stage-07-P0-Gap-Audit.md#rev-0113) chuyển sang FIXED_PENDING_REVIEW. Tám kết luận nghiệm thu cũ giữ nguyên.

- Áp dụng `0423_food_places_overview_chronology.sql` sau 0422. Đã thử nâng cấp dữ liệu mẫu, chạy lại và cài mới trên PostgreSQL riêng. `python scripts/integration_db.py -k test_m03_overview -k test_m03_discovery` đạt 4/4.
- [Đối chiếu trên ego-browser](../ReviewFindings/History/2026-12-29.md#os-jngnwx) ở 1908 px và 390 px. Playwright theo `playwright.media.config.ts` với `e2e/food-places/` đạt 20/20 desktop và 20/20 mobile.
- Local đạt lint, typecheck, build, 417/417 Vitest và 21/21 kiểm thử yêu cầu. `node scripts/check_quality.mjs` kiểm kê đủ 8 worker, 20 bước kiểm tra chạy một lần, 242 cặp project và test riêng biệt cùng một ca kiểm tra truyền lỗi. Đây là kết quả local trước push.

30/12/2026 · [review_m03](../ReviewFindings/History/2026-12-30.md) ACCEPT REV-0112/0113 tại 5fdb2f41. Cả hai VERIFIED_FIXED.
