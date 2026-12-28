# Stage 11 · Kiểm kê P0 Special Moments

Đối chiếu [BRD M08](../01_OURSPACE_MASTER_SPEC_APPROVED.md) §1–18, M10 D35/D37 và DEC-01/02 với bản làm việc sau `f7201bea`. Xem [nhật ký](../BuildReports/Stage-11-Special-Moments.md). Mỗi mã dưới đây trỏ tới một dòng triển khai bằng số nhóm G. Cột kiểm thử nêu nơi kiểm tra, không phải bằng chứng tất cả điều kiện đã đạt. Dùng §16 của BRD cho quan hệ nhiều nhóm.

## Nhóm triển khai và kiểm chứng

SQL trong `db/migrations`, hàm trong `app_internal`, API dưới `/api/special-moments/` qua `SpecialMomentsService`, UI ở `src/modules/special-moments/features`. a/b/c/d/z là các test_* tương ứng ở `scripts/m08_workspace_integration.py`, dùng với `e2e/special-moments/workspace.spec.ts`. reveal là `scripts/m08_reveal_integration.py` và `e2e/special-moments/reveal.spec.ts`. capsule là `test_m05_sealed_capsule_recipient_clock_cancel_revoke_and_replay` và `e2e/couple-calendar/capsule.spec.ts`. Baseline 5/5 chỉ kiểm tra một phần, z có kỳ vọng trái DEC-02. Mọi hàng OPEN cho tới khi có bằng chứng và review cụ thể.

| G | Knowns | Migration | Hàm | API | SM | Test | Thiếu bằng chứng |
|---|---|---|---|---|---|---|---|
| 1 | OS-25VM7V | 0368–69,0377,0379–81 | m08_timeline, m08_share_moment, m08_write_perspective, list_collections | moments, collections, workspace | 02–05,19 | a + workspace + stories | Các trường bổ sung và review |
| 2 | OS-F7B3TM | 0369,0377,0379,0381 | m08_context, m08_edit_milestone, list_milestones | milestones, workspace | 06–07 | a + A3 + stories + capsule + snapshot | Tình huống xóa nguồn và review |
| 3 | OS-3J6RZ6 | 0370,0375,0377–78,0382–84 | m08_compose, m08_mailbox, m08_schedule_letter, m08_run_letters, m08_letter_notices, m08_read_mail, m08_change_link | letters, sources | 08–10,18 | B1–4, E, T, W, L | Review ACL, giao và D35 |
| 4 | OS-AZA7YD | 0321,0327,0368,0377–78,0381,0385–88 | m08_plan_surprise, m08_surprise_page, m08_reveal_due, m08_run_surprises | surprises | 11–12 | R, R2, A3, L, z | Kiểm tra kênh gián tiếp và review |
| 5 | OS-MVDM0F | 0368,0371,0373,0376,0378,0389–94 | m08_change_capsule, m08_capsule_layout, m08_review_capsule, m08_seal_verified, m08_capsule_plan | capsule-builder | 14–15 | c + C2 + C3 + C4 + W | Kiểm tra khôi phục, review |
| 6 | OS-T77RKF | 0322,0371,0373,0376,0394–0400 | m08_decide_cancellation, m08_capsule_inbox, m08_archive_capsule, available_time_capsules, m08_open_plan, m08_checked_capsule, m08_open_asset, m08_schedule_capsule, m08_capsule_notices | capsule-builder, capsules, notifications/list, count | 13,16–18 | c + capsule + C3 + F + H + W + snapshot + J | OP-02 và review |
| 7 | OS-03C1EG | 0368,0371,0373,0386,0394–95,0399 | m08_pending_resume, m08_resume_item, m08_cancellation_cards | reconnect, capsule-builder | 18,20 | z + G + W + J | M09 Opened và quyền hiện hành |
| 8 | OS-JE9PG5 | 0372,0374,0378,0401–03 | m08_apply_trash_transition, m08_export_view, m08_read_export, m08_personal_history, m08_backup_create, m08_restore_backup | trash, export, backup | 20 | d + H + I + K + I2 + W + snapshot + R | Chính sách xóa, review |
| 9 | OS-BKCN70 | 0368–78 | SpecialMomentsWorkspace | workspace | 01–20 | tất cả | Offline, retry, hai thiết bị, review độc lập và Quality |

P0 theo §14.1. P1 gồm mẫu thư, hiệu ứng nâng cao, PDF trình bày, email/push, read receipt tự nguyện, mở đồng thời, audio và tài liệu. P2 gồm AI, video recap, gợi ý, mở theo điều kiện khác thời gian và dịch vụ gửi quà. Các hàng nói tới nhiều mức chỉ nghiệm thu phần P0.

### Bằng chứng local 11.01

Xem [kết quả và giới hạn từng lệnh](../BuildReports/Stage-11-Special-Moments.md). Các ký hiệu a–e và z chỉ test Python workspace. workspace, reveal, snapshot, capsule là các spec cùng tên. Ở cột trạng thái, PARTIAL ghi phần đã thử và không thay cho nghiệm thu.

### Bằng chứng 11.02

A1 = test_a_moments_perspectives_collections_milestones. A2 = test_a_timeline_editor_scope_and_calendar_date trong scripts/m08_workspace_integration.py. S = e2e/special-moments/stories.spec.ts, W = workspace.spec.ts. S kiểm tra mất phản hồi khi lưu nháp, thử lại, editor bị thu quyền, 14 mục cùng ngày, đổi ngày và gỡ liên kết. A2 kiểm thêm snapshot Capsule, thời điểm mở, hai cấp quyền, phiên bản góc nhìn và xóa Collection. Xem [nhật ký mốc](../BuildReports/Stage-11-Special-Moments.md). Các kết quả vẫn chờ review.

### Bằng chứng 11.03

A3 = test_a_linked_sources_and_private_preparation, L = snapshot.spec.ts, R = reveal.spec.ts. 0381, m08_source_rows/m08_story_links/m08_change_link, API sources, StoryLinks ở G1, G2 và G4. A3 thử quyền từ RPC nghiệp vụ, nhiều nguồn, gỡ liên kết, Task và Expense riêng. L dùng tệp M02 tải lên, cấp và thu quyền ảnh bìa. R thử API và giao diện A/B trước và sau Reveal. Chưa nghiệm thu toàn bộ kênh và xử lý xóa.

