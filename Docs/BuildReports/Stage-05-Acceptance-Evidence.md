# Stage 05 — M01 acceptance evidence map

Updated 2026-12-12. Approved requirements are [M01 §13](../01_OURSPACE_MASTER_SPEC_APPROVED.md). This map preserves all 72 criteria; it is not a blanket PASS declaration. Final-source CI and the complete fresh-database browser run must succeed before Stage05 is DONE. [Stage report](Stage-05-Photobooks-Diary.md) records exact tested SHAs and outcomes.

Correction from the 2026-12-13 full BRD audit: CI #693 passed on99224cd, but the map omitted required screen/core-tool responsibilities and overstated several criteria. The [18-group P0 gap audit](../ReviewFindings/Stage-05-P0-Gap-Audit.md) is authoritative for remaining implementation work. All-P0 and Stage05 completion are explicitly unproven.

The separate authorized reviewer audited AC-01–72 and found missing AC-25/28 coverage. The image/text and shape-color corrections passed on `b2edd7c`; a subsequent review identified the same AC-28 requirement for text typography color and resize. That follow-up passed fresh desktop/mobile and exact-source CI #693 on `99224cd`, with independent confirmation. This scoped acceptance does not close the 18 remaining capability groups. [Review history](../ReviewFindings/History/2026-12-12.md) records the scope. Local QA latency and synthetic recovery are not claims about production networking or production backup policy.

Evidence locations:

- [Main Photobook browser scenarios](../../e2e/photobooks/books/photobook.spec.ts), [Book sharing](../../e2e/photobooks/books/book-sharing.spec.ts), [Diary](../../e2e/photobooks/diary/diary.spec.ts).
- [PostgreSQL integration](../../scripts/integration_db.py), including private-create, templates, publication restore/history, lifecycle, Diary snapshots, exclusive leases and negative runtime privilege tests.
- [Collaboration probe](../../scripts/photobook_collaboration_probe.mjs) and [Book presence probe](../../scripts/photobook_presence_probe.mjs).
- [Protected recovery browser test](../../e2e/photobooks/recovery/backup.spec.ts), [operator drill](../../scripts/photobook_recovery_drill.mjs), [sanitized committed recovery result](Stage-05-Recovery-f1fec2a.json).

