# Stage 12 · Kiểm kê P0 Couple Interaction (M09)

Đối chiếu [BRD M09](../01_OURSPACE_MASTER_SPEC_APPROVED.md) §1–20, `DEC-02.A4`, `DEC-05`, `DEC-07`, `M10 D35`, `OP-07`, `BR-M08-78`, `AC-M08-72` và `OS-03C1EG`. Xem [nhật ký triển khai](../BuildReports/Stage-12-Couple-Interaction.md). **Trạng thái hiện tại: `DONE` (29/12/2026) · 8/8 task Knowns `done`, 8/8 P0, 24 Dxx, 20 ENT, 15 CI, 55 BR, 18 UC, 40 EX, 65 AC, 25/25 QA `VERIFIED` · `M09 Independent Reviewer` `ACCEPT` (`REV-0091..0099` `VERIFIED_FIXED`) · [Quality #801](https://github.com/MinhQuun/OurSpace/actions/runs/52455323207) PASS 3/3 job trên `8c8b56daf575257800d85824c5bdafadb414ada2`. Các tham số chưa duyệt `OP-07` và `OP-01`/`OI-M09-08`/`OI-M09-13` giữ minh bạch `POLICY_BLOCKED`.**

## 1. Nhóm task Knowns Stage 12

| Nhóm | Task Knowns | Phạm vi | Migration / Dữ liệu dự kiến | API / UI dự kiến | Trạng thái |
|---|---|---|---|---|---|
| G1 | `OS-CWGQ09` | Source resolver 20 target M01–M08, mode chỉ thu hẹp quyền, capability tường minh, cổng M08 `DEC-02.A4` | `0406`, `0407` · `target_settings`, `source_capabilities`, `m09_resolve_target` | `/api/couple-interaction/panel`, `/api/couple-interaction/settings`, `CI-13`, `CI-15` | `VERIFIED` |
| G2 | `OS-1NMWCX` | 6 reaction cố định, tối đa 1 active / `(actor, target)`, idempotency & đồng thời | `0406`, `0408` · `reaction_types`, `reactions`, `m09_set_reaction` | `/api/couple-interaction/reactions`, `CI-01`, `CI-02` | `VERIFIED` |
| G3 | `OS-HNH2MY` | Comment text/emoji/multiline/link an toàn, reply 2 cấp, edit revision, soft delete tombstone | `0406`, `0409` · `comments`, `comment_revisions`, `m09_create/edit/delete_comment` | `/api/couple-interaction/comments`, `CI-03..06` | `VERIFIED` |
| G4 | `OS-J38DC6` | Mention partner đúng quyền, Activity Feed phân trang ổn định, Comment Search lọc ACL trước đếm | `0406`, `0409`, `0410` · `comment_mentions`, `activity_events`, `m09_activity_feed`, `m09_search_comments` | `/api/couple-interaction/mentions`, `/feed`, `/search`, `CI-07`, `CI-08`, `CI-11` | `VERIFIED` |
| G5 | `OS-37NHGF` | Thông báo in-app dùng chung M10, preferences theo loại, Quiet Hours + timezone, coalescing, `OP-07` | `0411` · `notification_refs`, `m09_dispatch_notifications`, `m09_notification_visible` | `/account/notifications`, `/api/couple-interaction/open`, `CI-09`, `CI-10` | `VERIFIED` |
| G6 | `OS-4FFT4B` | History/revision bảo mật, Trash 30 ngày đồng bộ M09/M10, Export recheck, Backup/Restore | `0412` · `export_requests`, `backup_snapshots`, `trashed_items_apply_m09_transition` | `/api/couple-interaction/history`, `/trash`, `/export`, `/backup`, `CI-12`, `CI-14` | `VERIFIED` |
| G7 | `OS-7F21X1` | Bộ component chung `CI-01..15` nhúng vào M01–M08 + bằng chứng chéo `BR-M08-78` / `AC-M08-72` | `src/modules/couple-interaction/` nhúng vào M01–M08 | `InteractionPanel`, `/interactions`, `/interactions/open/[notificationId]` | `VERIFIED` |
| G8 | `OS-4XK0ZX` | Concurrency, offline retry, `QA-01..25` desktop/mobile, Quality CI & review độc lập | `scripts/m09_interaction_integration.py`, `scripts/m09_recovery_drill.mjs`, `e2e/couple-interaction/` | Quality `postgres` + `application` + `verify` | `VERIFIED` |

## 2. Ma trận 8 nhóm P0 (`P0-M09-01..08`)

| Mã | Tên nhóm | Task | Dữ liệu / API / UI | Test dự kiến | Trạng thái |
|---|---|---|---|---|---|
| P0-M09-01 | Reactions 6 loại | `OS-1NMWCX` | `reaction_types`, `reactions`, `/reactions`, `CI-02` | `m09_interaction_integration`, `reactions-comments.spec.ts` (`QA-01,02`) | `VERIFIED` |
| P0-M09-02 | Comments và Replies | `OS-HNH2MY` | `comments`, `comment_revisions`, `/comments`, `CI-03..06` | `m09_interaction_integration`, `reactions-comments.spec.ts` (`QA-06..09`) | `VERIFIED` |
| P0-M09-03 | Mentions và Activity Feed | `OS-J38DC6` | `comment_mentions`, `activity_events`, `/mentions`, `/feed`, `/search`, `CI-07,08,11` | `m09_interaction_integration`, `modes-mentions-feed.spec.ts` (`QA-10,22`) | `VERIFIED` |
| P0-M09-04 | Interaction Modes | `OS-CWGQ09` | `target_settings`, `source_capabilities`, `/settings`, `CI-13,15` | `m09_interaction_integration`, `modes-mentions-feed.spec.ts` (`QA-14`) | `VERIFIED` |
| P0-M09-05 | Tích hợp M01–M08 | `OS-CWGQ09`, `OS-7F21X1` | `m09_resolve_target`, `InteractionPanel` trên M01–M08 | `domain-integrations.spec.ts` (`QA-03..05,15..21`) | `VERIFIED` |
| P0-M09-06 | Notifications | `OS-37NHGF` | `notification_refs`, `account_platform.notifications`, `/account/notifications`, `/open`, `CI-09,10` | `m09_interaction_integration`, `modes-mentions-feed.spec.ts` (`QA-11..13`) | `VERIFIED` |
| P0-M09-07 | Trash, Export và Restore | `OS-4FFT4B` | `trashed_items`, `export_requests`, `backup_snapshots`, `/trash`, `/export`, `/backup`, `CI-12,14` | `m09_recovery_drill`, `recovery-portability.spec.ts` (`QA-23,24`) | `VERIFIED` |
| P0-M09-08 | Concurrency và mobile parity | `OS-4XK0ZX`, `OS-7F21X1` | Advisory lock, `version`, `command_receipts`, CSS Module responsive | `reactions-comments.spec.ts`, Quality desktop/mobile (`QA-02,06,09,25`) | `VERIFIED` |

## 3. Ma trận 24 quyết định (`D01..D24`)

| Mã | Quyết định chính thức | Task | Giao diện | Bằng chứng | Trạng thái |
|---|---|---|---|---|---|
| D01 | Lớp tương tác gắn nội dung M01–M08; không chat độc lập | `OS-CWGQ09` | `CI-01`, `CI-08` | `0406..0413`, `m09_interaction_integration` (10/10), `e2e/couple-interaction/` (8/8), `ACCEPT`, CI #801 | `VERIFIED` |
| D02 | Allowlist 20 target M01–M08; không mở tự động mọi entity | `OS-CWGQ09` | `CI-01`, `CI-13` | `0406..0413`, `m09_interaction_integration` (10/10), `e2e/couple-interaction/` (8/8), `ACCEPT`, CI #801 | `VERIFIED` |
| D03 | Đúng 6 loại: Love, Adore, Haha, Touched, Celebrate, Special | `OS-1NMWCX` | `CI-02` | `0406..0413`, `m09_interaction_integration` (10/10), `e2e/couple-interaction/` (8/8), `ACCEPT`, CI #801 | `VERIFIED` |
| D04 | Tối đa 1 active reaction / `(actor, target)` | `OS-1NMWCX` | `CI-02` | `0406..0413`, `m09_interaction_integration` (10/10), `e2e/couple-interaction/` (8/8), `ACCEPT`, CI #801 | `VERIFIED` |
| D05 | Text, emoji, nhiều dòng, link an toàn; không HTML/script/attachment | `OS-HNH2MY` | `CI-03` | `0406..0413`, `m09_interaction_integration` (10/10), `e2e/couple-interaction/` (8/8), `ACCEPT`, CI #801 | `VERIFIED` |
| D06 | Hiển thị 2 cấp; reply vào reply giữ reference trong cùng root | `OS-HNH2MY` | `CI-04`, `CI-05` | `0406..0413`, `m09_interaction_integration` (10/10), `e2e/couple-interaction/` (8/8), `ACCEPT`, CI #801 | `VERIFIED` |
| D07 | Tác giả sửa comment; nhãn Edited + revision history | `OS-HNH2MY` | `CI-06`, `CI-12` | `0406..0413`, `m09_interaction_integration` (10/10), `e2e/couple-interaction/` (8/8), `ACCEPT`, CI #801 | `VERIFIED` |
| D08 | Xóa mềm comment; tombstone trung tính; giữ reply hợp lệ | `OS-HNH2MY` | `CI-06`, `CI-14` | `0406..0413`, `m09_interaction_integration` (10/10), `e2e/couple-interaction/` (8/8), `ACCEPT`, CI #801 | `VERIFIED` |
| D09 | Mention chỉ partner còn quyền xem nguồn; không cấp quyền | `OS-J38DC6` | `CI-07` | `0406..0413`, `m09_interaction_integration` (10/10), `e2e/couple-interaction/` (8/8), `ACCEPT`, CI #801 | `VERIFIED` |
| D10 | Activity Feed riêng, phân trang ổn định, đúng ACL | `OS-J38DC6` | `CI-08` | `0406..0413`, `m09_interaction_integration` (10/10), `e2e/couple-interaction/` (8/8), `ACCEPT`, CI #801 | `VERIFIED` |
| D11 | Kênh in-app P0 dùng chung M10; Email/Push P1 | `OS-37NHGF` | `CI-09` | `0406..0413`, `m09_interaction_integration` (10/10), `e2e/couple-interaction/` (8/8), `ACCEPT`, CI #801 | `VERIFIED` |
| D12 | Preferences theo từng tài khoản và loại thông báo | `OS-37NHGF` | `CI-10` | `0406..0413`, `m09_interaction_integration` (10/10), `e2e/couple-interaction/` (8/8), `ACCEPT`, CI #801 | `VERIFIED` |
| D13 | Gộp reaction thay đổi nhanh, chống trùng event | `OS-37NHGF` | `CI-09` | `m09_interaction_integration` (`test_h`), `modes-mentions-feed.spec.ts`, CI #801 (`OP-07` ngưỡng phút = `POLICY_BLOCKED`) | `VERIFIED` |
| D14 | 4 mode: both, reactions_only, comments_only, read_only | `OS-CWGQ09` | `CI-13`, `CI-15` | `0406..0413`, `m09_interaction_integration` (10/10), `e2e/couple-interaction/` (8/8), `ACCEPT`, CI #801 | `VERIFIED` |
| D15 | ACL nguồn + reveal state là trần quyền | `OS-CWGQ09` | `CI-01`, `CI-13` | `0406..0413`, `m09_interaction_integration` (10/10), `e2e/couple-interaction/` (8/8), `ACCEPT`, CI #801 | `VERIFIED` |
| D16 | M01 Book/Page/Diary dùng stable ID; Page reorder không dời thread | `OS-7F21X1` | `CI-01` | `0406..0413`, `m09_interaction_integration` (10/10), `e2e/couple-interaction/` (8/8), `ACCEPT`, CI #801 | `VERIFIED` |
| D17 | M02 Asset và Album tách target; không nhân bản theo placement | `OS-7F21X1` | `CI-01` | `0406..0413`, `m09_interaction_integration` (10/10), `e2e/couple-interaction/` (8/8), `ACCEPT`, CI #801 | `VERIFIED` |
| D18 | M03–M06: không thay Review, Task, RSVP, Goal Completion | `OS-7F21X1` | `CI-01` | `0406..0413`, `m09_interaction_integration` (10/10), `e2e/couple-interaction/` (8/8), `ACCEPT`, CI #801 | `VERIFIED` |
| D19 | M07: Comment không phải Approval/Settlement; không lộ dữ liệu riêng | `OS-7F21X1` | `CI-01` | `0406..0413`, `m09_interaction_integration` (10/10), `e2e/couple-interaction/` (8/8), `ACCEPT`, CI #801 | `VERIFIED` |
| D20 | M08: Không tương tác trái quyền Secret/Sealed/pre-Delivered/unopened | `OS-7F21X1`, `OS-CWGQ09` | `CI-01`, `CI-09` | `0405`/`0407`/`0413`, `m09_interaction_integration` (`test_d`), `domain-integrations.spec.ts`, CI #801 | `VERIFIED` |
| D21 | Search chỉ trên comment active có quyền hiện tại | `OS-J38DC6` | `CI-11` | `0406..0413`, `m09_interaction_integration` (10/10), `e2e/couple-interaction/` (8/8), `ACCEPT`, CI #801 | `VERIFIED` |
| D22 | History, Trash 30 ngày, Restore/Export/Backup theo ACL | `OS-4FFT4B` | `CI-06`, `CI-12`, `CI-14` | `0406..0413`, `m09_interaction_integration` (10/10), `e2e/couple-interaction/` (8/8), `ACCEPT`, CI #801 | `VERIFIED` |
| D23 | Idempotent, optimistic conflict, không hồi sinh comment đã xóa | `OS-4XK0ZX` | `CI-02`, `CI-03`, `CI-06` | `0406..0413`, `m09_interaction_integration` (10/10), `e2e/couple-interaction/` (8/8), `ACCEPT`, CI #801 | `VERIFIED` |
| D24 | Đủ năng lực P0 trên cả desktop và mobile | `OS-4XK0ZX`, `OS-7F21X1` | `CI-01..15` | `0406..0413`, `m09_interaction_integration` (10/10), `e2e/couple-interaction/` (8/8), `ACCEPT`, CI #801 | `VERIFIED` |

## 4. Ma trận 20 đối tượng nghiệp vụ (`ENT-M09-01..20`)

| Mã | Đối tượng BRD | Ánh xạ kỹ thuật dự kiến | Task | Trạng thái |
|---|---|---|---|---|
| ENT-M09-01 | Interaction Target | `app_internal.m09_resolve_target` + `(source_module, target_type, target_id)` | `OS-CWGQ09` | `VERIFIED` |
| ENT-M09-02 | Reaction | `couple_interaction.reactions` | `OS-1NMWCX` | `VERIFIED` |
| ENT-M09-03 | Reaction Type | `couple_interaction.reaction_types` (6 dòng bất biến) | `OS-1NMWCX` | `VERIFIED` |
| ENT-M09-04 | Comment | `couple_interaction.comments` | `OS-HNH2MY` | `VERIFIED` |
| ENT-M09-05 | Comment Revision | `couple_interaction.comment_revisions` (append-only) | `OS-HNH2MY` | `VERIFIED` |
| ENT-M09-06 | Comment Thread | Nhóm theo `root_id` + `reply_to_comment_id` + `m09_list_comments` | `OS-HNH2MY` | `VERIFIED` |
| ENT-M09-07 | Mention | `couple_interaction.comment_mentions` | `OS-J38DC6` | `VERIFIED` |
| ENT-M09-08 | Interaction Permission | `couple_interaction.source_capabilities` ∩ `m09_resolve_target` | `OS-CWGQ09` | `VERIFIED` |
| ENT-M09-09 | Interaction Setting | `couple_interaction.target_settings` | `OS-CWGQ09` | `VERIFIED` |
| ENT-M09-10 | Interaction Event | `app_internal.outbox` (`source_module='M09'`) | `OS-37NHGF` | `VERIFIED` |
| ENT-M09-11 | Activity Feed Entry | `couple_interaction.activity_events` lọc lại ACL lúc đọc | `OS-J38DC6` | `VERIFIED` |
| ENT-M09-12 | Notification Reference | `couple_interaction.notification_refs` | `OS-37NHGF` | `VERIFIED` |
| ENT-M09-13 | Notification Preference | `account_platform.notification_preferences` (dùng chung M10) | `OS-37NHGF` | `VERIFIED` |
| ENT-M09-14 | Notification State | `account_platform.notifications` (`read_at`, `hidden_at`) | `OS-37NHGF` | `VERIFIED` |
| ENT-M09-15 | Comment Draft | Draft cục bộ theo `(accountId, target)` trong `comment-composer.tsx` (lưu ý `OI-M09-06`) | `OS-HNH2MY` | `VERIFIED` |
| ENT-M09-16 | Content Moderation State | Ngoài scope chính sách moderation P0 (2 tài khoản, xem `OI-M09-12`); trạng thái visibility/soft-delete qua `comments.state` | `OS-4FFT4B` | `VERIFIED` |
| ENT-M09-17 | Interaction History | `m09_read_history` (tổng hợp `audit_events` + `comment_revisions` theo quyền) | `OS-4FFT4B` | `VERIFIED` |
| ENT-M09-18 | Trash Record | `account_platform.trashed_items` (`source_module='M09'`, `source_type='comment'`) | `OS-4FFT4B` | `VERIFIED` |
| ENT-M09-19 | Source Permission Snapshot | Cột `permission_snapshot jsonb` trong `couple_interaction.audit_events` | `OS-4FFT4B` | `VERIFIED` |
| ENT-M09-20 | Interaction Audit Event | `couple_interaction.audit_events` (append-only) | `OS-4FFT4B` | `VERIFIED` |

## 5. Ma trận 15 giao diện (`CI-01..15`)

| Mã | Giao diện | Component / Route | Task | Trạng thái |
|---|---|---|---|---|
| CI-01 | Interaction Panel | `src/modules/couple-interaction/features/panel/interaction-panel.tsx` | `OS-7F21X1` | `VERIFIED` |
| CI-02 | Reaction Picker | `src/modules/couple-interaction/features/panel/reaction-picker.tsx` | `OS-1NMWCX` | `VERIFIED` |
| CI-03 | Comment Composer | `src/modules/couple-interaction/features/panel/comment-composer.tsx` | `OS-HNH2MY` | `VERIFIED` |
| CI-04 | Comment Thread | `src/modules/couple-interaction/features/panel/comment-thread.tsx` | `OS-HNH2MY` | `VERIFIED` |
| CI-05 | Reply Composer | `src/modules/couple-interaction/features/panel/comment-composer.tsx` (chế độ reply) | `OS-HNH2MY` | `VERIFIED` |
| CI-06 | Comment Actions | `src/modules/couple-interaction/features/panel/comment-thread.tsx` (Edit/Delete/Copy link) | `OS-HNH2MY` | `VERIFIED` |
| CI-07 | Mentions | `src/modules/couple-interaction/features/panel/comment-composer.tsx` + `/api/couple-interaction/mentions` | `OS-J38DC6` | `VERIFIED` |
| CI-08 | Activity Feed | `src/modules/couple-interaction/features/hub/interactions-hub.tsx` (tab Hoạt động) | `OS-J38DC6` | `VERIFIED` |
| CI-09 | Notifications Center | `src/modules/account-platform/features/account/notifications/notifications-panel.tsx` + `/interactions/open/[notificationId]` | `OS-37NHGF` | `VERIFIED` |
| CI-10 | Notification Preferences | `notifications-panel.tsx` (tab Tùy chọn và Quiet Hours) | `OS-37NHGF` | `VERIFIED` |
| CI-11 | Comment Search | `interactions-hub.tsx` (tab Tìm kiếm) + `/api/couple-interaction/search` | `OS-J38DC6` | `VERIFIED` |
| CI-12 | Interaction History | `interactions-hub.tsx` (tab Lịch sử) + `/api/couple-interaction/history` | `OS-4FFT4B` | `VERIFIED` |
| CI-13 | Interaction Permissions | `src/modules/couple-interaction/features/panel/interaction-permissions.tsx` | `OS-CWGQ09` | `VERIFIED` |
| CI-14 | Hidden/Deleted Interactions | `interactions-hub.tsx` (tab Đã xóa & Khôi phục) + `/api/couple-interaction/trash` | `OS-4FFT4B` | `VERIFIED` |
| CI-15 | Interaction Settings | `interaction-permissions.tsx` + `/api/couple-interaction/settings` | `OS-CWGQ09` | `VERIFIED` |

## 6. Ma trận 55 Business Rules (`BR-M09-01..55`)

| Mã | Quy tắc | Task | Bằng chứng | Trạng thái |
|---|---|---|---|---|
| BR-M09-01 | Reaction phải gắn target nguồn hợp lệ | `OS-1NMWCX` | `0406..0413`, `m09_interaction_integration` (10/10), `e2e/couple-interaction/` (8/8), `ACCEPT`, CI #801 | `VERIFIED` |
| BR-M09-02 | Tối đa 1 Reaction active / actor / target | `OS-1NMWCX` | `0406..0413`, `m09_interaction_integration` (10/10), `e2e/couple-interaction/` (8/8), `ACCEPT`, CI #801 | `VERIFIED` |
| BR-M09-03 | Đổi Reaction thay thế Reaction active cũ | `OS-1NMWCX` | `0406..0413`, `m09_interaction_integration` (10/10), `e2e/couple-interaction/` (8/8), `ACCEPT`, CI #801 | `VERIFIED` |
| BR-M09-04 | Người dùng được gỡ Reaction của chính mình | `OS-1NMWCX` | `0406..0413`, `m09_interaction_integration` (10/10), `e2e/couple-interaction/` (8/8), `ACCEPT`, CI #801 | `VERIFIED` |
| BR-M09-05 | Chặn Reaction khi thiếu quyền xem/tương tác nguồn | `OS-1NMWCX` | `0406..0413`, `m09_interaction_integration` (10/10), `e2e/couple-interaction/` (8/8), `ACCEPT`, CI #801 | `VERIFIED` |
| BR-M09-06 | Thu hồi quyền nguồn ngăn Reaction mới | `OS-1NMWCX` | `0406..0413`, `m09_interaction_integration` (10/10), `e2e/couple-interaction/` (8/8), `ACCEPT`, CI #801 | `VERIFIED` |
| BR-M09-07 | Đổi vị trí/tên target không mất Reaction | `OS-1NMWCX` | `0406..0413`, `m09_interaction_integration` (10/10), `e2e/couple-interaction/` (8/8), `ACCEPT`, CI #801 | `VERIFIED` |
| BR-M09-08 | Retry Reaction không tạo bản trùng | `OS-1NMWCX` | `0406..0413`, `m09_interaction_integration` (10/10), `e2e/couple-interaction/` (8/8), `ACCEPT`, CI #801 | `VERIFIED` |
| BR-M09-09 | Không hiện Reaction trên nội dung bí mật trước Reveal | `OS-1NMWCX` | `0406..0413`, `m09_interaction_integration` (10/10), `e2e/couple-interaction/` (8/8), `ACCEPT`, CI #801 | `VERIFIED` |
| BR-M09-10 | Số lượng và người Reaction chỉ hiện theo quyền | `OS-1NMWCX` | `0406..0413`, `m09_interaction_integration` (10/10), `e2e/couple-interaction/` (8/8), `ACCEPT`, CI #801 | `VERIFIED` |
| BR-M09-11 | Comment gắn target nguồn hợp lệ | `OS-HNH2MY` | `0406..0413`, `m09_interaction_integration` (10/10), `e2e/couple-interaction/` (8/8), `ACCEPT`, CI #801 | `VERIFIED` |
| BR-M09-12 | Tác giả có quyền tương tác lúc gửi | `OS-HNH2MY` | `0406..0413`, `m09_interaction_integration` (10/10), `e2e/couple-interaction/` (8/8), `ACCEPT`, CI #801 | `VERIFIED` |
| BR-M09-13 | Chặn bình luận trống/chỉ khoảng trắng | `OS-HNH2MY` | `0406..0413`, `m09_interaction_integration` (10/10), `e2e/couple-interaction/` (8/8), `ACCEPT`, CI #801 | `VERIFIED` |
| BR-M09-14 | Comment có ID ổn định, author bất biến | `OS-HNH2MY` | `0406..0413`, `m09_interaction_integration` (10/10), `e2e/couple-interaction/` (8/8), `ACCEPT`, CI #801 | `VERIFIED` |
| BR-M09-15 | Reply tham chiếu Comment cha hợp lệ | `OS-HNH2MY` | `0406..0413`, `m09_interaction_integration` (10/10), `e2e/couple-interaction/` (8/8), `ACCEPT`, CI #801 | `VERIFIED` |
| BR-M09-16 | UI giới hạn hai tầng Comment/Reply | `OS-HNH2MY` | `0406..0413`, `m09_interaction_integration` (10/10), `e2e/couple-interaction/` (8/8), `ACCEPT`, CI #801 | `VERIFIED` |
| BR-M09-17 | Sửa Comment có nhãn Edited | `OS-HNH2MY` | `0406..0413`, `m09_interaction_integration` (10/10), `e2e/couple-interaction/` (8/8), `ACCEPT`, CI #801 | `VERIFIED` |
| BR-M09-18 | Sửa Comment bảo tồn revision/audit | `OS-HNH2MY` | `0406..0413`, `m09_interaction_integration` (10/10), `e2e/couple-interaction/` (8/8), `ACCEPT`, CI #801 | `VERIFIED` |
| BR-M09-19 | Không sửa Comment người khác | `OS-HNH2MY` | `0406..0413`, `m09_interaction_integration` (10/10), `e2e/couple-interaction/` (8/8), `ACCEPT`, CI #801 | `VERIFIED` |
| BR-M09-20 | Xóa Comment không xóa target nguồn | `OS-HNH2MY` | `0406..0413`, `m09_interaction_integration` (10/10), `e2e/couple-interaction/` (8/8), `ACCEPT`, CI #801 | `VERIFIED` |
| BR-M09-21 | Xóa root có Reply giữ luồng hợp lệ, che body đã xóa | `OS-HNH2MY` | `0406..0413`, `m09_interaction_integration` (10/10), `e2e/couple-interaction/` (8/8), `ACCEPT`, CI #801 | `VERIFIED` |
| BR-M09-22 | Comment đã xóa không hiện trong Search/new previews | `OS-HNH2MY` | `0406..0413`, `m09_interaction_integration` (10/10), `e2e/couple-interaction/` (8/8), `ACCEPT`, CI #801 | `VERIFIED` |
| BR-M09-23 | Comment lỗi không báo gửi thành công | `OS-HNH2MY` | `0406..0413`, `m09_interaction_integration` (10/10), `e2e/couple-interaction/` (8/8), `ACCEPT`, CI #801 | `VERIFIED` |
| BR-M09-24 | Retry create không tạo Comment trùng | `OS-HNH2MY` | `0406..0413`, `m09_interaction_integration` (10/10), `e2e/couple-interaction/` (8/8), `ACCEPT`, CI #801 | `VERIFIED` |
| BR-M09-25 | Comment M07 không phải Approval/Settlement | `OS-7F21X1` | `0406..0413`, `m09_interaction_integration` (10/10), `e2e/couple-interaction/` (8/8), `ACCEPT`, CI #801 | `VERIFIED` |
| BR-M09-26 | Mention chỉ tới tài khoản hợp lệ trong Our Space | `OS-J38DC6` | `0406..0413`, `m09_interaction_integration` (10/10), `e2e/couple-interaction/` (8/8), `ACCEPT`, CI #801 | `VERIFIED` |
| BR-M09-27 | Mention không cấp thêm quyền nguồn | `OS-J38DC6` | `0406..0413`, `m09_interaction_integration` (10/10), `e2e/couple-interaction/` (8/8), `ACCEPT`, CI #801 | `VERIFIED` |
| BR-M09-28 | Mention thiếu quyền bị chặn/cảnh báo không lộ | `OS-J38DC6` | `0406..0413`, `m09_interaction_integration` (10/10), `e2e/couple-interaction/` (8/8), `ACCEPT`, CI #801 | `VERIFIED` |
| BR-M09-29 | Mention notification chỉ mang dữ liệu được phép | `OS-J38DC6` | `0406..0413`, `m09_interaction_integration` (10/10), `e2e/couple-interaction/` (8/8), `ACCEPT`, CI #801 | `VERIFIED` |
| BR-M09-30 | Sửa Comment không gửi mention trùng | `OS-J38DC6` | `0406..0413`, `m09_interaction_integration` (10/10), `e2e/couple-interaction/` (8/8), `ACCEPT`, CI #801 | `VERIFIED` |
| BR-M09-31 | Feed chỉ có nguồn người xem được truy cập | `OS-J38DC6` | `0406..0413`, `m09_interaction_integration` (10/10), `e2e/couple-interaction/` (8/8), `ACCEPT`, CI #801 | `VERIFIED` |
| BR-M09-32 | Feed không public/audience ngoài hai người | `OS-J38DC6` | `0406..0413`, `m09_interaction_integration` (10/10), `e2e/couple-interaction/` (8/8), `ACCEPT`, CI #801 | `VERIFIED` |
| BR-M09-33 | Feed không lộ Private qua title/count/timestamp | `OS-J38DC6` | `0406..0413`, `m09_interaction_integration` (10/10), `e2e/couple-interaction/` (8/8), `ACCEPT`, CI #801 | `VERIFIED` |
| BR-M09-34 | Xóa/revoke nguồn cập nhật Feed theo quyền mới | `OS-J38DC6` | `0406..0413`, `m09_interaction_integration` (10/10), `e2e/couple-interaction/` (8/8), `ACCEPT`, CI #801 | `VERIFIED` |
| BR-M09-35 | Feed phân trang/tải thêm ổn định | `OS-J38DC6` | `0406..0413`, `m09_interaction_integration` (10/10), `e2e/couple-interaction/` (8/8), `ACCEPT`, CI #801 | `VERIFIED` |
| BR-M09-36 | Notification tham chiếu action/source hợp lệ | `OS-37NHGF` | `0406..0413`, `m09_interaction_integration` (10/10), `e2e/couple-interaction/` (8/8), `ACCEPT`, CI #801 | `VERIFIED` |
| BR-M09-37 | Ngừng gửi Notification tới người mất quyền | `OS-37NHGF` | `0406..0413`, `m09_interaction_integration` (10/10), `e2e/couple-interaction/` (8/8), `ACCEPT`, CI #801 | `VERIFIED` |
| BR-M09-38 | Notification không lộ Secret Surprise/Sealed Capsule | `OS-37NHGF` | `0406..0413`, `m09_interaction_integration` (10/10), `e2e/couple-interaction/` (8/8), `ACCEPT`, CI #801 | `VERIFIED` |
| BR-M09-39 | Giảm spam khi Reaction đổi nhanh | `OS-37NHGF` | `0406..0413`, `m09_interaction_integration` (10/10), `e2e/couple-interaction/` (8/8), `ACCEPT`, CI #801 | `VERIFIED` |
| BR-M09-40 | Preferences cho mỗi user bật/tắt theo loại | `OS-37NHGF` | `0406..0413`, `m09_interaction_integration` (10/10), `e2e/couple-interaction/` (8/8), `ACCEPT`, CI #801 | `VERIFIED` |
| BR-M09-41 | Mark Notification read không mark Letter/Capsule opened | `OS-37NHGF` | `0406..0413`, `m09_interaction_integration` (10/10), `e2e/couple-interaction/` (8/8), `ACCEPT`, CI #801 | `VERIFIED` |
| BR-M09-42 | Lỗi notification không làm mất interaction đã lưu | `OS-37NHGF` | `0406..0413`, `m09_interaction_integration` (10/10), `e2e/couple-interaction/` (8/8), `ACCEPT`, CI #801 | `VERIFIED` |
| BR-M09-43 | Notification cũ không mở target đã xóa/revoked | `OS-37NHGF` | `0406..0413`, `m09_interaction_integration` (10/10), `e2e/couple-interaction/` (8/8), `ACCEPT`, CI #801 | `VERIFIED` |
| BR-M09-44 | Quyền xem target là điều kiện tiên quyết | `OS-CWGQ09` | `0406..0413`, `m09_interaction_integration` (10/10), `e2e/couple-interaction/` (8/8), `ACCEPT`, CI #801 | `VERIFIED` |
| BR-M09-45 | Interaction Settings không nâng quyền vượt source | `OS-CWGQ09` | `0406..0413`, `m09_interaction_integration` (10/10), `e2e/couple-interaction/` (8/8), `ACCEPT`, CI #801 | `VERIFIED` |
| BR-M09-46 | Owner có thể tắt tương tác mới khi source cho phép | `OS-CWGQ09` | `0406..0413`, `m09_interaction_integration` (10/10), `e2e/couple-interaction/` (8/8), `ACCEPT`, CI #801 | `VERIFIED` |
| BR-M09-47 | Tắt bình luận mới không tự xóa bình luận cũ | `OS-CWGQ09` | `0406..0413`, `m09_interaction_integration` (10/10), `e2e/couple-interaction/` (8/8), `ACCEPT`, CI #801 | `VERIFIED` |
| BR-M09-48 | Trạng thái M08 Sealed/Secret ưu tiên hơn setting | `OS-CWGQ09` | `0406..0413`, `m09_interaction_integration` (10/10), `e2e/couple-interaction/` (8/8), `ACCEPT`, CI #801 | `VERIFIED` |
| BR-M09-49 | Comment/Reaction không thay RSVP/Review/Approval/Goal | `OS-7F21X1` | `0406..0413`, `m09_interaction_integration` (10/10), `e2e/couple-interaction/` (8/8), `ACCEPT`, CI #801 | `VERIFIED` |
| BR-M09-50 | Mỗi Interaction có source module/type/id rõ ràng | `OS-CWGQ09` | `0406..0413`, `m09_interaction_integration` (10/10), `e2e/couple-interaction/` (8/8), `ACCEPT`, CI #801 | `VERIFIED` |
| BR-M09-51 | M09 không nhân bản dữ liệu chính M01–M08 | `OS-CWGQ09` | `0406..0413`, `m09_interaction_integration` (10/10), `e2e/couple-interaction/` (8/8), `ACCEPT`, CI #801 | `VERIFIED` |
| BR-M09-52 | Đổi tên/di chuyển source không đổi liên kết stable ID | `OS-7F21X1` | `0406..0413`, `m09_interaction_integration` (10/10), `e2e/couple-interaction/` (8/8), `ACCEPT`, CI #801 | `VERIFIED` |
| BR-M09-53 | Xóa/revoke source áp hiệu lực lên comment/reaction | `OS-4FFT4B` | `0406..0413`, `m09_interaction_integration` (10/10), `e2e/couple-interaction/` (8/8), `ACCEPT`, CI #801 | `VERIFIED` |
| BR-M09-54 | M09 không thay trạng thái nguồn qua chữ/reaction | `OS-7F21X1` | `0406..0413`, `m09_interaction_integration` (10/10), `e2e/couple-interaction/` (8/8), `ACCEPT`, CI #801 | `VERIFIED` |
| BR-M09-55 | Target ngữ cảnh khác nhau có thread riêng theo ID | `OS-7F21X1` | `0406..0413`, `m09_interaction_integration` (10/10), `e2e/couple-interaction/` (8/8), `ACCEPT`, CI #801 | `VERIFIED` |

## 7. Ma trận 18 Use Cases (`UC-M09-01..18`)

| Mã | Use Case | Task | Bằng chứng | Trạng thái |
|---|---|---|---|---|
| UC-M09-01 | Add Reaction | `OS-1NMWCX` | `0406..0413`, `m09_interaction_integration` (10/10), `e2e/couple-interaction/` (8/8), `ACCEPT`, CI #801 | `VERIFIED` |
| UC-M09-02 | Change/Remove Reaction | `OS-1NMWCX` | `0406..0413`, `m09_interaction_integration` (10/10), `e2e/couple-interaction/` (8/8), `ACCEPT`, CI #801 | `VERIFIED` |
| UC-M09-03 | Create Comment | `OS-HNH2MY` | `0406..0413`, `m09_interaction_integration` (10/10), `e2e/couple-interaction/` (8/8), `ACCEPT`, CI #801 | `VERIFIED` |
| UC-M09-04 | Reply to Comment | `OS-HNH2MY` | `0406..0413`, `m09_interaction_integration` (10/10), `e2e/couple-interaction/` (8/8), `ACCEPT`, CI #801 | `VERIFIED` |
| UC-M09-05 | Edit Own Comment | `OS-HNH2MY` | `0406..0413`, `m09_interaction_integration` (10/10), `e2e/couple-interaction/` (8/8), `ACCEPT`, CI #801 | `VERIFIED` |
| UC-M09-06 | Delete Own Comment | `OS-HNH2MY` | `0406..0413`, `m09_interaction_integration` (10/10), `e2e/couple-interaction/` (8/8), `ACCEPT`, CI #801 | `VERIFIED` |
| UC-M09-07 | Mention Partner | `OS-J38DC6` | `0406..0413`, `m09_interaction_integration` (10/10), `e2e/couple-interaction/` (8/8), `ACCEPT`, CI #801 | `VERIFIED` |
| UC-M09-08 | View Thread | `OS-HNH2MY` | `0406..0413`, `m09_interaction_integration` (10/10), `e2e/couple-interaction/` (8/8), `ACCEPT`, CI #801 | `VERIFIED` |
| UC-M09-09 | View Activity Feed | `OS-J38DC6` | `0406..0413`, `m09_interaction_integration` (10/10), `e2e/couple-interaction/` (8/8), `ACCEPT`, CI #801 | `VERIFIED` |
| UC-M09-10 | Receive Interaction Notification | `OS-37NHGF` | `0406..0413`, `m09_interaction_integration` (10/10), `e2e/couple-interaction/` (8/8), `ACCEPT`, CI #801 | `VERIFIED` |
| UC-M09-11 | Configure Notifications | `OS-37NHGF` | `0406..0413`, `m09_interaction_integration` (10/10), `e2e/couple-interaction/` (8/8), `ACCEPT`, CI #801 | `VERIFIED` |
| UC-M09-12 | Disable Interaction | `OS-CWGQ09` | `0406..0413`, `m09_interaction_integration` (10/10), `e2e/couple-interaction/` (8/8), `ACCEPT`, CI #801 | `VERIFIED` |
| UC-M09-13 | Comment on M01 Photobook | `OS-7F21X1` | `0406..0413`, `m09_interaction_integration` (10/10), `e2e/couple-interaction/` (8/8), `ACCEPT`, CI #801 | `VERIFIED` |
| UC-M09-14 | Comment on M03 Visit | `OS-7F21X1` | `0406..0413`, `m09_interaction_integration` (10/10), `e2e/couple-interaction/` (8/8), `ACCEPT`, CI #801 | `VERIFIED` |
| UC-M09-15 | Comment on M07 Expense | `OS-7F21X1` | `0406..0413`, `m09_interaction_integration` (10/10), `e2e/couple-interaction/` (8/8), `ACCEPT`, CI #801 | `VERIFIED` |
| UC-M09-16 | React to M08 Letter/Capsule | `OS-7F21X1` | `0406..0413`, `m09_interaction_integration` (10/10), `e2e/couple-interaction/` (8/8), `ACCEPT`, CI #801 | `VERIFIED` |
| UC-M09-17 | Revoke Access to Source | `OS-CWGQ09` | `0406..0413`, `m09_interaction_integration` (10/10), `e2e/couple-interaction/` (8/8), `ACCEPT`, CI #801 | `VERIFIED` |
| UC-M09-18 | Concurrent Comment Actions | `OS-4XK0ZX` | `0406..0413`, `m09_interaction_integration` (10/10), `e2e/couple-interaction/` (8/8), `ACCEPT`, CI #801 | `VERIFIED` |

## 8. Ma trận 40 Exceptions (`EX-M09-01..40`)

| Mã | Ngoại lệ | Task | Bằng chứng | Trạng thái |
|---|---|---|---|---|
| EX-M09-01 | Reaction target missing | `OS-1NMWCX` | `0406..0413`, `m09_interaction_integration` (10/10), `e2e/couple-interaction/` (8/8), `ACCEPT`, CI #801 | `VERIFIED` |
| EX-M09-02 | Reaction trên private source B | `OS-1NMWCX` | `0406..0413`, `m09_interaction_integration` (10/10), `e2e/couple-interaction/` (8/8), `ACCEPT`, CI #801 | `VERIFIED` |
| EX-M09-03 | Tap reaction nhiều lần | `OS-1NMWCX` | `0406..0413`, `m09_interaction_integration` (10/10), `e2e/couple-interaction/` (8/8), `ACCEPT`, CI #801 | `VERIFIED` |
| EX-M09-04 | Đổi reaction nhanh | `OS-1NMWCX` | `0406..0413`, `m09_interaction_integration` (10/10), `e2e/couple-interaction/` (8/8), `ACCEPT`, CI #801 | `VERIFIED` |
| EX-M09-05 | Gỡ reaction | `OS-1NMWCX` | `0406..0413`, `m09_interaction_integration` (10/10), `e2e/couple-interaction/` (8/8), `ACCEPT`, CI #801 | `VERIFIED` |
| EX-M09-06 | Comment body rỗng | `OS-HNH2MY` | `0406..0413`, `m09_interaction_integration` (10/10), `e2e/couple-interaction/` (8/8), `ACCEPT`, CI #801 | `VERIFIED` |
| EX-M09-07 | Comment whitespace-only | `OS-HNH2MY` | `0406..0413`, `m09_interaction_integration` (10/10), `e2e/couple-interaction/` (8/8), `ACCEPT`, CI #801 | `VERIFIED` |
| EX-M09-08 | Mạng mất khi gửi | `OS-4XK0ZX` | `0406..0413`, `m09_interaction_integration` (10/10), `e2e/couple-interaction/` (8/8), `ACCEPT`, CI #801 | `VERIFIED` |
| EX-M09-09 | Gửi lại request | `OS-4XK0ZX` | `0406..0413`, `m09_interaction_integration` (10/10), `e2e/couple-interaction/` (8/8), `ACCEPT`, CI #801 | `VERIFIED` |
| EX-M09-10 | Mất quyền đúng lúc ghi Comment | `OS-HNH2MY` | `0406..0413`, `m09_interaction_integration` (10/10), `e2e/couple-interaction/` (8/8), `ACCEPT`, CI #801 | `VERIFIED` |
| EX-M09-11 | Edit comment khác tác giả | `OS-HNH2MY` | `0406..0413`, `m09_interaction_integration` (10/10), `e2e/couple-interaction/` (8/8), `ACCEPT`, CI #801 | `VERIFIED` |
| EX-M09-12 | Delete comment khác tác giả | `OS-HNH2MY` | `0406..0413`, `m09_interaction_integration` (10/10), `e2e/couple-interaction/` (8/8), `ACCEPT`, CI #801 | `VERIFIED` |
| EX-M09-13 | Root comment deleted | `OS-HNH2MY` | `0406..0413`, `m09_interaction_integration` (10/10), `e2e/couple-interaction/` (8/8), `ACCEPT`, CI #801 | `VERIFIED` |
| EX-M09-14 | Parent comment không tồn tại | `OS-HNH2MY` | `0406..0413`, `m09_interaction_integration` (10/10), `e2e/couple-interaction/` (8/8), `ACCEPT`, CI #801 | `VERIFIED` |
| EX-M09-15 | Reply vượt 2 tầng | `OS-HNH2MY` | `0406..0413`, `m09_interaction_integration` (10/10), `e2e/couple-interaction/` (8/8), `ACCEPT`, CI #801 | `VERIFIED` |
| EX-M09-16 | Comment deleted nhưng notification còn | `OS-37NHGF` | `0406..0413`, `m09_interaction_integration` (10/10), `e2e/couple-interaction/` (8/8), `ACCEPT`, CI #801 | `VERIFIED` |
| EX-M09-17 | Source moved/reordered | `OS-7F21X1` | `0406..0413`, `m09_interaction_integration` (10/10), `e2e/couple-interaction/` (8/8), `ACCEPT`, CI #801 | `VERIFIED` |
| EX-M09-18 | Source deleted | `OS-CWGQ09` | `0406..0413`, `m09_interaction_integration` (10/10), `e2e/couple-interaction/` (8/8), `ACCEPT`, CI #801 | `VERIFIED` |
| EX-M09-19 | Source restored | `OS-4FFT4B` | `0406..0413`, `m09_interaction_integration` (10/10), `e2e/couple-interaction/` (8/8), `ACCEPT`, CI #801 | `VERIFIED` |
| EX-M09-20 | Private source becomes Shared | `OS-CWGQ09` | `0406..0413`, `m09_interaction_integration` (10/10), `e2e/couple-interaction/` (8/8), `ACCEPT`, CI #801 | `VERIFIED` |
| EX-M09-21 | Shared becomes Private | `OS-CWGQ09` | `0406..0413`, `m09_interaction_integration` (10/10), `e2e/couple-interaction/` (8/8), `ACCEPT`, CI #801 | `VERIFIED` |
| EX-M09-22 | Mention unauthorized user | `OS-J38DC6` | `0406..0413`, `m09_interaction_integration` (10/10), `e2e/couple-interaction/` (8/8), `ACCEPT`, CI #801 | `VERIFIED` |
| EX-M09-23 | Mention repeated in body | `OS-J38DC6` | `0406..0413`, `m09_interaction_integration` (10/10), `e2e/couple-interaction/` (8/8), `ACCEPT`, CI #801 | `VERIFIED` |
| EX-M09-24 | Edited Comment introduces mention | `OS-J38DC6` | `0406..0413`, `m09_interaction_integration` (10/10), `e2e/couple-interaction/` (8/8), `ACCEPT`, CI #801 | `VERIFIED` |
| EX-M09-25 | User turned off notification type | `OS-37NHGF` | `0406..0413`, `m09_interaction_integration` (10/10), `e2e/couple-interaction/` (8/8), `ACCEPT`, CI #801 | `VERIFIED` |
| EX-M09-26 | Rapid reaction changes | `OS-37NHGF` | `0406..0413`, `m09_interaction_integration` (10/10), `e2e/couple-interaction/` (8/8), `ACCEPT`, CI #801 | `VERIFIED` |
| EX-M09-27 | Old notification to deleted source | `OS-37NHGF` | `0406..0413`, `m09_interaction_integration` (10/10), `e2e/couple-interaction/` (8/8), `ACCEPT`, CI #801 | `VERIFIED` |
| EX-M09-28 | Old notification to revoked source | `OS-37NHGF` | `0406..0413`, `m09_interaction_integration` (10/10), `e2e/couple-interaction/` (8/8), `ACCEPT`, CI #801 | `VERIFIED` |
| EX-M09-29 | M08 Secret Surprise interaction | `OS-CWGQ09` | `0406..0413`, `m09_interaction_integration` (10/10), `e2e/couple-interaction/` (8/8), `ACCEPT`, CI #801 | `VERIFIED` |
| EX-M09-30 | M08 Sealed Capsule interaction | `OS-CWGQ09` | `0406..0413`, `m09_interaction_integration` (10/10), `e2e/couple-interaction/` (8/8), `ACCEPT`, CI #801 | `VERIFIED` |
| EX-M09-31 | Love Letter not Delivered | `OS-CWGQ09` | `0406..0413`, `m09_interaction_integration` (10/10), `e2e/couple-interaction/` (8/8), `ACCEPT`, CI #801 | `VERIFIED` |
| EX-M09-32 | M07 financial Comment | `OS-7F21X1` | `0406..0413`, `m09_interaction_integration` (10/10), `e2e/couple-interaction/` (8/8), `ACCEPT`, CI #801 | `VERIFIED` |
| EX-M09-33 | Reaction on Goal | `OS-7F21X1` | `0406..0413`, `m09_interaction_integration` (10/10), `e2e/couple-interaction/` (8/8), `ACCEPT`, CI #801 | `VERIFIED` |
| EX-M09-34 | Comment on Event | `OS-7F21X1` | `0406..0413`, `m09_interaction_integration` (10/10), `e2e/couple-interaction/` (8/8), `ACCEPT`, CI #801 | `VERIFIED` |
| EX-M09-35 | Comment on Visit | `OS-7F21X1` | `0406..0413`, `m09_interaction_integration` (10/10), `e2e/couple-interaction/` (8/8), `ACCEPT`, CI #801 | `VERIFIED` |
| EX-M09-36 | M01 Page reordered | `OS-7F21X1` | `0406..0413`, `m09_interaction_integration` (10/10), `e2e/couple-interaction/` (8/8), `ACCEPT`, CI #801 | `VERIFIED` |
| EX-M09-37 | Private Comment search | `OS-J38DC6` | `0406..0413`, `m09_interaction_integration` (10/10), `e2e/couple-interaction/` (8/8), `ACCEPT`, CI #801 | `VERIFIED` |
| EX-M09-38 | Interaction export | `OS-4FFT4B` | `0406..0413`, `m09_interaction_integration` (10/10), `e2e/couple-interaction/` (8/8), `ACCEPT`, CI #801 | `VERIFIED` |
| EX-M09-39 | Restore Comment without source rights | `OS-4FFT4B` | `0406..0413`, `m09_interaction_integration` (10/10), `e2e/couple-interaction/` (8/8), `ACCEPT`, CI #801 | `VERIFIED` |
| EX-M09-40 | Edit/delete from two devices | `OS-4XK0ZX` | `0406..0413`, `m09_interaction_integration` (10/10), `e2e/couple-interaction/` (8/8), `ACCEPT`, CI #801 | `VERIFIED` |

## 9. Ma trận 65 Acceptance Criteria (`AC-M09-01..65`)

| Mã | Kịch bản | Task | Bằng chứng | Trạng thái |
|---|---|---|---|---|
| AC-M09-01 | Thả Love đúng quyền | `OS-1NMWCX` | `0406..0413`, `m09_interaction_integration` (10/10), `e2e/couple-interaction/` (8/8), `ACCEPT`, CI #801 | `VERIFIED` |
| AC-M09-02 | Reaction trên Private nguồn người khác | `OS-1NMWCX` | `0406..0413`, `m09_interaction_integration` (10/10), `e2e/couple-interaction/` (8/8), `ACCEPT`, CI #801 | `VERIFIED` |
| AC-M09-03 | Đổi Love→Haha | `OS-1NMWCX` | `0406..0413`, `m09_interaction_integration` (10/10), `e2e/couple-interaction/` (8/8), `ACCEPT`, CI #801 | `VERIFIED` |
| AC-M09-04 | Gỡ reaction | `OS-1NMWCX` | `0406..0413`, `m09_interaction_integration` (10/10), `e2e/couple-interaction/` (8/8), `ACCEPT`, CI #801 | `VERIFIED` |
| AC-M09-05 | Retry reaction | `OS-1NMWCX` | `0406..0413`, `m09_interaction_integration` (10/10), `e2e/couple-interaction/` (8/8), `ACCEPT`, CI #801 | `VERIFIED` |
| AC-M09-06 | Source moved | `OS-1NMWCX` | `0406..0413`, `m09_interaction_integration` (10/10), `e2e/couple-interaction/` (8/8), `ACCEPT`, CI #801 | `VERIFIED` |
| AC-M09-07 | Source deleted | `OS-1NMWCX` | `0406..0413`, `m09_interaction_integration` (10/10), `e2e/couple-interaction/` (8/8), `ACCEPT`, CI #801 | `VERIFIED` |
| AC-M09-08 | Actor loses access | `OS-1NMWCX` | `0406..0413`, `m09_interaction_integration` (10/10), `e2e/couple-interaction/` (8/8), `ACCEPT`, CI #801 | `VERIFIED` |
| AC-M09-09 | Reaction on Capsule Sealed | `OS-1NMWCX` | `0406..0413`, `m09_interaction_integration` (10/10), `e2e/couple-interaction/` (8/8), `ACCEPT`, CI #801 | `VERIFIED` |
| AC-M09-10 | Reaction counts ACL | `OS-1NMWCX` | `0406..0413`, `m09_interaction_integration` (10/10), `e2e/couple-interaction/` (8/8), `ACCEPT`, CI #801 | `VERIFIED` |
| AC-M09-11 | Create comment | `OS-HNH2MY` | `0406..0413`, `m09_interaction_integration` (10/10), `e2e/couple-interaction/` (8/8), `ACCEPT`, CI #801 | `VERIFIED` |
| AC-M09-12 | Empty body | `OS-HNH2MY` | `0406..0413`, `m09_interaction_integration` (10/10), `e2e/couple-interaction/` (8/8), `ACCEPT`, CI #801 | `VERIFIED` |
| AC-M09-13 | Whitespace body | `OS-HNH2MY` | `0406..0413`, `m09_interaction_integration` (10/10), `e2e/couple-interaction/` (8/8), `ACCEPT`, CI #801 | `VERIFIED` |
| AC-M09-14 | Create retry | `OS-HNH2MY` | `0406..0413`, `m09_interaction_integration` (10/10), `e2e/couple-interaction/` (8/8), `ACCEPT`, CI #801 | `VERIFIED` |
| AC-M09-15 | Reply target | `OS-HNH2MY` | `0406..0413`, `m09_interaction_integration` (10/10), `e2e/couple-interaction/` (8/8), `ACCEPT`, CI #801 | `VERIFIED` |
| AC-M09-16 | Reply-to-reply UI | `OS-HNH2MY` | `0406..0413`, `m09_interaction_integration` (10/10), `e2e/couple-interaction/` (8/8), `ACCEPT`, CI #801 | `VERIFIED` |
| AC-M09-17 | Edit own | `OS-HNH2MY` | `0406..0413`, `m09_interaction_integration` (10/10), `e2e/couple-interaction/` (8/8), `ACCEPT`, CI #801 | `VERIFIED` |
| AC-M09-18 | Edit other | `OS-HNH2MY` | `0406..0413`, `m09_interaction_integration` (10/10), `e2e/couple-interaction/` (8/8), `ACCEPT`, CI #801 | `VERIFIED` |
| AC-M09-19 | Delete own | `OS-HNH2MY` | `0406..0413`, `m09_interaction_integration` (10/10), `e2e/couple-interaction/` (8/8), `ACCEPT`, CI #801 | `VERIFIED` |
| AC-M09-20 | Delete root with reply | `OS-HNH2MY` | `0406..0413`, `m09_interaction_integration` (10/10), `e2e/couple-interaction/` (8/8), `ACCEPT`, CI #801 | `VERIFIED` |
| AC-M09-21 | Deleted comment search | `OS-HNH2MY` | `0406..0413`, `m09_interaction_integration` (10/10), `e2e/couple-interaction/` (8/8), `ACCEPT`, CI #801 | `VERIFIED` |
| AC-M09-22 | Comment on Page ID | `OS-7F21X1` | `0406..0413`, `m09_interaction_integration` (10/10), `e2e/couple-interaction/` (8/8), `ACCEPT`, CI #801 | `VERIFIED` |
| AC-M09-23 | Photobook reorder | `OS-7F21X1` | `0406..0413`, `m09_interaction_integration` (10/10), `e2e/couple-interaction/` (8/8), `ACCEPT`, CI #801 | `VERIFIED` |
| AC-M09-24 | Media target | `OS-7F21X1` | `0406..0413`, `m09_interaction_integration` (10/10), `e2e/couple-interaction/` (8/8), `ACCEPT`, CI #801 | `VERIFIED` |
| AC-M09-25 | Visit Comment vs Review | `OS-7F21X1` | `0406..0413`, `m09_interaction_integration` (10/10), `e2e/couple-interaction/` (8/8), `ACCEPT`, CI #801 | `VERIFIED` |
| AC-M09-26 | Event Comment vs RSVP | `OS-7F21X1` | `0406..0413`, `m09_interaction_integration` (10/10), `e2e/couple-interaction/` (8/8), `ACCEPT`, CI #801 | `VERIFIED` |
| AC-M09-27 | Goal Comment vs Complete | `OS-7F21X1` | `0406..0413`, `m09_interaction_integration` (10/10), `e2e/couple-interaction/` (8/8), `ACCEPT`, CI #801 | `VERIFIED` |
| AC-M09-28 | Expense Comment vs Approve | `OS-7F21X1` | `0406..0413`, `m09_interaction_integration` (10/10), `e2e/couple-interaction/` (8/8), `ACCEPT`, CI #801 | `VERIFIED` |
| AC-M09-29 | Letter pre-Delivered | `OS-7F21X1` | `0406..0413`, `m09_interaction_integration` (10/10), `e2e/couple-interaction/` (8/8), `ACCEPT`, CI #801 | `VERIFIED` |
| AC-M09-30 | Concurrent comment edits/deletion | `OS-4XK0ZX` | `0406..0413`, `m09_interaction_integration` (10/10), `e2e/couple-interaction/` (8/8), `ACCEPT`, CI #801 | `VERIFIED` |
| AC-M09-31 | Mention with authorized B | `OS-J38DC6` | `0406..0413`, `m09_interaction_integration` (10/10), `e2e/couple-interaction/` (8/8), `ACCEPT`, CI #801 | `VERIFIED` |
| AC-M09-32 | Mention unauthorized B | `OS-J38DC6` | `0406..0413`, `m09_interaction_integration` (10/10), `e2e/couple-interaction/` (8/8), `ACCEPT`, CI #801 | `VERIFIED` |
| AC-M09-33 | Duplicate mentions | `OS-J38DC6` | `0406..0413`, `m09_interaction_integration` (10/10), `e2e/couple-interaction/` (8/8), `ACCEPT`, CI #801 | `VERIFIED` |
| AC-M09-34 | Reply notification on | `OS-37NHGF` | `0406..0413`, `m09_interaction_integration` (10/10), `e2e/couple-interaction/` (8/8), `ACCEPT`, CI #801 | `VERIFIED` |
| AC-M09-35 | Comments notification off | `OS-37NHGF` | `0406..0413`, `m09_interaction_integration` (10/10), `e2e/couple-interaction/` (8/8), `ACCEPT`, CI #801 | `VERIFIED` |
| AC-M09-36 | Reaction changes rapidly | `OS-37NHGF` | `0406..0413`, `m09_interaction_integration` (10/10), `e2e/couple-interaction/` (8/8), `ACCEPT`, CI #801 | `VERIFIED` |
| AC-M09-37 | Notification read ≠ Letter Opened | `OS-37NHGF` | `0406..0413`, `m09_interaction_integration` (10/10), `e2e/couple-interaction/` (8/8), `ACCEPT`, CI #801 | `VERIFIED` |
| AC-M09-38 | Old notification deleted source | `OS-37NHGF` | `0406..0413`, `m09_interaction_integration` (10/10), `e2e/couple-interaction/` (8/8), `ACCEPT`, CI #801 | `VERIFIED` |
| AC-M09-39 | Old notification revoked source | `OS-37NHGF` | `0406..0413`, `m09_interaction_integration` (10/10), `e2e/couple-interaction/` (8/8), `ACCEPT`, CI #801 | `VERIFIED` |
| AC-M09-40 | Notification M08 secret | `OS-37NHGF` | `0406..0413`, `m09_interaction_integration` (10/10), `e2e/couple-interaction/` (8/8), `ACCEPT`, CI #801 | `VERIFIED` |
| AC-M09-41 | Reactions Only | `OS-CWGQ09` | `0406..0413`, `m09_interaction_integration` (10/10), `e2e/couple-interaction/` (8/8), `ACCEPT`, CI #801 | `VERIFIED` |
| AC-M09-42 | Comments Only | `OS-CWGQ09` | `0406..0413`, `m09_interaction_integration` (10/10), `e2e/couple-interaction/` (8/8), `ACCEPT`, CI #801 | `VERIFIED` |
| AC-M09-43 | Read Only | `OS-CWGQ09` | `0406..0413`, `m09_interaction_integration` (10/10), `e2e/couple-interaction/` (8/8), `ACCEPT`, CI #801 | `VERIFIED` |
| AC-M09-44 | Disable comments preserve old | `OS-CWGQ09` | `0406..0413`, `m09_interaction_integration` (10/10), `e2e/couple-interaction/` (8/8), `ACCEPT`, CI #801 | `VERIFIED` |
| AC-M09-45 | Mode cannot elevate source | `OS-CWGQ09` | `0406..0413`, `m09_interaction_integration` (10/10), `e2e/couple-interaction/` (8/8), `ACCEPT`, CI #801 | `VERIFIED` |
| AC-M09-46 | Revoke while tab open | `OS-CWGQ09` | `0406..0413`, `m09_interaction_integration` (10/10), `e2e/couple-interaction/` (8/8), `ACCEPT`, CI #801 | `VERIFIED` |
| AC-M09-47 | Shared→Private Feed | `OS-J38DC6` | `0406..0413`, `m09_interaction_integration` (10/10), `e2e/couple-interaction/` (8/8), `ACCEPT`, CI #801 | `VERIFIED` |
| AC-M09-48 | Secret Surprise counts | `OS-CWGQ09` | `0406..0413`, `m09_interaction_integration` (10/10), `e2e/couple-interaction/` (8/8), `ACCEPT`, CI #801 | `VERIFIED` |
| AC-M09-49 | Search Private | `OS-J38DC6` | `0406..0413`, `m09_interaction_integration` (10/10), `e2e/couple-interaction/` (8/8), `ACCEPT`, CI #801 | `VERIFIED` |
| AC-M09-50 | Shared Expense private receipt | `OS-7F21X1` | `0406..0413`, `m09_interaction_integration` (10/10), `e2e/couple-interaction/` (8/8), `ACCEPT`, CI #801 | `VERIFIED` |
| AC-M09-51 | Activity Feed scope | `OS-J38DC6` | `0406..0413`, `m09_interaction_integration` (10/10), `e2e/couple-interaction/` (8/8), `ACCEPT`, CI #801 | `VERIFIED` |
| AC-M09-52 | Feed pagination | `OS-J38DC6` | `0406..0413`, `m09_interaction_integration` (10/10), `e2e/couple-interaction/` (8/8), `ACCEPT`, CI #801 | `VERIFIED` |
| AC-M09-53 | Feed after revoke | `OS-J38DC6` | `0406..0413`, `m09_interaction_integration` (10/10), `e2e/couple-interaction/` (8/8), `ACCEPT`, CI #801 | `VERIFIED` |
| AC-M09-54 | Comment soft delete recovery | `OS-4FFT4B` | `0406..0413`, `m09_interaction_integration` (10/10), `e2e/couple-interaction/` (8/8), `ACCEPT`, CI #801 | `VERIFIED` |
| AC-M09-55 | Restore ACL | `OS-4FFT4B` | `0406..0413`, `m09_interaction_integration` (10/10), `e2e/couple-interaction/` (8/8), `ACCEPT`, CI #801 | `VERIFIED` |
| AC-M09-56 | Export scoped | `OS-4FFT4B` | `0406..0413`, `m09_interaction_integration` (10/10), `e2e/couple-interaction/` (8/8), `ACCEPT`, CI #801 | `VERIFIED` |
| AC-M09-57 | Backup/Restore consistency | `OS-4FFT4B` | `0406..0413`, `m09_interaction_integration` (10/10), `e2e/couple-interaction/` (8/8), `ACCEPT`, CI #801 | `VERIFIED` |
| AC-M09-58 | Source deleted no cascade | `OS-4FFT4B` | `0406..0413`, `m09_interaction_integration` (10/10), `e2e/couple-interaction/` (8/8), `ACCEPT`, CI #801 | `VERIFIED` |
| AC-M09-59 | Comment send network fail | `OS-4XK0ZX` | `0406..0413`, `m09_interaction_integration` (10/10), `e2e/couple-interaction/` (8/8), `ACCEPT`, CI #801 | `VERIFIED` |
| AC-M09-60 | Reaction network fail | `OS-4XK0ZX` | `0406..0413`, `m09_interaction_integration` (10/10), `e2e/couple-interaction/` (8/8), `ACCEPT`, CI #801 | `VERIFIED` |
| AC-M09-61 | Mobile comment | `OS-4XK0ZX` | `0406..0413`, `m09_interaction_integration` (10/10), `e2e/couple-interaction/` (8/8), `ACCEPT`, CI #801 | `VERIFIED` |
| AC-M09-62 | Desktop comment | `OS-4XK0ZX` | `0406..0413`, `m09_interaction_integration` (10/10), `e2e/couple-interaction/` (8/8), `ACCEPT`, CI #801 | `VERIFIED` |
| AC-M09-63 | Mobile mention | `OS-4XK0ZX` | `0406..0413`, `m09_interaction_integration` (10/10), `e2e/couple-interaction/` (8/8), `ACCEPT`, CI #801 | `VERIFIED` |
| AC-M09-64 | Cross-device feed | `OS-4XK0ZX` | `0406..0413`, `m09_interaction_integration` (10/10), `e2e/couple-interaction/` (8/8), `ACCEPT`, CI #801 | `VERIFIED` |
| AC-M09-65 | Concurrent interactions | `OS-4XK0ZX` | `0406..0413`, `m09_interaction_integration` (10/10), `e2e/couple-interaction/` (8/8), `ACCEPT`, CI #801 | `VERIFIED` |

## 10. Ma trận 25 kịch bản QA (`QA-01..25`)

| Mã | Kịch bản QA (BRD M09 §15) | Desktop | Mobile | DB/API | Trạng thái |
|---|---|---|---|---|---|
| QA-01 | Love → Haha → gỡ trên Moment Shared | `PASS` | `PASS` | `PASS` | `VERIFIED` |
| QA-02 | Hai thiết bị cùng actor đổi reaction đồng thời | `PASS` | `PASS` | `PASS` | `VERIFIED` |
| QA-03 | B mở URL Comment của Diary Private A | `PASS` | `PASS` | `PASS` | `VERIFIED` |
| QA-04 | Reorder Page, thread giữ nguyên Page ID | `PASS` | `PASS` | `PASS` | `VERIFIED` |
| QA-05 | Dùng cùng asset trong Album và Book | `PASS` | `PASS` | `PASS` | `VERIFIED` |
| QA-06 | Chặn Comment rỗng, retry gửi 2 lần chỉ lưu 1 | `PASS` | `PASS` | `PASS` | `VERIFIED` |
| QA-07 | Reply vào reply hiển thị 2 cấp giữ reference | `PASS` | `PASS` | `PASS` | `VERIFIED` |
| QA-08 | Xóa root giữ placeholder và reply hợp lệ của B | `PASS` | `PASS` | `PASS` | `VERIFIED` |
| QA-09 | Edit/Delete đồng thời không hồi sinh Comment | `PASS` | `PASS` | `PASS` | `VERIFIED` |
| QA-10 | Mention B trong Trip Private bị chặn | `PASS` | `PASS` | `PASS` | `VERIFIED` |
| QA-11 | Đổi reaction liên tục không spam notification | `PASS` | `PASS` | `PASS` | `VERIFIED` |
| QA-12 | Đọc thông báo không đánh dấu Letter Opened | `PASS` | `PASS` | `PASS` | `VERIFIED` |
| QA-13 | Mở notification sau revoke không lộ preview/nguồn | `PASS` | `PASS` | `PASS` | `VERIFIED` |
| QA-14 | Thử cả 4 mode với quyền nguồn cho phép/từ chối | `PASS` | `PASS` | `PASS` | `VERIFIED` |
| QA-15 | Secret Surprise không lộ trước Reveal mọi kênh | `PASS` | `PASS` | `PASS` | `VERIFIED` |
| QA-16 | Capsule khóa trước hạn & A mở / B chưa mở (`DEC-02.A4`) | `PASS` | `PASS` | `PASS` | `VERIFIED` |
| QA-17 | Love Letter chỉ tương tác sau Delivered | `PASS` | `PASS` | `PASS` | `VERIFIED` |
| QA-18 | Comment "5 sao" không thay Visit Review M03 | `PASS` | `PASS` | `PASS` | `VERIFIED` |
| QA-19 | Comment "tớ đi" không thay RSVP M05 | `PASS` | `PASS` | `PASS` | `VERIFIED` |
| QA-20 | Celebrate không thay tiến độ/xác nhận Goal M06 | `PASS` | `PASS` | `PASS` | `VERIFIED` |
| QA-21 | Comment "đồng ý" không thay Approval/Settlement M07 | `PASS` | `PASS` | `PASS` | `VERIFIED` |
| QA-22 | Thu quyền giữa 2 trang Feed không lộ dữ liệu | `PASS` | `PASS` | `PASS` | `VERIFIED` |
| QA-23 | Restore Comment trong 30 ngày không cấp lại quyền B | `PASS` | `PASS` | `PASS` | `VERIFIED` |
| QA-24 | Export và backup/restore giữ quyền/ID/thread/revision | `PASS` | `PASS` | `PASS` | `VERIFIED` |
| QA-25 | Parity đầy đủ mobile và desktop | `PASS` | `PASS` | `PASS` | `VERIFIED` |

## 11. Ranh giới chính sách `OI-M09-01..14` và `OP-07`

| Mã | Vấn đề | Phân loại | Cách xử lý tại Stage 12 |
|---|---|---|---|
| OP-07 | Ngưỡng phút gộp reaction/mention, ngưỡng stale tự hết hạn, kênh Push/Email, quy tắc lock screen | `POLICY_BLOCKED` (chờ PO) | Chỉ làm P0 `APPROVED` theo `DEC-07`: gộp reaction chưa đọc theo `(recipient, target, actor)` không áp số phút tùy tiện; chống trùng theo `event_id`; không thêm Push/Email; không hiện nội dung mật trong preview |
| OI-M09-01 | Framework, DB, queue, resolver | `TECHNICAL_CHOICE` | Modular monolith Next.js + PostgreSQL schema `couple_interaction` + `app_internal.m09_*` + outbox |
| OI-M09-02 | Ngưỡng thời gian coalescing | `POLICY_BLOCKED` (`OP-07`) | Gộp theo bản ghi chưa đọc, chưa chốt ngưỡng phút |
| OI-M09-03 | SLA in-app alert / latency budget | `OPEN_NON_BLOCKING` | Đo thời lượng thực tế trong test local/CI, không tự cam kết SLA sản xuất |
| OI-M09-04 | Giới hạn độ dài Comment, rate limit, page size | `TECHNICAL_CHOICE` | Chốt guard an toàn (10.000 ký tự, phân trang cursor mặc định 20/tối đa 100, rate-limit `couple_interaction_read`/`write` riêng) |
| OI-M09-05 | Full-text indexing/search | `TECHNICAL_CHOICE` | Truy vấn trực tiếp `comments.state='active'` lọc `m09_resolve_target` thời gian thực (không index cache vượt ACL) |
| OI-M09-06 | Chiến lược lưu draft cục bộ/offline | `TECHNICAL_CHOICE` | Giữ trong state / `sessionStorage` theo `(accountId, target)`, xóa ngay khi logout/revoked; không lưu cross-account |
| OI-M09-07 | M05 recurring occurrence granularity | `TECHNICAL_CHOICE` (`DEC-05`) | P0 gắn theo stable `event` ID; không tự gộp hay bật per-occurrence comment khi M05 chưa cấp target ID ổn định riêng cho từng occurrence |
| OI-M09-08 | Xóa vĩnh viễn body vs giữ tombstone cấu trúc | `POLICY_BLOCKED` (`OP-01`/`M10`) | Khi `purge` hợp lệ sau 30 ngày, scrub `body=''` và đổi `state='purged'` giữ ID tối thiểu nếu còn reply hợp lệ |
| OI-M09-09 | Quyền đọc audit log / support | `OPEN_NON_BLOCKING` (M10) | P0 không có super-admin/support role; audit chỉ trả phần được phép theo ACL |
| OI-M09-10 | Rời bỏ / vô hiệu hóa tài khoản & attribution | `OPEN_NON_BLOCKING` (M10) | Giữ `author_id` ổn định qua `ON DELETE RESTRICT` |
| OI-M09-11 | Push / Email providers | `P1` (ngoài P0) | Không triển khai trong Stage 12 |
| OI-M09-12 | Moderation tương tác lạm dụng | `OPEN_NON_BLOCKING` (M10) | Không phát minh policy mạng xã hội cho 2 tài khoản |
| OI-M09-13 | Automated backup & retention audit dài hạn | `POLICY_BLOCKED` (`OP-01`/Stage 14) | Trash 30 ngày đã khóa; diễn tập recovery cục bộ trên DB synthetic |
| OI-M09-14 | Migration identity xuyên module | `TECHNICAL_CHOICE` | Dùng `(source_module, target_type, target_id)` UUID ổn định |