### Bằng chứng 11.04

G3 dùng LettersPanel, LetterReader, /special-moments/letters/[letterId], API letters và worker m08_delivery_worker.py. Trong script workspace, B1 = test_b_love_letters_revisions_open_and_cancel, B2 = test_b_mailbox_followup_clock_and_private_archive, B3 = test_b_rollback_delivery_then_retry, E = test_e_letter_worker_offline_replay_and_races. T = delivery-time.test.ts. W = workspace.spec.ts. B2 kiểm liên kết M05, hai thư cùng giờ, đính chính, quyền người nhận và bản cũ. B3 chèn lỗi có kiểm soát khi tạo trạng thái đọc. E kiểm hai phiên, thu quyền, chạy lại notification và worker sau khi hủy phiên tác giả. W thử mất phản hồi Send Now. Bằng chứng giao thư không thay cho QA tương ứng của Capsule.

### Bằng chứng 11.05

G3, 0384. B4 = test_b_unschedule_is_versioned_and_obsoletes_old_job. W thử chuyển về nháp, thêm chữ ký và hẹn lại rồi đọc phiên bản mới. L kiểm ảnh M02 trong thư trước và sau giao, khi chưa có quyền, khi được cấp và sau thu quyền. Dùng lại StoryLinks và API sources. Thay đổi liên kết chỉ có hiệu lực lúc nháp, làm cũ phiên bản chuẩn bị gửi, không cấp quyền qua thư.

### Bằng chứng 11.06

R2 = test_workspace_plan_delivery_clock_retry_and_archives trong scripts/m08_reveal_integration.py. Hai worker chạy song song với Cancel. Kiểm tra không lặp notification, read_notifications và unread_notification_count M10 sau khi thu quyền, lưu trữ riêng. R thử UI và API trước/sau Reveal, chỉ rõ bốn trường được phép trên Teaser. L kiểm tra hủy rồi Trash Surprise khi có ảnh M02, thư và Capsule. z bổ sung Surprise, đến hạn khi ngắt kết nối, lùi thời điểm kiểm tra tới 31 ngày sau và xác nhận lại trên Space mới. Chưa thay thế thử nghiệm chuyển trạng thái Closed/Archived.

### Bằng chứng 11.07

- C2 · test_c_builder_revision_race_and_incomplete_seal kiểm tra nháp thiếu giờ, người nhận, mục, phiên bản cũ, chữ ký và hai phiên sửa/Seal đồng thời. C3 · snapshot.spec.ts với WebM, liên kết, quyền M02, ảnh thêm ở v6 sau khi A xác nhận v5, kho thiếu tệp rồi phục hồi và retry. W · workspace.spec.ts với nháp, DST, hai người nhận và mất phản hồi sau Seal. Xem CapsulesPanel, SpecialMomentsService.changeCapsule và 0389–0391. Chưa xác minh toàn bộ khôi phục bản sao và kênh gián tiếp.

### Bằng chứng 11.08

C4 · test_c_layout_and_review_follow_the_exact_revision kiểm tra hai vị trí không liền kề, thử lại cùng lệnh, đổi bìa sau khi ký, sai phiên bản, quá giờ khi ký, tài khoản không được mời, nội dung bìa và thứ tự trong snapshot, từ chối đổi bìa sau Seal. Ready được tính ở thời điểm yêu cầu theo quyền và thời gian qua m08_review_capsule. Bìa dùng mẫu trang trí, không dùng thumbnail của nội dung.

### Bằng chứng 11.09

F · test_f_capsule_due_boundary_notices_and_races. Ép lỗi outbox khi Seal và lỗi chèn thông báo sau hạn. Thử lại với hai worker, Cancel/Open đồng thời đúng giờ, Revoke/Open, kiểm tra số đếm, bí mật, quyền từng người và URL. G · test_g_capsule_disconnect_boundary_and_closed_space. Tách ba giao dịch ngắt kết nối trước, đúng và sau hạn 1 µs, thử Frozen, 30 ngày, Archived và Closed. z và W đối chiếu Space mới, consent theo mục và thông báo M10. W mở từ liên kết thông báo mà chưa ghi Opened rồi chủ động mở.

### Bằng chứng 11.10

0396 và capsule-detail kiểm tra tệp thật, tách nhận dữ liệu khỏi xác nhận mở. W ngắt kết nối sau từng phản hồi prepare/open rồi thử lại. snapshot gỡ tạm video synthetic trong Storage, xác minh từ chối cả hai thao tác, phục hồi tệp và mở lại. Trạng thái và byte chỉ cấp theo quyền hiện hành. Còn kiểm tra khôi phục từ backup riêng ở G8.

### Bằng chứng 11.11

H · test_h_inbox_metadata_and_personal_archive. So sánh toàn bộ danh sách khi thêm Secret trước giờ mở, kiểm tra ba trường cho Countdown, người ngoài cặp và lưu trữ độc lập A/B. W · bật Countdown trong Builder, chuyển giờ thiết bị tới năm 2100, không có liên kết mở, mất quyền khi Frozen, kiểm tra lại và lưu trữ riêng sau khi kết nối lại và mở. snapshot · Secret không xuất hiện kể cả khi người nhận từng cộng tác soạn hộp.

### Bằng chứng 11.12

J · cancellation.spec.ts. Hai phiên đăng nhập, bàn phím, giữ hộp sau phản đối, đề nghị mới, mất phản hồi khi chấp thuận, một audit hủy, không thông báo hay mở từ job cũ. z kiểm tra phiếu khác Space, khác phiên bản, đề nghị đã bị từ chối và phát lại lệnh. OP-02 chưa có ngoại lệ được duyệt. Không hủy khi thiếu đồng thuận và không coi hủy là xóa toàn diện.

### Bằng chứng 11.13

