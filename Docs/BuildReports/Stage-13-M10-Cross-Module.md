# Stage 13 · M10, thông báo và vòng đời liên module

**IN_PROGRESS** · [Ma trận và findings](../ReviewFindings/Stage-13-P0-Gap-Audit.md) · [Review](../ReviewFindings/History/2026-12-29.md)

## Bàn giao và kế hoạch

Ngày 29/12/2026, master sạch, HEAD, upstream và ls-remote origin/master đều là `e4f51667cdc5ab1d1aa98a3e26d118b6421784cb`. Chỉ Docs và Knowns thay đổi từ source `8c8b56daf575257800d85824c5bdafadb414ada2`. GitHub xác nhận [Quality #801](https://github.com/MinhQuun/OurSpace/actions/runs/52455323207) thành công trên source đó, application 26m57, postgres 23m03, verify 3s theo báo cáo Stage 12. Không có dispatch trên HEAD. Đây là bằng chứng nền.

- Stage 02 có POC, Stage 03.4m–r đã đính chính phạm vi export và recovery. Không sử dụng tuyên bố hoàn tất cũ để nghiệm thu.
- M01, M03–M09 có bằng chứng lịch sử theo chỉ mục, cần hồi quy. M09 8/8 task done nhưng 24 ô AC trả về completed=false, đối chiếu bằng chứng riêng. M02 còn REV-0004/0007/0008/0015 chờ review vận hành. Không can thiệp production. REV-0061–0070 trong chỉ mục vẫn ghi chờ review, cần đối chiếu lịch sử.
- T01–T15 là 15 task mới theo bảng thực thi. T01–02 đang làm, 13 todo, chưa đóng task nào. REV-0100–0111 OPEN. Mốc 13.01 kiểm D32, AC74–75 và EX45 tại Trash Center trước khi chuyển sang Frozen, quyền, bảo mật, hồ sơ, Home, notification, export, recovery, tài khoản và gate cuối.
- Chưa chạy test Stage 13, chưa push, chưa có Quality hoặc desktop/mobile mới. Gate gồm lint, typecheck, vitest, requirements, migration, PostgreSQL và script M08/M09, build, recovery, E2E đăng nhập với database mới, review và Quality trên source cuối. Chọn test bằng tên unittest đã kiểm tra. Không tái chạy full DB nếu postgres đã đủ bằng chứng cùng SHA.

## Chính sách

APPROVED áp dụng DEC-01–07, OP-03/04 theo [ủy quyền Stage 10](Stage-10-Budget-Savings.md). Không tự mở quyền hậu Closed/Delete. OP-05/06 giữ hành vi DEC-05/06, kiểm lại triển khai hiện hữu M05, chưa tìm thấy phê duyệt riêng cho thay đổi UX. TECHNICAL_CHOICE chỉ trong ranh giới đó.

Các điểm PO còn cần chốt nếu mở rộng hành vi dưới đây được giữ POLICY_BLOCKED.

- OP-01, BR82 và AC87. Thời hạn và ngoại lệ full deletion cho snapshot, derivative và purge backup là gì? Chưa được tự xóa hoặc báo Deleted. Không chặn Trash thông thường, kiểm integrity hoặc recovery cô lập.
- OP-02, DEC-01.A5 và AC84. Ai được quyết định hủy Capsule chung khi một bên không phản hồi? Giữ Seal và Pause, không trao quyền đơn phương.
- OP-07, AC62. Có cần ngưỡng gộp theo phút hay không? Hiện chỉ dùng định danh, không tự chốt số phút, kênh ngoài app nằm ngoài P0.

## 13.01 · Thời hạn Trash 30 ngày và khôi phục an toàn xuyên miền

- **Task:** `OS-S09MDF` (T01) và `OS-Z0TRAG` (T02) = **`done`** (`2/15` task Stage 13 `done`, `OS-259526` và `OS-V5T57E` đang `in-progress`).
- **Finding:** `REV-0100` = **`VERIFIED_FIXED`** (`Stage13 Trash Reviewer` lượt 2 **`ACCEPT`**, 0 `CRITICAL`/`HIGH`/`MEDIUM` mở; đã sửa cả 4 lỗi `MEDIUM` lượt 1).
- **Thay đổi chính:**
  - Migration `db/migrations/0414_platform_trash_retention.sql`: mặc định `expires_at = now() + interval '720 hours'`, `trip_trash_manifest_valid`, `trash_item_purgeable`, `guard_trash_transition` (`BEFORE UPDATE OF state` khóa `FOR UPDATE OF c` với `M04/trip`, dùng `app_internal.m09_now()` cho `M09`), `list_trashed_items_with_status` (1 `checked_at` mỗi dòng qua `CROSS JOIN LATERAL`), `purge_expired_trashed_items` dùng chung predicate (bảo toàn loại trừ `M02/media`, `M01/photobook` còn `binary_objects`, `M04/trip` thiếu/hỏng `trash_contents`).
  - `scripts/provision_runtime.py`: cấp `EXECUTE ON FUNCTION app_internal.list_trashed_items_with_status(text)` cho `ourspace_runtime`.
  - `src/modules/account-platform/trash/{eligibility.ts,eligibility.test.ts,service.server.ts}` và `src/modules/account-platform/features/account/trash/trash-panel.tsx`: đồng bộ `is_expired`/`is_purgeable` từ DB, `canRequestPurge` chỉ mở xóa tay cho `M01/photobook`, `M02/album`, `M04/trip` khi `is_expired && is_purgeable`, `loadSeqRef` chống race, không xóa `items` khi lỗi, xử lý `401`, `purgeExpired()` chờ `await load(true)`.
  - Kiểm thử cập nhật: `scripts/integration_cases/{platform,calendar_scheduling,calendar_sources,media_library_albums,photobooks_library,places_catalog,travel_planner_memories,travel_planner_recovery}.py`, `e2e/{couple-calendar/source-links,media-library/albums/library,travel-planner/recovery}.spec.ts`.
- **Bằng chứng kiểm thử:**
  - Lượt 1: `npm run lint` PASS (0 warning), `npm run typecheck` PASS, `eligibility.test.ts` **7/7 PASS (375 ms)**, `npm run test:requirements` **18/18 PASS (1,235 s)**, `npm run build` PASS (**22,3 s**, 164 trang tĩnh), `git diff --check` sạch.
  - `integration_db.py` chọn lọc (10 test gồm M01–M07 và `test_trash_retention_boundary_and_manifest_guard`): **10/10 PASS (220,717 s)**.
  - `m08_workspace_integration.py` (`test_d`, `test_i`): **2/2 PASS (29,217 s)**. `m09_interaction_integration.py` (`test_i`, `test_j`): **2/2 PASS (27,398 s)**.
  - ST-21 desktop/mobile E2E (`source-links`, `library`, `recovery`) trên DB synthetic mới `ourspace_m10_1301_e2e`: **26/26 PASS (77,4 s)**.
  - Lượt 2 (sau sửa 4 `MEDIUM`): `npm run lint` PASS, `npm run typecheck` PASS, `eligibility.test.ts` **7/7 PASS (313 ms)**, `npm run build` PASS (**18,56 s**), `test_m04_recovery_export_archive_restore_and_expiry` PASS (bỏ `ROLLBACK` thủ công, `command_receipts=0`), `test_trash_retention_boundary_and_manifest_guard` **1/1 PASS (15,269 s)** dưới `SET ROLE ourspace_runtime` (biên `719h 59m 30s`, `command_receipts=0`, album thật), ST-21 E2E retest (`library`, `recovery`) trên DB synthetic mới `ourspace_m10_1301_e2e2`: **18/18 PASS (58,7 s)**.
- **Lưu ý môi trường:** DB local mặc định `ourspace` có lỗi lệch checksum CRLF/LF có sẵn ở `0161_m02_media_export_requests.sql`; giữ nguyên không ghi đè, mọi E2E chạy trên DB synthetic mới và tự dọn sau khi xong.
- **Trạng thái push / Quality CI:** Commit `c62180cf406b9cf1553dfe8c48480a8a59de2c3d` **PUSHED** (`git rev-parse HEAD` = `git ls-remote --heads origin master`). Không dispatch Quality CI cho mốc đơn lẻ theo quy tắc tối ưu tầng 1.
- **Bước tiếp theo:** Mốc **13.02** (`OS-259526` T03, `OS-V5T57E` T04 — `REV-0102`, `REV-0103`, `REV-0104`, `REV-0110` phần Space).

## 13.02 · Khóa Frozen Space xuyên module, đối soát M07 theo Space và đóng Space sau 30 ngày

- **Task:** `OS-259526` (T03) và `OS-V5T57E` (T04) = **`done`** (`4/15` task Stage 13 `done`; `OS-HJ4YMX` và `OS-K5FBQX` đang `in-progress`).
- **Finding:** `REV-0102`, `REV-0103`, `REV-0104` = **`VERIFIED_FIXED`** (`Stage13 Lifecycle Reviewer` lượt 2 **`ACCEPT`** trên cả 3 mục và phần Space của `REV-0110`; giữ `REV-0110` `OPEN` cho phần Account ST-23 ở mốc 13.08).
- **Thay đổi chính:**
  - Migration `db/migrations/0415_platform_frozen_lifecycle_and_reconciliation.sql`:
    - `REV-0102`: `photobook_has_partner_contribution`, `require_active_space_for_shared_resource(p_resource_id, p_for_update)` (khóa `accounts` duy nhất toàn cục theo `ORDER BY a.id`, tránh nâng cấp `FOR SHARE -> FOR UPDATE`), cập nhật `trash_item_purgeable` và trigger `account_photobook_purge_contributions` bảo vệ Photobook có đóng góp Partner / grant ở Space không active; wrapper `set_photobook_archive`, `trash_photobook` (replay `command_receipts` trước khóa Frozen) và `trash_calendar_event`.
    - `REV-0103`: `m08_lock_access` chặn owner ghi trên shared M08 item (gồm `m08_write_perspective`) khi Space gốc Frozen; `m09_resource_space_active` (gồm ánh xạ `('M06','achievement')` về `coalesce(a.goal_id, a.wish_id)`), wrap `m09_resolve_target_for_account` (trả literal có kiểu khi `IF NOT FOUND`) và 6 hàm ghi M09 khóa đúng Space gốc qua `m09_lock_target_space`.
    - `REV-0104`: `budget_savings.compute_balances_for_space`, gán `space_id` theo grant của `expenseId` khi tạo settlement, khôi phục thứ tự khóa `M07-NEW-05` (`resources FOR UPDATE` trước `INSERT settlements`, `check_space_policy` khóa `accounts FOR SHARE` trước `couple_spaces FOR UPDATE`), tách `legacySpaceBalances` trong `read_budget_savings` dùng `clock_timestamp()`.
    - `REV-0110` (phần Space): `app_internal.finalize_expired_space(text, uuid, uuid)` (`frozen -> closed` sau `processing_until`, idempotent qua `command_receipts`, policy `space_finalize`).
    - Least-privilege: trong block `DO $runtime$`, `REVOKE EXECUTE` toàn bộ 11 hàm cũ bị đổi tên (`set_photobook_archive_0223`, `trash_photobook_0223`, `trash_calendar_event_0299`, `m09_resolve_target_for_account_0413`, `m09_set_reaction_0408`, `m09_create_comment_0409`, `m09_edit_comment_0409`, `m09_delete_comment_0413`, `m09_set_target_mode_0407`, `m09_set_source_capability_0407`, `read_budget_savings_0363`) từ `ourspace_runtime`; chỉ cấp wrapper mới và `finalize_expired_space`.
  - `scripts/provision_runtime.py`: thêm grant `finalize_expired_space(text,uuid,uuid)` và policy `space_finalize`.
  - `src/modules/account-platform/spaces/service.server.ts`, `src/server/account-platform/spaces-api.server.ts`, `src/app/api/spaces/finalize/route.ts`, `src/modules/account-platform/features/account/spaces/space-panel.tsx`: thêm `can_finalize` từ server, API đóng Space sau 30 ngày, copy nguyên văn BRD M10 §14.6 cho Disconnect/Reconnect và danh sách 9 nhóm dữ liệu chung chịu ảnh hưởng (gồm D35).
  - Kiểm thử mới: `scripts/integration_cases/m10_lifecycle.py` (4 test, đã nối vào `scripts/integration_db.py`).
- **Bằng chứng kiểm thử (trên source 13.02 cuối):**
  - `npm run lint` PASS (0 warning), `npm run typecheck` PASS, `git diff --check` sạch (`54s`).
  - `vitest run` đầy đủ: **72/72 file, 417/417 PASS (3,37 s)**; `npm run test:requirements`: **18/18 PASS (0,874 s)**; `npm run build`: **PASS (26,95 s)** (gồm `/api/spaces/finalize`) — chạy trên code TS/JS không đổi sau đó.
  - `python scripts/integration_db.py M10LifecycleTests`: **4/4 PASS (46,697 s)** (gồm `has_function_privilege = 'f'` trên cả 11 hàm đổi tên, `('M06','achievement')` active Partner allowed / frozen Owner blocked sau Reconnect, và replay `set_photobook_archive` sau Freeze).
  - Hồi quy DB sau bản sửa `0415` cuối (`task-404`): `m09_interaction_integration.py` **10/10 PASS (70,410 s)**; `m08_workspace_integration.py` (3 test: `moments_perspectives_collections_milestones`, `g_capsule_disconnect_boundary_and_closed_space`, `z_d35_pause_and_reconnect_requires_both_consents`) **3/3 PASS (51,671 s)**; `integration_db.py` (`m01_photobook_archive_trash_and_restore_lifecycle`, `m05_event_trash_restore_preserves_identity_and_future_reminders`, `m07_outstanding_and_frozen_cutoff`) **3/3 PASS (54,006 s)**.
  - Authenticated E2E `e2e/account-platform/identity/pairing-ui.spec.ts` (desktop + mobile) trên DB synthetic mới `ourspace_m10_1302_auth` (đã seed `app_internal.auth_verifier` không log secret, tự xóa DB sau khi chạy): **6/6 PASS (37,7 s)** (password, TOTP, recovery trên cả `Desktop Chrome` và `Pixel 7`).
- **Lưu ý tồn dư nhỏ (không chặn):** `trash_calendar_event` chưa kiểm replay `command_receipts` trước khóa Frozen (fail-closed an toàn); kiểm thử nâng cấp DB thật có sẵn grant cũ trước khi chạy `0415` và deadlock đồng thời nhiều connection sẽ rà thêm ở gate cuối 13.09.
- **Trạng thái push / Quality CI:** Commit `760aff826021eade03a96034d28fb2499bffff11` **PUSHED** (`git rev-parse HEAD` = `git ls-remote --heads origin master`). Không dispatch Quality CI cho mốc đơn lẻ theo quy tắc tối ưu tầng 1.
- **Bước tiếp theo:** Mốc **13.03** (`OS-HJ4YMX` T05, `OS-K5FBQX` T06 — `REV-0107`).

## 13.03 · Che tên Pairing khi hết hiệu lực, idempotent create, rate limit HMAC và ST-24

- **Task:** `OS-HJ4YMX` (T05) và `OS-K5FBQX` (T06) = **`done`** (`6/15` task Stage 13 `done`; `OS-M82S63` T07 đang `in-progress`).
- **Finding:** `REV-0107` = **`VERIFIED_FIXED`** (`Stage13 Security Reviewer` vòng 3 **`ACCEPT`**, 0 `CRITICAL`/`HIGH`/`MEDIUM` mở sau 2 vòng sửa `H1–H3`, `M1–M5`, `H-NEW-1`, `H-NEW-2`).
- **Thay đổi chính:**
  - Migration `db/migrations/0416_platform_pairing_privacy_and_security_activity.sql`:
    - Che `display_name` (`NULL`) trong `inspect_pairing_invitation` / `list_pairing_invitations` khi lời mời `revoked`/`rejected`/`expired` hoặc Space `closed`/`archived` hoặc tài khoản không `active`; che `partner_name` trong `list_my_spaces` khi Space `closed`/`archived` hoặc đối tác không `active`.
    - Rate limiting bằng hash HMAC-SHA-256 (`app_internal.auth_rate_policies`, `app_internal.auth_rate_buckets` có index `window_start`, `check`/`consume`/`reset_auth_rate_limit`, cột `notified` / `just_blocked` chống spam log, dọn TTL có giới hạn 100 dòng, `auth_ip = 500/900s`, `login_fail = 10/900s`, `mfa_fail = 10/900s`, `password_recovery = 5/900s`, `signup = 10/900s`, `password_prepare = 10/900s`, `password_complete = 10/900s`, `mfa_reauth = 10/900s`, `mfa_resume_removal = 10/900s`, `security_activity_list = 60/60s`). RLS forced, `REVOKE ALL FROM PUBLIC`, không cấp bảng trực tiếp cho `ourspace_runtime`.
    - ST-24 (`account_platform.security_events`, `security_event_summary`, `record_my_security_event`, `list_my_security_activity`): strict allowlist 18 loại sự kiện, không có cột secret/payload tự do, cô lập tuyệt đối theo `session_actor`, ghép `app_internal.audit_events` (`module = 'M10'`).
    - Ghi `security_events` nguyên tử trong cùng transaction DB cho `finish_credential_change` (`password_changed`), `finish_mfa_removal` (`mfa_removed`/`mfa_cancelled`), `revoke_session` (`session_revoked`), `revoke_other_sessions` (`other_sessions_revoked`), `issue_verified_session` (`login_succeeded`), và toàn bộ 6 hàm MFA (`begin_mfa_enrollment`, `record_mfa_factor`, `record_mfa_recovery`, `replace_mfa_recovery_receipt`, `cancel_pending_mfa`, `authorize_mfa_removal`).
  - `scripts/provision_runtime.py`: thêm grant thực thi cho 5 hàm rate-limit & ST-24.
  - `src/modules/account-platform/auth/security-activity.server.ts`, `session.server.ts` (`AuthSecondFactorError`), `src/server/account-platform/auth-runtime.server.ts`, `auth-api.server.ts`: HMAC-SHA-256 domain-separated (`fail-closed` ở production non-loopback), `sourceIpKey` mặc định `"local"` (chỉ tin header proxy khi `TRUSTED_PROXY=true`, đọc hop cuối bên phải), atomic `consumeRateLimit` trước provider call, header `Referrer-Policy: no-referrer`, không để lỗi ghi `mfa_failed` che `401`.
  - ST-24 UI & API: `src/app/api/auth/security-activity/route.ts`, `src/modules/account-platform/features/account/security-activity/security-activity-panel.tsx`, `src/app/account/security-activity/page.tsx`, liên kết từ `src/app/account/page.tsx`.
  - Idempotent Pairing Create: `src/modules/account-platform/pairing/service.server.ts`, `src/server/account-platform/pairing-api.server.ts` (nhận tùy chọn `{ id, token }` đã kiểm tra), `src/modules/account-platform/features/account/pairing/pairing-panel.tsx` (giữ proposal duy nhất trong `useRef` RAM, không dùng Web Storage).
  - Kiểm thử mới: `scripts/integration_cases/m10_security_pairing.py` (3 test, nối vào `scripts/integration_db.py`) và `e2e/account-platform/identity/security-activity.spec.ts` (nối vào `playwright.auth.config.ts` desktop + mobile).
- **Bằng chứng kiểm thử:**
  - `npm run lint` PASS (0 warning), `npm run typecheck` PASS, `npm run build` **PASS (167 route, `1m 19s`)**.
  - `M10SecurityPairingTests` (3/3) + MFA DB regressions (2/2): **5/5 PASS (60,402 s)**; hồi quy đầy đủ pairing/session/MFA trước vòng 3: **8/8 PASS (68,550 s)**.
  - Authenticated E2E (`auth-http` 12, `mfa-ui` 2, `pairing-ui` 6, `recovery-ui` 10, `security-activity` 2) trên DB synthetic mới `ourspace_m10_1303_32pass` (đã seed `app_internal.auth_verifier`, tự xóa sau chạy): **32/32 PASS (2,3 m)**.
- **Lưu ý nhỏ (không chặn):** `resetRateLimit("mfa_fail")` sau commit MFA chưa bọc `.catch`; `issue_verified_session` khi xoay session MFA có thể ghi thêm 1 dòng `login_succeeded`. Ghi nhận kiểm thêm ở gate 13.09 nếu cần.
- **Trạng thái push / Quality CI:** Commit `95a7b27dd0f4684919187cfb4dc9c82f16799250` **PUSHED** (đã đẩy cùng `58c0c9708ea97d72ae9f7d64d2e5a81b67f3ab21`). Không dispatch Quality CI cho mốc đơn lẻ theo quy tắc tối ưu tầng 1.
- **Bước tiếp theo:** Mốc **13.04** (`OS-M82S63` T07 — `REV-0108`, Privacy Center ST-11 & Effective Permission Inspector ST-12).

## 13.04 · Privacy Center (ST-11) và Effective Permission Inspector (ST-12)

- **Task:** `OS-M82S63` (T07) = **`done`** (`7/15` task Stage 13 `done`; `OS-MM1SG9` T08 và `OS-8YZ97W` T09 đang `in-progress`).
- **Finding:** `REV-0108` = **`VERIFIED_FIXED`** (`Stage13 Privacy Reviewer` vòng 2 **`ACCEPT`**, 0 `CRITICAL`/`HIGH`/`MEDIUM` mở).
- **Thay đổi chính:**
  - Migration `db/migrations/0417_platform_privacy_center_and_effective_inspector.sql`: giữ nguyên `inspect_resource_access` / `list_owned_resource_grants` tương thích ngược; thêm:
    - `inspect_effective_resource_access(text, uuid)` dùng `LEFT JOIN LATERAL` chọn `role` và `space_state` từ **cùng một hàng grant thắng** (ưu tiên `(s.state='active') DESC` rồi bậc role), `can_share` yêu cầu `access_mode = 'standard'`, `can_download`/`can_export` fail-closed `owner`, `requires_domain_policy` phủ `M01/M05/M06/M07/M08/M09`/conditional, `linked_resources_independent = true`, trả 0 dòng khi không có quyền/Secret.
    - `list_owned_resource_grants_detailed(text, uuid)` trả đủ `grantee_id`, `recipient_id`, `recipient_name` (che `NULL` khi account không active hoặc Space `closed`/`archived`), `space_state`.
    - `list_my_privacy_overview(text)` (`LIMIT 101` + `ORDER BY` tường minh + `has_more`), chỉ trả tài nguyên caller sở hữu đang chia sẻ across M01–M10.
  - `scripts/provision_runtime.py`: cấp `EXECUTE` 3 hàm mới cho `ourspace_runtime`.
  - `src/modules/account-platform/permissions/service.server.ts`, `src/app/api/permissions/effective/route.ts`, `src/app/api/permissions/privacy-overview/route.ts`: danh sách cột tường minh, rate limit, `sec-fetch-site`, `no-store`/`Vary: Cookie`/`nosniff`/`no-referrer`, từ chối query param lạ.
  - `src/modules/account-platform/features/account/permissions/permission-panel.tsx` (ST-12) & `src/modules/account-platform/features/account/privacy/privacy-center-panel.tsx` + `src/app/account/privacy/page.tsx` (ST-11, liên kết từ `/account`): dùng `seqRef` + `AbortController` chống race sau revoke, sửa `grantee_id`/`recipient_id` (fallback nhãn trung tính thay UUID thô), xử lý `429`/lỗi/empty/hasMore, hiển thị ma trận quyền hiệu lực và chỉ báo độc lập tài nguyên liên kết.
  - Kiểm thử mới: `scripts/integration_cases/m10_privacy_inspector.py` (1 test tổng hợp, nối vào `scripts/integration_db.py`) và `e2e/account-platform/permissions/privacy-center.spec.ts` (nối vào `playwright.auth.config.ts` desktop + mobile).
- **Bằng chứng kiểm thử:**
  - `npm run lint` PASS (0 warning), `npm run typecheck` PASS, `npm run build` **PASS (170 route, `1m 6s`)**.
  - `M10PrivacyInspectorTests`: **1/1 PASS (13,589 s)** (gồm 2-Space `frozen` editor + `active` viewer trả đúng `viewer`/`active`/`can_edit=false`, `deleted_at`, `conditional` `can_share=false`, `can_export=false` cho non-owner, inactive masking, invalid token, `ourspace_runtime` denial).
  - Authenticated E2E (`auth-http` Inspector 1, `permissions.spec.ts` 4, `privacy-center.spec.ts` 2) trên DB synthetic mới `ourspace_m10_1304_final` (tự xóa): **7/7 PASS (15,5 s)**.
- **Trạng thái push / Quality CI:** Commit `58c0c9708ea97d72ae9f7d64d2e5a81b67f3ab21` **PUSHED** (`git rev-parse HEAD` = `git ls-remote --heads origin master`). Không dispatch Quality CI cho mốc đơn lẻ theo quy tắc tối ưu tầng 1.
- **Bước tiếp theo:** Mốc **13.05** (`OS-MM1SG9` T08, `OS-8YZ97W` T09 — `REV-0109`, Profile/Media/Theme/Locale/A11y & real-data Home widgets).

## 13.05 · Profile avatar M02, Couple Profile liên kết M05 live và Home cá nhân hóa

- **Task:** `OS-MM1SG9` (T08) và `OS-8YZ97W` (T09) = **`done`** (`9/15` task Stage 13 `done`; `OS-QPGKAQ` T10 và `OS-Z88V4F` T11 đang `in-progress`).
- **Finding:** `REV-0109` = **`VERIFIED_FIXED`** (`Stage13 Profile Home Reviewer` vòng 2 **`ACCEPT`**, 0 `CRITICAL`/`HIGH`/`MEDIUM` mở sau khi sửa 3 `HIGH` + 4 `MEDIUM` ở vòng 1).
- **Thay đổi chính:**
  - Migration `db/migrations/0418_platform_profile_media_and_home_widgets.sql`:
    - Mở rộng `account_platform.couple_profiles` và `couple_profile_revisions` thêm `cover_media_ref`, `anniversary_id` (nullable); cập nhật `record_couple_profile_revision()`. Không nhân bản tên/ngày kỷ niệm.
    - Thêm `read_my_avatar_status(text)`, `update_my_profile_avatar(text, uuid, bigint, uuid)` (ràng buộc `M02`/`media`/`deleted_at IS NULL`/`access_mode = 'standard'`/`can_read_resource`).
    - Thêm `read_couple_profile_extended(text, uuid)` (join live `couple_calendar.anniversaries`, che `NULL` khi mất quyền/xóa/conditional) và `update_couple_profile_links(text, uuid, uuid, bigint, uuid, uuid)` (khóa advisory + `lock_active_space_write` + optimistic concurrency + idempotency).
    - Tạo `account_platform.home_widget_preferences` (RLS forced, validator allowlist `valid_home_widgets` 5 khối), `update_home_widgets` và `read_home_dashboard` (`VOLATILE` do gọi `read_notifications`; lọc `access_mode = 'standard'`, `deleted_at IS NULL`, `can_read_resource` trước mọi phép đếm/projection; `ORDER BY` trong `jsonb_agg`).
    - Bản sửa sau review vòng 1: lọc bản nháp/chưa xuất bản M01 **Photobook** (`photobook_publications` snapshot cho `viewer`/`commenter`), lọc bản nháp M01 **Diary** (khớp `browse_diary`), thêm `r.kind = 'moment'` M08, gọi `bucket_list.linked_progress` cho M06 `linked` goal (gồm `unavailable`), loại sự kiện `completed` & giữ multi-day đang diễn ra ở `upcoming_events`, thêm `hasCoverMedia` cho `couple_summary`.
    - Mở rộng `pairing_request_policies_action_check` an toàn qua `pg_get_constraintdef` cho `profile_avatar`, `profile_couple_links`, `home_dashboard`, `home_widgets`; cấp `EXECUTE` tối thiểu cho `ourspace_runtime`.
  - `scripts/provision_runtime.py`: thêm 4 policy rate-limit mới.
  - Service & API: `src/modules/account-platform/home/service.server.ts`, `src/modules/account-platform/profile/service.server.ts`, `src/server/account-platform/auth-runtime.server.ts`, `/api/profile/avatar`, `/api/profile/couple_links`, `/api/home/dashboard`, `/api/home/widgets` (case-insensitive `Content-Type`, header `no-store`/`Vary: Cookie`/`nosniff`/`no-referrer`, rate limit, CSRF/Origin).
  - UI: `src/modules/account-platform/features/home/home-dashboard.tsx`, `src/app/page.tsx`, `profile-panel.tsx`, `couple-panel.tsx` (giữ tương thích selector E2E cũ, `safeHref` chặn `//`, `AbortController`/`seqRef`, payload-keyed `commandId` retry, tách `formKey` khỏi avatar, hiển thị lỗi reload sau save trung thực, thông báo `disconnecting`/`frozen`, ghi chú chính sách `29/02`).
  - Kiểm thử mới: `scripts/integration_cases/m10_profile_home.py` (2 test, nối vào `scripts/integration_db.py`) và `e2e/account-platform/home/home-personalization.spec.ts` (nối vào `playwright.auth.config.ts` desktop + mobile).
- **Bằng chứng kiểm thử (trên source 13.05 cuối):**
  - `npm run lint` PASS (0 warning), `npm run typecheck` PASS, `git diff --check` sạch, `npm run build` **PASS (174 route, `1m 27s`)**.
  - `python scripts/integration_db.py M10ProfileHomeTests`: **2/2 PASS (`27,121 s`)** (avatar M02 ACL/soft-delete, Couple Profile live M05 `2024-02-29` `Asia/Ho_Chi_Minh`, Frozen Space guard, Home ACL-before-count, Photobook published snapshot vs working copy, Diary draft exclusion, completed event exclusion, ongoing multi-day event inclusion, linked M03 missing source `unavailable: true`).
  - Authenticated E2E (`home-personalization`, `preferences`, `couple-profile`, `partner-profile`, `profile` × desktop + mobile) trên DB synthetic mới `ourspace_e2e_1305b_c8256af6` (tự xóa): **10/10 PASS (`22,5 s`)**.
- **Lưu ý tồn dư nhỏ (`LOW`, không chặn):** `read_home_dashboard` Photobook check tương đồng `0177` (chưa join active space trong 2-Space edge case); `profile-panel.tsx` có thể trả cờ `avatarOk` riêng nếu `/api/profile/avatar` lỗi cục bộ sau save; `home-dashboard.tsx` định dạng date-only cố định `dd/MM/yyyy` (không lệch ngày).
- **Trạng thái push / Quality CI:** Commit `1fce2201c070d563de8fcdab0550d458c49fbc6a` **PUSHED** (`git rev-parse HEAD` = `git ls-remote --heads origin master`). Không dispatch Quality CI cho mốc đơn lẻ theo quy tắc tối ưu tầng 1.
- **Bước tiếp theo:** Mốc **13.06** (`OS-QPGKAQ` T10, `OS-Z88V4F` T11 — `REV-0105`, `REV-0106`, Unified Notification Center, `read_all` ACL, DEC-07 dedup & Quiet Hours).

## 13.06 · Notification Center hợp nhất, ACL xuyên module, Quiet Hours và cảnh báo thiết yếu

- **Task:** `OS-QPGKAQ` (T10) và `OS-Z88V4F` (T11) = **`done`** (`11/15` task Stage 13 `done`; `OS-ZCWA61` T12 và `OS-QRPPZZ` T13 đang `in-progress`).
- **Finding:** `REV-0105`, `REV-0106` = **`VERIFIED_FIXED`** (`Stage13 Notification Reviewer` vòng 2 **`ACCEPT`**, 0 `CRITICAL`/`HIGH`/`MEDIUM` mở sau khi sửa `HIGH-1`, `MEDIUM-1..3`, `LOW-1..4`).
- **Ngoại lệ miền đã xác minh (M05):** Giữ nguyên `0291`/`0323` (`calendar_defer`/`skip` trong `process_due_calendar_reminders` và `process_anniversary_reminders`) vì test Stage 06 (`scripts/integration_cases/calendar_scheduling.py:167-175, 421-428`) và dropdown UI hiện hành khẳng định rõ hai chế độ này cho nhắc lịch M05.
- **Thay đổi chính:**
  - Migration `db/migrations/0419_platform_notifications_unified_acl_and_quiet_hours.sql`:
    - Predicate `app_internal.notification_row_visible` dùng chung cho `read_notifications`, `unread_notification_count`, `mark_notification_read`, `mark_all_notifications_read` (`ORDER BY n.id FOR UPDATE`), `hide_notification`, và `open_notification_target`: phủ M01–M10, buộc canonical `dedup_key`/`link_href`/`space_id`/`recipient_id`/active `couple_spaces`/`m08_reveal_policy = 'Allowed'` cho M08 letter & surprise, giữ nguyên nhánh M08 capsule `0395`, kiểm `m09_notification_visible` cho M09, chặn `source_id IS NOT NULL` cho M10.
    - `open_notification_target(text, uuid)` kiểm lại ACL thời điểm bấm mở deep link; không bao giờ đánh dấu `opened_at` M08 hay sửa RSVP/Approval.
    - `update_notification_preferences` kiểm JSON object, max 32 key, regex key, giá trị strictly boolean, cấm `security: false`, `actor IS NULL` trả `42501`, thứ tự khóa chuẩn `accounts -> sessions -> notification_preferences`.
    - `enqueue_platform_notification` (nội bộ, không cấp `ourspace_runtime`): dedup theo `(recipient_id, dedup_key)` (không tự đặt ngưỡng phút `OP-07`), dùng `IS DISTINCT FROM 'false'::jsonb` an toàn với dữ liệu cũ, đặt `body_key = 'quiet.recorded'` & `priority = 'low'` khi Quiet Hours, bypass `enabled=false`/Quiet Hours cho cảnh báo thiết yếu (`is_essential = true`, `priority = 'high'`), bọc `EXCEPTION WHEN OTHERS` chống rollback nghiệp vụ.
    - Cập nhật `m08_capsule_notices`, `m08_letter_notices`, `m08_surprise_notices` (giữ worker-only, `REVOKE ALL FROM PUBLIC`) và `bucket_list.sync_assignment_notices`: vẫn ghi nhận inbox ưu tiên thấp (`quiet.recorded`) khi Quiet Hours bằng một lần đánh giá `LATERAL m09_is_quiet_hours`.
    - Trigger cảnh báo thiết yếu không làm rollback: `security_events_notify_essential` (4 sự kiện trọng yếu) và `couple_spaces_notify_frozen` (`dedup_key` kèm `NEW.version`).
    - Policy rate-limit `notifications_open` (`60/60s`) trong `0419` và `scripts/provision_runtime.py`.
  - Service, API & UI: `notifications/service.server.ts`, `src/app/api/notifications/open/route.ts`, `notifications-panel.tsx` (`safeHref` cho phép query/hash an toàn của 7 deep link M09 trong khi chặn `//`, `seqRef` cho list/count/prefs, gỡ `conflict` khi reload prefs, kiểm `data.updated === false` ở `markRead`/`hide`, bỏ `markRead` thừa khi đã đọc, khóa checkbox bảo mật thiết yếu, tiêu đề riêng cho 4 cảnh báo bảo mật, ghi chú `space` gồm cả M08, xử lý `429`).
  - Kiểm thử mới: `scripts/integration_cases/m10_notifications.py` (2 test, nối vào `scripts/integration_db.py`) và `e2e/account-platform/notifications/notifications.spec.ts` (nối vào `playwright.auth.config.ts` desktop + mobile).
- **Bằng chứng kiểm thử (Tier 1 + Tier 2 checkpoint):**
  - `npm run lint` PASS (0 warning), `npm run typecheck` PASS, `git diff --check` sạch, `npm run build` **PASS (175 route, `1m 4s`)**.
  - Full Vitest (chạy ở lượt Tier 2 trước tinh chỉnh nhỏ JS/SQL): **72/72 file, 417/417 PASS (`3,70 s`)**; `npm run test:requirements`: **18/18 PASS (`1,157 s`)**.
  - DB sau sửa Pass 2: `M10NotificationsTests` **2/2 PASS (`18,720 s`)** (gồm chặn Frozen M08 letter & legacy non-boolean `type_preferences`); `SpecialMomentsWorkspaceTests` (`test_e`, `test_f`) **2/2 PASS (`32,929 s`)**.
  - Hồi quy cùng mốc: `m09_interaction_integration.py` **10/10 PASS (`78,658 s`)**; `SpecialMomentsWorkspaceTests` (`test_e/f/g/z_d35`) **4/4 PASS (`64,932 s`)**; M05 reminders **2/2 PASS**; `BucketListTests.test_m06_assignment_notifications_acl_and_preferences` **1/1 PASS (`19,094 s`)**.
  - Authenticated E2E (`home-personalization` + `notifications` × desktop + mobile) trên DB synthetic mới `ourspace_e2e_1306c_a7c42890` (tự xóa): **4/4 PASS (`11,3 s`)**.
- **Trạng thái push / Quality CI:** Commit `ed6e64b0a272bb37ea9bd1345315ce9fb13656e1` **PUSHED** (`git rev-parse HEAD` = `git ls-remote --heads origin master`). Không dispatch Quality CI cho mốc đơn lẻ theo quy tắc tối ưu tầng 1.
- **Bước tiếp theo:** Mốc **13.07** (`OS-ZCWA61` T12, `OS-QRPPZZ` T13 — `REV-0101`, Storage Overview ST-18, My/Shared Export ST-19 & Automated Backup / Controlled System Restore ST-20 cô lập).

## 13.07 · Storage Overview (ST-18), My/Shared Export (ST-19) và Backup/Controlled Restore (ST-20)

- **Task:** `OS-ZCWA61` (T12) và `OS-QRPPZZ` (T13) = **`done`** (`13/15` task Stage 13 `done`; `OS-TTZ6VJ` T14 đang `in-progress`, `OS-QFT7ZP` T15 `todo`).
- **Finding:** `REV-0101` = **`VERIFIED_FIXED`** (`Stage13 Recovery Reviewer` vòng 2 **`ACCEPT`**, 0 `CRITICAL`/`HIGH`/`MEDIUM` mở sau khi sửa `HIGH-1`, `HIGH-2`, `MEDIUM-3..6`, `LOW-7`).
- **Thay đổi chính:**
  - Migration `db/migrations/0420_platform_storage_export_and_controlled_backup.sql`:
    - **ST-18 (`read_storage_overview`):** Tái sử dụng `media_storage_dashboard` (owner-only) và đếm tài nguyên M01–M10 sau lọc `deleted_at IS NULL`, `access_mode = 'standard'`, `can_read_resource`, M01 published/diary (kiểm trạng thái Space cho nhánh `editor` grant), M09 comment active trên target đọc được (`m09_target_extra_acl` + `m09_resolve_target`), M10 trash owner-only.
    - **ST-19 (`export_manifests`, `build_live_export_bundle`, `create_export_job`, `download_export_job`):** Thay thế stub `0079`; kiểm live ACL cả lúc tạo lẫn lúc tải, loại trừ thầm lặng mục bị thu hồi (`revokedExcludedCount`, không lộ ID/title), loại credential/Secret/unopened Sealed/unopened delivered letter, dùng `orientation` snapshot cho non-owner M01, kiểm `m09_target_extra_acl` + `m09_resolve_target`. Giữ nguyên path `account_export_artifacts` (`0080`/`0081`) tương thích ngược.
    - **ST-20 (`backup_manifests`, mở rộng `restore_jobs`, `create_backup_job`, `create_restore_job`, `approve_restore_job`, `list_restore_jobs`, `list_restore_jobs_detailed`):** Manifest M01–M10 kèm SHA-256 (tuyệt đối không lưu sealed plaintext); `personal` đặt `space_id = NULL` và khóa về đúng owner; `shared`/`full_system` cấm scope downgrade, bắt buộc `pending_approval` và chỉ thành viên thứ 2 của Space (`active`/`disconnecting`/`frozen`) được phê duyệt (D31, chặn self-approve và outsider); kiểm chéo `v_computed_sha <> v_manifest.manifest_sha256 OR v_src_job.result_ref <> v_manifest.manifest_sha256` cả lúc create lẫn approve.
    - Mở rộng `pairing_request_policies` (`storage_overview`, `export_job_download`, `restore_jobs_approve`) và cấp `EXECUTE` tối thiểu cho `ourspace_runtime` trong cả `0420` lẫn `scripts/provision_runtime.py`.
  - Services, APIs & UI: `storage/service.server.ts`, `/api/storage/overview`, `/account/storage` (`StoragePanel`, liên kết từ `/account`); `export/service.server.ts` (`downloadJob`), `/api/export/download`, nâng cấp `ExportPanel` (`loadingJobs`, xử lý `409`, tạo/tải gói cá nhân & chia sẻ); `backup/service.server.ts` (`approveRestore`, `listRestoresDetailed`), `/api/backup/restores_approve`, `backup-api.server.ts` (case-insensitive `Content-Type`), nâng cấp `BackupPanel` (phân biệt Export/Item Restore/System Restore, `approveCommands` ref idempotent, xử lý `409`).
  - Diễn tập khôi phục cô lập M10: mở rộng `scripts/local_recovery_artifact.mjs` (`synthetic-m10-system-recovery`) và `scripts/local_recovery_drill.mjs` (`moduleName === "m10"`), tạo `scripts/m10_recovery_drill.mjs` (`npm run test:m10:recovery`), seed đủ M01 published, **1 binary PNG M02 thật**, M05/M06 link, M07 confirmed expense/settlement, M08 delivered letter + Paused capsule (không plaintext trong manifest), M09 thread (đã dispatch trước backup), revoked grant, trashed event, backup+dual-control restore job; xác minh corrupt artifact reject, drop DB & storage, restore cô lập, SHA-256 bytes, 0 duplicate letter/notification và Paused Capsule không reveal.
  - Kiểm thử mới: `scripts/integration_cases/m10_storage_export_backup.py` (nối vào `scripts/integration_db.py`), `e2e/account-platform/backup/storage-backup.spec.ts` (nối vào `playwright.auth.config.ts`) và mở rộng `e2e/account-platform/export/export.spec.ts` (tạo + tải gói JSON `personal`).
- **Bằng chứng kiểm thử (trên source 13.07 cuối):**
  - `npm run lint` PASS (0 warning), `npm run typecheck` PASS, `git diff --check` sạch, `npm run build` **PASS (179 route, tổng chuỗi kiểm chứng `99,1 s`)**.
  - `npm run test:recovery:artifact`: **5/5 PASS (`138,6 ms`)**.
  - `npm run test:m10:recovery`: **`M10_RECOVERY_DRILL_PASS {"tables":202,"assets":1,"migrations":421}`**.
  - `python scripts/integration_db.py M10StorageExportBackupTests`: **1/1 PASS (`16,250 s`)** (gồm cross-account personal restore `denied`, scope mismatch/downgrade `restore scope mismatch`, self-approve `dual control required`, outsider approve `denied`, tamper manifest trên cả create lẫn approve `source backup manifest corrupted`).
  - Authenticated E2E (`storage-backup.spec.ts` + `export.spec.ts` × desktop + mobile) trên DB synthetic mới `ourspace_e2e_1307_r2` (tự xóa): **4/4 PASS (`14,9 s`, tổng `31,01 s`)**.
- **Trạng thái push / Quality CI:** Commit `a18694b7891c5b93b37e528016040c8fb6d8aee9` **PUSHED** (`git rev-parse HEAD` = `git ls-remote --heads origin master`). Không dispatch Quality CI cho mốc đơn lẻ theo quy tắc tối ưu tầng 1).
- **Bước tiếp theo:** Mốc **13.08** (`OS-TTZ6VJ` T14 — `REV-0110` phần ST-23 Deactivate & Delete Account).

