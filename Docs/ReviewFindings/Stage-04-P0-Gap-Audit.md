# Stage 04 · Kiểm kê P0 M02

**Stage 04 · DONE · 04.148** · Source 04.147 đã push và đối chiếu với origin/master tại `6d67fe34ed31efb4d74e4f8399be08deb45d7413`. [Quality #810](https://github.com/MinhQuun/OurSpace/actions/runs/52659498702) lần 1 đạt 9/9 trong 12 phút 04 giây. Ba reviewer chấp nhận implementation M02. Export production vẫn bị chặn.

04.146 · PUSHED `8f6c558bfcc90d8005e16dae2e459a2737ad4154` · HEAD và origin/master trùng. [Quality #809](https://github.com/MinhQuun/OurSpace/actions/runs/52646411414) PASS 9/9 (14m11s).

**Kết quả nghiệm thu**. 8/8 P0, 13/13 ML, 66/66 AC đạt, không có ngoại lệ nghiệp vụ. D01–D20 đã đối chiếu. [Kết quả local và CI](../BuildReports/Stage-04-Media-Library.md) áp dụng cho toàn bộ bảng trên SHA 04.147. Migration 0430 bổ sung kiểm tra thứ tự grant và dependency. Chỉ phần vận hành đã được PO tách riêng. [Nguồn BRD §17–20](../01_OURSPACE_MASTER_SPEC_APPROVED.md) · [Lệnh, môi trường và SHA](../BuildReports/Stage-04-Media-Library.md) · [Nhận xét độc lập](History/2026-12-30.md). Số trong bảng dùng tiền tố P0-M02, AC-M02, D, ML, BR-M02, UC-M02 và EX-M02 tương ứng. Mỗi AC kế thừa đường dẫn, test, bằng chứng quyền và thiết bị của nhóm. D18 loại trừ Smart AI. D04 chỉ nghiệm thu Smart Upload và Recovery.

| P0 | AC | D | ML | BR | UC | EX | Implementation | API, SQL, Knowns, REV | Test và phạm vi quyền | Kết quả M02 |
|---|---|---|---|---|---|---|---|---|---| --- |
| 01 | 01–14,65 | 01,02,03,04,05 | 04 | 013–022,040,043 | 01,02,12 | 01–06,10,18,22,29,31,32,37 | media/uploads, media/videos · upload | media/upload · 0085+ · OS-5ANFKV, OS-B780BE · REV-0028/0032 | media_uploads.py, albums/library, api/media · A upload, B private dedup | PASS |
| 02 | 15–16,28–30,34–40,59–61 | 09,10,11,20 | 01,02,03,07,09,10 | 001,011,012,017,018,022,024,025,038,045 | 10,13,14 | 07,08,11,15,21,30,36,40 | media/service.server.ts, gallery, viewer | media · 0150/0224/0425 · OS-4XM8PY, OS-769EVJ | media_items.py, gallery/*, viewer/* · quyền A/B, bộ lọc và tab cũ | PASS |
| 03 | 17–27,66 | 06,07,16 | 05,06 | 002,003,007,023,039 | 03,07,09 | 12,13,20,23,24,34 | albums, gallery | albums · 0150/0426/0428 · OS-MS4HKY, OS-0Q4FR6 | media_library_albums.py, albums/*, gallery/smart-collection · editor đồng thời, B không thấy ảnh Private | PASS |
| 04 | 31–33 | 08 | 08 | 004,005,027,045 | 05 | 17,35 | viewer/image-editor, media/delivery | media/variants · 0197/0202 · OS-GS7JGX, OS-TMVJX1 | viewer/image-editor, api/media, photobooks_publication.py · version và publication | PASS |
| 05 | 43,45–49 | 02,12 | 11 | 006–011,016,018,040,044 | 06,07 | 09,16,20,24,28,38,39 | media/delivery, albums/sharing | media, permissions · 0224/0425/0430 · OS-3Y2NWV, OS-S6YG2S | albums/sharing, integration/storage.test.ts · B viewer, editor, revoke, URL trực tiếp | PASS |
| 06 | 41–42,44,62 | 17 | 07 | 025–028,031 | 04,13 | 14,35,38 | media/service.server.ts, picker | media/usage · 0197/0201/0202/0427/0429/0430 · OS-6S4805, OS-2Z3Z88 | api/picker, media_items.py, photobooks_diary.py · kiểm quyền hai đầu | PASS |
| 07 | 50–56,63 | 13,14 | 12,13 | 029–035 | 08,11 | 14,19,25–27,33 | media/exports, gallery | media/export, trash · 0161–0173/0183/0190/0193/0424/0427/0428/0430 · OS-XH806W, OS-DXYG05, OS-C08F3R · REV-0001–0015/0017 | media_exports.py, albums/trash-bulk, exports/*, integration/media-export-* · revoke và delivery | PASS |
| 08 | 57–58,64 | 15,19 | 13 | 036,037,041,042 | 15 | 25,26 | storage, scripts/local_recovery_drill.mjs | media/storage · 0085+ · OS-TC9EDQ | storage/dashboard, recovery · tổng theo owner, B bị từ chối | PASS |

Đường dẫn rút gọn từ `src/modules/media-library`, `features/media`, `src/app/api`, `db/migrations`, `scripts/integration_cases` và `e2e/media-library`. Desktop Chrome và Pixel 7 dùng chung spec giao diện. Nhóm http chạy riêng. Chưa kết luận từ số lượng ca kiểm thử.

## Trách nhiệm nguồn và liên kết

M02 giữ original, variant, ACL và ID. M01 Page/Diary dùng tham chiếu (0197/0201/0202/0220), M03 Place và Visit (0335), M04 Trip (0346), M05 Event (0305), M06 Inspiration (0354), M07 receipt (0359/0363/0366). M08 pin bản đã niêm phong (0376), M09 kiểm quyền target (0407/0413), M10 avatar, cover và Home (0418). Không mặc định mọi consumer có hàng media_usage_links. DEC-01 tách quyền bản sao, quyền nguồn và snapshot.

## Phạm vi và kết quả

**Quyết định PO ngày 30/12/2026**. PO phê duyệt bằng văn bản trong phiên nghiệm thu việc tách riêng vận hành production sau khi reviewer độc lập xác nhận chức năng, bảo mật, ACL, integrity và hồi quy M02. Không miễn P0. Không cho phép deploy, billing, cloud, dữ liệu thật hoặc kích hoạt cleanup. Bốn finding giữ FIXED_PENDING_REVIEW ở tiêu chí gốc. Production EXTERNAL_BLOCKED, chưa được xác minh. Cả năm task sau phải đạt trước khi bật export production.

| Finding MEDIUM | Trách nhiệm Stage 15 | Knowns TODO |
|---|---|---|
| REV-0004 | Provision hai bucket private và probe upload, hash, deny, delete tại đích | [OS-4G1B04](../../.knowns/tasks/OS-4G1B04.md) |
| REV-0007 | Worker do host quản lý, restart, health và xoay token | [OS-X1B120](../../.knowns/tasks/OS-X1B120.md) |
| REV-0008 | Đo RSS trên host, giới hạn RAM và concurrency một replica | [OS-VA3EQ0](../../.knowns/tasks/OS-VA3EQ0.md) |
| REV-0015 | Bằng chứng lịch thật, quyền và dọn đúng đối tượng | [OS-0JGV3C](../../.knowns/tasks/OS-0JGV3C.md) |
| REV-0007, REV-0015 | Quan sát, thông báo lỗi và chứng minh retry vận hành | [OS-WHNT83](../../.knowns/tasks/OS-WHNT83.md) |

## D01–D20 và 13 giao diện

| Quyết định | Nội dung | Kiểm tra | Kết quả M02 |
|---|---|---| --- |
| D01 | Ảnh và video | AC01–14,30,34 | PASS |
| D02 | Quyền mặc định | AC13,23–24,38,45 | PASS |
| D03 | Upload hàng loạt | AC02–04 | PASS |
| D04 | Upload tự động | AC04,07,12. Smart Upload và Recovery P0 | PASS phần P0 |
| D05 | Duplicate | AC05,11–13 | PASS |
| D06 | Album | AC17–27 | PASS |
| D07 | Một ảnh nhiều album | AC18–20 | PASS |
| D08 | Chỉnh ảnh | AC31–33 | PASS |
| D09 | Metadata | AC09,28,48,63 | PASS |
| D10 | Search | AC15–16,36–38,44 | PASS |
| D11 | Favorites | AC39–40 | PASS |
| D12 | Chia sẻ | AC43,45–49 | PASS |
| D13 | Delete | AC50–53,62 | PASS |
| D14 | Export | AC54–56,63 | PASS |
| D15 | Storage Dashboard | AC64 | PASS |
| D16 | Quản lý album chung | AC26–27,66 | PASS |
| D17 | Liên kết | AC41–44 và ma trận consumer | PASS |
| D18 | Smart AI Features | P2, ngoài V1.0, không tính PASS | Ngoài P0 |
| D19 | Data Protection | AC57–58 | PASS |
| D20 | Mobile/Desktop | AC06,60–61 | PASS |

| ML | Giao diện | Phạm vi desktop và mobile | Kết quả M02 |
|---|---|---| --- |
| ML-01 | Media Library Home | Gallery chung, gần đây, album và lối vào upload | PASS |
| ML-02 | All Photos | Lưới ảnh, ngày và chọn nhiều qua trang | PASS |
| ML-03 | All Videos | Lọc video, trình phát và fallback | PASS |
| ML-04 | Upload Center | Queue theo file, khôi phục và kiểm tra giới hạn | PASS |
| ML-05 | Albums Library | Danh sách album và bộ sưu tập động | PASS |
| ML-06 | Album Detail | Bìa, membership, quyền, version và thứ tự | PASS |
| ML-07 | Media Viewer | Xem ảnh, zoom, thông tin và điều hướng có ACL | PASS |
| ML-08 | Media Editor | Chỉnh ảnh và lưu phiên bản | PASS |
| ML-09 | Search & Filters | Tìm, lọc và sắp xếp ổn định | PASS |
| ML-10 | Favorites | Favorite từng tài khoản | PASS |
| ML-11 | Shared With Me | Bộ lọc media và album được chia sẻ với tôi, role và quyền tải từng file | PASS |
| ML-12 | Trash | Trash dùng chung với luồng restore của M02 | PASS |
| ML-13 | Storage & Export | Dung lượng theo owner, tạo và theo dõi export | PASS |

## 66 tiêu chí BRD §19

Bảng dùng tên rút gọn của test hoặc fixture. Các đường dẫn giao diện nối thêm `.spec.ts`, test SQL nối `.py`, unit nối `.test.ts`. `gallery/acceptance` kiểm tra A/B với PostgreSQL, phiên riêng và private Storage. `exports/export-jobs` chỉ kiểm tương tác, kết quả xử lý gói dùng `integration/media-export-artifact-live.test.ts`, `media_exports.py` và probe worker. Đối chiếu mã P0 với bảng đầu để tra API, migration, Knowns, reviewer và quyền. OS-S6YG2S bao phủ phần bổ sung 04.146.

| AC | P0 | Test | Hành vi kiểm tra | Kết quả M02 |
|---|---|---|---| --- |
| AC-M02-01 | 01 | api/media, albums/library | Upload riêng tư, đọc lại đúng bytes | PASS |
| AC-M02-02 | 01 | albums/library, gallery/acceptance | Từng item và tổng kết queue | PASS |
| AC-M02-03 | 01 | gallery/acceptance | 18/20 original đọc lại từng byte, 2 lỗi độc lập | PASS |
| AC-M02-04 | 01 | albums/library, upload-retry | Chỉ gửi lại file lỗi | PASS |
| AC-M02-05 | 01 | media_uploads, albums/library | Reuse, giữ riêng, cancel theo hash | PASS |
| AC-M02-06 | 01 | albums/library, gallery/acceptance | Chọn file trên Pixel 7 | PASS |
| AC-M02-07 | 01 | upload-retry, media_uploads | Lost response và resume giữ Completed | PASS |
| AC-M02-08 | 01 | gallery/acceptance, api/media | Hiển thị 300000 byte theo fixture, API 413 tại 300001 | PASS |
| AC-M02-09 | 01 | capture-metadata, api/media | Lưu ngày khi có nguồn, loại GPS khỏi preview | PASS |
| AC-M02-10 | 01 | validate-image, validate-video, api/media | Từ chối giả MIME và dữ liệu hỏng | PASS |
| AC-M02-11 | 01 | media_uploads, upload-original-name | Không hợp nhất theo tên | PASS |
| AC-M02-12 | 01 | api/media, media_uploads | PUT đồng thời trả cùng mediaId | PASS |
| AC-M02-13 | 01 | media_uploads, api/media | Không dò trùng nguồn private của B | PASS |
| AC-M02-14 | 01 | albums/library, api/media, viewer/video-viewer | Bảo tồn HEIC và MOV, báo khi không thể phát | PASS |
| AC-M02-15 | 02 | gallery/select-all-pagination, api/media | Phân trang đã lọc quyền | PASS |
| AC-M02-16 | 02 | gallery/capture-filter | Ngày chụp, lưu, kỷ niệm tách biệt và giữ null | PASS |
| AC-M02-17 | 03 | albums/library, media_library_albums | Tạo private, retry giữ ID | PASS |
| AC-M02-18 | 03 | media_recovery_fixture, media_library_albums | Hai membership, một ID nguồn | PASS |
| AC-M02-19 | 03 | media_recovery_fixture, albums/library | Gỡ một nơi vẫn còn ở album kia và trang sách | PASS |
| AC-M02-20 | 03 | api/media, media_library_albums | Trash album giữ nguồn | PASS |
| AC-M02-21 | 03 | albums/library | Đổi tên có version | PASS |
| AC-M02-22 | 03 | media_library_albums, albums/library | Bìa theo quyền, không đổi file | PASS |
| AC-M02-23 | 03 | albums/sharing | B xem album và media có grant | PASS |
| AC-M02-24 | 03 | albums/sharing, api/media | Không lộ media private của A | PASS |
| AC-M02-25 | 03 | gallery/smart-collection | Favorite, năm và loại cập nhật theo quyền | PASS |
| AC-M02-26 | 03 | media_library_albums | Hai Editor, không ghi đè membership | PASS |
| AC-M02-27 | 03 | albums/library, media_library_albums | Conflict tên hoặc bìa theo version | PASS |
| AC-M02-28 | 02 | viewer/original-name, api/media | Ảnh, tên gốc và metadata được phép | PASS |
| AC-M02-29 | 02 | gallery/acceptance, albums/sharing | Bỏ qua item bị revoke trên tab cũ | PASS |
| AC-M02-30 | 02 | viewer/video-viewer, api/media | Phát WebM thật trong Viewer, kiểm MP4 riêng | PASS |
| AC-M02-31 | 04 | viewer/image-editor, api/media | Variant ID mới, bytes nguồn bất biến | PASS |
| AC-M02-32 | 04 | viewer/image-editor | Reset chỉnh sửa và xem lại | PASS |
| AC-M02-33 | 04 | media_recovery_fixture, photobooks_publication | Sau C2, người đọc B còn thấy C1 | PASS |
| AC-M02-34 | 02 | albums/library, api/media | Fallback định dạng không hỗ trợ | PASS |
| AC-M02-35 | 02 | albums/sharing, delivery/video | Revoke chặn request tiếp theo | PASS |
| AC-M02-36 | 02 | gallery/capture-filter, viewer/original-name, gallery/acceptance | Tên gốc sau đổi, album, tag, ngày, uploader, sách | PASS |
| AC-M02-37 | 02 | gallery/capture-filter, gallery/smart-collection | Kết hợp filter và cursor gắn scope | PASS |
| AC-M02-38 | 02 | api/media, gallery/acceptance | Không suy ra media private hoặc tiêu đề Draft | PASS |
| AC-M02-39 | 02 | gallery/bulk-selection, api/media | Favorite cá nhân và retry | PASS |
| AC-M02-40 | 02 | api/media, albums/sharing | Favorite không lan sang B | PASS |
| AC-M02-41 | 06 | api/picker, media_items | Picker chỉ đưa ID có quyền, variant ready | PASS |
| AC-M02-42 | 06 | media_items, photobooks_diary | Một nguồn, nhiều tham chiếu, ACL hai đầu | PASS |
| AC-M02-43 | 05 | api/picker, albums/sharing, media_exports, gallery/acceptance | Quyền hiện tại ở truy vấn và trước giao | PASS |
| AC-M02-44 | 06 | media_items, gallery/acceptance | Giấu liên kết ngoài quyền và trường Draft | PASS |
| AC-M02-45 | 05 | albums/sharing | Xác nhận riêng tư, chia sẻ hoặc sao chép | PASS |
| AC-M02-46 | 05 | gallery/acceptance, media_exports | Viewer không được tải, không kế thừa grant cũ | PASS |
| AC-M02-47 | 05 | api/media, integration/storage | Từ chối thumbnail và bytes ngoài quyền | PASS |
| AC-M02-48 | 05 | api/media, delivery/video, image-variant | Gỡ GPS/EXIF khỏi preview ảnh và MP4 | PASS |
| AC-M02-49 | 05 | albums/sharing, media_items | Bản sao độc lập về quyền và vòng đời | PASS |
| AC-M02-50 | 07 | media_items, albums/trash-bulk | Receipt, owner, 30 ngày | PASS |
| AC-M02-51 | 07 | media_recovery_fixture, gallery/acceptance | Giữ quan hệ hợp lệ, báo album đã mất | PASS |
| AC-M02-52 | 07 | gallery/acceptance, media_items | Hỏi trước khi đưa vào Trash, giữ Book và Diary | PASS |
| AC-M02-53 | 07 | media_items, media_library_albums | Chặn purge media khi chưa xử lý dependency | PASS |
| AC-M02-54 | 07 | media_exports, integration/media-export | Kiểm quyền tải từng item khi chạy và giao | PASS |
| AC-M02-55 | 07 | api/album-metadata-export, media_exports | JSON chỉ chứa trường được phép xem, không trả hash. Kiểm SHA-256 riêng ở Storage và ZIP | PASS |
| AC-M02-56 | 07 | integration/media-export, export-artifact, media_exports | Revoke trước Pass 2 hoặc GET cuối đều chặn | PASS |
| AC-M02-57 | 08 | photobook_recovery_drill, media_recovery_fixture | Restore DB và Storage thực, kiểm hash và usage | PASS |
| AC-M02-58 | 08 | photobooks/recovery/backup, media_recovery_fixture | B không đọc được nguồn private sau restore | PASS |
| AC-M02-59 | 02 | gallery/select-all-pagination, api/media | 50 mỗi trang, thumbnail theo nhu cầu | PASS |
| AC-M02-60 | 02 | albums/library, viewer/image-editor, gallery/acceptance | Luồng cảm ứng trên Pixel 7 mô phỏng | PASS |
| AC-M02-61 | 02 | gallery/acceptance, gallery/bulk-selection, albums/reorder | Thả file, đa chọn, điều hướng bàn phím và chuột | PASS |
| AC-M02-62 | 06 | photobooks_pages, media_items, gallery/acceptance | Giữ publication, ẩn nguồn mất quyền | PASS |
| AC-M02-63 | 07 | exports/export-jobs, media_exports | Cảnh báo metadata khi lấy original | PASS |
| AC-M02-64 | 08 | storage/dashboard, storage-dashboard | Tách original, variant và Trash theo owner | PASS |
| AC-M02-65 | 01 | media_uploads, api/media | Cancel không xóa Completed | PASS |
| AC-M02-66 | 03 | albums/sharing, media_library_albums | Không tin quyền từ tab cũ | PASS |

## §20.2 và xuyên phân hệ

| Kịch bản | Đường kiểm tra | Hành vi đối chiếu | Kết quả M02 |
|---|---|---| --- |
| §20.2 A | gallery/acceptance, albums/sharing, api/picker, photobooks/books/source-selection | A chọn nguồn private, chia sẻ tường minh, B chỉ thấy trang và nguồn được cấp, không mở rộng sang album | PASS |
| B | media_recovery_fixture, viewer/image-editor, photobooks_publication | Lưu crop C2 sau Published, đọc current bằng B vẫn trả đúng variant C1 | PASS |
| C | media_recovery_fixture, media_library_albums, photobooks_diary | Sau khi gỡ một membership vẫn đọc nguồn, membership bên kia và usage, tách độc lập Diary | PASS |
| D | media_exports, integration/media-export-artifact-live, export-worker và export-artifact | Revoke trong worker hoặc trước delivery chặn gói cũ, không chỉ kiểm lúc xếp hàng | PASS |
| E | gallery/acceptance, albums/trash-bulk, media_items | Báo trang sách và album trước Trash, xóa riêng album rồi restore media. Không tạo lại album, cảnh báo mất liên kết | PASS |
| E2E-01/02/03 | media_items, media_library_albums, albums/sharing, api/media | Pairing không tự share. Không hé lộ ảnh Private của album chung. Grant và ID của copy tách biệt | PASS |
| E2E-04/05/06 | photobooks_pages, photobooks_publication, photobooks_diary, photobooks/books/book-sharing, gallery/acceptance | Page riêng và Diary không mở theo quyền Book. Snapshot độc lập, giao media theo quyền hiện tại | PASS |
| E2E-23 | m10_privacy_inspector, m10_contracts_ct01_ct08, m08_workspace_integration | Tách quyền Secret khỏi tham chiếu, không dùng tên nội dung ẩn làm gợi ý tìm kiếm | PASS |
| E2E-28/30 | media_items, m09_interaction_integration, photobooks/recovery/backup, media_recovery_fixture | Không cascade qua tham chiếu. Restore DB, file, quyền và usage, không hồi sinh grant. Chỉ nghiệm thu phần M02 | PASS |
| E2E-38/39 | media_exports, media_items, gallery/acceptance, photobooks_publication | Giữ ACL sau Disconnect, không lấy grant của Space cũ cho original hay export. Xóa nguồn và copy theo hai vòng đời | PASS |

Các mã E2E là đối chiếu [master matrix](../02_OURSPACE_SOURCE_ARCHIVE/Reviews/Acceptance/OUR_SPACE_MASTER_P0_ACCEPTANCE_MATRIX_DRAFT_V1.0.md) theo phần phụ thuộc M02. Mỗi dòng ghép các ca UI, API hoặc SQL có thật. Không tính thành 11 bài Playwright độc lập, không xác nhận PDF toàn hệ thống, settle, gửi lại hay phục hồi ngoài M02.
