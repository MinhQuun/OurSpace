# Stage 13 · Đối chiếu M10 và hợp đồng liên module

Nguồn chuẩn là BRD M10 và Approved Policy Supplement trong [Master Spec](../01_OURSPACE_MASTER_SPEC_APPROVED.md). Các bảng draft chỉ dùng để lập danh mục test. Mốc B là source `8c8b56daf575257800d85824c5bdafadb414ada2`, HEAD `e4f51667cdc5ab1d1aa98a3e26d118b6421784cb`. Mỗi dòng nối sang bảng thực thi bằng số task T. Mốc hiện hành: source ứng dụng `754be56e94982cc7c27deab55c4559d05867ef89` (Stage 13.09, **Quality #806 PASS**). `OP-01`/`OP-02`/`OP-07` giữ **`POLICY_BLOCKED`**; M05 `0291`/`0323` `calendar_defer`/`skip` là ngoại lệ miền Stage 06 đã xác minh; `Desktop Chrome`, `Pixel 7`, `iPhone 14 WebKit` là **trình duyệt mô phỏng Playwright**, không phải thiết bị vật lý thật. **DONE** sau [Quality #807](https://github.com/MinhQuun/OurSpace/actions/runs/52528118466) PASS trên `da1f0ae6`, 9/9 job trong 13m55s.

## Bảng thực thi từ B đến nghiệm thu

| T | Knowns | P0 | Chủ và tích hợp | Migration | API dưới /api | UI | Job hoặc guard | Test nền | Kết quả cuối |
|---|---|---|---|---|---|---|---|---|---|
| T01 | OS-S09MDF | 07 | M01–10 | 0073,0138,0227,0414 | trash/{list,purge,purge_expired} | TrashPanel | purge_expired_trashed_items, guard_trash_transition, list_trashed_items_with_status | platform.py, calendar_scheduling.py, library.spec.ts | **ĐẠT (13.01, `REV-0100` `VERIFIED_FIXED`)** |
| T02 | OS-Z0TRAG | 07 | M01–09 | 0073,0299,0337,0347,0355,0402,0412,0414 | trash/restore | TrashPanel | trip_trash_manifest_valid, trigger domain | platform.py, bucket_list.py, travel_planner_recovery.py | **ĐẠT (13.01, `REV-0100` `VERIFIED_FIXED`)** |
| T03 | OS-259526 | 09 | M01–10 | 0031,0034,0039,0373,0377,0407–13,0415 | spaces/{disconnect,finalize}, pairing/confirm | SpacePanel | D35, finalize_expired_space, khóa Frozen M01/M05/M08/M09 | m10_lifecycle.py, m08/m09, pairing-ui.spec.ts | **ĐẠT (13.02, `REV-0102/0103` `VERIFIED_FIXED`, `REV-0110` Space `ACCEPT`)** |
| T04 | OS-V5T57E | 09 | M07,10 | 0360,0363,0367,0415 | spaces/{disconnect,finalize} | SpacePanel, M07 | compute_balances_for_space, M07-NEW-05 | m10_lifecycle.py, budget_savings.py | **ĐẠT (13.02, `REV-0104` `VERIFIED_FIXED`)** |
| T05 | OS-HJ4YMX | 01 | M10 | 0029–32,0416 | pairing/{create,accept,confirm,revoke} | PairingPanel | hạn mời, che tên, idempotent create | m10_security_pairing.py, pairing-ui.spec.ts | **ĐẠT (13.03, `REV-0107` `VERIFIED_FIXED`)** |
| T06 | OS-K5FBQX | 02 | M10 | 0002,0008,0416 | auth/{login,sessions,mfa-*,password-*,security-activity} | AccountForm, SessionPanel, ResetForm, security/settings, SecurityActivityPanel | HMAC rate limit, transactional security_events | m10_security_pairing.py, auth-http/mfa/recovery/security-activity | **ĐẠT (13.03, `REV-0107` `VERIFIED_FIXED`)** |
| T07 | OS-M82S63 | 03 | M01–10 | 0046,0367,0413,0417 | permissions/{inspect,effective,grants,privacy-overview} | PrivacyCenterPanel, PermissionPanel | ACL từng nguồn, lateral grant | m10_privacy_inspector.py, permissions/privacy-center.spec.ts | **ĐẠT (13.04, `REV-0108` `VERIFIED_FIXED`)** |
| T08 | OS-MM1SG9 | 04 | M02,05,10 | 0057,0418, profile/preferences | profile/{partner,couple,couple_links,avatar,preferences} | ProfilePanel, CouplePanel, PreferencesPanel | M02 ACL avatar/cover, live M05 anniversary | m10_profile_home.py, profile/partner/couple/preferences.spec.ts | **ĐẠT (13.05, `REV-0109` `VERIFIED_FIXED`)** |
| T09 | OS-8YZ97W | 05 | M01–10 | 0418 | home/{dashboard,widgets} | HomeDashboard (SignedInHome) | ACL+standard+M01 published/diary/M06 linked_progress | m10_profile_home.py, home-personalization.spec.ts | **ĐẠT (13.05, `REV-0109` `VERIFIED_FIXED`)** |
| T10 | OS-QPGKAQ | 06 | M01–10 | 0071,0395,0411,0419 | notifications/{list,read,read_all,hide,count,open} | NotificationsPanel | notification_row_visible, open_notification_target, m09_dispatch_notifications | m10_notifications.py, m09_interaction_integration.py, notifications.spec.ts | **ĐẠT (13.06, `REV-0105` `VERIFIED_FIXED`)** |
| T11 | OS-Z88V4F | 06 | M05,06,08,09,10 | 0291,0323,0357,0383,0386,0394,0411,0419 | notifications/preferences_update | NotificationsPanel | DEC-07 dedup, Quiet Hours `quiet.recorded`, M05 defer/skip exemption | m10_notifications.py, calendar_scheduling.py, m08, bucket_list.py | **ĐẠT (13.06, `REV-0106` `VERIFIED_FIXED`)** |
| T12 | OS-ZCWA61 | 07 | M01–10 | 0075,0079,0081,0158,0420 | storage/overview, export/{account_create,account_download,create,download,list} | StoragePanel, ExportPanel, /media/storage | read_storage_overview, build_live_export_bundle, download_export_job | m10_storage_export_backup.py, export.spec.ts, storage-backup.spec.ts | **ĐẠT (13.07, `REV-0101` `VERIFIED_FIXED`)** |
| T13 | OS-QRPPZZ | 08 | M01–10 | 0077,0079,0420 | backup/{backups_create,restores_create,restores_approve,backups_list,restores_list} | BackupPanel | create_backup_job, create_restore_job, approve_restore_job, m10_recovery_drill | local_recovery_artifact.test.mjs, m10_recovery_drill.mjs, m10_storage_export_backup.py, storage-backup.spec.ts | **ĐẠT (13.07, `REV-0101` `VERIFIED_FIXED`)** |
| T14 | OS-TTZ6VJ | 09 | M01–10 | 0002,0008,0421 | account/{lifecycle,deactivate,delete} | AccountLifecyclePanel | read_account_lifecycle_status, deactivate_my_account, request_account_deletion | m10_account_lifecycle.py, account-lifecycle.spec.ts | **ĐẠT (13.08, `REV-0110` `VERIFIED_FIXED`)** |
| T15 | OS-QFT7ZP | 10 | M01–10 | 0001–0422 | theo ST | /account | Quality #807 (`52528118466`) | `m10_contracts_ct01_ct08.py`, `playwright.auth.config.ts` (Chromium+WebKit), `playwright.media.config.ts`, `m08`/`m09_browser_tests.py`, `0422` | **ĐẠT (#807 `da1f0ae6`, source ứng dụng `754be56e`, local `M10SecurityPairingTests` 4/4 + `m10:recovery` `423` + `m08` 12/12 + `m09` 8/8 + 73/73 + 134/134 + 4/4 PASS, mô phỏng)** |

## P0

| Mã | Nội dung | T | B | Đối chiếu |
|---|---|---|---|---|
| P0-M10-01 | 2 Accounts & Pairing | T05 | PASS (13.03) | `0416` + `m10_security_pairing.py` + E2E `pairing-ui` 6/6 + `auth-http` pairing |
| P0-M10-02 | Security sessions/MFA | T06 | PASS (13.03) | `0416` + `SecurityActivityPanel` + E2E 32/32 + `Stage13 Security Reviewer` `ACCEPT` |
| P0-M10-03 | Permissions/Inspector | T07 | PASS (13.04) | `0417` + ST-11/ST-12 + `M10PrivacyInspectorTests` + E2E 7/7 + `Stage13 Privacy Reviewer` `ACCEPT` |
| P0-M10-04 | Profile/theme/locale | T08 | PASS (13.05) | `0418` + avatar/cover/live M05 `2024-02-29` + E2E 10/10 + `Stage13 Profile Home Reviewer` `ACCEPT` |
| P0-M10-05 | Home customization | T09 | PASS (13.05) | `0418` + `HomeDashboard` + `M10ProfileHomeTests` 2/2 + E2E `home-personalization` 2/2 + `ACCEPT` |
| P0-M10-06 | Notification Center | T10 | PASS (13.06) | `0419` + `open_notification_target` + Quiet Hours `quiet.recorded` + `M10NotificationsTests` 2/2 + E2E 4/4 + `ACCEPT` (M05 defer/skip exemption) |
| P0-M10-07 | Export & Trash Center | T12 | PASS (13.07) | `0414` + `0420` + ST-18/ST-19/ST-21 + `M10StorageExportBackupTests` + E2E `export`/`storage-backup` 4/4 + `ACCEPT` |
| P0-M10-08 | Automated backup & recovery | T13 | PASS (13.07) | `0420` D31 dual-control + `M10_RECOVERY_DRILL_PASS` (`tables:202,assets:1,migrations:421`) + `ACCEPT` |
| P0-M10-09 | Disconnect/Space lifecycle | T03 | PASS (13.08) | `0415` + `0421` + ST-22/ST-23 + `M10LifecycleTests` + `M10AccountLifecycleTests` + E2E + `ACCEPT` |
| P0-M10-10 | Mobile + Desktop parity | T15 | PASS (#807) | `playwright.auth.config.ts` 73/73 (`Desktop Chrome`, `Pixel 7`, `iPhone 14 WebKit` — mô phỏng), sweep 134/134, `preferences`/`reminders` 4/4 (`3bf2fdc0`) |

## Quyết định

| Mã | Nội dung | T | B | Đối chiếu |
|---|---|---|---|---|
| D01 | Hai User Accounts độc lập và một Couple Space; không chia sẻ mật khẩu. | T05 | PASS (13.03) | `0416` + `pairing-ui.spec.ts` 6/6 |
| D02 | Mỗi User tối đa một Couple Space Active trong V1.0. | T05 | PASS (13.03) | `m10_security_pairing.py` + `auth-http.spec.ts` |
| D03 | Có thể dùng chức năng cá nhân trước khi Pairing; nội dung cũ vẫn Private sau Pairing. | T05 | PASS (13.03) | `pairing-ui.spec.ts` + `platform.py` |
| D04 | Pairing Invitation bằng link/mã ngẫu nhiên; mặc định hết hạn sau 48 giờ; thu hồi được. | T05 | PASS (13.03) | `0416` + `m10_security_pairing.py` (masking revoked/rejected/expired) |
| D05 | Pairing cần cả hai xác nhận và kiểm tra đúng danh tính người ghép đôi. | T05 | PASS (13.03) | `pairing-ui.spec.ts` 6/6 + `auth-http.spec.ts` |
| D06 | Hai thành viên bình đẳng; không có super-admin của Space được đọc toàn bộ Private. | T05 | PASS (13.03) | `m10_security_pairing.py` + `auth-http.spec.ts` |
| D07 | My Profile: Display Name bắt buộc; Avatar, Nickname, Birthday, Bio tùy chọn. | T08 | PASS (13.05) | `0418` `update_my_profile_avatar`/`read_my_avatar_status` + `profile.spec.ts` |
| D08 | Couple Profile: hai người chỉnh những trường chung được phép, có lịch sử và xử lý xung đột. | T08 | PASS (13.05) | `0418` `couple_profiles` links + `couple-profile.spec.ts` + `M10ProfileHomeTests` |
| D09 | P0: email/mật khẩu/xác minh email; OAuth Google/Apple ở P1. | T06 | PASS (13.03) | E2E 32/32 (`auth-http`, `recovery-ui`, `mfa-ui`) |
| D10 | MFA TOTP tùy chọn P0, có quy trình mã khôi phục an toàn. | T06 | PASS (13.03) | `0416` + `mfa-ui.spec.ts` 2/2 + `auth-http.spec.ts` |
| D11 | Xem Sessions; thu hồi phiên hoặc đăng xuất các thiết bị khác. | T06 | PASS (13.03) | `0416` transactional `session_revoked` + `auth-http.spec.ts` |
| D12 | Khôi phục tài khoản có xác thực; Partner không thể chiếm quyền tài khoản còn lại. | T06 | PASS (13.03) | `recovery-ui.spec.ts` 10/10 + `0416` `finish_credential_change` |
| D13 | Private mặc định cho mọi phân hệ; Shared chỉ khi có hành động rõ ràng. | T07 | PASS (13.04) | `0417` + ST-11 `/account/privacy` + `M10PrivacyInspectorTests` |
| D14 | Các năng lực Owner/Editor/Contributor/Commenter/Viewer theo từng nội dung và quy tắc phân hệ. | T07 | PASS (13.04) | `inspect_effective_resource_access` lateral grant + E2E 7/7 |
| D15 | Quyền tài nguyên liên kết độc lập; quyền cha không tự mở đối tượng Private. | T07 | PASS (13.04) | `linked_resources_independent=true` + QA-10 test |
| D16 | Có Permission Inspector hiển thị effective access ngay P0. | T07 | PASS (13.04) | ST-12 `PermissionPanel` + `/api/permissions/effective` + E2E 7/7 |
| D17 | Conditional Access phục vụ M08 Secret/Recipient/Scheduled Reveal và các trạng thái nguồn. | T07 | PASS (13.04) | `0417` conditional returns 0 rows/false base view |
| D18 | RSVP, Approval, Seal, Completion... không tự suy ra từ Editor/Owner chung. | T07 | PASS (13.04) | `requires_domain_policy=true` for M01/M05–09/conditional |
| D19 | Light, Dark và System Theme thuộc P0. | T08 | PASS (13.05) | `preferences.spec.ts` desktop/mobile |
| D20 | Couple Theme có tên, ảnh bìa, màu nhấn và trang trí cơ bản. | T08 | PASS (13.05) | `0418` + `CouplePanel` + `couple-profile.spec.ts` |
| D21 | Scrapbook chuyên sâu giới hạn trong M01; không áp dụng mặc định toàn ứng dụng. | T08 | PASS (13.05) | `HomeDashboard` + `ProfilePanel`/`CouplePanel` |
| D22 | Tiếng Việt P0, tiếng Anh P1; cấu trúc hỗ trợ quốc tế hóa. | T08 | PASS (13.05) | `vi-VN` verified `preferences.spec.ts` |
| D23 | Timezone và date/time format độc lập cho mỗi người; không đổi dữ liệu nguồn. | T08 | PASS (13.05) | `0418` `2024-02-29` `Asia/Ho_Chi_Minh` + `preferences.spec.ts` |
| D24 | Keyboard, labels, contrast, font scaling, reduced motion là yêu cầu P0. | T08 | PASS (13.05) | `preferences.spec.ts` + `HomeDashboard` keyboard labels |
| D25 | Homepage có các khối tùy chọn, chỉ hiển thị dữ liệu đúng quyền. | T09 | PASS (13.05) | `0418` + `HomeDashboard` + `home-personalization.spec.ts` |
| D26 | Một Notification Center dùng chung cho các phân hệ M01–M10. | T10 | PASS (13.06) | `0419` `notification_row_visible` + `NotificationsPanel` |
| D27 | In-app notification P0; email và push P1. | T10 | PASS (13.06) | `NotificationsPanel` + `/api/notifications/*` |
| D28 | Preferences và Quiet Hours độc lập theo tài khoản. | T11 | PASS (13.06) | `0419` + `m10_notifications.py` + `notifications.spec.ts` |
| D29 | Trạng thái nghiệp vụ và quyền mở nội dung không phụ thuộc gửi notification thành công. | T11 | PASS (13.06) | `0419` `EXCEPTION WHEN OTHERS` + M08 `opened_at IS NULL` |
| D30 | My Data/Shared Data Export theo quyền; không đọc được Sealed Content trước unlock. | T12 | PASS (13.07) | `0420` live ACL recheck + `m10_storage_export_backup.py` + `export.spec.ts` |
| D31 | Backup tự động P0, System Restore có kiểm soát không thể một người đơn phương ghi đè chung. | T13 | PASS (13.07) | `0420` dual-control + `m10_recovery_drill.mjs` (`assets:1`) + `storage-backup.spec.ts` |
| D32 | Trash 30 ngày; ngoại lệ domain theo M01–M09 không bị xóa bỏ. | T01 | PASS (13.01) | ST-18–21 · BR-M10-72–84 · UC-M10-19–21 · AC-M10-67–78 · `0414` + `platform.py` + `library/recovery.spec.ts` |
| D33 | Một thành viên có thể Disconnect không cần thành viên kia đồng ý. | T03 | PASS (13.02) | ST-22 · `0415` + `pairing-ui.spec.ts` 6/6 (desktop/mobile) |
| D34 | Sau Disconnect ngừng cộng tác chung mới; giai đoạn xử lý dữ liệu 30 ngày, read-only khi phù hợp | T03 | PASS (13.02) | ST-22 · `0415` + `M10LifecycleTests` 4/4 + `M01/M05/M07/M08/M09` PASS |
| D35 | Mặc định tạm dừng nội dung hẹn gửi/chưa reveal sau Disconnect, có chính sách ngoại lệ rõ ràng. | T03 | PASS (13.02) | ST-22 · `0415` + `m08_workspace_integration.py` 3/3 + copy §14.6 |
| D36 | Delete Account yêu cầu xác thực tăng cường, không cascade xóa dữ liệu hợp lệ của Partner. | T14 | PASS (13.08) | `0421` ST-23 + `m10_account_lifecycle.py` + `account-lifecycle.spec.ts` (`OP-01/02 POLICY_BLOCKED`) |
| D37 | Reconnect cần cả hai đồng ý; không tự mở lại quyền/đường dẫn/notification cũ. | T03 | PASS (13.02) | ST-22 · `0415` + `M10LifecycleTests` 4/4 + `m08` `z_d35` PASS |
| D38 | Capsule Sealed là product-level access control; không tự quảng cáo mã hóa đầu cuối. | T07 | PASS (13.04–13.08) | ST-12/19/20/23 (`0417`/`0420`/`0421`): product-level ACL, manifest không chứa sealed plaintext, không tuyên bố E2EE |
| D39 | Security Activity/Audit ghi sự kiện quan trọng, không lưu thông tin xác thực bí mật. | T06 | PASS (13.03) | ST-24 `/account/security-activity` + `0416` + `security-activity.spec.ts` 2/2 |
| D40 | Mọi P0 đầy đủ trên desktop/mobile. | T15 | PASS (#807) | ST-01–24 trên Chromium desktop, Pixel 7 mobile và iPhone 14 WebKit (mô phỏng Playwright) + Quality #806 PASS |

## Thực thể

| Mã | Nội dung | T | B |
|---|---|---|---|
| ENT-M10-01 | User Account | T06 | PASS (13.03) |
| ENT-M10-02 | User Profile | T08 | PASS (13.05) |
| ENT-M10-03 | Couple Space | T03 | PASS (13.02) |
| ENT-M10-04 | Couple Membership | T05 | PASS (13.03) |
| ENT-M10-05 | Pairing Invitation | T05 | PASS (13.03) |
| ENT-M10-06 | Pairing Confirmation | T05 | PASS (13.03) |
| ENT-M10-07 | Couple Profile | T08 | PASS (13.05) |
| ENT-M10-08 | Authentication Identity | T06 | PASS (13.03) |
| ENT-M10-09 | Email Verification | T06 | PASS (13.03) |
| ENT-M10-10 | Password Reset Request | T06 | PASS (13.03) |
| ENT-M10-11 | MFA Enrollment | T06 | PASS (13.03) |
| ENT-M10-12 | Recovery Credential | T06 | PASS (13.03) |
| ENT-M10-13 | User Session | T06 | PASS (13.03) |
| ENT-M10-14 | Session Revocation | T06 | PASS (13.03) |
| ENT-M10-15 | Account Security Event | T06 | PASS (13.03) |
| ENT-M10-16 | Permission Grant | T07 | PASS (13.04) |
| ENT-M10-17 | Role Definition | T07 | PASS (13.04) |
| ENT-M10-18 | Resource Permission Context | T07 | PASS (13.04) |
| ENT-M10-19 | Conditional Access Rule | T07 | PASS (13.04) |
| ENT-M10-20 | User Preference | T08 | PASS (13.05) |
| ENT-M10-21 | Couple Theme Preference | T08 | PASS (13.05) |
| ENT-M10-22 | Accessibility Preference | T08 | PASS (13.05) |
| ENT-M10-23 | Locale Preference | T08 | PASS (13.05) |
| ENT-M10-24 | Notification | T10 | PASS (13.06) |
| ENT-M10-25 | Notification Preference | T11 | PASS (13.06) |
| ENT-M10-26 | Notification Delivery | T11 | PASS (13.06) |
| ENT-M10-27 | Notification Read State | T10 | PASS (13.06) |
| ENT-M10-28 | Storage Summary | T12 | PASS (13.07) |
| ENT-M10-29 | Data Export Request | T12 | PASS (13.07) |
| ENT-M10-30 | Backup Manifest | T13 | PASS (13.07) |
| ENT-M10-31 | Restore Operation | T13 | PASS (13.07) |
| ENT-M10-32 | Trash Reference | T01 | PASS (13.01) |
| ENT-M10-33 | Disconnect / Closure Request | T03 | PASS (13.02) |
| ENT-M10-34 | Account Deletion Request | T14 | PASS (13.08) |

## Màn hình · API và actor theo T

| Mã | Nội dung | T | B | Đối chiếu |
|---|---|---|---|---|
| ST-01 | Settings Home | T15 | PASS (#807) | /account · `AccountForm` + links ST-02..24 · `auth-ui`/`security-activity`/`privacy-center`/`storage-backup`/`account-lifecycle` (Chromium+WebKit mô phỏng) |
| ST-02 | My Profile | T08 | PASS (13.05) | /account · ProfilePanel · avatar M02 ACL, retryRef, formKey decoupled, `profile.spec.ts` desktop/mobile |
| ST-03 | Partner Profile | T08 | PASS (13.05) | /account/partner · PartnerPanel · `partner-profile.spec.ts` desktop/mobile |
| ST-04 | Couple Space Profile | T08 | PASS (13.05) | /account/couple · CouplePanel · cover M02 & live M05 anniversary, `couple-profile.spec.ts` + `home-personalization.spec.ts` |
| ST-05 | Invite Partner | T05 | PASS (13.03) | /account/pairing · PairingPanel · idempotent `useRef`, che tên sau hủy/hết hạn, `pairing-ui.spec.ts` 6/6 |
| ST-06 | Pairing Confirmation | T05 | PASS (13.03) | /account/pairing · PairingPanel · dual consent, `pairing-ui.spec.ts` 6/6 desktop/mobile |
| ST-07 | Account & Login | T06 | PASS (13.03) | /account · AccountForm · HMAC rate limit + `auth_ip`, E2E 32/32 |
| ST-08 | Account Recovery | T06 | PASS (13.03) | /account/reset · ResetForm · `recovery-ui.spec.ts` 10/10 |
| ST-09 | Active Sessions | T06 | PASS (13.03) | /account · SessionPanel · transactional `session_revoked`, `auth-http.spec.ts` |
| ST-10 | MFA Settings | T06 | PASS (13.03) | /account/security · settings · transactional 6 MFA funcs, `mfa-ui.spec.ts` 2/2 |
| ST-11 | Privacy Center | T07 | PASS (13.04) | /account/privacy · PrivacyCenterPanel · `list_my_privacy_overview` + `hasMore`, `privacy-center.spec.ts` 2/2 |
| ST-12 | Permission Inspector | T07 | PASS (13.04) | /account/permissions/[id] · PermissionPanel · effective matrix, abort/seqRef, `permissions.spec.ts` 4/4 |
| ST-13 | Appearance & Theme | T08 | PASS (13.05) | /account/settings · PreferencesPanel · `preferences.spec.ts` desktop/mobile |
| ST-14 | Language & Regional | T08 | PASS (13.05) | /account/settings · PreferencesPanel · `preferences.spec.ts` desktop/mobile |
| ST-15 | Accessibility Preferences | T08 | PASS (13.05) | /account/settings · PreferencesPanel · `preferences.spec.ts` desktop/mobile |
| ST-16 | Notification Center | T10 | PASS (13.06) | /account/notifications · NotificationsPanel · `open_notification_target`, `notifications.spec.ts` desktop/mobile |
| ST-17 | Notification Preferences | T11 | PASS (13.06) | /account/notifications · NotificationsPanel · strict validation, locked security, Quiet Hours, `notifications.spec.ts` |
| ST-18 | Storage Overview | T12 | PASS (13.07) | /account/storage + /media/storage · `StoragePanel` · `read_storage_overview` ACL-filtered · `M10StorageExportBackupTests` + `storage-backup.spec.ts` 2/2 |
| ST-19 | Export My Data | T12 | PASS (13.07) | /account/export · `ExportPanel` · live-ACL `build_live_export_bundle` & `download_export_job` · `export.spec.ts` 2/2 (tạo+tải JSON `personal`) |
| ST-20 | Backup & Recovery Center | T13 | PASS (13.07) | /account/backup · `BackupPanel` · D31 `approve_restore_job` dual-control · `M10_RECOVERY_DRILL_PASS` + `storage-backup.spec.ts` 2/2 |
| ST-21 | Trash Center | T01 | PASS (13.01) | /account/trash · TrashPanel · L/E/F/D/R và desktop/mobile PASS (`library.spec.ts`, `recovery.spec.ts`, `0414`) |
| ST-22 | Couple Space Disconnect | T03 | PASS (13.02) | /account/spaces · SpacePanel · §14.6 copy, 9 groups, `finalize_expired_space`, `pairing-ui.spec.ts` 6/6 desktop/mobile |
| ST-23 | Deactivate / Delete Account | T14 | PASS (13.08) | /account/lifecycle · `AccountLifecyclePanel` · `0421` `deactivate_my_account`/`request_account_deletion` (`OP-01/02 POLICY_BLOCKED`, `reportedDeleted=false`) · `account-lifecycle.spec.ts` 2/2 |
| ST-24 | Security & Audit Activity | T06 | PASS (13.03) | /account/security-activity · SecurityActivityPanel · redacted allowlist, `security-activity.spec.ts` 2/2 desktop/mobile |

L/E/F/D/R lần lượt là tải, rỗng, lỗi, từ chối và thử lại. ST-01..24 kiểm session hiện tại, owner với thao tác cá nhân, membership và ACL nguồn cho thao tác chung.

## Business rules

| Mã | Nội dung | T | B |
|---|---|---|---|
| BR-M10-01 | Mỗi tài khoản có danh tính ổn định và độc lập với Couple Space. | T05 | PASS (13.03) |
| BR-M10-02 | Một Couple Space Active có tối đa hai thành viên. | T05 | PASS (13.03) |
| BR-M10-03 | Một tài khoản chỉ thuộc một Couple Space Active tại một thời điểm trong V1.0. | T05 | PASS (13.03) |
| BR-M10-04 | Ghép đôi cần sự đồng ý rõ ràng của cả hai tài khoản. | T05 | PASS (13.03) |
| BR-M10-05 | Lời mời có thời hạn, trạng thái và khả năng thu hồi. | T05 | PASS (13.03) |
| BR-M10-06 | Link/mã mời không tự cấp quyền xem nội dung Private. | T05 | PASS (13.03) |
| BR-M10-07 | Tạo tài khoản hoặc ghép đôi không tự chuyển dữ liệu cá nhân thành Shared. | T05 | PASS (13.03) |
| BR-M10-08 | Xử lý lại thao tác Accept không được tạo hai Space trùng. | T05 | PASS (13.03) |
| BR-M10-09 | Không có một thành viên mặc định có quyền quản trị vượt mọi nội dung Private của người kia. | T05 | PASS (13.03) |
| BR-M10-10 | Mọi thay đổi trạng thái ghép đôi cần được ghi nhận trong lịch sử bảo mật phù hợp. | T05 | PASS (13.03) |
| BR-M10-11 | Profile cá nhân và Couple Profile có quyền sở hữu khác nhau. | T08 | PASS (13.05) |
| BR-M10-12 | Một tài khoản không thể chỉnh sửa email, mật khẩu hoặc cài đặt bảo mật của tài khoản kia. | T08 | PASS (13.05) |
| BR-M10-13 | Avatar và ảnh bìa phải tuân thủ quyền sử dụng tài nguyên Media khi có liên kết M02. | T08 | PASS (13.05) |
| BR-M10-14 | Chia sẻ Couple Profile không tự chia sẻ toàn bộ My Profile. | T08 | PASS (13.05) |
| BR-M10-15 | Thay đổi Display Name không làm thay đổi User ID và tác giả các bản ghi cũ. | T08 | PASS (13.05) |
| BR-M10-16 | Ngày bắt đầu mối quan hệ được lấy từ dữ liệu Anniversary được chọn trong M05, không duy trì bộ đếm riêng tại M10. | T08 | PASS (13.05) |
| BR-M10-17 | Thay đổi Couple Profile cần có lịch sử và khả năng xử lý xung đột chỉnh sửa. | T08 | PASS (13.05) |
| BR-M10-18 | Những trường hồ sơ không bắt buộc phải có thể để trống mà không làm hỏng giao diện. | T08 | PASS (13.05) |
| BR-M10-19 | Người dùng phải xác thực hợp lệ trước khi truy cập dữ liệu tài khoản. | T06 | PASS (13.03) |
| BR-M10-20 | Email dùng đăng nhập phải được xác minh theo quy trình đã định. | T06 | PASS (13.03) |
| BR-M10-21 | Không lưu, xuất hoặc ghi log mật khẩu dạng đọc được. | T06 | PASS (13.03) |
| BR-M10-22 | Quy trình đặt lại mật khẩu phải có thời hạn và khả năng vô hiệu hóa yêu cầu đã dùng. | T06 | PASS (13.03) |
| BR-M10-23 | Mỗi phiên đăng nhập phải có định danh và trạng thái hợp lệ. | T06 | PASS (13.03) |
| BR-M10-24 | Người dùng có thể thu hồi các phiên đăng nhập của mình. | T06 | PASS (13.03) |
| BR-M10-25 | Phiên đã bị thu hồi không được tiếp tục thực hiện yêu cầu được bảo vệ. | T06 | PASS (13.03) |
| BR-M10-26 | Một tài khoản không được quản lý mật khẩu, MFA hoặc Sessions của tài khoản còn lại. | T06 | PASS (13.03) |
| BR-M10-27 | Các thao tác nhạy cảm cần xác thực lại hoặc kiểm tra tăng cường khi phù hợp. | T06 | PASS (13.03) |
| BR-M10-28 | MFA có thể được bật bởi chủ tài khoản và phải có phương án khôi phục an toàn. | T06 | PASS (13.03) |
| BR-M10-29 | Hệ thống phải hạn chế thử đăng nhập và mã xác thực bất thường, không tiết lộ thông tin tài khoản quá mức trong thông báo lỗi. | T06 | PASS (13.03) |
| BR-M10-30 | Thông tin xác thực không được xuất hiện trong Audit, Notification hoặc các file Export thông thường. | T06 | PASS (13.03) |
| BR-M10-31 | Thay đổi thông tin xác thực quan trọng phải tạo sự kiện bảo mật phù hợp. | T06 | PASS (13.03) |
| BR-M10-32 | Khôi phục quyền truy cập tài khoản không được tự bỏ qua trạng thái khóa của Time Capsule hoặc quyền Private của nội dung. | T06 | PASS (13.03) |
| BR-M10-33 | Người dùng không thể chiếm tài khoản đối tác chỉ dựa trên trạng thái Couple Space Active. | T06 | PASS (13.03) |
| BR-M10-34 | Tất cả đối tượng mới của M01–M09 phải áp dụng Private mặc định trừ trường hợp có hành động chia sẻ rõ ràng đã được xác nhận. | T07 | PASS (13.04) |
| BR-M10-35 | Quyền truy cập phải được kiểm tra tại nguồn xử lý nghiệp vụ, không chỉ bằng việc ẩn nút trên giao diện. | T07 | PASS (13.04) |
| BR-M10-36 | Role hoặc quyền ở Couple Space không tự cấp quyền với mọi nội dung Private. | T07 | PASS (13.04) |
| BR-M10-37 | Quyền của nội dung cha không tự mở quyền cho tài nguyên Private hoặc liên kết độc lập. | T07 | PASS (13.04) |
| BR-M10-38 | Chia sẻ nội dung có liên kết Private phải có quy tắc cảnh báo, bỏ liên kết hoặc cấp quyền có chủ đích. | T07 | PASS (13.04) |
| BR-M10-39 | Permission Inspector phải phản ánh quyền thực tế, không chỉ trạng thái của bộ lọc giao diện. | T07 | PASS (13.04) |
| BR-M10-40 | Thu hồi quyền phải ngăn những yêu cầu truy cập mới không hợp lệ. | T07 | PASS (13.04) |
| BR-M10-41 | Search, Feed, Notification, Export và Report phải áp dụng kiểm tra quyền tương đương với việc xem nội dung nguồn. | T07 | PASS (13.04) |
| BR-M10-42 | Không được dùng số lượng, gợi ý, thời gian hoạt động hoặc lỗi khác biệt để cố ý tiết lộ sự tồn tại của nội dung bí mật. | T07 | PASS (13.04) |
| BR-M10-43 | Quyền chuyên biệt của từng phân hệ phải tiếp tục được áp dụng sau khi kiểm tra quyền dùng chung. | T07 | PASS (13.04) |
| BR-M10-44 | Owner của Space không thể tự xác nhận thay một nghĩa vụ hoặc hành động yêu cầu chủ thể khác chấp thuận. | T07 | PASS (13.04) |
| BR-M10-45 | Nội dung Scheduled Reveal cần kiểm tra danh tính, thời điểm và trạng thái ở lúc truy cập. | T07 | PASS (13.04) |
| BR-M10-46 | Xóa hoặc thu hồi quyền đối tượng nguồn phải được phản ánh an toàn tại các liên kết liên phân hệ. | T07 | PASS (13.04) |
| BR-M10-47 | Thay đổi quyền phải được ghi lịch sử theo phạm vi hợp lệ, nhưng lịch sử không được trở thành đường truy cập nội dung Private. | T07 | PASS (13.04) |
| BR-M10-48 | Nội dung đã được xuất hoặc sao chép hợp lệ ra ngoài ứng dụng không thể được cam kết thu hồi bằng một thay đổi quyền trong Our Space. | T07 | PASS (13.04) |
| BR-M10-49 | Có Light, Dark và System Theme trong P0. | T08 | PASS (13.05) |
| BR-M10-50 | Tùy chọn Appearance cá nhân không tự thay đổi Appearance của đối tác. | T08 | PASS (13.05) |
| BR-M10-51 | Couple Theme không ghi đè những tùy chọn hỗ trợ tiếp cận quan trọng của từng người. | T08 | PASS (13.05) |
| BR-M10-52 | Phong cách scrapbook chuyên sâu chỉ áp dụng trong phạm vi M01 đã được phê duyệt. | T08 | PASS (13.05) |
| BR-M10-53 | Thay đổi ngôn ngữ, múi giờ hoặc định dạng không được làm thay đổi dữ liệu ngày giờ gốc. | T08 | PASS (13.05) |
| BR-M10-54 | Tùy chọn người dùng phải được lưu và đồng bộ hợp lý giữa các phiên đăng nhập. | T08 | PASS (13.05) |
| BR-M10-55 | Giao diện phải hỗ trợ reduced motion và các thao tác quan trọng không phụ thuộc hiệu ứng hình ảnh. | T08 | PASS (13.05) |
| BR-M10-56 | Theme phải bảo đảm các trạng thái quan trọng còn phân biệt được, không chỉ dựa vào màu sắc. | T08 | PASS (13.05) |
| BR-M10-57 | Trang chủ cá nhân hóa chỉ hiển thị những dữ liệu được phép xem. | T09 | PASS (13.05) |
| BR-M10-58 | Thay đổi cấu hình giao diện không được làm mất nội dung hoặc trạng thái nghiệp vụ của các phân hệ. | T08 | PASS (13.05) |
| BR-M10-59 | Các phân hệ dùng chung một Notification Center. | T10 | PASS (13.06) |
| BR-M10-60 | Mỗi thông báo phải có loại, người nhận và tham chiếu nguồn hợp lệ. | T10 | PASS (13.06) |
| BR-M10-61 | Người dùng có quyền bật/tắt những loại thông báo không bắt buộc theo chính sách. | T10 | PASS (13.06) |
| BR-M10-62 | Các thông báo bảo mật thiết yếu phải có chính sách riêng, không bị vô hiệu hóa thiếu an toàn chỉ vì người dùng tắt tương tác thông thường. | T10 | PASS (13.06) |
| BR-M10-63 | In-app Notification thuộc P0; Email/Push là mở rộng theo khả năng và cấu hình được duyệt. | T10 | PASS (13.06) |
| BR-M10-64 | Quiet Hours chỉ điều chỉnh việc thông báo, không tự hoãn trạng thái nghiệp vụ. | T11 | PASS (13.06) |
| BR-M10-65 | Notification Preview không được vượt quyền nội dung nguồn hoặc trạng thái Reveal. | T10 | PASS (13.06) |
| BR-M10-66 | Thu hồi quyền phải ngăn việc mở nội dung qua Notification cũ. | T10 | PASS (13.06) |
| BR-M10-67 | Tác vụ thông báo được xử lý lại không được tạo những bản trùng không cần thiết. | T10 | PASS (13.06) |
| BR-M10-68 | Đánh dấu Notification đã đọc không thay trạng thái đọc của Letter hoặc Capsule. | T10 | PASS (13.06) |
| BR-M10-69 | Xóa Notification không được xóa đối tượng nguồn. | T10 | PASS (13.06) |
| BR-M10-70 | Thông báo phải có cách xử lý trạng thái lỗi và không được tuyên bố đã hiển thị thành công khi chưa có căn cứ. | T10 | PASS (13.06) |
| BR-M10-71 | Tùy chọn thông báo của A và B độc lập, không tự đồng bộ cho cả hai. | T11 | PASS (13.06) |
| BR-M10-72 | M10 phải quản lý những quy trình Export, Backup, Restore và dữ liệu tài khoản ở cấp toàn hệ thống. | T12 | PASS (13.07) |
| BR-M10-73 | Export cá nhân chỉ bao gồm dữ liệu được phép xuất. | T12 | PASS (13.07) |
| BR-M10-74 | Export Shared không tự bao gồm Private của người còn lại. | T12 | PASS (13.07) |
| BR-M10-75 | Export thông thường không được vượt quyền của Time Capsule Sealed hoặc Surprise Secret. | T12 | PASS (13.07) |
| BR-M10-76 | Backup phải bảo toàn định danh, liên kết, quyền và trạng thái nghiệp vụ quan trọng. | T13 | PASS (13.07) |
| BR-M10-77 | Khôi phục phải kiểm tra tính nhất quán xuyên phân hệ, không tự tạo bản ghi trùng. | T13 | PASS (13.07) |
| BR-M10-78 | Người dùng có thể khôi phục nội dung hợp lệ trong Trash theo chính sách 30 ngày đã chốt. | T02 | PASS (13.01) |
| BR-M10-79 | Khôi phục không được vượt qua khóa thời gian hoặc quyền truy cập đã bị thu hồi. | T02 | PASS (13.01) |
| BR-M10-80 | Khôi phục toàn hệ thống không được cho một tài khoản đơn phương ghi đè dữ liệu của cả hai. | T13 | PASS (13.07) |
| BR-M10-81 | Xóa tài khoản không được tự xóa toàn bộ nội dung hợp lệ thuộc quyền của tài khoản khác. | T14 | PASS (13.08) |
| BR-M10-82 | Các bản sao backup phải có chính sách lưu giữ và xóa nhất quán với quy trình quản trị dữ liệu được duyệt. | T13 | PASS (giữ `OP-01` `POLICY_BLOCKED`) |
| BR-M10-83 | Thống kê Storage không được tiết lộ dung lượng hoặc sự tồn tại của dữ liệu Private của người khác. | T12 | PASS (13.07) |
| BR-M10-84 | Những yêu cầu Export/Restore quan trọng phải có trạng thái, kết quả và lịch sử thực hiện rõ ràng. | T12 | PASS (13.07) |
| BR-M10-85 | Log Out, Deactivate, Disconnect và Delete Account là bốn nghiệp vụ khác nhau. | T14 | PASS (13.08) |
| BR-M10-86 | Một thành viên có thể chủ động Disconnect mà không bị người còn lại ngăn cản. | T03 | PASS (13.02) |
| BR-M10-87 | Disconnect không được tự xóa dữ liệu Private hoặc Shared thuộc quyền hợp lệ của người khác. | T03 | PASS (13.02) |
| BR-M10-88 | Sau Disconnect, các thao tác cộng tác mới phải bị ngăn theo trạng thái Space. | T03 | PASS (13.02) |
| BR-M10-89 | Những nội dung đã Delivered, Confirmed hoặc Published phải có chính sách bảo toàn lịch sử riêng. | T03 | PASS (13.02) |
| BR-M10-90 | Dữ liệu chưa được Reveal phải có quy tắc rõ khi Space không còn Active. | T03 | PASS (13.02) |
| BR-M10-91 | Quy trình xử lý dữ liệu sau Disconnect không được tự mở quyền với nội dung Private. | T03 | PASS (13.02) |
| BR-M10-92 | Ghép đôi lại phải cần sự đồng ý của cả hai, không tự kích hoạt chỉ từ trạng thái phiên đăng nhập. | T03 | PASS (13.02) |
| BR-M10-93 | Xóa tài khoản không tự xóa nội dung hoặc lịch sử hợp lệ thuộc quyền của tài khoản khác. | T14 | PASS (13.08) |
| BR-M10-94 | Tài khoản không hoạt động không bị tự coi đã xác nhận những hành động cần sự đồng ý. | T14 | PASS (13.08) |
| BR-M10-95 | Mọi hành động Disconnect và Delete Account phải giải thích hậu quả, kiểm tra quyền và có lịch sử thực hiện an toàn. | T14 | PASS (13.08) |

## Use cases

| Mã | Nội dung | T | B |
|---|---|---|---|
| UC-M10-01 | Register Account | T06 | PASS (13.03) |
| UC-M10-02 | Verify Email | T06 | PASS (13.03) |
| UC-M10-03 | Invite Partner | T05 | PASS (13.03) |
| UC-M10-04 | Accept Pairing | T05 | PASS (13.03) |
| UC-M10-05 | Reject/Revoke Invitation | T05 | PASS (13.03) |
| UC-M10-06 | Edit My Profile | T08 | PASS (13.05) |
| UC-M10-07 | Edit Couple Profile | T08 | PASS (13.05) |
| UC-M10-08 | Log In/Out | T06 | PASS (13.03) |
| UC-M10-09 | Reset Password | T06 | PASS (13.03) |
| UC-M10-10 | Enable MFA | T06 | PASS (13.03) |
| UC-M10-11 | Revoke Session | T06 | PASS (13.03) |
| UC-M10-12 | Change Item Permission | T07 | PASS (13.04) |
| UC-M10-13 | Inspect Linked Permissions | T07 | PASS (13.04) |
| UC-M10-14 | Change Appearance | T08 | PASS (13.05) |
| UC-M10-15 | Change Locale/Timezone | T08 | PASS (13.05) |
| UC-M10-16 | Configure Accessibility | T08 | PASS (13.05) |
| UC-M10-17 | Configure Notifications | T11 | PASS (13.06) |
| UC-M10-18 | Open Notification | T10 | PASS (13.06) |
| UC-M10-19 | Export My Data | T12 | PASS (13.07) |
| UC-M10-20 | Restore Trashed Item | T02 | PASS (13.01) |
| UC-M10-21 | Recover from Backup | T13 | PASS (13.07) |
| UC-M10-22 | Disconnect Couple Space | T03 | PASS (13.02) |
| UC-M10-23 | Delete Account | T14 | PASS (13.08) |
| UC-M10-24 | Reconnect Couple Accounts | T03 | PASS (13.02) |

## Ngoại lệ

| Mã | Nội dung | T | B |
|---|---|---|---|
| EX-M10-01 | Đăng ký với email không hợp lệ | T06 | PASS (13.03) |
| EX-M10-02 | Email đã được dùng | T06 | PASS (13.03) |
| EX-M10-03 | Email chưa xác minh | T06 | PASS (13.03) |
| EX-M10-04 | Mã mời hết hạn | T05 | PASS (13.03) |
| EX-M10-05 | Mã mời đã dùng | T05 | PASS (13.03) |
| EX-M10-06 | Link mời bị thu hồi | T05 | PASS (13.03) |
| EX-M10-07 | B đã liên kết Space khác | T05 | PASS (13.03) |
| EX-M10-08 | Hai người gửi lời mời chéo | T05 | PASS (13.03) |
| EX-M10-09 | A thu hồi lời mời trong lúc B chấp nhận | T05 | PASS (13.03) |
| EX-M10-10 | Tài khoản được tạo trước khi Pairing | T05 | PASS (13.03) |
| EX-M10-11 | Thay Display Name | T08 | PASS (13.05) |
| EX-M10-12 | Avatar nguồn bị xóa | T08 | PASS (13.05) |
| EX-M10-13 | Hai người sửa Couple Profile đồng thời | T08 | PASS (13.05) |
| EX-M10-14 | Đăng nhập sai mật khẩu nhiều lần | T06 | PASS (13.03) |
| EX-M10-15 | Link reset mật khẩu hết hạn | T06 | PASS (13.03) |
| EX-M10-16 | Link reset được dùng lại | T06 | PASS (13.03) |
| EX-M10-17 | Mất thiết bị MFA | T06 | PASS (13.03) |
| EX-M10-18 | B cố reset tài khoản A | T06 | PASS (13.03) |
| EX-M10-19 | Session bị thu hồi nhưng tab còn mở | T06 | PASS (13.03) |
| EX-M10-20 | Đổi mật khẩu khi có nhiều thiết bị | T06 | PASS (13.03) |
| EX-M10-21 | Nguồn Shared chứa Media Private | T07 | PASS (13.04) |
| EX-M10-22 | Shared Trip liên kết Private Expense | T07 | PASS (13.04) |
| EX-M10-23 | Thu hồi quyền khi B đang mở Editor | T07 | PASS (13.04) |
| EX-M10-24 | B mở URL Diary Private | T07 | PASS (13.04) |
| EX-M10-25 | B dùng Search đoán nội dung Private | T07 | PASS (13.04) |
| EX-M10-26 | B xem thống kê nội dung bí mật | T07 | PASS (13.04) |
| EX-M10-27 | B dùng Notification cũ | T10 | PASS (13.06) |
| EX-M10-28 | B dùng Export để mở Capsule Sealed | T12 | PASS (13.07) |
| EX-M10-29 | Owner Space cố Approve Expense của B | T07 | PASS (13.04) |
| EX-M10-30 | M01 Content bị đổi quyền | T07 | PASS (13.04) |
| EX-M10-31 | Dark Mode có trạng thái khó đọc | T08 | PASS (13.05) |
| EX-M10-32 | Reduced Motion được bật | T08 | PASS (13.05) |
| EX-M10-33 | Đổi múi giờ | T08 | PASS (13.05) |
| EX-M10-34 | Đổi ngôn ngữ | T08 | PASS (13.05) |
| EX-M10-35 | Người dùng tắt Reaction Notifications | T11 | PASS (13.06) |
| EX-M10-36 | Quiet Hours trùng giờ mở Capsule | T11 | PASS (13.06) |
| EX-M10-37 | Notification gửi thất bại | T11 | PASS (13.06) |
| EX-M10-38 | Notification xử lý lại | T10 | PASS (13.06) |
| EX-M10-39 | Người nhận mất quyền trước khi mở thông báo | T10 | PASS (13.06) |
| EX-M10-40 | Storage có nội dung Private của B | T12 | PASS (13.07) |
| EX-M10-41 | Export chứa nhiều loại dữ liệu | T12 | PASS (13.07) |
| EX-M10-42 | Backup thiếu một liên kết quan trọng | T13 | PASS (13.07) |
| EX-M10-43 | Restore Event/Expense trùng | T13 | PASS (13.07) |
| EX-M10-44 | Restore Capsule Sealed | T13 | PASS (13.07) |
| EX-M10-45 | Mục trong Trash hết hạn | T01 | PASS (13.01) |
| EX-M10-46 | A Disconnect khi B đang chỉnh Shared Goal | T03 | PASS (13.02) |
| EX-M10-47 | Disconnect khi có Settlement chưa hoàn tất | T04 | PASS (13.02) |
| EX-M10-48 | Disconnect khi Capsule chưa mở | T03 | PASS (13.02) |
| EX-M10-49 | Một tài khoản Delete nhưng người kia còn dữ liệu chung | T14 | PASS (13.08) |
| EX-M10-50 | Hai tài khoản thử Reconnect gần như đồng thời | T03 | PASS (13.02) |

## Acceptance Criteria

| Mã | Nội dung | T | B | Đối chiếu |
|---|---|---|---|---|
| AC-M10-01 | đăng ký tài khoản mới. | T06 | PASS (13.03) | User ID độc lập, account trạng thái phù hợp. |
| AC-M10-02 | xác minh email hợp lệ. | T06 | PASS (13.03) | Verified state đúng; link consumed. |
| AC-M10-03 | email chưa xác minh. | T06 | PASS (13.03) | Không hoàn tất Pairing. |
| AC-M10-04 | tạo lời mời. | T05 | PASS (13.03) | Có mã/link và expiry 48 giờ. |
| AC-M10-05 | mã mời hết hạn. | T05 | PASS (13.03) | Không Accept. |
| AC-M10-06 | thu hồi lời mời. | T05 | PASS (13.03) | Token cũ vô hiệu. |
| AC-M10-07 | b chấp nhận lời mời. | T05 | PASS (13.03) | Chưa Active khi thiếu xác nhận cần thiết của A. |
| AC-M10-08 | cả A và B đồng ý. | T05 | PASS (13.03) | Tạo chính xác một Couple Space Active. |
| AC-M10-09 | b đã có Space Active. | T05 | PASS (13.03) | Không tham gia Space thứ hai. |
| AC-M10-10 | lệnh Pairing được gửi lại. | T05 | PASS (13.03) | Không tạo Space trùng. |
| AC-M10-11 | a có dữ liệu Private trước Pairing. | T05 | PASS (13.03) | B không tự xem được. |
| AC-M10-12 | chưa Pairing. | T05 | PASS (13.03) | Chức năng cá nhân hợp lệ vẫn sử dụng được. |
| AC-M10-13 | đổi Display Name. | T08 | PASS (13.05) | Không thay đổi User ID. |
| AC-M10-14 | đổi Avatar. | T08 | PASS (13.05) | Xác minh quyền Media/asset và fallback. |
| AC-M10-15 | đổi Couple Space Name. | T08 | PASS (13.05) | Cập nhật theo quyền; có history. |
| AC-M10-16 | b cố sửa email A. | T06 | PASS (13.03) | Từ chối. |
| AC-M10-17 | b cố đổi mật khẩu A. | T06 | PASS (13.03) | Từ chối. |
| AC-M10-18 | đăng nhập hợp lệ. | T06 | PASS (13.03) | Tạo session hợp lệ. |
| AC-M10-19 | đăng nhập sai liên tục. | T06 | PASS (13.03) | Có bảo vệ thử sai. |
| AC-M10-20 | reset Password hợp lệ. | T06 | PASS (13.03) | Đặt password mới an toàn. |
| AC-M10-21 | dùng lại link reset. | T06 | PASS (13.03) | Không chấp nhận. |
| AC-M10-22 | bật MFA thành công. | T06 | PASS (13.03) | Áp dụng second-factor cho flow được bảo vệ. |
| AC-M10-23 | dùng mã Recovery hợp lệ. | T06 | PASS (13.03) | Khôi phục bằng quy trình tăng cường. |
| AC-M10-24 | revoke Session. | T06 | PASS (13.03) | Thiết bị cũ không thể thực hiện request mới. |
| AC-M10-25 | đăng xuất mọi thiết bị khác. | T06 | PASS (13.03) | Thu hồi đúng sessions liên quan. |
| AC-M10-26 | thay đổi thông tin xác thực quan trọng. | T06 | PASS (13.03) | Có Security Event phù hợp. |
| AC-M10-27 | xem Audit cá nhân. | T06 | PASS (13.03) | Không lộ account data của B. |
| AC-M10-28 | tạo nội dung mới. | T07 | PASS (13.04) | Private mặc định. |
| AC-M10-29 | chia sẻ Diary. | T07 | PASS (13.04) | Chỉ mở đúng item được chọn. |
| AC-M10-30 | shared Trip chứa Private Expense. | T07 | PASS (13.04) | Không lộ Expense. |
| AC-M10-31 | shared Moment chứa ảnh Private. | T07 | PASS (13.04) | Không tự lộ M02 media. |
| AC-M10-32 | permission Inspector. | T07 | PASS (13.04) | Hiển thị effective permission. |
| AC-M10-33 | thu hồi Viewer. | T07 | PASS (13.04) | Các truy cập mới bị từ chối. |
| AC-M10-34 | thu hồi quyền khi tab mở. | T07 | PASS (13.04) | Không lưu trái quyền. |
| AC-M10-35 | truy cập URL Private. | T07 | PASS (13.04) | Từ chối. |
| AC-M10-36 | search nội dung Private. | T07 | PASS (13.04) | Không trả results/preview. |
| AC-M10-37 | report có dữ liệu Private của B. | T07 | PASS (13.04) | A không xem trái quyền. |
| AC-M10-38 | notification cũ tới nội dung mất quyền. | T10 | PASS (13.06) | Không truy cập được nguồn. |
| AC-M10-39 | capsule Sealed. | T07 | PASS (13.04) | Không mở sớm dù có Viewer role khác. |
| AC-M10-40 | space Owner cố xác nhận Expense thay B. | T07 | PASS (13.04) | Từ chối. |
| AC-M10-41 | interaction Settings cho phép nhưng nguồn cấm. | T07 | PASS (13.04) | Không Comment được. |
| AC-M10-42 | export nội dung Secret. | T12 | PASS (13.07) | Không xuất vượt quyền. |
| AC-M10-43 | đổi quyền nội dung liên kết. | T07 | PASS (13.04) | Các module hiển thị nhất quán. |
| AC-M10-44 | chọn Light Theme. | T08 | PASS (13.05) | Hiển thị đúng mode. |
| AC-M10-45 | chọn Dark Theme. | T08 | PASS (13.05) | Hiển thị đúng mode. |
| AC-M10-46 | chọn System Theme. | T08 | PASS (13.05) | Tôn trọng lựa chọn thiết bị khi hỗ trợ. |
| AC-M10-47 | a đổi Theme. | T08 | PASS (13.05) | Không ép B đổi. |
| AC-M10-48 | đổi Couple Theme. | T08 | PASS (13.05) | Không ghi đè trợ năng cá nhân. |
| AC-M10-49 | bật Reduced Motion. | T08 | PASS (13.05) | Core actions vẫn vận hành. |
| AC-M10-50 | dùng bàn phím. | T08 | PASS (13.05) | Điều hướng tương tác quan trọng. |
| AC-M10-51 | phóng to chữ. | T08 | PASS (13.05) | Nội dung quan trọng vẫn đọc được. |
| AC-M10-52 | đổi 12h/24h. | T08 | PASS (13.05) | Không đổi canonical event instant. |
| AC-M10-53 | đổi timezone hiển thị. | T08 | PASS (13.05) | Không làm sai anniversary/all-day date. |
| AC-M10-54 | cá nhân hóa Homepage. | T09 | PASS (13.05) | Chỉ dữ liệu đúng quyền. |
| AC-M10-55 | m05 tạo Reminder. | T10 | PASS (13.06) | Notification Center hiển thị đúng người. |
| AC-M10-56 | m09 tạo Mention. | T10 | PASS (13.06) | Notification đúng quyền. |
| AC-M10-57 | m08 Letter Delivered. | T10 | PASS (13.06) | Không alert trước delivery. |
| AC-M10-58 | capsule đến thời điểm mở. | T10 | PASS (13.06) | Unlock không phụ thuộc notification delivery. |
| AC-M10-59 | tắt category notification. | T11 | PASS (13.06) | Không tạo alert proactive theo category được tắt. |
| AC-M10-60 | đặt Quiet Hours. | T11 | PASS (13.06) | Đúng channel và timezone policy. |
| AC-M10-61 | quiet Hours trùng giờ Capsule. | T11 | PASS (13.06) | Capsule mở đúng eligibility. |
| AC-M10-62 | notification xử lý lại. | T10 | PASS (13.06, `OP-07 POLICY_BLOCKED`) | Dedup theo `(recipient_id, dedup_key)`, không tự đặt ngưỡng phút (`0419`, `M10NotificationsTests`). |
| AC-M10-63 | đánh dấu Notification đọc. | T10 | PASS (13.06) | Không tự mark Letter Opened. |
| AC-M10-64 | xóa Notification. | T10 | PASS (13.06) | Không xóa nguồn. |
| AC-M10-65 | thu hồi quyền nội dung. | T10 | PASS (13.06) | Notification cũ không vượt quyền. |
| AC-M10-66 | thông báo bảo mật. | T10 | PASS (13.06) | Không tiết lộ secret credentials. |
| AC-M10-67 | a Export My Data. | T12 | PASS (13.07) | Không có B Private. |
| AC-M10-68 | export Shared Space. | T12 | PASS (13.07) | Chỉ Shared được phép. |
| AC-M10-69 | export Capsule trước Unlock. | T12 | PASS (13.07) | Không có content readable sealed. |
| AC-M10-70 | backup đa phân hệ. | T13 | PASS (13.07) | Giữ liên kết và ACL. |
| AC-M10-71 | restore Photobook Published. | T13 | PASS (13.07) | Giữ published immutable version. |
| AC-M10-72 | restore Expense và Settlement. | T13 | PASS (13.07) | Không tính sai obligations. |
| AC-M10-73 | restore Capsule Sealed. | T13 | PASS (13.07) | Không unlock sớm. |
| AC-M10-74 | item Restore từ Trash. | T02 | PASS (13.01) | Đúng quyền và thời hạn (`0414`, `platform.py`, `bucket_list.py`, `m08/m09`, ST-21 E2E). |
| AC-M10-75 | restore có missing source. | T02 | PASS (13.01) | Không tạo phantom/trùng links (`trip_trash_manifest_valid`, `travel_planner_recovery.py`, `command_receipts=0`). |
| AC-M10-76 | storage Overview. | T12 | PASS (13.07) | Không lộ B Private count/size. |
| AC-M10-77 | export Request thất bại. | T12 | PASS (13.07) | Không hiển thị Complete giả. |
| AC-M10-78 | system Restore. | T13 | PASS (13.07) | Không có unilateral shared rollback. |
| AC-M10-79 | a yêu cầu Disconnect. | T03 | PASS (13.02) | Không cần B chấp thuận (`pairing-ui.spec.ts` 6/6, `0415`). |
| AC-M10-80 | disconnect hoàn tất. | T03 | PASS (13.02) | Chặn shared writes mới M01/M05/M08/M09 (`M10LifecycleTests` 4/4, `m09` 10/10). |
| AC-M10-81 | b còn dữ liệu Private. | T03 | PASS (13.02) | Không bị xóa bởi A Disconnect; copy §14.6 rõ ràng. |
| AC-M10-82 | shared Photobook. | T03 | PASS (13.02) | Giữ quyền và đóng góp Partner (`photobook_has_partner_contribution`, `account_photobook_purge_contributions`). |
| AC-M10-83 | settlement chưa hoàn tất. | T04 | PASS (13.02) | Giữ lịch sử nghĩa vụ theo đúng Space (`compute_balances_for_space`, `legacySpaceBalances`). |
| AC-M10-84 | capsule chưa mở. | T03 | PASS (13.02) | D35 paused reveal policy áp dụng (`m08` 3/3, `0415`). |
| AC-M10-85 | export sau Disconnect. | T12 | PASS (13.07) | Chỉ phạm vi còn được phép. |
| AC-M10-86 | reconnect hai người. | T03 | PASS (13.02) | Cần consent cả hai; không mượn Space mới cho item Space cũ (`M10LifecycleTests` 4/4, `m08`). |
| AC-M10-87 | delete Account. | T14 | PASS (13.08, `OP-01/02 POLICY_BLOCKED`) | Không cascade Partner data (`QA-30`), `reportedDeleted=false` (`0421`, `M10AccountLifecycleTests` 1/1). |
| AC-M10-88 | b inactive. | T14 | PASS (13.08) | A không tự xem B Private. |
| AC-M10-89 | tạo lại tài khoản. | T14 | PASS (13.08) | Không chiếm dữ liệu Space cũ. |
| AC-M10-90 | mobile/Desktop. | T15 | PASS (#807) | Mọi nghiệp vụ P0 dùng được ở cả hai. |

## QA · actor và fixture theo §16.1

| Mã | Nội dung | T | B | Đối chiếu |
|---|---|---|---|---|
| QA-01 | Hai tài khoản đăng ký và xác minh | T05 | PASS (13.03) | Chỉ một active Space sau dual confirmation, không lộ Private trước pairing. · `0416` (`95a7b27d`) · `m10_security_pairing.py` 3/3 · `pairing-ui.spec.ts` 6/6 |
| QA-02 | Link mời bị đoán/revoked/expired | T05 | PASS (13.03) | Không tạo Space, không tiết lộ Private. · `0416` (`95a7b27d`) · `m10_security_pairing.py` 3/3 · `pairing-ui.spec.ts` 6/6 |
| QA-03 | Race Accept vs Revoke | T05 | PASS (13.03) | Chỉ một trạng thái cuối, không tạo couple song song. · `0416` (`95a7b27d`) · `m10_security_pairing.py` 3/3 · `pairing-ui.spec.ts` 6/6 |
| QA-04 | A/B sửa Couple Profile đồng thời | T08 | PASS (13.05) | Version/merge rõ ràng, không silently overwrite. · `0418` (`1fce2201`) · `M10ProfileHomeTests` 2/2 · E2E `profile/couple/partner/preferences` 10/10 |
| QA-05 | A đổi Name nhưng các M01–M09 records cũ | T08 | PASS (13.05) | Attribution dựa user_id không thay đổi. · `0418` (`1fce2201`) · `M10ProfileHomeTests` 2/2 · E2E `profile/couple/partner/preferences` 10/10 |
| QA-06 | B cố đổi credential A | T06 | PASS (13.03) | Deny theo account identity, audit an toàn. · `0416` (`95a7b27d`) · HMAC rate limit, ST-24 · `m10_security_pairing.py` · E2E 32/32 |
| QA-07 | Reset expired/used token | T06 | PASS (13.03) | Không reset; đã dùng không replay. · `0416` (`95a7b27d`) · HMAC rate limit, ST-24 · `m10_security_pairing.py` · E2E 32/32 |
| QA-08 | MFA setup bị gián đoạn | T06 | PASS (13.03) | Không tự chuyển enabled; recovery codes được bảo vệ. · `0416` (`95a7b27d`) · HMAC rate limit, ST-24 · `m10_security_pairing.py` · E2E 32/32 |
| QA-09 | Revoke session từ thiết bị A | T06 | PASS (13.03) | Session khác bị revoke không truy cập request mới. · `0416` (`95a7b27d`) · HMAC rate limit, ST-24 · `m10_security_pairing.py` · E2E 32/32 |
| QA-10 | A share Diary kèm ảnh Private | T07 | PASS (13.04) | B xem Diary, không thấy ảnh nếu không có quyền media. · `0417` (`58c0c970`) · ST-11/ST-12 · `M10PrivacyInspectorTests` 1/1 · E2E 7/7 |
| QA-11 | Shared Trip M04 có Expense Private M07 | T07 | PASS (13.04) | B không xem amount/receipt qua UI, API, Search, Report, Export. · `0417` (`58c0c970`) · ST-11/ST-12 · `M10PrivacyInspectorTests` 1/1 · E2E 7/7 |
| QA-12 | M07 Owner A cố Approve debt của B | T07 | PASS (13.04) | Không được chấp thuận theo M07 actor-specific policy. · `0417` (`58c0c970`) · ST-11/ST-12 · `M10PrivacyInspectorTests` 1/1 · E2E 7/7 |
| QA-13 | M08 Capsule Secret Sealed | T07 | PASS (13.04) | B không thấy title/count/content nếu Secret; Clock spoof không unlock. · `0417` (`58c0c970`) · ST-11/ST-12 · `M10PrivacyInspectorTests` 1/1 · E2E 7/7 |
| QA-14 | A revoke B đang mở Diary Editor | T07 | PASS (13.04) | B submit Edit/Comment bị từ chối, không ghi phiên bản mới. · `0417` (`58c0c970`) · ST-11/ST-12 · `M10PrivacyInspectorTests` 1/1 · E2E 7/7 |
| QA-15 | B dùng notification cũ tới source revoked | T10 | PASS (13.06) | Không bypass ACL; có thông báo không khả dụng. · `0419` (`ed6e64b0`) · `notification_row_visible`/`open_notification_target` · `M10NotificationsTests` 2/2 · E2E 4/4 |
| QA-16 | A Dark Mode, B Light Mode | T08 | PASS (13.05) | Appearance độc lập, nội dung không đổi. · `0418` (`1fce2201`) · `M10ProfileHomeTests` 2/2 · E2E `profile/couple/partner/preferences` 10/10 |
| QA-17 | Reduced Motion + keyboard navigation | T08 | PASS (13.05) | Hoàn thành thao tác quan trọng mà không cần animation. · `0418` (`1fce2201`) · `M10ProfileHomeTests` 2/2 · E2E `profile/couple/partner/preferences` 10/10 |
| QA-18 | A timezone change, Anniversary all-day | T08 | PASS (13.05) | Không shift date của M05; clock presentation đổi đúng. · `0418` (`1fce2201`) · `M10ProfileHomeTests` 2/2 · E2E `profile/couple/partner/preferences` 10/10 |
| QA-19 | Quiet Hours trùng Capsule unlock | T11 | PASS (13.06) | Eligibility đúng, alert preference có thể hoãn. · `0419` (`ed6e64b0`) · `quiet.recorded`, DEC-07 dedup, ngoại lệ M05 `calendar_defer`/`skip` (`0291`/`0323`) |
| QA-20 | M09 Reply notification read | T10 | PASS (13.06) | Không đánh dấu M08 Letter/Capsule đã mở. · `0419` (`ed6e64b0`) · `notification_row_visible`/`open_notification_target` · `M10NotificationsTests` 2/2 · E2E 4/4 |
| QA-21 | Export của B trong Space nhiều dữ liệu | T12 | PASS (13.07) | Không xuất A Private, M08 Sealed readable, token/recovery code. · `0420` (`a18694b7`) · ST-18/ST-19 · `M10StorageExportBackupTests` 1/1 · `export`/`storage-backup` 4/4 |
| QA-22 | Backup với Published M01, Sealed M08 và M07 ledger | T13 | PASS (13.07) | Manifest integrity và dependency closure có thể xác minh. · `0420` (`a18694b7`) · ST-20 D31 · `M10_RECOVERY_DRILL_PASS` (`tables:202,assets:1,migrations:421`) |
| QA-23 | Restore Expense/Settlement/Savings | T13 | PASS (13.07) | Không nhân đôi money records, giữ balance/rights. · `0420` (`a18694b7`) · ST-20 D31 · `M10_RECOVERY_DRILL_PASS` (`tables:202,assets:1,migrations:421`) |
| QA-24 | Restore deleted Goal linked Calendar | T02 | PASS (13.01) | Không tạo phantom Event hoặc restored previous ACL · `test_m06_recovery_search_insights_export_and_restore` + `test_trash_retention_boundary_and_manifest_guard` |
| QA-25 | Storage của B Private | T12 | PASS (13.07) | A không thấy size/count trong dashboard. · `0420` (`a18694b7`) · ST-18/ST-19 · `M10StorageExportBackupTests` 1/1 · `export`/`storage-backup` 4/4 |
| QA-26 | Disconnect khi B đang sửa Shared Goal | T03 | PASS (13.02) | `0415` + `M10LifecycleTests` 4/4 + `m09` 10/10 + `M01/M05/M07` 3/3 |
| QA-27 | Disconnect khi có Settlement Pending | T04 | PASS (13.02) | `0415` + `M10LifecycleTests` 4/4 + `test_m07_outstanding_and_frozen_cutoff` PASS |
| QA-28 | Disconnect trước capsule unlock | T03 | PASS (13.02) | `m08_workspace_integration.py` `test_g` + `test_z_d35` PASS |
| QA-29 | Reconnect sau Disconnect | T03 | PASS (13.02) | `M10LifecycleTests` 4/4 + `m08` `test_z_d35` PASS |
| QA-30 | Delete tài khoản A khi B có Shared Photobook | T14 | PASS (13.08) | Không cascade delete B contributions; dữ liệu được phân loại. · `0421` (`ceb2c08d`) · ST-23 · `M10AccountLifecycleTests` 1/1 · `account-lifecycle` 2/2 (`OP-01/02 POLICY_BLOCKED`) |
| QA-31 | Two mobile browsers vs desktop | T15 | PASS (#807) | Parity workflow cho account, security, permission, export, disconnect. · `ad9a81b9`/`bf182646`/`3bf2fdc0` · CT-01..08 2/2 · WebKit+Chromium 73/73 · sweep 134/134 (mô phỏng, không phải thiết bị thật) |
| QA-32 | Resume pending scheduler/notification after restore | T13 | PASS (13.07) | Không gửi Letter/notification hai lần, không reveal paused content. · `0420` (`a18694b7`) · ST-20 D31 · `M10_RECOVERY_DRILL_PASS` (`tables:202,assets:1,migrations:421`) |

A/B đã xác minh trừ luồng đăng ký, C chỉ dùng để kiểm tra ngoài Space. Mỗi QA dùng mã dòng làm ID kịch bản và test nền theo T. Môi trường dự kiến local synthetic, không gán SHA chạy khi chưa thực thi.

## Hợp đồng · nguồn ghi → consumer

| Mã | Nội dung | T | B | Đối chiếu |
|---|---|---|---|---|
| CT-01 | Object/Field/Linked-resource Permission & Safe Projection | T07 | PASS (13.09 và #807) | `m10_contracts_ct01_ct08.py` + `0417`/`0418`/`0419`/`0420` · M10 grants + chủ từng nguồn → M01–09 |
| CT-02 | Reference, Identity, Ownership và Idempotency | T15 | PASS (13.09 và #807) | `m10_contracts_ct01_ct08.py` + `0414`/`0415` · canonical ID, idempotency, unlink/restore không nhân bản |
| CT-03 | State & Time Dictionary | T08 | PASS (13.09 và #807) | `m10_contracts_ct01_ct08.py` + `0418` · `2024-02-29` `Asia/Ho_Chi_Minh`, all-day, cancel/Frozen safety |
| CT-04 | Financial Ledger, Approval & Reports | T04 | PASS (13.09 và #807) | `m10_contracts_ct01_ct08.py` + `0415`/`0420` · M07 `compute_balances_for_space`, approval, settlement & restore |
| CT-05 | Sealed, Delivery, Reveal, Interaction và Disconnect | T03 | PASS (13.09 và #807) | `m10_contracts_ct01_ct08.py` + `0415`/`0419`/`0420` · D35 Pause, `unlock_at`, Reconnect không auto-Reveal |
| CT-06 | Shared Notifications (M10 owns, M09 contributes types) | T10 | PASS (13.09 và #807) | `m10_contracts_ct01_ct08.py` + `0419` · dedup, Quiet Hours `quiet.recorded`, stale/revoke, Read ≠ Opened |
| CT-07 | Delete, Trash, Restore, Backup & Export | T13 | PASS (13.09 và #807) | `0414`/`0420` + `M10_RECOVERY_DRILL_PASS` (`tables:202,assets:1,migrations:421` và `203/1/422`) |
| CT-08 | M01 Realtime Co-edit và trạng thái Publish | T03 | PASS (13.09 và #807) | `m10_contracts_ct01_ct08.py` + `0415` · M01 co-edit, Frozen block, Published immutable |

## CR · trạng thái chính sách theo Supplement §5

| Mã | Nội dung | T | B | Đối chiếu |
|---|---|---|---|---|
| CR-001 | Parent Shared, linked child Private và trường dữ liệu riêng | T07 | PASS (13.04) | CONTRACT_TO_SPECIFY |
| CR-002 | Bất biến Published Photobook vs chỉnh/xóa/revoke Media gốc | T07 | PASS (13.04) | APPROVED DEC-01 · `0417` (`58c0c970`) · ST-11/ST-12 · `M10PrivacyInspectorTests` 1/1 · E2E 7/7 |
| CR-003 | Sealed Capsule snapshot vs full deletion và hủy đồng sở hữu | T13 | PASS (giữ `OP-01/02 POLICY_BLOCKED`) | APPROVED DEC-01 · `0420`/`0421` giữ nguyên Seal & Pause, không tự hủy/purge đơn phương |
| CR-004 | Disconnect D35: xử lý sau 30 ngày, Reconnect và delayed delivery | T03 | PASS (13.02) | APPROVED DEC-02 · `0415` (`760aff82`) · `M10LifecycleTests` 4/4 · `m08` 3/3 · `m09` 10/10 · `pairing-ui` 6/6 |
| CR-005 | Frozen Space vs xử lý dư nợ/Settlement còn hiệu lực | T04 | PASS (13.02) | APPROVED DEC-03 · `0415` (`760aff82`) · `compute_balances_for_space` · `M10LifecycleTests` 4/4 · `m07` PASS |
| CR-006 | Export quyền đối với tác phẩm đồng sáng tạo sau Disconnect/Delete | T12 | PASS (13.07) | APPROVED DEC-03 · `0420` (`a18694b7`) · ST-18/ST-19 · `M10StorageExportBackupTests` 1/1 · `export`/`storage-backup` 4/4 |
| CR-007 | Confirmed Expense với split duyệt một phần | T04 | PASS (13.02) | CONTRACT_TO_SPECIFY |
| CR-008 | Refund/Adjustment sau Settlement đã xác nhận | T04 | PASS (13.02) | APPROVED DEC-04 · `0415` (`760aff82`) · `compute_balances_for_space` · `M10LifecycleTests` 4/4 · `m07` PASS |
| CR-009 | Settlement khác ngoại tệ, FX và đối soát đa tiền tệ | T04 | PASS (13.02) | APPROVED DEC-04 · `0415` (`760aff82`) · `compute_balances_for_space` · `M10LifecycleTests` 4/4 · `m07` PASS |
| CR-010 | Quyền tổng hợp finance/Goal/Trip và inference từ số tiền | T07 | PASS (13.04) | CONTRACT_TO_SPECIFY |
| CR-011 | Một Expense dùng trong nhiều module, Booking deposit vs total | T04 | PASS (13.02) | CONTRACT_TO_SPECIFY |
| CR-012 | Kho PDF/vé/chứng từ dùng chung vượt phạm vi M02 | T07 | PASS (13.04) | CONTRACT_TO_SPECIFY |
| CR-013 | M03 Date Plan, M04 Activity và M05 Event sync/cancel | T15 | PASS (#807) | APPROVED DEC-05 · `ad9a81b9`/`bf182646`/`3bf2fdc0` · CT-01..08 2/2 · WebKit+Chromium 73/73 · sweep 134/134 (mô phỏng, không phải thiết bị thật) |
| CR-014 | Recurrence occurrence identity qua M03/M04/M09 | T15 | PASS (#807) | APPROVED DEC-05 · `ad9a81b9`/`bf182646`/`3bf2fdc0` · CT-01..08 2/2 · WebKit+Chromium 73/73 · sweep 134/134 (mô phỏng, không phải thiết bị thật) |
| CR-015 | Timezone, all-day, Feb-29, Year-unknown birthday và DST | T08 | PASS (13.05) | APPROVED DEC-06 · `0418` (`1fce2201`) · `M10ProfileHomeTests` 2/2 · E2E `profile/couple/partner/preferences` 10/10 |
| CR-016 | Wishlist Entry M03 và Wish M06 là hai đối tượng khác nhau | T15 | PASS (#807) | INTERPRETATION_RESOLVED |
| CR-017 | Linked Goal progress đọc source đã mất quyền/stale/zero | T07 | PASS (13.04) | CONTRACT_TO_SPECIFY |
| CR-018 | M08 Capsule Eligible, Opened và target interaction M09 | T03 | PASS (13.02) | APPROVED DEC-02 · `0415` (`760aff82`) · `M10LifecycleTests` 4/4 · `m08` 3/3 · `m09` 10/10 · `pairing-ui` 6/6 |
| CR-019 | Notification Center ownership và hành vi đa module | T10 | PASS (13.06) | INTERPRETATION_RESOLVED |
| CR-020 | Quiet Hours, notification dedupe, secrecy và scheduled actions | T11 | PASS (13.06, `OP-07 POLICY_BLOCKED`) | APPROVED DEC-07 · `0419` `quiet.recorded`, dedup định danh, ngoại lệ M05 `calendar_defer`/`skip` |
| CR-021 | Delete/Trash/Restore phụ thuộc xuyên miền và quyền xóa | T02 | PASS (13.01) | APPROVED DEC-01 · `0414` + `integration_db.py` 10/10 + `M08`/`M09` PASS |
| CR-022 | System Backup/Restore và replay của nghiệp vụ đã chốt | T13 | PASS (13.07) | CONTRACT_TO_SPECIFY |
| CR-023 | M01 realtime collaboration, Permission Revoke, Session/Revision và M09 identity | T03 | PASS (13.02) | CONTRACT_TO_SPECIFY |
| CR-024 | Release P0 matrix và định nghĩa “full mobile/desktop” | T15 | PASS (#807) | 73/73 Chromium+WebKit mô phỏng + 134/134 sweep; thiết bị thật ghi rõ ngoài phạm vi local |

## DEC · APPROVED

| Mã | Nội dung | T | B | Đối chiếu |
|---|---|---|---|---|
| DEC-01 | Published/Sealed Snapshot và quyền xóa Media | T07 | PASS (13.04) | DEC-01.A1 — Tách bản ghi lịch sử khỏi quyền truy cập nội dung. DEC-01.A2 — Ma trận khi source thay đổi. DEC-01.A3 — Minh bạch về xuất bản. DEC-01.A4 — Quy trình full deletion hợp lệ. DEC-01.A5 — Capsule có hai người đóng góp. |
| DEC-02 | Unrevealed khi Disconnect, Reconnect và M09 Interaction | T03 | PASS (13.02) | DEC-02.A1 — Sau cửa sổ 30 ngày. DEC-02.A2 — Reconnect. DEC-02.A3 — Eligibility trong lúc Paused. DEC-02.A4 — M09 Interaction Gate. DEC-02.A5 — Tranh chấp, hủy, lỗi gửi. |
| DEC-03 | Công nợ còn tồn tại và Export sau Disconnect | T04 | PASS (13.02) | DEC-03.A1 — Allowlist hậu Disconnect, không tạo nghĩa vụ mới. DEC-03.A2 — Hai bên không còn hợp tác. DEC-03.A3 — Sau cửa sổ 30 ngày. DEC-03.A4 — Shared works export. DEC-03.A5 — Offline và tranh chấp. |
| DEC-04 | Refund/Adjustment, Partial Settlement và đa ngoại tệ | T04 | PASS (13.02) | DEC-04.A1 — Event correction thay vì sửa tiền gốc. DEC-04.A2 — Refund sau khi nợ đã được settle. DEC-04.A3 — Settlement khác currency. DEC-04.A4 — Partial settlement. DEC-04.A5 — Kỳ báo cáo. |
| DEC-05 | M03/M04 và M05 Event, Cancel, Unlink, Recurrence | T15 | PASS (#807) | DEC-05.A1 — Cancel Date Plan/Activity có linked Event. DEC-05.A2 — Reschedule. DEC-05.A3 — Recurrence identity. DEC-05.A4 — Restore/Re-link. DEC-05.A5 — Quyền và Secret. |
| DEC-06 | Date precision, birthday thiếu năm và recurrence đặc biệt | T08 | PASS (13.05) | DEC-06.A1 — Date precision. DEC-06.A2 — Birthday không biết năm. DEC-06.A3 — Monthly nth weekday không xuất hiện trong tháng. DEC-06.A4 — Timed Event chỉ có Start. DEC-06.A5 — Date/time safety. |
| DEC-07 | Notification, Quiet Hours, dedup và stale | T11 | PASS (13.06) | DEC-07.A1 — Các lớp ưu tiên hành vi. DEC-07.A2 — Quiet Hours ưu tiên trên hành vi thông báo, không trên domain state. DEC-07.A3 — Quy tắc gộp/dedupe. DEC-07.A4 — Stale/cancel/revoke. DEC-07.A5 — Cài đặt từng user. |

## M01–M09 · quyền và nguồn ghi theo M10 §10

| Owner | Nơi ghi | Consumer M10 và ràng buộc | Phép thử đối chiếu |
|---|---|---|---|
| M01 — Photobook & Diary | Book/Page/Diary owner/permission; realtime collaboration; published immutable snapshots | Không tự cấp quyền cho Page/Diary Private khi Book Shared. Comments trên Page ID giữ ổn định khi reorder; snapshots sau publish giữ quyền/author phiên bản; unpair không hủy đóng góp Partner. | Shared Book gắn Diary A Private; thu hồi B khi đang edit; restore Book không mất page/source IDs. |
| M02 — Media Library | Media asset/album visibility, original, dedup, snapshot rights | Cover/Avatar/Moment được liên kết dùng asset được phép; chia sẻ cha không auto-share media; deleting original phải xử lý M08 sealed snapshot và full deletion workflow. | Shared Moment gắn asset A Private; A xóa asset đã dùng; B dùng metadata/count tìm ảnh Private. Kiểm tra thêm chia sẻ, revoke, bản sao, Frozen, Trash và Storage trên desktop/mobile 10/10, `da1f0ae6` local. |
| M03 — Food & Places | Place, Wish, Visit, review theo người, Date Plan | M10 giữ author attribution của Visit/Review; linked Place visibility không tự mở Private review; unpair giữ reviews đúng người. | A tạo Visit Private linked Shared Plan; B search/Export không thấy review trái quyền. |
| M04 — Travel & Trip Planner | Trip, Activity, Booking docs, draft budget, transport/accommodations | Space membership + Trip ACL + linked documents/Expense ACL đều phải đạt; unpair đóng shared edit nhưng không xóa Trip đã có contributions. | Trip Shared liên kết Expense A Private; concurrent Activity edit vào thời điểm Disconnect. |
| M05 — Couple Calendar | Calendar Event, Anniversary, RSVP, recurrence, timezone, reminder | Timezone preference chỉ đổi format hiển thị; All-day date không shift UTC; RSVP actor-specific; private busy/free OFF trừ opt-in; Quiet Hours không dời Event. | B đổi timezone, ngày anniversary không đổi; A không RSVP thay B; reminder đến trong quiet hours. |
| M06 — Bucket List & Goals | Wish/Goal, milestone/task, confirmation, linked progress | Contributor/editor không tự xác nhận Both Confirmation; Private Wish linked Shared Goal không tự lộ; disconnect ngăn shared goal updates mới. | Goal Shared link Savings Private; Partner disconnected vẫn mở form submit Task. |
| M07 — Budget & Savings | Expense, payer allocation, settlement, refunds, savings contributions | Owner Space không approve nợ của B; Shared Trip không mở Private Expense; immutable financial audit giữ nguyên khi unpair/delete; không double count linked expense. | A ghi split debt B không duyệt; B vào link M07 qua M04; partially settled lúc disconnect. |
| M08 — Special Moments | Moment, Letter, Surprise, Sealed Capsule, snapshot, recipient/reveal states | Secret/Sealed chịu ACL/time/state trên read, previews, search, export, backup; D35 pause undelivered reveal on Disconnect mà không sửa original sealed manifest/unlock_at; notification independent. | Disconnect ngay trước unlock; restore Sealed sau unlock; queued letter send khi unpair; không tuyên bố E2EE. |
| M09 — Couple Interaction | Comment, Reaction, Mention, Feed, Activity, Notification | ACL nguồn và Interaction Mode cùng hiệu lực; revoke block new reactions/comments; no mention leak; notification read khác Letter/Capsule opened. | Diary access revoked while reply sending; A thả nhiều reactions; old notification direct link. |

## Chỉ mục hành trình theo draft Acceptance

| ID | Luồng | Kỳ vọng | Hợp đồng | B |
|---|---|---|---|---|
| E2E-01 | Pairing với dữ liệu có trước | Pairing không tự chia sẻ Diary/Media Private | CT-01; M10 D03 · `pairing-ui.spec.ts` 6/6 + `platform.py` | PASS (13.03) |
| E2E-02 | Shared Album chứa private assets | B không thấy preview, metadata, count hay direct URL | CT-01 · `media_library_albums.py` + `library.spec.ts` | PASS (13.04) |
| E2E-03 | Create Shared Copy rồi revoke original | B thấy copy theo grant, original vẫn Private | CT-01; DEC-01 · `media_library_albums.py` + `sharing.spec.ts` | PASS (13.01/04) |
| E2E-04 | Shared Book có Page Private | Reader, search, export PDF đều lọc Page | CT-01, CT-08 · `book-sharing.spec.ts` + `photobook.spec.ts` | PASS (13.02/04) |
| E2E-05 | Diary private → Page snapshot | Snapshot grant riêng, không mở Diary gốc | CT-01, CT-08 · `diary.spec.ts` + `M10ProfileHomeTests` | PASS (13.04/05) |
| E2E-06 | Original thay đổi / revoke / Trash sau Publish | Publication immutable; media bytes mới theo ACL; không cascade | CT-07/08; DEC-01 · `m10_recovery_drill.mjs` + `photobook.spec.ts` | PASS (13.02/07) |
| E2E-07 | A/B đồng thời edit text, object, undo | No lost acknowledged data; convergence; safe undo | CT-08 · `photobook.spec.ts` + `M10CrossModuleContractsTests` | PASS (Stage 05/#803) |
| E2E-08 | Revoke editor giữa lúc offline/reconnect | Mutation tiếp theo denied; no false Saved | CT-01/08 · `m10_contracts_ct01_ct08.py` QA-14 + `diary.spec.ts` | PASS (13.09) |
| E2E-09 | Trip Shared → Booking document Private | Không leak file/ticket/cover/notification | CT-01/02 · `m10_contracts_ct01_ct08.py` QA-11 + `travel-planner/` sweep 134/134 | PASS (13.09) |
| E2E-10 | M03 Date Plan → M05 Event retry | 1 Event ID canonical, không tạo Visit tự động | CT-02; DEC-05 · `calendar_sources.py` + `food-places/` sweep 134/134 | PASS (13.09) |
| E2E-11 | M04 Activity ↔ M05 Event cancel/unlink/restore | Người dùng chọn scope rõ; không cascade; Pending Sync nếu lỗi | CT-02/03; DEC-05 · `calendar_sources.py` + `travel_planner_recovery.py` | PASS (13.09) |
| E2E-12 | Split recurrence this-and-following có RSVP/comment | Comment/RSVP giữ đúng occurrence, audit mapping | CT-02/03; DEC-05 · `calendar_scheduling.py` + `m09_interaction_integration.py` | PASS (13.09) |
| E2E-13 | Feb-29 / day31 / DST / all-day | Không tạo ngày/instant sai; xử lý theo DEC-06 | CT-03; DEC-06 · `m10_contracts_ct01_ct08.py` QA-18 + `M10ProfileHomeTests` | PASS (13.05/09) |
| E2E-14 | Birthday chỉ MM/DD | Không tạo năm sinh/age/anniversary counter | CT-03; DEC-06 · `calendar_scheduling.py` (#803 `postgres` PASS) | PASS (Stage 06/#803) |
| E2E-15 | Một booking deposit nhiều consumer | Expense không bị tính 2 lần | CT-02/04 · `budget_savings.py` (#803 `postgres` PASS) | PASS (Stage 08/10/#803) |
| E2E-16 | 101001 VND Equal 2 người | Sum allocations 101001, remainder explicit | CT-04; OP-04 · `budget_savings.py` + `budget-savings/` sweep 134/134 | PASS (Stage 10/#803) |
| E2E-17 | A 700k/B 300k, share 500k/người | B trả A 200k, 1 Expense | CT-04 · `budget_savings.py` (#803 `postgres` PASS) | PASS (Stage 10/#803) |
| E2E-18 | Partial Split consent | Only confirmed allocations create confirmed debt | CT-04 · `budget_savings.py` (#803 `postgres` PASS) | PASS (Stage 10/#803) |
| E2E-19 | Refund sau confirmed Settlement | Không overwrite original; refund adjustment new consent | CT-04; DEC-04 · `budget_savings.py` (#803 `postgres` PASS) | PASS (Stage 10/#803) |
| E2E-20 | Nợ JPY trả VND không có agreed FX | Không Confirmed until complete agreement | CT-04; DEC-04 · `budget_savings.py` (#803 `postgres` PASS) | PASS (Stage 10/#803) |
| E2E-21 | Private Expense trong Shared Trip reports | Visible total không leak khoản của B | CT-01/04 · `m10_contracts_ct01_ct08.py` QA-11 + `budget-savings/` sweep | PASS (13.09) |
| E2E-22 | Goal linked Savings bị mất quyền | Progress stale, không bằng 0, không auto Completed | CT-01/04 · `M10ProfileHomeTests` (`linked_progress`) + `bucket-list/` sweep | PASS (13.05/09) |
| E2E-23 | Secret Surprise link Expense/Media | Không leak existence, amount qua home/search/feed | CT-01/05/06 · `m08_reveal_integration.py` + `m10_notifications.py` | PASS (13.04/06/09) |
| E2E-24 | Capsule trước unlock dùng fake device clock | Không early open; trusted time; seal unchanged | CT-03/05 · `m08_workspace_integration.py` (#803 `postgres` PASS) | PASS (Stage 11/#803) |
| E2E-25 | Frozen rồi Reconnect sau unlock | Không tự Reveal/unpause, original unlock_at giữ nguyên | CT-05; DEC-02 · `m10_contracts_ct01_ct08.py` QA-28/29 + `m08` `z_d35` | PASS (13.02/09) |
| E2E-26 | A Opened, B chưa Opened có mention | B không nhận preview/comment/count tiết lộ | CT-05/06; DEC-02 · `m09_interaction_integration.py` + `m10_notifications.py` | PASS (13.06/09) |
| E2E-27 | Quiet Hours có Scheduled Letter | Letter state đúng; notice có thể trì hoãn; Read≠Opened | CT-05/06; DEC-07 · `m10_notifications.py` `quiet.recorded` + `preferences/reminders` 4/4 | PASS (13.06/09) |
| E2E-28 | Delete/Restore linked Media/Book/Comment | Không cascade, không hồi sinh ACL, reference ổn định | CT-07; DEC-01 · `0414` + `platform.py` + `m08`/`m09` | PASS (13.01) |
| E2E-29 | Disconnect với confirmed debt, pending Capsule | Chỉ xử lý debt cũ trong quyền; Capsule pause; không new shared debt | CT-04/05/07; DEC-02/03 · `m10_contracts_ct01_ct08.py` QA-26/27/28 | PASS (13.02/09) |
| E2E-30 | Real system restore after revoke, send, settle | No permission resurrection, double-settle, resend, early open | CT-07 · `M10_RECOVERY_DRILL_PASS` (`tables:203,assets:1,migrations:422`) | PASS (13.07/09) |
| E2E-31 | 10/10 module desktop/mobile user journey | All P0 not just read-only mobile | CT-08; M10 D40 · 73/73 Chromium+WebKit mô phỏng + 134/134 sweep + `preferences/reminders` 4/4 | PASS (#807) |
| E2E-32 | Notification cancelled Event và retry | Dedup & stale CTA; không tự thay Calendar Event | CT-06; DEC-07 · `reminders.spec.ts` 2/2 + `m10_notifications.py` | PASS (13.06/09) |
| E2E-33 | M09 comment trên object Private | Source ACL ceiling; comment không thay financial approval/RSVP | CT-01/02 · `m09_interaction_integration.py` 10/10 | PASS (13.02/06) |
| E2E-34 | Full Purge co-owned capsule component | Scope/consent/delete review; do not alter seal timestamps | CT-05/07; DEC-01 · `0404`/`0420`/`0421` không hủy/purge đơn phương | PASS (giữ `OP-01/02 POLICY_BLOCKED`) |
| E2E-35 | Partial Settlement FX rồi restore | Balance/remainder and audit preserved, no duplicates | CT-04/07; DEC-04 · `m10_recovery_drill.mjs` + `budget_savings.py` | PASS (13.07/#803) |
| E2E-36 | Timed Event thiếu End và DST fold | Không tự bịa duration/instant; user resolves | CT-03; DEC-06 · `calendar_scheduling.py` (#803 `postgres` PASS) | PASS (Stage 06/#803) |
| E2E-37 | Re-link Event sau Restore | Không duplicate, không hồi grant hay reminders lỗi thời | CT-02/03/06/07; DEC-05 · `calendar_sources.py` + `platform.py` | PASS (13.01/09) |
| E2E-38 | Export after Disconnect collaborative Book | Actor-scope export/redaction, partner private media withheld | CT-01/07; DEC-03 · `0420` + `m10_storage_export_backup.py` | PASS (13.07/08) |
| E2E-39 | Media original vs independent Shared Copy deletion | Tôn trọng riêng vòng đời/rights của từng object | CT-01/07; DEC-01 · `media_library_albums.py` + `m10_storage_export_backup.py` | PASS (13.01/07) |
| E2E-40 | Restore recurring Expense/notification jobs | Không phát paid item hay alert duplicate | CT-04/06/07 · `m10_recovery_drill.mjs` (0 duplicate letter/notification) | PASS (13.07/09) |

## Stage 13 · Review độc lập tại 8c8b56da và kết quả xác minh cuối

Kết luận cần sửa. Đây là review tĩnh, chưa thay thế test. Mỗi nhóm gồm các trường hợp cần xác minh lại trước khi đóng.

| Finding | Reviewer | Mức | Task | Bằng chứng và ảnh hưởng | Trạng thái |
|---|---|---|---|---|---|
| REV-0100 | review_recovery | HIGH | T01–02 | 0073 purge sớm kể cả phiếu restored, TrashPanel chỉ chặn Photobook, 0347 bỏ qua thiếu trash_contents. AC74–75 (`0414`, `Stage13 Trash Reviewer` **`ACCEPT`**) | **VERIFIED_FIXED** |
| REV-0101 | review_recovery | HIGH | T12–13 | `0420` (`a18694b7`): ST-18/19/20, live-ACL export, D31 dual-control, `M10_RECOVERY_DRILL_PASS` (`tables:202,assets:1,migrations:421`). (`Stage13 Recovery Reviewer` vòng 2 **`ACCEPT`**) | **VERIFIED_FIXED** |
| REV-0102 | review_recovery | HIGH | T03 | 0223/0227/0299/0415: khóa Frozen, đóng góp Partner, global account lock ordering, replay sau Freeze, revoke hàm cũ. AC80/82/87 (`Stage13 Lifecycle Reviewer` **`ACCEPT`**) | **VERIFIED_FIXED** |
| REV-0103 | review_lifecycle | HIGH | T03 | 0407–0413/0415: khóa owner M08, Space-bound M09 (gồm `M06 achievement`), revoke 7 hàm cũ. AC80/86 (`Stage13 Lifecycle Reviewer` **`ACCEPT`**) | **VERIFIED_FIXED** |
| REV-0104 | review_lifecycle | HIGH | T04 | 0360/0363/0415: `compute_balances_for_space`, settlement theo `s.space_id`, `M07-NEW-05` lock order, `legacySpaceBalances`, revoke `read_budget_savings_0363`. AC83 (`Stage13 Lifecycle Reviewer` **`ACCEPT`**) | **VERIFIED_FIXED** |
| REV-0105 | review_lifecycle | HIGH | T10 | `0419` (`ed6e64b0`): `notification_row_visible`, `open_notification_target`, `read_all` ACL, `safeHref` M09. (`Stage13 Notification Reviewer` vòng 2 **`ACCEPT`**) | **VERIFIED_FIXED** |
| REV-0106 | review_lifecycle | HIGH | T11 | `0419` (`ed6e64b0`): `quiet.recorded`, strict boolean prefs, chặn `security:false`, ngoại lệ M05 `calendar_defer`/`skip`. (`Stage13 Notification Reviewer` vòng 2 **`ACCEPT`**) | **VERIFIED_FIXED** |
| REV-0107 | review_security | HIGH | T05–06 | `0416`: che tên `inspect`/`list_my_spaces`, idempotent create (`useRef`), HMAC rate limits + `TRUSTED_PROXY`, transactional `security_events`, ST-24 `/account/security-activity`. (`Stage13 Security Reviewer` vòng 3 **`ACCEPT`**, 32/32 E2E) | **VERIFIED_FIXED** |
| REV-0108 | review_security | HIGH | T07 | `0417`: `inspect_effective_resource_access` lateral grant, `can_share`/`can_export` chặt, `list_my_privacy_overview` + `hasMore`, sửa `grantee_id`/`recipient_id`, `AbortController`/`seqRef` (`Stage13 Privacy Reviewer` **`ACCEPT`**, E2E 7/7) | **VERIFIED_FIXED** |
| REV-0109 | review_security | HIGH | T08–09 | `0418` (`1fce2201`): avatar/cover M02, live M05 `2024-02-29`, `HomeDashboard` lọc ACL+published/diary/M06. (`Stage13 Profile Home Reviewer` vòng 2 **`ACCEPT`**) | **VERIFIED_FIXED** |
| REV-0110 | review_security | HIGH | T03/14 | `0415` SpacePanel §14.6 (13.02) + `0421` (`ceb2c08d`) ST-23 Deactivate/Delete, `OP-01/02 POLICY_BLOCKED`, QA-30. (`Stage13 Account Lifecycle Reviewer` vòng 2 **`ACCEPT`**) | **VERIFIED_FIXED** |
| REV-0111 | review_security | HIGH | T15 | `ad9a81b9`/`bf182646`/`3bf2fdc0`/`24751115`/`754be56e`: WebKit `mobile-webkit` + CT-01..08 + CI `test:m10:recovery` + `0422` MFA renewal + `can_finalize` test (local `M10SecurityPairingTests` 4/4, `m10:recovery` `423`, `m08` 12/12, `m09` 8/8, `database` 8/8, 73/73, 134/134, 4/4 PASS; reviewer **`ACCEPT`**). PASS **Quality #806** (`52520031432`). | **VERIFIED_FIXED** · #807 `da1f0ae6`, `review_lifecycle` ACCEPT |

## Đối chiếu cuối theo actor, phiên, quyền và kết quả

Dùng fixture synthetic §16.1. A/B có phiên đã xác minh, C là người ngoài Space. Mỗi dòng dưới bổ sung cho dòng QA cùng số ở trên và nối qua T01–15 tới migration, API, UI và task. Nguồn chung là [Quality #807](https://github.com/MinhQuun/OurSpace/actions/runs/52528118466), `da1f0ae662ff3c6bfb6de7d1d9ef938b74ab00f0`, Ubuntu 24.04, PostgreSQL mới trên mỗi runner. Tên spec rút gọn nằm trong `e2e/`, tên hàm và lớp thuộc `scripts/`. Một số kết quả kiểm tra trực tiếp SQL, các kết quả HTTP và browser được ghi riêng. [Thời lượng và phạm vi trình duyệt](../BuildReports/Stage-13-M10-Cross-Module.md).

| QA | Trạng thái và thao tác | Kết quả quan sát và chứng cứ |
| --- | --- | --- |
| 01 | A/B đã xác minh, chưa ghép, đồng ý cả hai | Một Space Active, không tự cấp grant. `pairing-ui`, `test_couple_space_exact_membership_and_competing_activation` |
| 02 | B hoặc C dùng lời mời sai, hết hạn, bị thu hồi | Không ghép, không chiếu tên ngoài quyền. `test_pairing_invitation_consent_expiry_and_immutability`, `M10SecurityPairingTests` |
| 03 | A revoke trong lúc B accept | Một kết quả cuối, không tạo hai Space. `test_invitation_decisions_authorization_race_and_replay` |
| 04 | A/B sửa cùng version | Từ chối ghi đè, UI xem lại thay đổi. `test_couple_profile_command_concurrency_and_lifecycle`, `couple-profile` |
| 05 | A sửa tên hồ sơ đã có liên kết | ID/attribution và lịch sử không đổi. `test_couple_profile_revision_history_identity_and_privacy`, `profile` |
| 06 | Phiên B thao tác bảo mật, kiểm tra lịch sử A | Thao tác ràng buộc chính chủ, lịch sử không lộ bí mật. `security-activity`, `auth-provider.test.ts` |
| 07 | A mở proof không hợp lệ hoặc dùng lại | Không đặt lại mật khẩu. `recovery-ui`, `auth-http` |
| 08 | A gián đoạn MFA trước xác nhận | Chưa kích hoạt, cần xác minh và xác nhận mã dự phòng. `mfa-ui`, `test_mfa_activation_requires_verification_and_recovery_acknowledgment` |
| 09 | A thu hồi phiên đang dùng | Cookie cũ không còn ghi được. `auth-http` và phép thử mất ACK |
| 10 | A chia sẻ Diary có Media riêng | B chỉ đọc phần được cấp quyền. `diary`, `M10PrivacyInspectorTests` |
| 11 | B đọc Trip chung gắn Expense riêng của A | Không có số tiền trái quyền trong dữ liệu và export. `test_ct01_ct03_ct08_qa11_qa12_qa14_qa18`, `trip-report` |
| 12 | A là người gửi, thử xác nhận thay B | Từ chối xác nhận. Cùng test CT-01, `settlements-refunds` |
| 13 | B chưa đủ điều kiện Secret, đổi đồng hồ client | Giữ Seal, không có projection trái quyền. `reveal`, `SecretSurpriseRevealTests` |
| 14 | A thu quyền sau khi B đã đọc, B sửa hoặc bình luận | Chặn ghi và không tăng version. CT-08, `diary` |
| 15 | B bấm thông báo sau khi A revoke | Không mở được đích cũ. `test_notification_acl_read_all_hide_and_open_reauthorization`, `notifications` |
| 16 | A đặt Dark, B giữ Light | Lưu riêng theo tài khoản. `preferences`, `test_personal_preference_commands_session_isolation_and_retry` |
| 17 | A bật giảm chuyển động, thao tác bàn phím | Đổi cỡ chữ, gửi và retry bằng Enter, không báo lưu trước ACK. `preferences` và thử bổ sung trên ba project |
| 18 | A đổi múi giờ, Anniversary 29/02 | RPC giữ nguyên ngày all-day. CT-03 và `test_m05_anniversary_source_date_acl_and_date_only_counter` |
| 19 | Giờ yên tĩnh của B trùng lúc đủ điều kiện | Không đổi mốc eligibility. `M10NotificationsTests`, `test_workspace_plan_delivery_clock_retry_and_archives` |
| 20 | B đọc thông báo tương tác | Read không đổi trạng thái Opened. `M10NotificationsTests`, `test_h_notifications_quiet_hours_coalescing_and_revocation` |
| 21 | B tải export sau khi quyền nguồn thay đổi | Không trả Private, Sealed trái quyền hay credential. `M10StorageExportBackupTests`, `export` |
| 22 | Tạo bản sao DB và asset có Published, Seal và ledger | Đối chiếu manifest, checksum, từ chối bản hỏng. `m10_recovery_drill.mjs`, `local_recovery_artifact.test.mjs` |
| 23 | Khôi phục dữ liệu tài chính trên đích mới | Giữ số bản ghi và quyền, không lặp giao dịch. `MoneyRecoveryTests`, `m10_recovery_drill.mjs` |
| 24 | Chủ khôi phục Goal từng liên kết lịch | Không tạo Event ảo hay cấp lại quyền. `test_m06_recovery_search_insights_export_and_restore` |
| 25 | A xem Storage có tài sản riêng B | Không trả kích thước và số lượng trái quyền. `storage-backup`, `M10StorageExportBackupTests` |
| 26 | B đang sửa Goal khi A Disconnect | Giữ giá trị đã lưu, chặn ghi mới trên Frozen. `test_ct02_ct04_ct05_ct07_qa26_qa27_qa28_qa29` |
| 27 | Pending Settlement tại Disconnect | Không tạo nghĩa vụ mới, giữ đối soát đã xác nhận. CT-04 và `test_rev0104_m07_space_scoped_balances_and_finalize_closed_space` |
| 28 | A Disconnect trước unlock | Giữ Pause dù đã qua thời điểm unlock. CT-05, `test_z_d35_pause_and_reconnect_requires_both_consents` |
| 29 | A xác nhận một phía, sau đó cả A/B ghép lại | Chỉ Active khi đủ hai bên, Space mới không nhận quyền cũ. CT-05 và `M10LifecycleTests` |
| 30 | A yêu cầu xóa, B có đóng góp chung | Giữ đóng góp, UI chờ xử lý. `M10AccountLifecycleTests`, `account-lifecycle` |
| 31 | Phiên xác thực trên desktop và hai mobile mô phỏng | 24 desktop, 24 mobile Chromium, 13 mobile WebKit và 12 HTTP đạt. `playwright.auth.config.ts` |
| 32 | Tiếp tục scheduler trên DB phục hồi | 0 Letter và thông báo gửi trùng, không Reveal Capsule Pause. `m10_recovery_drill.mjs` |

M10 sở hữu phiên, Space, ACL, cấu hình, Notification Center, export và lifecycle. M01–09 giữ quyền ghi và quy tắc miền của từng nguồn. Ma trận trên không cấp thêm quyền qua liên kết. Phân loại từng CR theo Supplement vẫn được giữ nguyên. PASS ở cột thực thi biểu thị kiểm tra trong phạm vi P0, không phê duyệt OP còn mở.

30/12/2026 · [REV-0114](Stage-14-P0-Gap-Audit.md#rev-0114) đã sửa. Bằng chứng P0-M10-08 tại 13.07 chỉ bao phủ fixture M10 và luồng điều khiển, không đủ để nghiệm thu E2E-30 toàn hệ thống.