## 13.08 · Vòng đời tài khoản ST-23 (Deactivate & Delete Request), khóa OP-01/OP-02 và QA-30

- **Task:** `OS-TTZ6VJ` (T14) = **`done`** (`14/15` task Stage 13 `done`; `OS-QFT7ZP` T15 đang `in-progress`).
- **Finding:** `REV-0110` = **`VERIFIED_FIXED`** (`Stage13 Account Lifecycle Reviewer` vòng 2 **`ACCEPT`**, kết hợp phần Space đã `ACCEPT` ở 13.02).
- **Thay đổi chính:**
  - Migration `db/migrations/0421_platform_account_lifecycle_deactivate_delete.sql`:
    - Bảng `account_platform.account_lifecycle_requests` (`ENABLE`/`FORCE ROW LEVEL SECURITY`, `REVOKE ALL FROM PUBLIC`), tuyệt đối không cho phép ghi/báo `'deleted'` khi đang chờ (`active_deactivated` | `pending_policy_lock` | `processing`).
    - `read_account_lifecycle_status(text)`: trả trạng thái tài khoản, Space đang hoạt động/đóng băng, yêu cầu gần nhất, `policyLock` (`OP-01/OP-02 POLICY_BLOCKED`), `reportedDeleted: false`, và `impact` (gồm cả `budget_savings.settlements` lẫn `budget_savings.expenses` `status = 'confirmed'`).
    - `deactivate_my_account(text, text, uuid, boolean)`: xác thực step-up qua `app_internal.disconnect_actor` (password ≤ 300s + MFA `aal2` nếu bật MFA), chuyển `state = 'deactivated'`, thu hồi toàn bộ phiên và ghi `account_platform.session_revocations` (`reason = 'account_inactive'`), giữ nguyên Space và dữ liệu Partner.
    - `request_account_deletion(text, text, uuid, boolean)`: xác thực step-up qua `disconnect_actor`, khóa `accounts` `ORDER BY id FOR UPDATE` (khớp `0037`), re-check `v_rechecked_space` chống TOCTOU race với `confirm_pairing()` (`40001`), ghi `command_receipts` trước `outbox`, nguyên tử đóng băng Space active (`disconnecting -> frozen`), thu hồi pending pairing invitations & non-preserved active grants, **bảo toàn đóng góp Partner / Published Photobooks / M08 delivered letters / confirmed M07 obligations (`QA-30`)**, chuyển `state = 'deletion_requested'` (chỉ từ `active`), khóa final purge `OP-01/OP-02 POLICY_BLOCKED`, **không bao giờ báo `deleted`**.
    - Ranh giới đã giữ nguyên: `budget_savings.members_active` (`0367`) tiếp tục *fail-closed* theo OP-03 (không tự mở quyền M07 khi A ở `deletion_requested`); retry sau khi phiên bị thu hồi trả `401`/`403` để client tải lại trạng thái (không nới lỏng `session_actor`).
    - Policy rate-limit (`account_lifecycle_read`, `account_deactivate`, `account_delete_request`) và grant `EXECUTE` tối thiểu trong cả `0421` và `scripts/provision_runtime.py`.
  - Service, API & UI ST-23: `lifecycle/service.server.ts`, `/api/account/lifecycle`, `/api/account/deactivate`, `/api/account/delete` (CSRF/Origin/`Sec-Fetch-Site`, xóa cookie `ourspace_session` ngay sau thu hồi), `AccountLifecyclePanel` và `/account/lifecycle` (phân biệt rõ Đăng xuất / Disconnect / Deactivate / Delete Account, khóa nút đến khi xác nhận rõ, hiển thị `OP-01 / OP-02 POLICY_BLOCKED`, điều kiện hiển thị Frozen theo `disconnectedSpaceId`, nhãn tiếng Việt cho `activeSpace.state`), liên kết từ `/account`.
  - Kiểm thử mới: `scripts/integration_cases/m10_account_lifecycle.py` (nối vào `scripts/integration_db.py`) và `e2e/account-platform/lifecycle/account-lifecycle.spec.ts` (nối vào `playwright.auth.config.ts`).