W · tải JSON thật và mở lịch sử cá nhân. H · quyền theo từng người nhận, kiểm tra nội dung yêu cầu xuất và từ chối sau khi thu hồi. snapshot · so sánh bản xuất Secret trước hạn, khi đến hạn nhưng chưa mở và sau mở, từ chối bản cũ khi ảnh bị thu quyền. Bản xuất mới chỉ giữ loại tệp còn được xem. d · kiểm tra cả lúc tạo, giao và phục hồi Moment đã bị gỡ quyền.

### Bằng chứng 11.14

I · test_i_center_restore_retention_and_cancelled_capsule. Hai phiên khôi phục cùng mục qua M10 và M08 sau giờ mở, một lần thành công, lần kia bị từ chối. So sánh toàn bộ hàng capsule, snapshot, recipients. Giữ Cancel, không cấp byte hoặc thông báo. Kiểm tra hạn 720 giờ, chủ sở hữu, trạng thái đã khôi phục, hết hạn và quyền đã thu hồi của Moment. I2 · recovery.spec.ts ngắt phản hồi Restore rồi gửi lại cùng mã lệnh, một sự kiện audit.

### Bằng chứng 11.15

K · test_j_backup_scope_and_retained_identity. Phân biệt phạm vi cá nhân và chia sẻ của chủ sở hữu. Loại mục đã xóa, không sao chép nội dung hoặc cấp lại quyền. Đối chiếu bản khóa v4, manifest, hash, thời gian, người nhận và trạng thái hủy sau hạn. I2 · recovery.spec.ts bổ sung thử lại khi mất phản hồi sau ghi, một audit. W · xác nhận không có mục đủ điều kiện. Phục hồi hệ thống được kiểm tra riêng.

### Bằng chứng 11.16

R · scripts/m08_recovery_drill.mjs, scripts/local_recovery_drill.mjs, test:m08:recovery trong Quality. Phục hồi DB và kho tệp thật trên local sau khi gỡ dữ liệu thử. Đối chiếu nội dung từng bảng và tệp, lịch sử migration, quyền đã thu hồi, thời điểm khóa và manifest. 7 hộp bao gồm A đã mở và lưu trữ, B chưa mở, Secret, đủ hạn, bị thu quyền, media mất quyền, đã hủy và Pause do D35. 3 thư gồm đã giao chưa đọc, chờ giao và tạm dừng. Chạy lại worker sau phục hồi và khi chuyển đồng hồ DB qua hạn.

## Ma trận từng yêu cầu

