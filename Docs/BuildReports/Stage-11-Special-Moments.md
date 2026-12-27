# Stage 11 · M08 Special Moments

**IN_PROGRESS** · [Ma trận 317 yêu cầu](../ReviewFindings/Stage-11-P0-Gap-Audit.md) · 0/8 nhóm và 0/20 QA được nghiệm thu độc lập. Chỉ thực hiện Stage 11.

## 11.00 · Kiểm kê ban đầu

- Master local và remote `f7201bea02e5ef48c9b67fa9803fe9c0a2fc4282`. Stage 10.11 DONE, [Quality #793](https://github.com/MinhQuun/OurSpace/actions/runs/52064710207) thành công trên source M07 `6beba65c` ở application, postgres, verify. Chưa có Quality cho M08.
- Stage 06 có OS-9FD6BT (Secret/Teaser), OS-BM1H60 (Capsule text một người nhận), OS-0PVXTE (Calendar), OS-SDMC8Z (sửa REV-0061–0068). Các task này đã đóng trong phạm vi cũ. Trạng thái review cũ lưu tại [hồ sơ 24/12](../ReviewFindings/History/2026-12-24.md). Không dùng lại làm kết luận chung cho M08.
- Workspace có sẵn 0368–0372, API, UI, test và thay đổi Quality chưa commit. Đã giữ lại để kiểm tra. Workflow dispatch thủ công, bản làm việc chạy cả thư mục special-moments và couple-calendar một lần cho desktop/mobile, hai script DB riêng sau test:db.
- Kiểm tra lần đầu trên WIP bằng `npm run lint` PASS, `npm run typecheck` PASS (9,79 giây), `python scripts/m08_workspace_integration.py` 5 PASS, 0 FAIL, 0 SKIP (57,403 giây, migration DB synthetic mới). Ca z chấp nhận giao tự động sau Reconnect trái DEC-02. Không dùng kết quả này nghiệm thu D35.
- Knowns đã tạo 9 task theo ma trận, chưa đóng task nào. Chưa có review độc lập. [Các lỗi phát hiện](../ReviewFindings/History/2026-12-27.md#stage-11--kiểm-kê-trước-khi-tích-hợp).
- Kế hoạch mốc tích hợp đầu tiên gồm G5/G6/G7 và phần worker G3. Khóa trạng thái, giao nhận, xác nhận theo từng mục, không để API cũ vượt kiểm tra. Tiếp theo hoàn thiện G1/G2, G3/G4, G8, rồi G9. Chỉ push phần source đã đạt cổng kiểm thử D.1.2. Bản làm việc dùng chung nhiều route và migration nên chưa tách đưa lên nhánh chính.

- Đã push fast-forward `7ff518d3c67ffe98958fa5201287b2fa1723af2b` (chỉ Docs và Knowns). `git rev-parse HEAD` và `git ls-remote --heads origin master` trùng nhau. Đã kiểm tra 317 mã duy nhất, diff Docs và secrets. `git diff --cached --check` báo dòng trống cuối 9 file Markdown do Knowns tạo, giữ nguyên. Không dispatch Quality cho tài liệu.

## 11.01 · Giao thư và khóa nội dung theo từng phiên bản

Source `300e571cf8ad2c7d335d27f992ad291002354caa` · 60 tệp đã kiểm tra diff và quét bằng quy tắc audit_repository, 0 finding. Chuỗi signature=invalid là ca kiểm thử từ chối. Route workspace chưa có chức năng được giữ riêng cho 11.02. Đã push fast-forward và đối chiếu HEAD với git ls-remote origin/master trùng khớp.

Mốc tích hợp gồm workspace 0368–0372 có sẵn và 0373–0378. Mục tiêu chính là D07–09,16–23 cùng D35 M10, G3/G5/G6/G7. Sửa kèm quyền G1/G2/G8 của cùng lớp dữ liệu. Reviewer hiện tại là Codex tự kiểm, REV-0084–0089 OPEN. [Quality #794](https://github.com/MinhQuun/OurSpace/actions/runs/52123904368) · workflow_dispatch qua ego-browser, attempt 1, head_sha trùng source, đang chạy.

- Worker local `npm run worker:m08 -- --once` giao thư theo phiên bản khi phiên tác giả đã bị thu hồi. Thông báo retry độc lập. test_e chạy đồng thời Send và worker, Cancel với Delivery, kiểm tra replay sau revoke.
- G5/G6/G7 dùng đồng thuận lại theo mục trên Space mới, khóa bản chụp và manifest, kiểm ACL M02 tại lúc trả ảnh. snapshot.spec.ts dùng ảnh synthetic tải qua M02, sửa sau Seal, đổi giờ client, kiểm trước hạn, sau mở và sau thu quyền. Không dùng đồng hồ thử trong production.
- G1/G2 lọc count Collection và liên kết Anniversary theo quyền. G8 kiểm lại export lúc giao, giới hạn Restore vào Trash còn hạn và không cấp lại quyền. Đây chưa phải bằng chứng khôi phục toàn bộ hệ thống.
- Đã sửa lỗi tên cột không rõ trong restore (E2E lần đầu 4 đạt, 2 lỗi), chạy lại thành công. Ma trận nêu các QA có bằng chứng một phần. 9 task còn mở. Tiếp tục với G1/G2, các luồng hẹn gửi, DST, thông báo, recovery drill và review.

| Cổng local trên lược đồ tới 0378 | Kết quả | Thời lượng từ log |
|---|---|---|
| npm run lint, npm run typecheck, npm run build | PASS cả ba | Build biên dịch 3,2 s, TypeScript 7,5 s |
| npm test | 400/400, 68 tệp | 6,62 s |
| npm run test:requirements | 18/18 | 1,290 s |
| python scripts/m08_workspace_integration.py | 6/6 | 92,770 s |
| python scripts/m08_reveal_integration.py | 3/3 | 23,523 s |
| python scripts/integration_db.py -k test_m05_sealed_capsule -k test_m05_cross_module | 2/2 | 65,759 s |
| python scripts/m08_browser_tests.py | 6/6, 3 desktop và 3 mobile, DB mới | 22,4 s |
| npx playwright test --config playwright.media.config.ts e2e/couple-calendar/contracts.spec.ts e2e/couple-calendar/capsule.spec.ts --project=desktop --project=mobile | 4/4 | 26,6 s |

Các bộ đếm trên có 0 FAIL và 0 SKIP trong lượt cuối. Full test:db dành cho Quality.

## 11.02 · Moment, Timeline và ngày kỷ niệm

Source `1f97bb5fa0859278cc8e1efc91634ab447f9425a` · 20 tệp đã kiểm tra diff và quét quy tắc audit_repository, 0 finding. Đã push fast-forward, HEAD và origin/master trùng nhau.

- D02–06 · OS-25VM7V AC nội bộ 1–2, OS-F7B3TM AC nội bộ 1 đã có chứng cứ local. 0379–0380 cập nhật bộ lọc, phân trang theo ngày và ID, quyền chủ sở hữu và editor, phiên bản cảm nhận. SM-02–07 và 19 dùng route workspace, moments, milestones, collections. Tách phần đọc cảm nhận và chỉnh sửa. Nháp dùng lại mã lệnh nếu mất phản hồi. A2 thay ngày gốc M05, xác minh cả thời điểm mở lẫn SHA snapshot bất biến. Không đóng task khi thiếu review.
- Đã sửa alias ngày làm migration không chạy, lỗi đồng bộ thông báo trong test mất mạng, cảnh báo lint sau định dạng và nhãn/trường lặp khi đọc cảm nhận. Lần trước E2E có 6 đạt, 2 lỗi. Lượt cuối `python scripts/m08_browser_tests.py` **8/8** trên DB mới, desktop 4 và mobile 4 (23,4 s). Có kiểm tra dữ liệu lưu đúng một lần sau khi kết nối bị ngắt ở response.
- `npm run lint`, `npm run typecheck`, `npm run build` PASS. `npm test` 400/400 (4,37 s), `npm run test:requirements` 18/18 (1,116 s), `python scripts/m08_workspace_integration.py` 7/7 (72,222 s), `python scripts/integration_db.py -k test_m05_sealed_capsule -k test_m05_cross_module` 2/2 (47,696 s). 0 lỗi và 0 bỏ qua ở lượt cuối. Đã nâng cấp DB synthetic 1101 đến 0380 và provision runtime.
- Reviewer hiện tại là Codex tự kiểm. Chưa có CI cho 11.02. #794 chỉ kiểm 11.01. REV-0084–0089 và 9 task đang mở. Tiếp theo 11.03 về liên kết nguồn M01–M07, kiểm quyền từng nguồn và Secret Surprise. Còn thiếu các trường mở rộng của Moment, thông báo, các luồng offline, phục hồi và kiểm tra chính sách ở ma trận.

## 11.03 · Nguồn liên kết và chuẩn bị Surprise

- 0381 lưu ID, tra quyền trực tiếp khi đọc và tìm kiếm, lọc trước khi đếm, ẩn cả danh sách chuẩn bị của tác giả sau Reveal. OS-F7B3TM và OS-AZA7YD, AC-M08-11–13,38–39,69–71,75, QA-07. Xem A3, L và R trong ma trận. Chưa kiểm hết kênh gián tiếp hoặc chính sách xóa. Codex tự kiểm. 9 task và REV-0084–0089 chờ hoàn thiện và review.
- `npm run lint`, `npm run typecheck`, `npm run build` PASS. `npm test` 400/400 (4,50 s), `npm run test:requirements` 18/18 (1,571 s). Migration đến 0381 và runtime trên DB synthetic 1101. `python scripts/m08_workspace_integration.py` 8/8 (89,047 s), `python scripts/m08_reveal_integration.py` 3/3 (23,631 s), `python scripts/integration_db.py -k test_m05_sealed_capsule -k test_m05_cross_module` 2/2 (57,452 s).
- Lượt đầu E2E M08 6 đạt và 2 lỗi (33,9 s) do hai thẻ summary. Đã chọn đúng nhãn quyền và bổ sung kiểm tra sau Reveal. `python scripts/m08_browser_tests.py` trên DB mới 8/8 (26,0 s). Playwright M05 contracts và capsule cùng lệnh 11.01 đạt 4/4 (24,1 s). Mỗi bộ chạy cả desktop và mobile, 0 lỗi và 0 bỏ qua. Chưa chạy Quality cho 11.03. Tiếp theo là vòng đời thư và giờ địa phương.

- Khi nối lại phiên, một lượt kiểm tra lặp gặp EADDRINUSE ở cổng 3103 đang phục vụ M05. Chạy lại độc lập trên DB mới đạt 8/8 (23,1 s).

## Quyết định còn cần PO

- OP-01 · POLICY_BLOCKED cho thời hạn xóa, ngoại lệ pháp lý và purge trên backup/derivative (DEC-01.A4, AC-M08-70,81,83, EX-M08-36, QA-M08-19). Thời hạn và ngoại lệ nào áp dụng cho từng loại bản sao? Không tự ấn định hoặc tuyên bố đã xóa toàn bộ.
- OP-02 · POLICY_BLOCKED cho ngoại lệ hủy tác phẩm chung khi một người vắng mặt hoặc phản đối (DEC-01.A5, AC-M08-64,81, UC-M08-20). Ai có thẩm quyền xử lý và cần chứng cứ gì? Giữ Seal, không hủy đơn phương hoặc mở sớm. Yêu cầu xóa dữ liệu cá nhân đi riêng.