- **Bằng chứng kiểm thử (trên source 13.08 cuối):**
  - `npm run lint` PASS (0 warning), `npm run typecheck` PASS, `git diff --check` sạch, `npm run build` **PASS (183 route, `122,87 s`)**.
  - `python scripts/integration_db.py M10AccountLifecycleTests`: **1/1 PASS (`15,435 s`)** (gồm `confirmedObligationsPreserved >= 1`, chặn runtime truy cập trực tiếp `account_lifecycle_requests`, step-up/confirm negative, `session_revocations` `'account_inactive'`, `pairing_invitations` revoked, bảo toàn Published Photobook / M08 delivered letter / confirmed M07 expense / sách Partner B, `reportedDeleted = false`, và UUID đăng ký mới không kế thừa quyền cũ).
  - Authenticated E2E (`account-lifecycle.spec.ts` × desktop + mobile) trên DB synthetic mới `ourspace_e2e_1308_r2` (tự xóa): **2/2 PASS (`6,6 s`, tổng `14,67 s`)**.
- **Trạng thái push / Quality CI:** Commit `ceb2c08d31e7c5c5af6dd10c803b1ba7bf6f25b4` **PUSHED** (`git rev-parse HEAD` = `git ls-remote --heads origin master`). Không dispatch Quality CI cho mốc đơn lẻ theo quy tắc tối ưu tầng 1.
- **Bước tiếp theo:** Mốc **13.09** (`OS-QFT7ZP` T15 — `REV-0111`, `m10_contracts_ct01_ct08.py`, trình duyệt mobile thứ 2 `QA-31`, Tier 3 full gate, Quality CI trên source SHA cuối, ma trận traceability đầy đủ và closeout Stage 13 `DONE`).