| Mã | Phạm vi theo BRD | G | Trạng thái |
|---|---|---|---|
| P0-M08-01 | Khoảnh khắc và bộ sưu tập | 1 | OPEN |
| P0-M08-02 | Cột mốc và liên kết nguồn | 2 | OPEN |
| P0-M08-03 | Thư và giao theo lịch | 3 | PARTIAL · B1–3, E, W |
| P0-M08-04 | Surprise và liên kết bí mật | 4 | PARTIAL · R, R2 |
| P0-M08-05 | Capsule Builder, snapshot và Seal | 5 | PARTIAL · C2, C3, C4 |
| P0-M08-06 | Mở Capsule và thông báo theo người nhận | 6 | PARTIAL · F, W |
| P0-M08-07 | D35 và đồng thuận từng nội dung | 7 | PARTIAL · G, z, W |
| P0-M08-08 | Lịch sử, thùng rác, xuất và phục hồi | 8 | PARTIAL · d, H, I, K, W, snapshot, I2, R · còn QA-19 và OP-01/02 |
| D01 | Cấu trúc M08 | 9 | OPEN |
| D02 | Mặc định quyền | 1 | PARTIAL · S |
| D03 | Moment độc lập | 1 | PARTIAL · A1, S |
| D04 | Personal Perspectives | 1 | PARTIAL · A1, A2, W |
| D05 | Collections | 1 | PARTIAL · A1, A2, W |
| D06 | Anniversary | 2 | PARTIAL · A1, A2, S |
| D07 | Love Letter | 3 | PARTIAL · B1–3, W |
| D08 | Delivered immutable | 3 | PARTIAL · B1–2 |
| D09 | Read receipts | 3 | PARTIAL · B2, W |
| D10 | Surprise modes | 4 | PARTIAL · R, R2 |
| D11 | Chuẩn bị Surprise | 4 | PARTIAL · R, R2 |
| D12 | Capsule content | 5 | PARTIAL · C2, C3, W |
| D13 | Unlock time | 5 | PARTIAL · C2, C3, W |
| D14 | Recipients | 5 | PARTIAL · C2, C3, W |
| D15 | Reveal mode | 5 | PARTIAL · C2, C3, H, W |
| D16 | Seal immutable | 5 | PARTIAL · C2, C3, W |
| D17 | Creator read sealed? | 6 | OPEN |
| D18 | Sealed snapshot | 5 | PARTIAL · C2, C3, W |
| D19 | Cancel sealed capsule | 6 | PARTIAL · F, z, W, J |
| D20 | Open early | 6 | PARTIAL · F, W |
| D21 | Collaborative seal | 5 | PARTIAL · C2, C3, C4 |
| D22 | Trusted time | 6 | PARTIAL · F, W |
| D23 | Unlock vs Opened | 6 | PARTIAL · F, W |
| D24 | Notifications | 6 | PARTIAL · F, W |
| D25 | Asset permissions | 2 | PARTIAL · C3 |
| D26 | Prevent leaks | 4 | PARTIAL · R, R2 |
| D27 | Archive & delete | 8 | PARTIAL · d, I, I2, W |
| D28 | Export & Backup | 8 | PARTIAL · d, H, W, snapshot, K, I2, R |
| D29 | Collaboration | 5 | PARTIAL · C2, C3, C4 |
| D30 | Device parity | 9 | OPEN |
| SM-01 | Special Moments Home | 9 | OPEN |
| SM-02 | Our Timeline | 1 | PARTIAL · S |
| SM-03 | Moments Gallery | 1 | PARTIAL · S |
| SM-04 | Create / Edit Moment | 1 | PARTIAL · S |
| SM-05 | Moment Detail | 1 | PARTIAL · S, W |
| SM-06 | Milestones | 2 | PARTIAL · S |
| SM-07 | Milestone Detail | 2 | PARTIAL · S |
| SM-08 | Love Letters | 3 | PARTIAL · B2, W |
| SM-09 | Letter Composer | 3 | PARTIAL · T, W, B4, L |
| SM-10 | Letter Reader | 3 | PARTIAL · B2, W, L |
| SM-11 | Surprises | 4 | PARTIAL · R, R2 |
| SM-12 | Surprise Editor | 4 | PARTIAL · R, R2 |
| SM-13 | Time Capsules Gallery | 6 | PARTIAL · H, W, snapshot |
| SM-14 | Capsule Builder | 5 | PARTIAL · C2, C3, W, C4 |
| SM-15 | Capsule Sealing | 5 | PARTIAL · C2, C3, W, C4 |
| SM-16 | Locked Capsule View | 6 | PARTIAL · H, W, snapshot, J |
| SM-17 | Capsule Opening | 6 | PARTIAL · H, W, snapshot |
| SM-18 | Notifications & Scheduled Content | 6 | PARTIAL · F, W |
| SM-19 | Search, Filters & Collections | 1 | PARTIAL · W |
| SM-20 | Permissions, History, Trash & Export | 8 | PARTIAL · d, H, I, W, J, snapshot, K, I2, R |
| BR-M08-01 | Moment là nội dung độc lập, không bắt buộc gắn Event hay Trip. | 1 | PARTIAL · A1, S |
| BR-M08-02 | Ngày xảy ra Moment có thể khác ngày tạo bản ghi. | 1 | PARTIAL · A1, S |
| BR-M08-03 | Timeline sắp xếp theo ngày xảy ra, có thứ tự ổn định khi nhiều Moment cùng ngày. | 1 | PARTIAL · S |
| BR-M08-04 | Tạo Moment không tự tạo Visit, Expense, Trip hoặc Diary. | 1 | OPEN |
| BR-M08-05 | Moment Private không tự xuất hiện trên Timeline của người còn lại. | 1 | PARTIAL · S |
| BR-M08-06 | Một Moment có thể nằm trong nhiều Collection mà không nhân bản nội dung. | 1 | PARTIAL · A1 |
| BR-M08-07 | Xóa Collection không tự xóa các Moment bên trong. | 1 | PARTIAL · A2 |
| BR-M08-08 | Chia sẻ Collection không tự cấp quyền truy cập mọi ảnh hoặc Moment Private. | 1 | PARTIAL · A1 |
| BR-M08-09 | Ảnh/video đính kèm phải tuân thủ quyền và quan hệ M02. | 2 | OPEN |
| BR-M08-10 | Xóa/Archive Moment không xóa dây chuyền Place, Trip, Diary hoặc Media gốc. | 8 | OPEN |
| BR-M08-11 | Milestone tình cảm có thể liên kết Anniversary thuộc M05. | 2 | PARTIAL · A2 |
| BR-M08-12 | Thay đổi ngày gốc Anniversary phải phản ánh ở M08, không tạo hai ngày gốc độc lập. | 2 | PARTIAL · A2 |
| BR-M08-13 | Ghi Moment quá khứ không tự tạo Anniversary mới trong M05. | 2 | OPEN |
| BR-M08-14 | Milestone có thể tồn tại mà không có recurrence hằng năm. | 2 | PARTIAL · S |
| BR-M08-15 | Trip/Goal Completed không tự xác nhận Milestone M08; việc tạo nội dung phải theo hành động hợp lệ. | 2 | OPEN |
| BR-M08-16 | Love Letter Draft mặc định chỉ tác giả đọc. | 3 | PARTIAL · B2 |
| BR-M08-17 | Recipient không được thấy Scheduled Letter trước thời điểm trao hợp lệ. | 3 | PARTIAL · B2, W |
| BR-M08-18 | Gửi thư phải có đúng recipient, không suy luận từ Collection rights. | 3 | PARTIAL · B2, E |
| BR-M08-19 | Scheduled Letter có thời điểm và timezone xác định. | 3 | PARTIAL · T, W |
| BR-M08-20 | Không sửa âm thầm nội dung Letter Delivered. | 3 | PARTIAL · B1, B2 |
| BR-M08-21 | Xử lý lại send không tạo nhiều bản Delivered trùng. | 3 | PARTIAL · E, W |
| BR-M08-22 | Không báo đã gửi thành công trước khi có xác nhận delivery thực tế. | 3 | PARTIAL · B3, W |
| BR-M08-23 | Delivered khác Opened; lưu riêng. | 3 | PARTIAL · B1, E |
| BR-M08-24 | Người gửi không mặc định xem được read-history chi tiết của recipient. | 3 | PARTIAL · B2, W |
| BR-M08-25 | Recipient có thể archive/ẩn bản xem cá nhân mà không tự xóa bản lưu hợp lệ của author. | 3 | PARTIAL · B2, W |
| BR-M08-26 | Surprise mới mặc định Private + Secret. | 4 | PARTIAL · R, R2 |
| BR-M08-27 | Recipient không đọc được Surprise bí mật trước reveal. | 4 | PARTIAL · R, R2 |
| BR-M08-28 | Teaser chỉ hiển thị trường tác giả đã cho phép. | 4 | PARTIAL · R, R2 |
| BR-M08-29 | Link Surprise tới M05/M06/M07 không tự đổi quyền của nguồn. | 4 | PARTIAL · R, R2 |
| BR-M08-30 | Đổi lịch reveal phải cập nhật quyền và scheduled notifications còn hợp lệ. | 4 | PARTIAL · R, R2 |
| BR-M08-31 | Revealed không đồng nghĩa recipient đã xem. | 4 | PARTIAL · R, R2 |
| BR-M08-32 | Hủy Surprise không tự xóa Letter, Capsule, Expense hoặc Task nguồn. | 4 | PARTIAL · L |
| BR-M08-33 | Surprise Secret không lộ qua số lượng, search, recent activity, deep link. | 4 | PARTIAL · R, R2 |
| BR-M08-34 | Capsule Draft có thể sửa; Capsule Sealed không sửa trực tiếp nội dung/lịch mở. | 5 | PARTIAL · C2, C3, W |
| BR-M08-35 | Seal phải hoàn tất lưu và khóa nhất quán trước khi chuyển trạng thái thành công. | 5 | PARTIAL · C2, C3, W |
| BR-M08-36 | Nội dung Capsule Sealed không được đọc trước giờ mở qua quyền/giao diện thông thường. | 6 | PARTIAL · snapshot, W |
| BR-M08-37 | Recipient và unlock timestamp phải được xác định hợp lệ trước khi Seal. | 5 | PARTIAL · C2, C3, W |
| BR-M08-38 | Quyền unlock dựa vào thời gian hệ thống đáng tin cậy và timezone xác định. | 5 | PARTIAL · C2, C3, W |
| BR-M08-39 | Chỉnh giờ thiết bị không làm mở Capsule sớm. | 6 | PARTIAL · snapshot, W |
| BR-M08-40 | Đến giờ chỉ trao quyền mở, không auto mark Opened. | 6 | PARTIAL · F, W |
| BR-M08-41 | Mỗi recipient có trạng thái mở riêng khi Capsule dành cho cả hai. | 6 | PARTIAL · F, H, W |
| BR-M08-42 | Snapshot nội dung khi Seal ổn định theo chính sách lưu trữ đã duyệt. | 5 | PARTIAL · C3 |
| BR-M08-43 | Chỉnh nguồn ảnh/Diary không âm thầm sửa Capsule đã khóa. | 5 | PARTIAL · C3 |
| BR-M08-44 | Yêu cầu xóa nguồn phải có xử lý bản Snapshot rõ ràng và đúng quyền. | 8 | OPEN |
| BR-M08-45 | Hủy Capsule ngăn mọi tác vụ reveal/open/notification tương lai không còn hợp lệ. | 6 | PARTIAL · F, z, W, J |
| BR-M08-46 | Lỗi tải state không được tự mở khóa Capsule. | 6 | OPEN |
| BR-M08-47 | Deep link/Search/Export/Preview không vượt trạng thái Sealed. | 6 | PARTIAL · snapshot, H · còn search |
| BR-M08-48 | Kiểm tra quyền unlock lại tại yêu cầu truy cập, không chỉ lúc tải danh sách. | 6 | PARTIAL · F, W |
| BR-M08-49 | Người nhận offline có thể mở muộn hơn unlock time, không bị coi lỗi hoặc hết hạn. | 6 | PARTIAL · F, H, W |
| BR-M08-50 | Không tự xóa Capsule sau lần mở nếu không có yêu cầu. | 6 | PARTIAL · H, W |
| BR-M08-51 | Notification không được là điều kiện duy nhất quyết định Delivered hoặc Unlock Eligible. | 6 | PARTIAL · F, W |
| BR-M08-52 | Scheduled actions phải idempotent: không tạo delivery/open duplicate. | 3 | PARTIAL · E, F |
| BR-M08-53 | Thư hẹn và Capsule hợp lệ phải tiếp tục đến hạn dù tác giả offline. | 3 | PARTIAL · E, F |
| BR-M08-54 | Notification không lộ title/cover/excerpt bí mật trước giờ được phép. | 4 | PARTIAL · R2, F |
| BR-M08-55 | Hủy/thu hồi nội dung vô hiệu hóa notification tương lai khi phù hợp. | 4 | PARTIAL · R2, F |
| BR-M08-56 | Trạng thái chưa trao/đã trao/recipient đã mở phải tách biệt. | 6 | PARTIAL · F, W |
| BR-M08-57 | Chỉnh M05 Anniversary không tự đổi lịch unlock của Capsule Sealed. | 2 | PARTIAL · A2 |
| BR-M08-58 | Notification failure không làm mất quyền mở hợp lệ. | 6 | PARTIAL · F, W |
| BR-M08-59 | Quyền biết tồn tại khác quyền đọc metadata/content. | 4 | PARTIAL · R, R2 |
| BR-M08-60 | Secret không lộ qua Search, Analytics, Export, Notification, Activity Feed. | 4 | PARTIAL · R, R2, d, snapshot · còn các kênh gián tiếp |
| BR-M08-61 | Thu hồi quyền phải ngăn các truy cập mới, kể cả khi tab cũ còn mở. | 7 | PARTIAL · S, H, snapshot |
| BR-M08-62 | ACL M08 không tự thay thế ACL ảnh/Diary/Trip nguồn. | 2 | OPEN |
| BR-M08-63 | Capsule được mở chỉ khi danh tính, thời gian và trạng thái đều hợp lệ. | 6 | OPEN |
| BR-M08-64 | Thay đổi quyền sau Delivered không làm giả lịch sử đã trao. | 3 | PARTIAL · E |
| BR-M08-65 | Không thể hứa thu hồi dữ liệu người đã xem/tải/copy; UI phải không tạo kỳ vọng sai. | 8 | PARTIAL · ExportActions, W |
| BR-M08-66 | Nội dung Secret được bảo vệ mặc định, không phụ thuộc Shared Calendar/Collection. | 4 | PARTIAL · R, R2 |
| BR-M08-67 | Cùng edit Moment không mất thay đổi âm thầm. | 1 | PARTIAL · A1 |
| BR-M08-68 | Personal Perspective có tác giả và quyền riêng rõ. | 1 | PARTIAL · A1, A2 |
| BR-M08-69 | Collaborative Capsule cần xác nhận nội dung cuối trước Seal. | 5 | PARTIAL · C2, C3, C4 |
| BR-M08-70 | Edit đồng thời Seal phải xử lý revision conflict trước khi khóa. | 5 | PARTIAL · C2, C3, C4 |
| BR-M08-71 | Revoked editor không thể lưu thao tác trái quyền. | 1 | OPEN |
| BR-M08-72 | M08 P0 không yêu cầu live cursor hoặc keystroke collaboration. | 1 | OPEN |
| BR-M08-73 | M05 là nguồn Anniversary và recurrence duy nhất. | 2 | OPEN |
| BR-M08-74 | M08 không tự copy Diary/Photobook chỉ vì có related link. | 2 | OPEN |
| BR-M08-75 | M02 là nguồn media gốc; sealed snapshot là bản bảo vệ với chính sách xóa riêng. | 5 | OPEN |
| BR-M08-76 | Trip/Goal Completed không tự tạo Moment/Letter công khai. | 2 | OPEN |
| BR-M08-77 | Delete/Archive Moment không cascade delete đối tượng nguồn. | 8 | OPEN |
| BR-M08-78 | M09 comment/reaction phải kế thừa quyền của nội dung M08 và reveal state. | 7 | OPEN |
| BR-M08-79 | Link nguồn bị xóa/mất quyền phải được xử lý bằng unavailable/redaction hợp lệ. | 2 | OPEN |
| BR-M08-80 | Cross-module synchronization phải tránh Moment/link trùng. | 2 | OPEN |
| BR-M08-81 | Trash/Restore/Export/Backup không thể bypass secrecy hoặc pre-unlock access. | 8 | PARTIAL · d, H, I, W, snapshot, K, R |
| BR-M08-82 | Restore phải giữ recipients, access, delivery/open state, unlock timestamp và snapshot hợp lệ. | 8 | PARTIAL · I, K, I2, R |
| UC-M08-01 | Create Private Moment | 1 | PARTIAL · S |
| UC-M08-02 | Share Moment | 1 | PARTIAL · S |
| UC-M08-03 | Add Personal Perspective | 1 | PARTIAL · A1, A2, W |
| UC-M08-04 | Organize Moment Collection | 1 | PARTIAL · A1, A2, W |
| UC-M08-05 | Link Anniversary/Milestone | 2 | PARTIAL · A2, S |
| UC-M08-06 | Draft Love Letter | 3 | PARTIAL · B1, W |
| UC-M08-07 | Send Love Letter Now | 3 | PARTIAL · B3, E, W |
| UC-M08-08 | Schedule Love Letter | 3 | PARTIAL · T, E, W, B4 |
| UC-M08-09 | Cancel Scheduled Letter | 3 | PARTIAL · B1, E |
| UC-M08-10 | Prepare Secret Surprise | 4 | PARTIAL · R, R2 |
| UC-M08-11 | Reveal Surprise | 4 | PARTIAL · R, R2 |
| UC-M08-12 | Create Time Capsule | 5 | PARTIAL · C2, C3, W |
| UC-M08-13 | Add Capsule Contents | 5 | PARTIAL · C2, C3, W, C4 |
| UC-M08-14 | Seal Time Capsule | 5 | PARTIAL · C2, C3, W, C4 |
| UC-M08-15 | Seal Collaborative Capsule | 5 | PARTIAL · C2, C3, W, C4 |
| UC-M08-16 | Unlock Eligible Capsule | 6 | PARTIAL · F, W |
| UC-M08-17 | Open Time Capsule | 6 | PARTIAL · H, W, snapshot |
| UC-M08-18 | Reject Early Access | 6 | PARTIAL · F, H, W, snapshot |
| UC-M08-19 | Update Permissions | 7 | PARTIAL · F, W |
| UC-M08-20 | Cancel/Restore Capsule | 6 | PARTIAL · I, J, z · còn OP-02 |
| UC-M08-21 | Export Accessible Memories | 8 | PARTIAL · d, H, W, snapshot |
| UC-M08-22 | Resolve Concurrent Changes | 1 | OPEN |
| EX-M08-01 | Tạo Moment thiếu tên | 1 | OPEN |
| EX-M08-02 | Moment xảy ra trong quá khứ | 1 | PARTIAL · S |
| EX-M08-03 | Nhiều Moment cùng ngày | 1 | PARTIAL · S |
| EX-M08-04 | Hai người cùng sửa Moment | 1 | PARTIAL · A1 |
| EX-M08-05 | Thu hồi quyền trong lúc đang sửa | 1 | PARTIAL · A2, S |
| EX-M08-06 | Private Moment vào Shared Collection | 1 | PARTIAL · A1 |
| EX-M08-07 | Xóa Collection | 1 | PARTIAL · A2 |
| EX-M08-08 | Ảnh Moment bị xóa tại M02 | 2 | OPEN |
| EX-M08-09 | Ngày Anniversary M05 đổi | 2 | PARTIAL · A2, S |
| EX-M08-10 | Diary linked bị xóa | 2 | OPEN |
| EX-M08-11 | Draft Letter chưa có recipient | 3 | PARTIAL · B1, W |
| EX-M08-12 | Gửi Letter không body | 3 | PARTIAL · E |
| EX-M08-13 | Scheduled Letter có giờ không hợp lệ | 3 | PARTIAL · T, W |
| EX-M08-14 | Author mất kết nối khi Send | 3 | PARTIAL · W |
| EX-M08-15 | Send duplicated | 3 | PARTIAL · E, W |
| EX-M08-16 | Recipient chưa mở thư | 3 | PARTIAL · E, W |
| EX-M08-17 | Author sửa Delivered Letter | 3 | PARTIAL · B1, B2 |
| EX-M08-18 | Cancel đúng lúc Delivery | 3 | PARTIAL · E |
| EX-M08-19 | Recipient ẩn Letter | 3 | PARTIAL · B2, W |
| EX-M08-20 | Surprise Secret link Calendar | 4 | PARTIAL · R |
| EX-M08-21 | Surprise Secret link Expense | 4 | PARTIAL · R |
| EX-M08-22 | Recipient search Surprise trước reveal | 4 | PARTIAL · R |
| EX-M08-23 | Teaser trước reveal | 4 | PARTIAL · R, R2 |
| EX-M08-24 | Surprise Cancel trước ngày reveal | 4 | PARTIAL · R, R2 |
| EX-M08-25 | Surprise Revealed nhưng chưa xem | 4 | PARTIAL · R, R2 |
| EX-M08-26 | Capsule Draft thiếu recipient | 5 | PARTIAL · C2 |
| EX-M08-27 | Capsule Draft không content | 5 | PARTIAL · C2 |
| EX-M08-28 | Thiếu unlock date/time/timezone | 5 | PARTIAL · C2 |
| EX-M08-29 | Unlock thời điểm đã qua trước Seal | 5 | PARTIAL · C4 |
| EX-M08-30 | DST nonexistent local time | 5 | PARTIAL · W |
| EX-M08-31 | DST ambiguous time | 5 | PARTIAL · W |
| EX-M08-32 | User chỉnh clock client sang tương lai | 6 | PARTIAL · W |
| EX-M08-33 | Recipient đoán URL Capsule Secret | 6 | PARTIAL · W, C3 |
| EX-M08-34 | Creator đọc Capsule Sealed trước hạn | 6 | PARTIAL · C3 |
| EX-M08-35 | Ảnh nguồn sửa sau Seal | 5 | PARTIAL · C3 |
| EX-M08-36 | User yêu cầu xóa bản gốc và snapshot | 8 | OPEN |
| EX-M08-37 | Seal fail halfway | 5 | PARTIAL · C3 |
| EX-M08-38 | B thêm item đúng lúc A Seal | 5 | PARTIAL · C2 |
| EX-M08-39 | Collaborative thiếu B sign-off | 5 | PARTIAL · C2 |
| EX-M08-40 | Recipient offline khi unlock | 6 | PARTIAL · F, W |
| EX-M08-41 | Notification thất bại tại unlock | 6 | PARTIAL · F, W |
| EX-M08-42 | Unlock scheduled task chạy lại | 6 | PARTIAL · F, W |
| EX-M08-43 | A Opened, B chưa | 6 | PARTIAL · F, W |
| EX-M08-44 | Capsule Cancelled nhưng queued task tồn tại | 6 | PARTIAL · F, z, W, J |
| EX-M08-45 | Restore Sealed Capsule | 8 | PARTIAL · I, R |
| EX-M08-46 | Export trước unlock | 8 | PARTIAL · H, snapshot |
| EX-M08-47 | Restore từ backup | 8 | PARTIAL · K, I2, R |
| EX-M08-48 | Revocation với tab cũ | 7 | OPEN |
| EX-M08-49 | Xóa linked source M01–M07 | 2 | OPEN |
| EX-M08-50 | Mất mạng lúc save/open | 9 | OPEN |
| AC-M08-01 | Tạo Moment hợp lệ | 1 | PARTIAL · S |
| AC-M08-02 | Tạo Moment thiếu tên | 1 | OPEN |
| AC-M08-03 | Moment ngày quá khứ | 1 | PARTIAL · A1, S |
| AC-M08-04 | Moment mới không share | 1 | PARTIAL · S |
| AC-M08-05 | Share Moment với B | 1 | PARTIAL · S |
| AC-M08-06 | B không được share | 1 | PARTIAL · S |
| AC-M08-07 | Hai Personal Perspectives | 1 | PARTIAL · A1, W |
| AC-M08-08 | Tạo Collection | 1 | PARTIAL · A1, W |
| AC-M08-09 | Một Moment thuộc nhiều Collection | 1 | PARTIAL · A1 |
| AC-M08-10 | Xóa Collection | 1 | PARTIAL · A2 |
| AC-M08-11 | Liên kết M02 | 2 | PARTIAL L |
| AC-M08-12 | Liên kết Diary M01 | 2 | PARTIAL A3 |
| AC-M08-13 | Liên kết Trip M04 | 2 | PARTIAL A3 |
| AC-M08-14 | Milestone gắn M05 | 2 | PARTIAL · A2, S |
| AC-M08-15 | Timeline nhiều Moment | 1 | PARTIAL · S |
| AC-M08-16 | Tạo Draft Letter | 3 | PARTIAL · B1, W |
| AC-M08-17 | Draft chưa chọn recipient | 3 | PARTIAL · B1, W |
| AC-M08-18 | Send Letter body trống | 3 | PARTIAL · E |
| AC-M08-19 | Send Now | 3 | PARTIAL · B2, W |
| AC-M08-20 | Retry Send | 3 | PARTIAL · B3, E, W |
| AC-M08-21 | Scheduled Letter | 3 | PARTIAL · T, B2, W, B4 |
| AC-M08-22 | B truy cập trước giờ gửi | 3 | PARTIAL · B2, W |
| AC-M08-23 | A offline khi đến giờ gửi | 3 | PARTIAL · E |
| AC-M08-24 | Cancel Scheduled | 3 | PARTIAL · B1, E |
| AC-M08-25 | Author sửa Delivered | 3 | PARTIAL · B1, B2 |
| AC-M08-26 | B chưa đọc | 3 | PARTIAL · B2, E |
| AC-M08-27 | B mở Letter | 3 | PARTIAL · B1, W |
| AC-M08-28 | B Archive | 3 | PARTIAL · B2, W |
| AC-M08-29 | Letter link Anniversary | 3 | PARTIAL · B2 |
| AC-M08-30 | Thông báo thư Scheduled | 3 | PARTIAL · B3, E |
| AC-M08-31 | Tạo Surprise | 4 | PARTIAL · R, R2 |
| AC-M08-32 | B vào Home trước reveal | 4 | OPEN |
| AC-M08-33 | B Search | 4 | PARTIAL · R |
| AC-M08-34 | B truy cập direct URL | 4 | PARTIAL · R |
| AC-M08-35 | B xem Activity Feed | 4 | OPEN |
| AC-M08-36 | B xem counters | 4 | PARTIAL · R2 |
| AC-M08-37 | Teaser chosen | 4 | PARTIAL · R, R2 |
| AC-M08-38 | Linked M06 Private Task | 4 | PARTIAL · A3, R |
| AC-M08-39 | Linked M07 Private Expense | 4 | PARTIAL · A3, R |
| AC-M08-40 | Linked M02 Private asset | 4 | PARTIAL · L |
| AC-M08-41 | Surprise reveal time reached | 4 | PARTIAL · R, R2 |
| AC-M08-42 | Surprise Revealed chưa xem | 4 | PARTIAL · R, R2 |
| AC-M08-43 | Cancel Surprise | 4 | PARTIAL · R, R2 |
| AC-M08-44 | Xóa Surprise | 4 | PARTIAL · L |
| AC-M08-45 | Thay đổi quyền Surprise | 4 | PARTIAL · R2 |
| AC-M08-46 | Tạo Capsule Draft | 5 | PARTIAL · C2, W |
| AC-M08-47 | Capsule không item | 5 | PARTIAL · C2 |
| AC-M08-48 | Capsule không recipient | 5 | PARTIAL · C2 |
| AC-M08-49 | Thiếu date/time/timezone | 5 | PARTIAL · C2, C3, W |
| AC-M08-50 | Seal hợp lệ | 5 | PARTIAL · C2, C3, W, F |
| AC-M08-51 | Seal thất bại | 5 | PARTIAL · C3 |
| AC-M08-52 | Creator xem Sealed trước giờ | 6 | PARTIAL · C3 |
| AC-M08-53 | Recipient xem Sealed trước giờ | 6 | PARTIAL · C3, H, W, snapshot |
| AC-M08-54 | Recipient đổi device clock | 6 | PARTIAL · C3, W, snapshot |
| AC-M08-55 | Secret capsule direct URL | 6 | PARTIAL · C2, C3, H, W, snapshot |
| AC-M08-56 | Media nguồn sửa sau Seal | 5 | PARTIAL · C2, C3, W |
| AC-M08-57 | Concurrent draft edits | 5 | PARTIAL · C2, C3, W |
| AC-M08-58 | Collab Seal thiếu B approval | 5 | PARTIAL · C2, C3, W |
| AC-M08-59 | Draft đổi giữa verify/Seal | 5 | PARTIAL · C2, C4 |
| AC-M08-60 | Đến unlock time | 6 | PARTIAL · F, W, snapshot |
| AC-M08-61 | Offline at unlock | 6 | PARTIAL · F, W |
| AC-M08-62 | A Opened, B not opened | 6 | PARTIAL · F, H, W |
| AC-M08-63 | Retry unlock action | 6 | PARTIAL · F, W, snapshot |
| AC-M08-64 | Cancel Capsule | 6 | PARTIAL · F, z, W, J · còn OP-02 |
| AC-M08-65 | After capsule opened | 6 | PARTIAL · H, W |
| AC-M08-66 | M05 Anniversary date changes | 2 | PARTIAL · A2, S |
| AC-M08-67 | M05 date changes after Seal | 2 | PARTIAL · A2 |
| AC-M08-68 | M04 Trip Completed | 2 | OPEN |
| AC-M08-69 | M06 Goal Completed | 2 | PARTIAL A3 |
| AC-M08-70 | M02 media revoked | 2 | PARTIAL L |
| AC-M08-71 | M01 Diary Private linked | 2 | PARTIAL A3 |
| AC-M08-72 | M09 reaction before capsule reveal | 7 | OPEN |
| AC-M08-73 | Notification failed at unlock | 6 | PARTIAL · F, W |
| AC-M08-74 | Secret Surprise notification | 4 | PARTIAL · R2 |
| AC-M08-75 | Cross-module source multi-link | 2 | PARTIAL A3 |
| AC-M08-76 | Editor revoked while open | 7 | PARTIAL · A2, S |
| AC-M08-77 | Concurrent edit Moment | 1 | PARTIAL · A1 |
| AC-M08-78 | Audit read | 8 | PARTIAL · H, W |
| AC-M08-79 | Soft-delete Moment | 8 | PARTIAL · d, I, W |
| AC-M08-80 | Restore within 30 days | 8 | PARTIAL · d, I, W |
| AC-M08-81 | Restore Sealed Capsule | 8 | PARTIAL · I, R |
| AC-M08-82 | Export before unlock | 8 | PARTIAL · H, snapshot |
| AC-M08-83 | Backup/Restore | 8 | PARTIAL · K, I2, R · còn OP-01 |
| AC-M08-84 | P0 on mobile & desktop | 9 | OPEN |
| AC-M08-85 | Network loss save/open | 9 | PARTIAL · W, S, J, I2 |
| QA-M08-01 | A tạo Moment ngày quá khứ, nhập sau 2 năm | 1 | PARTIAL · A1, S |
| QA-M08-02 | Shared Moment, A/B cùng viết perspective | 1 | PARTIAL · A1, W |
| QA-M08-03 | Moment Private thuộc Shared Collection | 1 | PARTIAL · A1 |
| QA-M08-04 | Letter A→B, send now bị double click và worker retry | 3 | PARTIAL · E, B3, W |
| QA-M08-05 | Letter hẹn gửi, B mở direct URL trước giờ | 3 | PARTIAL · B2, W |
| QA-M08-06 | Cancel Letter cùng thời điểm delivery | 3 | PARTIAL · E |
| QA-M08-07 | A chuẩn bị Secret Surprise, link M06 Private Task/M07 Private Expense | 4 | PARTIAL · A3, R |
| QA-M08-08 | A bật Teaser chọn 1 message vô hại | 4 | PARTIAL · R, R2 |
| QA-M08-09 | Capsule Draft không recipient/item/zone | 5 | PARTIAL · C2, C3, W |
| QA-M08-10 | Capsule có ảnh P1, ảnh được chỉnh sửa tại M02 sau Seal | 5 | PARTIAL · snapshot · ảnh |
| QA-M08-11 | Capsule unlock ngày tương lai; B chỉnh đồng hồ thiết bị | 6 | PARTIAL · snapshot, W · giờ thiết bị 2100 |
| QA-M08-12 | Collaborative Capsule v5 A confirm, B thêm ảnh => v6 | 5 | PARTIAL · C2, C3 · ảnh ở v6 |
| QA-M08-13 | Capsule A+B, đến giờ A Opened, B offline | 6 | PARTIAL · c, F, H, W |
| QA-M08-14 | Capsule Cancelled trước hạn nhưng còn queued job | 6 | PARTIAL · F, z, W, J |
| QA-M08-15 | Restore capsule sealed từ backup | 8 | PARTIAL · K, I2, R · còn review |
| QA-M08-16 | Export của B khi Capsule Secret chưa đến hạn | 8 | PARTIAL · d, H, snapshot |
| QA-M08-17 | Revoke B khi B giữ tab editor cũ | 7 | PARTIAL · A2, S |
| QA-M08-18 | M05 Anniversary được dời sau Capsule sealed | 2 | PARTIAL · A2, S |
| QA-M08-19 | M02 source media bị xóa/xin xóa mọi phiên bản | 8 | OPEN |
| QA-M08-20 | Send/Seal/Unlock/Restore bị mất mạng giữa các bước | 9 | PARTIAL · W mất phản hồi Send, Seal, Unlock, I2 mất phản hồi Restore Thùng rác và Backup, J, d, C3 |