| AC | Approved scenario | Required result | Located verification |
| --- | --- | --- | --- |
| AC-01 | User tạo Book hợp lệ | Tạo một Draft với owner và default Private | DB private-create test and main library scenario: owner, private default and Draft. |
| AC-02 | User để title chỉ có khoảng trắng | Không tạo Book, hiện validation rõ | Main library scenario: whitespace title validation and no new Book. |
| AC-03 | User tạo hai sách cùng tên | Cả hai được phép với ID khác nhau | DB private-create test: equal titles create different IDs. |
| AC-04 | User mở Book đã lưu | Nội dung đã xác nhận vẫn còn | Main library scenario: reload and durable content assertions. |
| AC-05 | User thêm Page và reload | Page giữ ID và thứ tự hợp lệ | DB private-create test and main library scenario: Page creation/retry, stable ID and order. |
| AC-06 | User reorder Page | Comment/link còn gắn đúng Page, không theo index cũ | DB reorder tests preserve stable Page IDs and per-ID content/version/access. Source invariants bind references to Page IDs; these tests do not directly create comments/links and recheck their targets. |
| AC-07 | User chọn Portrait/Landscape | Layout/Reader/PDF tương ứng định hướng | Main library scenario and PDF assertions: portrait/landscape canvas and exported orientation. |
| AC-08 | User mở thư viện template | Có ít nhất 8 mẫu dùng được, preview hoạt động | PB-08 template scenario and DB template test: eight templates, previews and persisted pages. |
| AC-09 | User chọn sticker | Có thư viện sticker cơ bản, thêm được vào trang | Main library scenario and DB sticker command test: catalogue selection, persisted sticker and snapshot. |
| AC-10 | User chuyển Simple → Advanced → Simple | Không mất element/layout/style hoặc ID | Main library scenario: mode switches preserve element identity, layout and style. |
| AC-11 | User đổi template trang chứa nội dung | Có preview, cảnh báo/confirm, không tự xóa dữ liệu | PB-08 scenario: current-Page preview, confirmation, cancellation, replacement and recovery. |
| AC-12 | User xem Published | Chỉ thấy Publication đã chốt, không phải Draft mới | Main library and publication DB tests: Reader serves frozen publication while Draft changes. |
| AC-13 | User tiếp tục Edit sau Publish | Có Revision Draft tách khỏi Publication | Main library scenario: create a new Draft after Publish and edit independently. |
| AC-14 | User xóa Book | Chuyển vào Trash và giữ được ít nhất 30 ngày theo chính sách | Lifecycle browser/DB tests: Trash and 30-day retention/purge boundary. |
| AC-15 | User restore trong thời hạn | Book hoạt động trở lại, thông báo các resource thiếu nếu có | Lifecycle browser/DB tests: authorized restore and missing-resource handling. |
| AC-16 | User thêm ảnh/text/sticker/shape trong Advanced | Element xuất hiện, có thể chọn và chỉnh thuộc tính phù hợp | Main library scenario: image, text, sticker and shape tools with durable values. |
| AC-17 | User di chuyển/resize/rotate image | Layout hiển thị và lưu đúng | Main library scenario: pointer/touch resize, move, rotation and database assertions. |
| AC-18 | User thao tác layer/lock | Thứ tự/khóa được giữ khi reload | Main library and state/transform DB tests: layer order, lock and reload. |
| AC-19 | User gõ quá dài trong một text box | Cảnh báo overflow, không tự bỏ chữ | Main library and PDF preflight: text overflow feedback without truncating stored text. |
| AC-20 | User dùng Simple Edit Text/Replace Photo | Chỉ slot hợp lệ thay đổi, element nâng cao không mất | INCOMPLETE: mode switching and body editing exist, but media append/remove does not implement slot-preserving Replace Photo or individual template text slots. OS-GSC7NB. |
| AC-21 | User Undo/Redo thao tác cá nhân an toàn | Kết quả đúng và được đồng bộ | PARTIAL: layout/transform/state/crop/delete and body/title Yjs history verified; creation, other text/style/typography/background changes lack history. OS-ATPTAV. |
| AC-22 | User đóng tab sau Saved rồi mở lại | Tất cả thay đổi đã xác nhận còn nguyên | Main library scenario: confirmed values persist across reload. |
| AC-23 | A/B mở cùng Book | Presence cập nhật phù hợp cho cả hai | Book-presence browser scenario, projection DB test and WebSocket probe. |
| AC-24 | A/B ở cùng Page | Hiển thị vị trí/lựa chọn cộng tác theo khả năng và quyền | INCOMPLETE: page-level roster/privacy projection verified, but within-page selected-element/text-position transport and rendering are absent. OS-02C158. |
| AC-25 | A thêm image, B thêm text đồng thời | Cả hai thay đổi được giữ | New concurrent image/text scenario: same starting version, both commit orders, real APIs, exact two additions and reload. |
| AC-26 | A/B cùng nhập một text box | Không mất ký tự hợp lệ do overwrite toàn chuỗi | PARTIAL: Yjs page-title/page-text converge; arbitrary Advanced text boxes still use whole-string writes. OS-M35RJ0. |
| AC-27 | A kéo image, B cùng kéo image | Có điều phối, không liên tục nhảy vị trí | Two-account drag-lease scenario: exclusive acquisition, competing denial, renewal and later retry. |
| AC-28 | A đổi màu, B resize cùng element | Giữ cả hai nếu thuộc tính tương thích | Shape and text typography assertions in drag-lease scenario: both commit orders, exact property preservation, committed-response-loss retry and conflicting peer color. Both desktop/mobile and exact-source CI #693 passed on 99224cd with independent confirmation. New image appearance remains under separate implementation/verification. |
| AC-29 | A xóa element B đang sửa | Có cảnh báo/khôi phục, không mất câm công việc B | Two-account peer deletion after ambiguous write: denied retry, explicit resolution, other draft retained. |
| AC-30 | A/B đồng thời tạo Page | Hai Page tồn tại với thứ tự nhất quán | DB private-create test: concurrent two-actor Page creation and dense order, exact receipts. |
| AC-31 | A reorder Page, B sửa Page đó | B sửa đúng Page với ID không đổi | Two-account peer reorder: selected Page remains bound to its stable ID. |
| AC-32 | A Undo trong lúc B đã sửa độc lập | Không Undo nhầm nội dung của B | Two-account text Undo and independent-object canvas Undo retain peer additions. |
| AC-33 | A mất mạng, B edit | B tiếp tục bình thường, A thấy Offline | Two-account held/disconnected WebSocket scenario: Offline state and peer continues. |
| AC-34 | A reconnect với pending changes | Không ghi đè toàn trang bản mới từ B | Two-account reconnect: merge pending text, preserve canonical peer data, generation fence. |
| AC-35 | A có Conflict không hợp nhất an toàn | UI báo và cho xử lý/khôi phục, không giả vờ Saved | Two-account stale transform/state and peer-deletion conflict feedback/recovery. |
| AC-36 | Hai tab của cùng A cùng edit | Chúng là session riêng, đồng bộ hợp lệ | Same-account separate realtime connections/session numbers and second-tab deferred-refresh editing; these tabs reuse one authenticated login session. |
| AC-37 | Có thao tác đang Saving | Không hiển thị Saved trước khi được xác nhận | Held traffic/acknowledgement scenario: pending state cannot claim Saved or publish. |
| AC-38 | Retry change sau timeout | Không sinh duplicate page/element ngoài ý muốn | Response-loss regressions: identical command payload, fresh lease, one version increment; Page receipt replay. |
| AC-39 | Hai phiên ổn định sau sync | Nội dung được phép xem hội tụ cùng trạng thái | Two-account convergence: both visible content and durable Page state agree after synchronization. |
| AC-40 | Thao tác phổ biến trên môi trường QA ổn định | Đo kiểm mục tiêu p95 ≤2 giây theo kịch bản đã định | 40-sample/device browser timing regression; local QA scope and p95 recorded separately. |
| AC-41 | Book mới được tạo | Private dù Our Space có 2 người | Private-create DB and main library scenario: no implicit grant for partner. |
| AC-42 | Owner chia sẻ Book với Editor | Editor sửa trong phạm vi Page được quyền | PB-12 Book sharing scenario: Editor access constrained by Page rights. |
| AC-43 | Editor không có Publish grant bấm Publish | Từ chối xuất bản | Publish-grant DB and PB-12 scenario: editor without grant denied. |
| AC-44 | Owner thu hồi Editor khi người kia đang sửa | Session không được áp dụng cập nhật mới trái quyền | PB-12/live collaboration revoke scenarios: new writes denied and sockets closed. |
| AC-45 | Viewer truy cập Draft trực tiếp | Không có nội dung nháp | Main library permission scenario: Viewer direct Draft denial. |
| AC-46 | Page private override trong Book Shared | Người không quyền không xem Page qua Reader/thumbnail/search | Main library private-Page Reader/thumbnail filtering and presence projection. |
| AC-47 | Viewer export PDF của Book có Page riêng tư | PDF không chứa Page private | Main library actual PDF scenario: private Page omitted for Viewer. |
| AC-48 | Diary private đưa vào Book shared | Phải xác nhận trước khi chia sẻ snapshot, Diary nguồn vẫn Private | Diary snapshot DB/browser checks: explicit share confirmation, source remains private. |
| AC-49 | Tài khoản không quyền mở trực tiếp asset/revision | Truy cập bị từ chối không lộ nội dung | Media-picker/Reader/recovery tests: denied direct asset/revision reads and current ACL checks. |
| AC-50 | User tìm public/guest sharing trong V1 | Không có luồng chia sẻ công khai | Source and route review: sharing requires authentication and resource grants; this is not an executed absence test for all possible public routes. |
| AC-51 | User tạo Diary hợp lệ | Lưu được với Event Date và owner | Diary Timeline browser and owner/Event Date DB test. |
| AC-52 | Diary thiếu body và media | Không cho Publish bài rỗng | Diary browser/DB tests: empty body plus no media cannot publish. |
| AC-53 | User viết hôm nay về kỷ niệm năm cũ | Timeline hiển thị theo Event Date được chọn | Diary Timeline scenario: historical Event Date drives order. |
| AC-54 | Diary được chèn snapshot vào Book | Thay nội dung trong Book không sửa Diary gốc | Diary snapshot DB test: Book edit does not mutate source Diary. |
| AC-55 | Diary gốc bị xóa/sửa sau khi chèn | Snapshot không tự biến mất/thay đổi | Diary snapshot DB test: source edit/delete does not mutate or remove captured snapshot. |
| AC-56 | Hai tab cùng sửa Diary | Không bị overwrite câm, có bảo vệ version/conflict | Diary two-context scenario: version conflict preserves draft. |
| AC-57 | User thiếu quyền sửa Book đích | Không chèn snapshot được | Diary snapshot DB/browser tests: unauthorized destination denies insert. |
| AC-58 | User đọc sách trên desktop | Có Reader phù hợp, page flip hoặc transition thay thế | Main library Reader scenario: navigation and transition. |
| AC-59 | User đọc sách trên điện thoại | Có single-page, vuốt và zoom | Main library mobile Reader: single-page/swipe/zoom and orientation. |
| AC-60 | User bật giảm chuyển động | Reader không ép page-flip animation mạnh | Main library reduced-motion Reader assertion. |
| AC-61 | Owner Publish khi có pending save | Không tạo Publication không nhất quán | PARTIAL: local pending text/canvas gates verified; UC10 remote-editor pending coordination is absent. OS-0S5FV9. |
| AC-62 | Publication được tạo | Nội dung của phiên bản không tự đổi khi Draft tiếp tục sửa | Publication DB/main library tests: immutable snapshot after Draft mutations. |
| AC-63 | Owner restore Version | Tạo revision mới và giữ lịch sử trước đó | PB-11 preview/restore and DB restore test: new revision, previous history preserved. |
| AC-64 | User xuất PDF từ nội dung hợp lệ | PDF giữ Page order, orientation, ảnh, chữ, sticker trong quyền | Main library PDF file and rendered-content assertions: order, orientation, image/text/sticker, permission filtering. |
| AC-65 | Asset độ phân giải thấp/overflow khi export | Có cảnh báo phù hợp trước khi xuất | Main library PDF preflight: low-resolution/font/overflow warnings. |
| AC-66 | Export thất bại | Không trả file hỏng như file thành công, có thông báo/retry | Main library PDF failed asset fetch: failure feedback/retry, no successful corrupt file. |
| AC-67 | PDF đã tải sau đó bị revoke quyền hệ thống | UI không hứa thu hồi file PDF ngoài hệ thống | Main library PDF limitation wording: downloaded files cannot be remotely revoked. |
| AC-68 | M02 chưa có ảnh hoặc nội dung liên kết | M01 vẫn tạo sách với text/template/blank được | Private Book/blank Page/template/text tests create content without media. |
| AC-69 | User xóa Book đã dùng ảnh/Diary gốc | Ảnh/Diary gốc còn nguyên | DB test_m01_photobook_archive_trash_and_restore_lifecycle places media and Diary provenance, then trashes/restores/purges the Book and verifies source media/Diary rows survive. |
| AC-70 | Backup có dữ liệu Book/Page/asset/quyền | Kiểm thử restore đưa dữ liệu về trạng thái đọc/sửa được theo phạm vi cam kết | Protected recovery drill: 71 tables, 257 migrations, 8 original/variant assets; both owners read/edit, revoked/expired denial. |
| AC-71 | Search/Timeline đọc Diary theo quyền | Không lộ Diary Private, ngày kỷ niệm đúng Event Date | PARTIAL: global search/privacy, owner-only pagination and Event Date are verified. Timeline search/filter/sort and authorized Diary sharing are absent. OS-XWRYBP. |
| AC-72 | User chỉnh/đọc M01 trên mobile và desktop | Hoàn thành đủ kịch bản P0 trên cả hai nền tảng | INCOMPLETE: existing suite passed 24/24, recovery 2/2 and CI #693 on 99224cd. The 18-group BRD gap audit identifies missing P0 implementation and device coverage, so these passing checks do not prove all-P0 completion. |