## 13.09 · Hợp đồng CT-01..08, trình duyệt mobile thứ 2 (WebKit `QA-31`) và Gate cuối Stage 13

- **Task:** `OS-QFT7ZP` (T15) = `in-progress` (chờ **Quality CI** trên source SHA cuối).
- **Finding:** `REV-0111` chờ xác nhận Quality CI (code & local đa trình duyệt đã được `Stage13 Final Gate Reviewer` Pass 2 **`ACCEPT`**).
- **Thay đổi chính:**
  - Tạo `scripts/integration_cases/m10_contracts_ct01_ct08.py` (đăng ký trong `scripts/integration_db.py`) phủ `CT-01..08` và `QA-11`, `QA-12`, `QA-14`, `QA-18`, `QA-26`, `QA-27`, `QA-28`, `QA-29` với baseline dương trước thao tác và assert lỗi tường minh (`forbidden`, `diary entry denied`, `denied`, `space frozen`, `pairing denied`).
  - Cài **WebKit 27.2** (`webkit-2370`), thêm project `mobile-webkit` (`devices["iPhone 14"]`, 11 spec P0 gồm `preferences.spec.ts` không tốn email GoTrue) trong `playwright.auth.config.ts`.
  - Cập nhật `.github/workflows/quality.yml`: `npx playwright install --with-deps chromium webkit` và thêm bước `npm run test:m10:recovery` cạnh `npm run test:m09:recovery`.
