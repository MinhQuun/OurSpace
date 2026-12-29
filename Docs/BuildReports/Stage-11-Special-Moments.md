# Stage 11 · M08 Special Moments

**DONE** (29/12/2026) · [Ma trận 317 yêu cầu](../ReviewFindings/Stage-11-P0-Gap-Audit.md) · [Hồ sơ review 29/12](../ReviewFindings/History/2026-12-29.md) · **9/9 task Knowns `done`, 8/8 nhóm P0, 20/20 QA PASS.** `M08 Independent Reviewer` kết luận **`ACCEPT`** (0 `CRITICAL`/`HIGH`/`MEDIUM`, 7 `LOW` không chặn `M08-LOW-01..07`). **`REV-0084..0090` = `VERIFIED_FIXED`.** **[Quality #798](https://github.com/MinhQuun/OurSpace/actions/runs/52432153019) PASS cả 3 job** trên `33fbf17cf6dcf53887a021344e45337817500c94`. Dừng tại Stage 11, không chuyển sang Stage 12.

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

Mốc tích hợp gồm workspace 0368–0372 có sẵn và 0373–0378. Mục tiêu chính là D07–09,16–23 cùng D35 M10, G3/G5/G6/G7. Sửa kèm quyền G1/G2/G8 của cùng lớp dữ liệu. Reviewer hiện tại là Codex tự kiểm, REV-0084–0089 OPEN. [Quality #794](https://github.com/MinhQuun/OurSpace/actions/runs/52123904368) · workflow_dispatch qua ego-browser, attempt 1, head_sha trùng source, PASS cả application, postgres và verify. Bước Calendar + M08 desktop/mobile, toàn bộ test:db và các giao dịch Surprise/workspace đều thành công. Kết quả chỉ áp dụng cho 11.01.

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

Source `def9992dee22ba75d8359ba27ae4241eaeb098c7` · 22 tệp, kiểm tra diff và audit_repository không có phát hiện. Đã push fast-forward và xác minh HEAD trùng origin/master.

- 0381 lưu ID, tra quyền trực tiếp khi đọc và tìm kiếm, lọc trước khi đếm, ẩn cả danh sách chuẩn bị của tác giả sau Reveal. OS-F7B3TM và OS-AZA7YD, AC-M08-11–13,38–39,69–71,75, QA-07. Xem A3, L và R trong ma trận. Chưa kiểm hết kênh gián tiếp hoặc chính sách xóa. Codex tự kiểm. 9 task và REV-0084–0089 chờ hoàn thiện và review.
- `npm run lint`, `npm run typecheck`, `npm run build` PASS. `npm test` 400/400 (4,50 s), `npm run test:requirements` 18/18 (1,571 s). Migration đến 0381 và runtime trên DB synthetic 1101. `python scripts/m08_workspace_integration.py` 8/8 (89,047 s), `python scripts/m08_reveal_integration.py` 3/3 (23,631 s), `python scripts/integration_db.py -k test_m05_sealed_capsule -k test_m05_cross_module` 2/2 (57,452 s).
- Lượt đầu E2E M08 6 đạt và 2 lỗi (33,9 s) do hai thẻ summary. Đã chọn đúng nhãn quyền và bổ sung kiểm tra sau Reveal. `python scripts/m08_browser_tests.py` trên DB mới 8/8 (26,0 s). Playwright M05 contracts và capsule cùng lệnh 11.01 đạt 4/4 (24,1 s). Mỗi bộ chạy cả desktop và mobile, 0 lỗi và 0 bỏ qua. Chưa chạy Quality cho 11.03. Tiếp theo là vòng đời thư và giờ địa phương.

- Khi nối lại phiên, một lượt kiểm tra lặp gặp EADDRINUSE ở cổng 3103 đang phục vụ M05. Chạy lại độc lập trên DB mới đạt 8/8 (23,1 s).

## 11.04 · Hộp thư và giao theo lịch

Source `741550e3c953adfe5d81ff4348c0abe40c591c68` · Kiểm tra diff và audit_repository không có phát hiện. Đã push fast-forward và xác minh HEAD trùng origin/master.

- OS-3J6RZ6, D07–09, SM-08–10, UC-06–09, AC-16–30, QA-04–06. 0382–83 kiểm tra phiên bản khi hẹn, giới hạn quyền runtime, liên kết đính chính theo ID, lọc theo quyền M05 và giữ trạng thái lưu trữ/đã mở riêng. Không trả body cho người nhận qua danh sách. Thông báo chỉ chứa lời nhắn chung và đường dẫn cần kiểm tra quyền khi mở. Múi giờ dùng lại calendar-time của M05. Xem B1–3, E, W và T trong ma trận.
- `npm run lint`, `npm run typecheck` PASS. `npm run test:requirements` 18/18 (2,185 s). `npm test -- delivery-time` 3/3 (0,228 s). Một lượt unit khi chạy đồng thời có 402 đạt, một ca HEIC vượt 5 s. Giữ nguyên giới hạn và fixture. `npm test -- validate-image.test.ts` 5/5 (2,34 s), sau đó `npm test` 403/403 (6,43 s).
- Migration + provision DB synthetic 1101 đến 0383 PASS. `python scripts/m08_workspace_integration.py` 10/10 (121,894 s) trên 0382. Sau khi đổi đường dẫn thông báo, cùng lệnh thêm `-k test_b_ -k test_e_` 4/4 (47,524 s) trên 0383. Có thử giao thư cùng giờ hai chiều, worker offline, lỗi khi ghi trạng thái người nhận và mở lại sau thu quyền. `python scripts/m08_reveal_integration.py` 3/3 (20,650 s), `python scripts/integration_db.py -k test_m05_sealed_capsule -k test_m05_cross_module` 2/2 (72,705 s).
- `npm run build` PASS. `python scripts/m08_browser_tests.py` ban đầu đạt 8/8 (36,5 s). Sau khi bổ sung đường dẫn trực tiếp và lọc thư chưa đọc, một lượt trên build cũ đạt 6/8 (6 phút). Thư vừa mở bị lọc khỏi danh sách, cả hai thiết bị hết thời gian chờ. Đã chuyển sang mục Đã nhận khi mở, xác minh nội dung vẫn hiện trước khi lưu trữ. Build lại và chạy đủ desktop 4, mobile 4, **8/8** (36,4 s), 0 lỗi hoặc bỏ qua. Kiểm tra chặn URL trước giờ và mở đúng phiên bản sau giao.
- Reviewer Codex tự kiểm. Chưa có CI trên 11.04. Chưa đóng 9 task và REV-0084–0089. Tiếp theo kiểm tra chỉnh sửa lịch và tệp đính kèm M02 trước khi hoàn thiện Surprise.

## 11.05 · Hẹn lại thư và tệp đính kèm

Source `5e809b662d42cc2c3ff64cd915effa86c543578b` · Kiểm tra diff và audit_repository không có phát hiện. Đã push fast-forward và xác minh HEAD trùng origin/master.

- OS-3J6RZ6, SM-09–10, UC-06–09. 0384 chuyển thư còn hạn về nháp khi tác giả xác nhận. Khóa dòng, tăng version, vô hiệu job cũ, yêu cầu xác nhận lại khi gửi. Hỗ trợ chữ ký trong nội dung và liên kết M02/Moment. Chỉ trả liên kết cho người nhận sau khi mở và có quyền hiện tại. Không tự chia sẻ nguồn. Xem B4, W và L trong ma trận.
- Migration và provision đến 0384 PASS trên DB 1101. `npm run lint`, `npm run typecheck`, `npm run build` PASS. `npm test -- special-moments couple-calendar` 95/95 (4,98 s), `npm run test:requirements` 18/18 (1,470 s). `python scripts/m08_workspace_integration.py -k test_b_ -k test_e_ -k test_a_linked -k test_z_` 7/7 (95,813 s). `python scripts/m08_browser_tests.py` 8/8 (37,2 s), DB mới, desktop 4, mobile 4. Lượt cuối 0 lỗi và 0 bỏ qua.
- Codex tự kiểm, chờ review độc lập. 9 task và REV-0084–0089 mở. #794 chỉ kiểm 11.01. Tiếp theo Surprise, lịch Reveal và thông báo.

## 11.06 · Chuẩn bị, tiết lộ và lưu trữ Surprise

Source `dbd39ddcf0e2f4e2c06422e171c616d3c6635fbb` · Kiểm tra diff và audit_repository không có phát hiện. Đã push fast-forward và xác minh HEAD trùng origin/master. [Quality #795](https://github.com/MinhQuun/OurSpace/actions/runs/52202623638) workflow_dispatch qua ego-browser, attempt 1, head_sha trùng source. PASS application 161427741383 (gồm E2E Calendar và M08 desktop/mobile), postgres 161427741167 (full integration và M08), verify 161438498806.

- D10–11, SM-11–12, OS-AZA7YD và OS-03C1EG. 0385–88 tách ghi chú riêng khỏi nội dung trao, quản lý lịch theo version, giao dịch và outbox cho cả worker và request. Kiểm tra lại quyền khi đọc, hủy, đến hạn và trước khi thông báo. Chỉ người nhận chọn đánh dấu đã xem. R2 đã thử hai worker và một phiên hủy, retry, thu quyền, đếm và đọc thông báo M10. L có ảnh thật từ fixture M02, thư và Capsule, không xóa dây chuyền. z thử đồng hồ sau 31 ngày, Reconnect không tự gửi.
- `npm run lint`, `npm run typecheck`, `npm run build` PASS. `npm test -- --maxWorkers=4` 403/403 (11,76 s), `npm run test:requirements` 18/18 (1,225 s). `python scripts/m08_reveal_integration.py` 4/4 (34,657 s), `python scripts/m08_workspace_integration.py` 11/11 (146,958 s) tại 0387. Đã nâng cấp 1101 đến 0388 và provision runtime. `python scripts/integration_db.py -k test_m05_sealed_capsule -k test_m05_cross_module` 2/2 (58,632 s).
- Sau khi thêm liên kết riêng 0388, `python scripts/m08_browser_tests.py` DB mới 8/8 (42,0 s), mỗi thiết bị 4 ca. Các lượt cuối 0 lỗi, 0 bỏ qua. Quality #795 đã đạt tại mốc sáu commit source. Codex tự kiểm. 9 task và REV-0084–0089 đang mở, còn kiểm tra các kênh gián tiếp và trạng thái Closed/Archived. Tiếp theo Capsule Draft, Seal và Unlock.

## 11.07 · Soạn và niêm phong hộp thời gian theo phiên bản

Source `e6b4bdaf5e011328aac78e82e0c3d9ecf7240471` · Kiểm tra diff và audit_repository không có phát hiện. Đã push fast-forward và xác minh HEAD trùng origin/master.

- D12–18, AC-M08-46–59, OS-MVDM0F và OS-T77RKF. 0389–0391, CapsulesPanel, SpecialMomentsService và capsule-builder. Lưu nháp thiếu giờ, phân biệt giờ lặp DST, chọn người nhận, mời cộng tác, thêm/sửa/bỏ mục, tìm ảnh hoặc video từ M02 theo ACL, khóa bản nháp khi ghi, chỉ chấp nhận chữ ký trên đúng phiên bản. C2 kiểm tra hai phiên sửa đồng thời Seal. C3 xác minh A ký v5, B thêm ảnh lên v6, thiếu tệp không ghi snapshot, thử lại với WebM đọc được, khóa nội dung và thu hồi quyền nguồn.
- Đã sửa cảnh báo lint về hàm cũ không dùng. Lượt E2E M08 đầu 4 đạt, 4 lỗi (44,7 s). Đã giới hạn vùng chọn thông báo lỗi vào nội dung chính và tái hiện lỗi PostgreSQL ở biểu thức kiểm tra liên kết. 0391 tách giới hạn 500 ký tự thành kiểm tra độ dài. Sau khi sửa lỗi cú pháp lúc tạo migration, nâng cấp DB synthetic 1101 và provision runtime thành công.
- `npm run lint`, `npm run typecheck`, `npm run build` PASS. `npm test -- --maxWorkers=4` 403/403 (15,13 s), `npm run test:requirements` 18/18 (1,914 s). `python scripts/m08_reveal_integration.py` 4/4 (38,195 s, tại 0390). `python scripts/m08_workspace_integration.py` 12/12 (174,866 s tại 0390 và 180,104 s tại 0391).
- `python scripts/m08_browser_tests.py` 8/8 (52,5 s) DB mới tại 0391, mỗi thiết bị 4 ca. `npx playwright test --config playwright.media.config.ts e2e/couple-calendar/contracts.spec.ts e2e/couple-calendar/capsule.spec.ts --project=desktop --project=mobile` 4/4 (32,2 s, DB 1101). Các lượt cuối 0 lỗi, 0 bỏ qua.
- Codex tự kiểm. Chưa có review độc lập. Quality #795 chỉ kiểm tra 11.06. 9 task và REV-0084–0089 còn mở. Tiếp theo hoàn thiện thứ tự mục, bìa, xem trước và đối chiếu phiên bản trước khi ký, sau đó xử lý lịch mở, thông báo và trạng thái từng người.

## 11.08 · Bìa, thứ tự và kiểm tra bản nháp trước khi ký

Source `687f7a0866c13b9742a5e3e8ca1f36ed88c3ac6a` · Kiểm tra diff và audit_repository không có phát hiện. Đã push fast-forward và xác minh HEAD trùng origin/master.

- OS-MVDM0F · D12, D16, SM-14–15, UC-13–15, AC-57–59. 0392–93 và CapsulesPanel. Ba mẫu bìa độc lập với ảnh riêng. Đổi thứ tự hai mục trong giao dịch, bìa vào snapshot trước khi tính SHA-256. Ready được đánh giá lại khi xem trước và ký, dựa trên phiên bản đã lưu, quyền, hạn, người nhận và từng nguồn. Giao diện hiển thị nội dung theo thứ tự, giờ địa phương và UTC trước khi ký.
- Nâng cấp 1101 và cấp quyền runtime tại 0393. `python scripts/m08_workspace_integration.py -k test_c_` 3/3 (36,378 s). `python scripts/integration_db.py -k test_m05_sealed_capsule -k test_m05_cross_module` 2/2 (63,319 s).
- `python scripts/m08_browser_tests.py` lần đầu 6 đạt, 2 lỗi (1,3 phút) do thao tác đọc trước khi ký dùng giới hạn ghi của lịch. Đã chuyển sang GET không cache, giữ nguyên giới hạn và kiểm tra Restore. Lần cuối DB mới 8/8 (45,2 s), desktop và mobile mỗi loại 4. `npm run lint`, `npm run typecheck`, `npm run build` PASS, `npm test -- --maxWorkers=4` 403/403 (13,86 s). Lượt cuối 0 lỗi, 0 bỏ qua.
- Codex tự kiểm, chờ review độc lập. 9 task và REV-0084–0089 còn mở. Quality #795 chỉ bao gồm đến 11.06. Tiếp theo đưa lịch Capsule vào outbox, triển khai thông báo M10 và xác minh hủy, thu hồi, D35.

## 11.09 · Lịch mở và thông báo Capsule theo từng người nhận

Source `d80b3edb97f4beb59171f7b962769da35c38e846` · Kiểm tra diff và audit_repository không có phát hiện. Đã push fast-forward và xác minh HEAD trùng origin/master.

- OS-T77RKF, OS-03C1EG · D19–24, AC-50,60–64,73, QA-13–14, SM-18. 0394–95 tạo `capsule.due` trong giao dịch Seal. Worker kiểm tra Space, phiên bản, quyền, trạng thái mở, tùy chọn nhận tin. M10 kiểm tra lại khi đọc và đếm. Lỗi thông báo không ngăn người nhận mở đúng hạn. Không cấp thêm quyền đọc nguồn. Sau Reconnect, chỉ ghi lại lịch khi đủ đồng thuận cho chính hộp đó.
- DB 1101 nâng cấp 0395. `python scripts/m08_workspace_integration.py -k test_f_ -k test_z_` 2/2 (50,056 s), lỗi ghi lịch rollback toàn bộ Seal, thử lỗi ghi thông báo rồi hai worker, Cancel/Open và revoke/Open. `-k test_g_capsule` 1/1 (10,931 s), −1 µs, đúng giờ, +1 µs, Frozen, 30 ngày, Archived và Closed. `python scripts/m08_workspace_integration.py` 14/14 (201,549 s) trên DB mới, chạy trước khi thêm riêng ca G.
- `python scripts/m08_reveal_integration.py` 4/4 (37,552 s). `python scripts/integration_db.py -k test_notification_list_and_count_hide_unreadable_sources -k test_m05_sealed_capsule -k test_m05_cross_module` 3/3 (75,035 s). `npm run lint`, `npm run typecheck`, `npm run build` PASS. `npm test -- --maxWorkers=4` 403/403 (16,36 s).
- `python scripts/m08_browser_tests.py` 8/8 (56,5 s, DB mới). Mở từ thông báo M10 chưa ghi nhận Opened. `npx playwright test --config playwright.media.config.ts e2e/couple-calendar/contracts.spec.ts e2e/couple-calendar/capsule.spec.ts --project=desktop --project=mobile` 4/4 (32,1 s). Hai loại thiết bị, 0 lỗi và 0 bỏ qua.
- Codex tự kiểm, chưa có review độc lập. 9 task và REV-0084–0089 còn mở. Quality #795 cho 11.06. Tiếp theo kiểm tra tệp khi mở, Countdown, quyền hủy trên Space mới và lưu trữ riêng.

## 11.10 · Kiểm tra tệp khi mở và thử lại an toàn

Source `eda1acf2296db53a11d97db590dfa360b501d44c` · Kiểm tra diff và audit_repository không có phát hiện. Đã push fast-forward và xác minh HEAD trùng origin/master.

- OS-T77RKF · D23, AC-60–63, SM-17, QA-20. Migration 0396 tách prepare và open, kiểm tra quyền, giờ máy chủ, dữ liệu Storage và quyền nguồn ở mỗi bước. Giao diện chỉ xác nhận sau khi đã nhận dữ liệu, xóa nội dung khi ẩn tab và kiểm tra lại khi quay về. M05 vẫn hỗ trợ lệnh mở trực tiếp có xác nhận. Mất phản hồi sau khi máy chủ đã xác nhận mở vẫn giữ Opened.
- DB 1101 nâng cấp 0396. `python scripts/m08_workspace_integration.py` 15/15 (138,572 s), `python scripts/m08_reveal_integration.py` 4/4 (32,770 s). `python scripts/integration_db.py -k test_notification_list_and_count_hide_unreadable_sources -k test_m05_sealed_capsule -k test_m05_cross_module -k test_m06_board_acl_evidence_and_reveal` 4/4 (77,544 s).
- `npm run lint`, `npm run typecheck`, `npm run build` PASS. `npm test -- --maxWorkers=4` 403/403 (10,50 s), `npm run test:requirements` 18/18 (1,112 s). `python scripts/m08_browser_tests.py` DB mới 8/8 (41,7 s). Playwright M05 như 11.09 đạt 4/4 (27,2 s), cả desktop và mobile. Không lỗi hoặc bỏ qua.
- Codex tự kiểm. Còn review độc lập, 9 task và REV-0084–0089. Quality #795 cho 11.06. Tiếp theo làm Gallery, Countdown, lưu trữ riêng và xác nhận hủy theo Space.

## 11.11 · Hộp đã nhận, đếm ngược và lưu trữ cá nhân

Source `b5966532922948f937e59f6c52961e9046d5f1d4` · Kiểm tra diff và audit_repository không có phát hiện. Đã push fast-forward và xác minh HEAD trùng origin/master.

- OS-T77RKF #1 · D15, D22–23, SM-13,16–17, AC-53–55,62,65, QA-11,13. Gallery lọc theo vai trò và trạng thái riêng. Countdown do tác giả chọn chỉ trả trạng thái, thời điểm mở và số giây. Chuyển đồng hồ thiết bị đến năm 2100 vẫn không có liên kết mở. Lưu trữ không xóa hộp, không tác động người kia và không làm thay đổi phiên bản Seal.
- DB 1101 nâng cấp 0397–98. Lần đầu H lỗi với tài khoản ngoài cặp (7,866 s), bổ sung kiểm tra người nhận trước khi khóa để thống nhất lỗi. Lượt 16 ca đầu 15 đạt, 1 lỗi do số giây thay đổi (138,895 s). Cố định giờ DB thử nghiệm, giữ phép so sánh đầy đủ. `python scripts/m08_workspace_integration.py -k test_h_inbox` 1/1 (14,116 s), toàn bộ script 16/16 (144,183 s). `python scripts/m08_reveal_integration.py` 4/4 (26,033 s). Lệnh integration_db như 11.10 đạt 4/4 (88,901 s).
- Build phát hiện biến trùng trong E2E. Sau sửa, `npm run lint`, `npm run typecheck`, `npm run build` PASS. `npm test -- --maxWorkers=4` 403/403 (9,50 s), `npm run test:requirements` 18/18 (1,338 s). `python scripts/m08_browser_tests.py` DB mới 8/8 (44,9 s), Playwright M05 như 11.09 đạt 4/4 (27,1 s), desktop và mobile. Lượt cuối không lỗi, không bỏ qua.
- Codex tự kiểm, còn review độc lập, 9 task và REV-0084–0089. Quality #795 cho 11.06. Tiếp theo ràng buộc phiếu hủy với Space và phiên bản đã niêm phong.

## 11.12 · Hủy hộp chung theo đồng thuận hiện hành

Source `58591384a430fe607bb018b17fdc31035f5abbd3` · Kiểm tra diff và audit_repository không có phát hiện. Đã push fast-forward và xác minh HEAD trùng origin/master.

- OS-T77RKF, OS-03C1EG · D19, AC-64, UC-20. Migration 0399–0400. Tác giả có thể đề nghị hủy hoặc rút đề nghị. Đồng tác giả đã ký đúng bản niêm phong có thể từ chối hoặc đồng ý. Kiểm tra mã đề nghị, phiên bản và Space ngay trong giao dịch. Không chấp nhận phiếu cũ sau Reconnect. Khi thiếu đồng thuận, giữ hộp và lịch. OP-02 chưa có ngoại lệ.
- Nâng cấp DB 1101 và thử migration mới. `python scripts/m08_workspace_integration.py -k test_z_` 1/1 (24,473 s), cả script 16/16 (171,875 s). `python scripts/m08_reveal_integration.py` 4/4 (31,020 s). integration_db như 11.10 đạt 4/4 (96,106 s). Playwright M05 như 11.09 đạt 4/4 (30,4 s).
- `npm run lint`, `npm run typecheck`, `npm run build` PASS. `npm test -- --maxWorkers=4` 403/403 (10,34 s), `npm run test:requirements` 18/18 (1,423 s). Lượt `python scripts/m08_browser_tests.py` ban đầu đạt 8/8 (42,8 s) nhưng thiếu spec mới do testMatch liệt kê tên cũ. Đổi bộ lọc Playwright cho cả hai thiết bị, `--list` nhận 10 ca từ 5 tệp. Chạy lại trên DB mới đạt 10/10 (43,2 s), 5 desktop, 5 mobile, không lỗi hoặc bỏ qua.
- Codex tự kiểm, chờ review độc lập. Còn 9 task và REV-0084–0089. Quality #795 chỉ đến 11.06. [Quality #796](https://github.com/MinhQuun/OurSpace/actions/runs/52408595599) PASS · attempt 1, head_sha `58591384a430fe607bb018b17fdc31035f5abbd3`, application 20 phút 07 giây, postgres 25 phút 54 giây gồm test:db và M08, verify 3 giây. Mốc tiếp theo là quyền xuất tệp và lịch sử.

## 11.13 · Kiểm quyền bản xuất khi tải và lịch sử cá nhân

Source `07fa17ae31af405b3ef2506d755d5fa53329df7d` · Kiểm tra diff và audit_repository không có phát hiện. Đã push fast-forward và xác minh HEAD trùng origin/master.

- OS-JE9PG5 · D28, AC-78,82, UC-21, QA-16, SM-20. 0401 kiểm quyền khi tạo và khi giao, chỉ lưu định danh và dấu kiểm tra từng mục. Bản cũ bị từ chối nếu quyền hoặc dữ liệu thay đổi, không tự thêm mục mới. Hộp chỉ xuất cho người nhận đã mở. JSON gồm văn bản, liên kết và loại tệp còn quyền, không chứa bản sao nhị phân, tên tệp, vị trí Storage hay URL ký. Lịch sử cá nhân chỉ trả loại thao tác và thời điểm.
- DB 1101 nâng cấp 0401. `python scripts/m08_workspace_integration.py -k test_d_trash` 1/1 (12,717 s). `python scripts/m08_reveal_integration.py` 4/4 (31,259 s). `npm run lint`, `npm run typecheck`, `npm run build` PASS. `npm test -- --maxWorkers=4` 403/403 (9,76 s), `npm run test:requirements` 18/18 (1,348 s). `python scripts/m08_browser_tests.py` DB mới 10/10 (48,4 s), gồm tải JSON thật desktop và mobile, bản trước và sau Open, ảnh bị thu quyền. `python scripts/m08_workspace_integration.py` 16/16 (157,103 s). Lượt cuối không lỗi, không bỏ qua.
- Codex tự kiểm, chờ review độc lập. Quality #796 đang chạy cho 11.12, không bao gồm thay đổi này. Ghi nhận REV-0090 khi kiểm tra riêng Thùng rác M10, hai giao dịch DB thử nghiệm đều rollback. Còn 9 task, REV-0084–0090. Tiếp theo sửa và kiểm tra đường khôi phục chung M08/M10.

## 11.14 · Đồng bộ khôi phục và thời hạn Thùng rác M08/M10

Source `c5dd3ab4204300189cbce779613f5f4f8340fdde` · Kiểm tra diff và audit_repository không có phát hiện. Đã push fast-forward và xác minh HEAD trùng origin/master.

- OS-JE9PG5 · D27, AC-79–81, UC-20, QA-20. 0402 đồng bộ trạng thái nguồn và Thùng rác tại cả M10, M08. Ngăn purge sớm và purge sau khi khôi phục. Chỉ đưa hộp đã niêm phong vào thùng rác khi đã hủy và không có đồng tác giả. Khôi phục không xóa trạng thái hủy hay kích hoạt lại lịch. OP-01 và OP-02 chưa cho phép ngoại lệ.
- Nâng cấp DB 1101 và thử lại hai giao dịch tự hoàn tác của REV-0090. `python scripts/m08_workspace_integration.py -k test_i_center` 1/1 (9,473 s), toàn bộ script 17/17 (175,887 s), hai phiên M08/M10 và đồng hồ DB sau hạn. `python scripts/m08_reveal_integration.py` 4/4 (32,269 s). `python scripts/integration_db.py -k test_m07_export_scope_revocation_trash_and_restore -k test_m05_event_trash_restore -k test_m05_sealed_capsule -k test_m02_media_trash_source_lifecycle` 4/4 (63,305 s).
- `npm run lint`, `npm run typecheck`, `npm run build` PASS. `npm test -- --maxWorkers=4` 403/403 (9,32 s), `npm run test:requirements` 18/18 (1,239 s). `python scripts/m08_browser_tests.py` lần đầu 8 đạt, 2 lỗi (1,3 phút) do vượt hạn mức ghi ở W sau khi thêm Restore lần hai. Giữ nguyên W và giới hạn, tách ca mất phản hồi sang recovery.spec.ts với cặp synthetic riêng. Lượt cuối DB mới 12/12 (50,4 s), Playwright M05 như 11.09 đạt 4/4 (25,7 s), trên desktop và mobile. Không lỗi hoặc bỏ qua.
- Codex tự kiểm. Chờ review độc lập, 9 task và REV-0084–0090 còn mở. Quality #796 đang chạy cho 11.12, bước Calendar và M08 đã đạt trên SHA đó. Tiếp theo làm rõ phạm vi khôi phục trong ứng dụng và kiểm tra phục hồi hệ thống.

## 11.15 · Khôi phục đúng phạm vi và báo kết quả thực tế

Source `b552a25b468d1c727ca189e3ae79b05394c22c56` · Kiểm tra diff và audit_repository không có phát hiện. Đã push fast-forward và xác minh HEAD trùng origin/master.

- OS-JE9PG5 · D28, AC-83,85, EX-47, QA-15,20. 0403 giới hạn bản sao lưu trong ứng dụng theo chủ sở hữu và phạm vi được chọn, bỏ mục đã xóa. Lưu tham chiếu và trạng thái đối chiếu, không thêm bản nội dung, tệp hay grant. Không suy diễn phạm vi chia sẻ của v1. Chưa thay đổi chính sách lưu bản cũ. Khôi phục mục còn hạn theo trạng thái hiện hành, không tua ngược nội dung, quyền hay lịch. Báo số thực tế, lệnh đã xử lý và trường hợp không có mục phù hợp.
- Nâng DB 1101 lên 0403. `python scripts/m08_workspace_integration.py -k test_d_trash` 1/1 (13,280 s). `-k test_j_backup` ban đầu lỗi do đối chiếu với nháp v3 (9,477 s). Trigger guard_time_capsule_snapshot tăng phiên bản khi Seal. Kiểm tra v4 và so sánh trực tiếp với dữ liệu gốc, 1/1 (11,903 s), bổ sung v1 và hết hạn, 1/1 (13,052 s). `python scripts/m08_reveal_integration.py` 4/4 (29,144 s).
- `npm run lint`, `npm run typecheck`, `npm run build` PASS. `npm test -- --maxWorkers=4` 403/403 (9,77 s), `npm run test:requirements` 18/18 (1,227 s). `python scripts/m08_browser_tests.py` DB mới 12/12 (52,5 s) gồm mất phản hồi khi Restore và thử lại. Playwright M05 như 11.09 đạt 4/4 (27,6 s) desktop và mobile. `python scripts/m08_workspace_integration.py` 18/18 (162,126 s) trước hai kiểm tra bổ sung chạy riêng ở K. Lượt cuối không lỗi hoặc bỏ qua.
- Codex tự kiểm, chờ review độc lập. Còn 9 task và REV-0084–0090. Quality #796 cho 11.12 còn chờ kết quả chung. Tiếp theo diễn tập phục hồi hệ thống từ gói PostgreSQL và tệp private.

## 11.16 · Phục hồi PostgreSQL và kho tệp riêng sau sự cố

Source `ea0b45edd9800f8620f7a8f436e67a7f18582274` · Kiểm tra diff và audit_repository không có phát hiện. Đã push fast-forward và xác minh HEAD trùng origin/master.

- OS-JE9PG5 · D28, AC-81,83, QA-15, §11.2. Tách phần cô lập dùng chung với diễn tập M01. M08 dùng hai DB mới và bucket riêng, giữ khóa và gói trong bộ nhớ, thử gói hỏng, gỡ nguồn, phục hồi đích chưa tồn tại, chặn ghi đè. Đối chiếu SHA-256 từng bảng và tệp, lịch sử migration, trạng thái trước và sau khôi phục. Không kết luận về thời hạn lưu, RPO/RTO sản xuất hay E2EE.
- `npm run test:recovery:artifact` 5/5 (95,523 ms). `npm run test:m08:recovery` lần đầu lỗi truy vấn trường status do hàm hộp thư trả JSON. Dùng toán tử JSON đúng hợp đồng, lượt mới PASS 6,336 s, 183 bảng, 404 migration, 2 tệp, 7 Capsule và 3 thư. Xác nhận A lưu trữ, B chưa mở, chặn sớm, đúng hạn, ngắt kết nối, thu quyền nguồn, hủy, không tạo lại quyền hay phát lại worker. Thêm bước này vào Quality sau M01.
- `npm run lint` lần đầu lỗi một import thừa sau khi tách hàm M01. Đã bỏ import. `npm run typecheck` PASS, `npm test -- --maxWorkers=4` 403/403 (9,51 s), `npm run test:requirements` 18/18 (1,226 s), `python scripts/m08_reveal_integration.py` 4/4 (30,172 s). `python scripts/m08_workspace_integration.py` 18/18 (168,985 s).
- Lượt cuối lint, `npm run build` PASS. `npm run test:m01:recovery` 183 bảng, 404 migration, 8 tệp, E2E 2/2 (6,7 s). `python scripts/m08_browser_tests.py` 12/12 (45,9 s) trên DB mới, Playwright M05 như 11.09 đạt 4/4 (24,4 s), desktop và mobile. Không lỗi hoặc bỏ qua.
- Codex tự kiểm, chờ review độc lập. Còn 9 task và REV-0084–0090. Quality #796 đã PASS cho 11.12. [Quality #797](https://github.com/MinhQuun/OurSpace/actions/runs/52412650621) · attempt 1, head_sha trùng source 11.16, PASS cả 3 job (application 21m 08s, postgres 35m 16s, verify 2s). Tiếp theo QA-19, xử lý riêng yêu cầu xóa cá nhân.

## 11.17 · Quyền với tệp bị xóa và yêu cầu xem xét dữ liệu cá nhân

Source `15fe44cc3f2709fdf7ca633bee7534b8aa105e59` · Kiểm tra diff và audit_repository không có phát hiện. Đã push fast-forward và xác minh HEAD trùng origin/master.

- OS-JE9PG5 · DEC-01.A2–A5, BR-44, AC-70, EX-36, QA-19. 0404, API deletion-requests, tab Yêu cầu xóa. Phạm vi dữ liệu cá nhân hoặc một ảnh/video thuộc chủ sở hữu, bao gồm xem xét bản sao và bản đã niêm phong. Không truy vấn ngược liên kết Capsule, không lưu lý do dạng văn bản hoặc tên tệp trong phiếu. Chỉ chủ yêu cầu xem trạng thái. Chặn chuyển trạng thái sai, không cấp quyền phê duyệt hay purge cho runtime. OP-01 và OP-02 chưa chốt, chưa có quy trình vận hành phê duyệt và xóa mọi bản sao.
- DB 1101 nâng cấp 0404. `python scripts/m08_workspace_integration.py -k test_k_private` 1/1 (7,788 s), `python scripts/m08_reveal_integration.py` 4/4 (32,729 s). `python scripts/integration_db.py -k test_m05_cross_module_contracts -k test_m02_media_trash_source_lifecycle` 2/2 (31,492 s). `npm run test:m08:recovery` đạt 184 bảng, 405 migration, 2 tệp, 7 hộp, 3 thư (10,551 s).
- `npm run lint`, `npm run typecheck`, `npm run build` PASS. `npm test -- --maxWorkers=4` 403/403 (10,85 s), `npm run test:requirements` 18/18 (1,511 s). `python scripts/m08_workspace_integration.py` 19/19 (184,814 s). `python scripts/m08_browser_tests.py` 12/12 (53,2 s), M05 Playwright như 11.09 đạt 4/4 (27,4 s) desktop và mobile. Không lỗi hoặc bỏ qua.
- Codex tự kiểm, chờ review độc lập. Còn 9 task, REV-0084–0090. Quality #797 đã PASS cho 11.16. Tiếp theo OS-03C1EG, điều kiện truy cập nguồn M08 của M09 theo DEC-02.A4.

## 11.18 · Cổng tương tác M09 theo nguồn và trạng thái mở M08

Source `66b85061589f21069450233d349e5ecc9164839e` · Kiểm tra diff và audit_repository không có phát hiện. Đã push fast-forward và xác minh HEAD trùng origin/master.

- OS-03C1EG · G7, BR-78, AC-72, DEC-02.A4. 0405 thêm `app_internal.m08_interaction_source_visible(phiên, đích)` chỉ trả boolean theo phiên hiện hành, không tạo comment/reaction, thông báo, grant hay audit. Capsule chỉ hiện cho người thực sự đã Opened qua `available_time_capsules`, còn đủ quyền nguồn/media theo `m08_open_plan`, chưa hủy/thu hồi và đang Allowed theo D35; thư chỉ cho người nhận khi đã Delivered trong Space active; Surprise chỉ cho người nhận khi đã Revealed; Moment/Milestone chỉ khi còn grant trong Space active và state published. M09 chưa có runtime nên tích hợp end-to-end vẫn `BLOCKED_BY_DEPENDENCY`; không tạo tính năng Stage 12.
- DB 1101 xác nhận migration 0405 và quyền execute cho `ourspace_runtime`. `python scripts/m08_workspace_integration.py -k test_l_source -k test_d_trash -k test_f_capsule -k test_h_inbox -k test_j_backup -k test_z_ -k test_g_capsule` 7/7 (112,382 s), gồm L trước/sau giao, thu quyền, outsider, D35 và capsule từng người mở. `python scripts/m08_reveal_integration.py` 4/4 (41,996 s). `python scripts/integration_db.py -k test_m05_sealed_capsule -k test_m05_cross_module -k test_m02_media_trash_source_lifecycle -k test_notification_list_and_count_hide_unreadable_sources` 4/4 (86,590 s). `npm run test:m08:recovery` PASS 184 bảng, 406 migration, 2 tệp, 7 Capsule và 3 thư (14,457 s, tổng 16,3 s).
- `npm run lint`, `npm run typecheck`, `npm run build` PASS. `npm test -- --maxWorkers=4` 403/403 (12,33 s), `npm run test:requirements` 18/18 (1,452 s). `python scripts/m08_browser_tests.py` DB mới 12/12 (1,1 phút), snapshot kiểm tra `m08_interaction_source_visible` trước/sau mở, sau thu hồi ảnh và sau khi xóa/khôi phục nguồn; Playwright M05 4/4 (31,2 s) trên desktop và mobile. Không lỗi hoặc bỏ qua.
- Codex tự kiểm, chờ review độc lập. Còn 9 task, REV-0084–0090. Quality #797 PASS cho 11.16; chưa có Quality cho 11.17–11.18. Còn thiếu M09 runtime/comment, review độc lập, QA đầy đủ và Quality cuối Stage 11.

## 11.19 · Khép kín ma trận P0, kênh gián tiếp và nghiệm thu độc lập

Source/test `33fbf17cf6dcf53887a021344e45337817500c94` · 5 tệp (`scripts/m08_workspace_integration.py`, `e2e/special-moments/stories.spec.ts`, `e2e/special-moments/reveal.spec.ts`, `e2e/special-moments/workspace.spec.ts`, `Docs/BuildReports/Stage-11-Special-Moments.md`). Không đổi code production hay migration. Quét secrets diff sạch, `git diff --check` sạch. Đã push fast-forward và xác minh `git rev-parse HEAD` trùng `git ls-remote --heads origin master`.

- Bổ sung kiểm thử trực tiếp cho các mục còn `OPEN`/`PARTIAL`: `AC-M08-02`/`EX-M08-01` (title rỗng/toàn khoảng trắng bị chặn 400 ở API và `22023` ở SQL), `BR-M08-04`/`BR-M08-13` (tạo Moment quá khứ 2 năm không tự tạo bản ghi M01/M03/M04/M05/M07), `AC-M08-68`/`BR-M08-15`/`BR-M08-76` (hoàn tất Trip M04 không tự tạo Moment/Milestone/Letter), `BR-M08-62`/`BR-M08-74`/`BR-M08-80` (chia sẻ Moment không cấp grant nguồn, gắn lặp link không trùng), `BR-M08-73` (schema `special_moments` không có cột `recurrence`/`rrule`), `BR-M08-79`/`EX-M08-10`/`EX-M08-49` (Trash Diary liên kết giữ nguyên Moment và che metadata), `UC-M08-22`/`EX-M08-04` (xung đột phiên bản 409 khi A/B cùng sửa Moment Shared — sửa 1 kỳ vọng alert trong `stories.spec.ts` khớp thông báo thực tế `"Dữ liệu đã thay đổi"` và thêm `page.reload()` trước khi thu hồi quyền vì tab cũ giữ version cũ đúng thiết kế), `D17`/`AC-M08-52`/`EX-M08-34`/`BR-M08-63` (creator/collaborator `read_my_capsule` trả `items: []` và bị chặn mở trước giờ), `BR-M08-46`/`EX-M08-50` (lỗi 503 khi tải `CapsuleDetailView` fail-closed, thử lại thành công sau khi hết lỗi), và `AC-M08-32`/`AC-M08-35`/`BR-M08-47`/`BR-M08-60` (kênh gián tiếp `/`, `/special-moments`, `/account/notifications`, `/api/notifications/list`, `/api/notifications/count`, `/api/special-moments/export?history=1`, `/api/special-moments/moments?search=...` không rò rỉ Secret Surprise và nguồn M06/M07).

## Gate cuối & Nghiệm thu Stage 11

| Cổng trên `33fbf17cf6dcf53887a021344e45337817500c94` | Kết quả | Thời lượng từ log |
|---|---|---|
| `npm run lint` (`eslint . --max-warnings 0`) | PASS | — |
| `npm run typecheck` (`next typegen && tsc --noEmit`) | PASS | — |
| `npm test -- --maxWorkers=4` (Vitest) | **69/69 tệp, 403/403 test, 0 fail, 0 skip** | `9,56 s` |
| `npm run test:requirements` | **18/18, 0 fail, 0 skip** | `0,832 s` |
| `npm run test:recovery:artifact` | **5/5, 0 fail, 0 skip** | `121,6116 ms` |
| `npm run test:m08:recovery` | **PASS** (184 bảng, 406 migration, 2 ảnh, 7 hộp, 3 thư) | `9,427 s` |
| `python scripts/m08_reveal_integration.py` | **4/4, 0 fail, 0 skip** | `25,837 s` |
| `python scripts/m08_workspace_integration.py` | **20/20, 0 fail, 0 skip** | `233,607 s` |
| `python scripts/integration_db.py` (6 ca chọn lọc M02/M05/M06/M07/M10) | **6/6, 0 fail, 0 skip** | `139,936 s` |
| `npm run build` | PASS (`151/151` static pages) | Compile `3,1 s`, TS `5,0 s` |
| `python scripts/m08_browser_tests.py` (DB synthetic mới, desktop + mobile) | **12/12, 0 fail, 0 skip** | `1,1 m` |
| Playwright M05 `contracts.spec.ts` + `capsule.spec.ts` (DB synthetic mới, desktop + mobile) | **4/4, 0 fail, 0 skip** | `31,7 s` |
| `M08 Independent Reviewer` (subagent chỉ đọc `research`) | **`ACCEPT`** (0 `CRITICAL`/`HIGH`/`MEDIUM`; 7 `LOW` không chặn `M08-LOW-01..07`) | — |
| [Quality #798](https://github.com/MinhQuun/OurSpace/actions/runs/52432153019) (attempt 1, `head_sha = 33fbf17cf6dcf53887a021344e45337817500c94`) | **PASS cả 3 job** | Tổng **`29m 51s`** |

- **Chi tiết Quality #798:**
  - [postgres](https://github.com/MinhQuun/OurSpace/actions/runs/52432153019/job/162194138110): **SUCCESS** (`29m 43s`, `15/15` bước gồm toàn bộ `npm run test:db` và 2 script M08).
  - [application](https://github.com/MinhQuun/OurSpace/actions/runs/52432153019/job/162194138526): **SUCCESS** (`20m 32s`, `43/43` bước gồm Vitest 69/69 tệp 403/403, `database` 8/8, `auth` 17/17, `python scripts/audit_repository.py`, `npm audit --omit=dev --audit-level=high`, `npm run build`, `test:m01:recovery`, `test:m08:recovery`, Calendar + Special Moments desktop/mobile E2E). *(Lưu ý: `audit_repository.py` chạy chậm trên Windows do gọi `git cat-file` từng blob nên đã hủy lượt local và xác minh PASS trên Ubuntu runner của Quality #798.)*
  - [verify](https://github.com/MinhQuun/OurSpace/actions/runs/52432153019/job/162207240425): **SUCCESS** (`2s`).
- **Findings:** `REV-0084..0090` = **`VERIFIED_FIXED`**. 7 lưu ý mới mức `LOW` (`M08-LOW-01..07`) không chặn P0 được ghi nhận tại [hồ sơ review 29/12](../ReviewFindings/History/2026-12-29.md).
- **Knowns:** **9/9 task Stage 11 = `done`** (`OS-25VM7V`, `OS-F7B3TM`, `OS-3J6RZ6`, `OS-AZA7YD`, `OS-MVDM0F`, `OS-T77RKF`, `OS-03C1EG`, `OS-JE9PG5`, `OS-BKCN70` — đã dừng timer `OS-BKCN70`).
- **Ranh giới rõ ràng:** M09 comment/reaction runtime end-to-end thuộc **Stage 12** (`BLOCKED_BY_DEPENDENCY`); phía M08 đã hoàn tất và xác minh cổng `app_internal.m08_interaction_source_visible` (`0405`). Không tự cam kết E2EE; `Sealed` là kiểm soát quyền ở tầng ứng dụng và cơ sở dữ liệu.
- **Trạng thái cuối:** **Stage 11 = `DONE`**. Commit tổng kết tài liệu/Knowns `Stage: 11.20` nằm sau SHA source/CI `33fbf17cf6dcf53887a021344e45337817500c94`. Dừng tại Stage 11.

## Quyết định còn cần PO

- OP-01 · POLICY_BLOCKED cho thời hạn xóa, ngoại lệ pháp lý và purge trên backup/derivative (DEC-01.A4, AC-M08-70,81,83, EX-M08-36, QA-M08-19). Thời hạn và ngoại lệ nào áp dụng cho từng loại bản sao? Không tự ấn định hoặc tuyên bố đã xóa toàn bộ.
- OP-02 · POLICY_BLOCKED cho ngoại lệ hủy tác phẩm chung khi một người vắng mặt hoặc phản đối (DEC-01.A5, AC-M08-64,81, UC-M08-20). Ai có thẩm quyền xử lý và cần chứng cứ gì? Giữ Seal, không hủy đơn phương hoặc mở sớm. Yêu cầu xóa dữ liệu cá nhân đi riêng.
