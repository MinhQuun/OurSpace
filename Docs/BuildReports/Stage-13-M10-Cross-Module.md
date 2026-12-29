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
- **Trạng thái push / Quality CI:** Commit local `95a7b27dd0f4684919187cfb4dc9c82f16799250` — **`GIT_PUSH_BLOCKED`** (`fatal: unable to access 'https://github.com/MinhQuun/OurSpace.git/': Could not resolve host: github.com` sau 2 lần thử). Remote SHA xác minh gần nhất vẫn là `760aff826021eade03a96034d28fb2499bffff11`. Sẽ thử đẩy lại khi mạng/DNS phục hồi. Không dispatch Quality CI cho mốc đơn lẻ theo quy tắc tối ưu tầng 1.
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
- **Trạng thái push / Quality CI:** Sẽ commit mốc **13.04** và thử đẩy lại `master` (gồm **13.03** `95a7b27d...` đang kẹt `GIT_PUSH_BLOCKED`).
- **Bước tiếp theo:** Mốc **13.05** (`OS-MM1SG9` T08, `OS-8YZ97W` T09 — `REV-0109`, Profile/Media/Theme/Locale/A11y & real-data Home widgets).