- **Bằng chứng kiểm thử local (trên source 13.09 cuối):**
  - `python scripts/integration_db.py M10CrossModuleContractsTests`: **2/2 PASS (`24,412 s`)**.
  - `npm run lint`: **PASS (`0` warning, `45,49 s`)**; `npm run typecheck`: **PASS (`6,51 s`)**; `git diff --check`: **PASS (`0,1 s`)**.
  - Full `vitest run`: **72/72 tệp, 417/417 PASS (`7,2 s`)**.
  - `npm run test:requirements`: **18/18 PASS (`1,001 s`)**.
  - `npm run test:recovery:artifact`: **5/5 PASS (`103,5 ms`)**.
  - `npm run test:m10:recovery`: **`M10_RECOVERY_DRILL_PASS {"tables":203,"assets":1,"migrations":422}` (`11,8 s`)**.
  - Full `playwright.auth.config.ts` (`http`, `desktop`, `mobile`, `mobile-webkit`) trên DB synthetic `ourspace_e2e_1309` (tự xóa): **72/72 PASS (`3,9 m`, tổng `248,48 s`)** + `preferences.spec.ts --project=mobile-webkit` trên `ourspace_e2e_1309_pref` (tự xóa): **1/1 PASS (`5,8 s`, tổng `21,72 s`)** → **73/73 PASS**.
  - Giới hạn môi trường: `Desktop Chrome`, `Pixel 7` và `iPhone 14 WebKit` là **trình duyệt mô phỏng**, **khác thiết bị vật lý thật**. `audit_repository.py` trên Windows chậm do spawn `git cat-file` từng blob; chạy đầy đủ trong job `application` của Quality CI `ubuntu-24.04`.
- **Trạng thái push / Quality CI:** Đang chuẩn bị commit `Stage: 13.09`, push `origin/master` và dispatch **Quality CI**.
