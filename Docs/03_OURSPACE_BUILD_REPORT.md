# Our Space — Build Report Index

Updated 2026-12-21 (Asia/Saigon). Product acceptance is tracked separately from implementation evidence.

> Đây là chỉ mục tiến độ chung. Mở báo cáo stage trong bảng để xem lịch sử triển khai và bằng chứng chi tiết.

## Workspace and authority

- Workspace: `D:/MinhQuun/Tmp/OurSpace`.
- Repository: `https://github.com/MinhQuun/OurSpace`, PUBLIC expressly approved by Product Owner.
- Current development branch: `master` (new Product Owner objective, 2026-10-23). Previous `codex/ourspace-build` preserved; base commit `ae050dfd8e8cafb0cbb4670269fef58999cb8dbe`.
- Existing uncommitted Goal V1.1 additions retained; PUBLIC amendment supersedes private-repository gates only. Application Authentication/Authorization requirements remain.
- No production, billing, cloud account secrets, force push or history rewrite authorized/performed. Fast-forward recovery into master explicitly authorized and completed.

## Stage status

| Stage | Status | Evidence / remaining work | Detailed report |
|---|---|---|---|
| 00 | DONE | Audit and registry pushed and verified; source mappings retain explicit unresolved statuses  | [Stage 00](BuildReports/Stage-00-Workspace-Audit.md) |
| 01 | DONE | Local app/DB/Auth, seed, migrations, policy/ownership foundations and hosted CI verified  | [Stage 01](BuildReports/Stage-01-Platform-CI.md) |
| 02 | DONE (POC gate) | Real Auth/MFA/pairing/ACL/storage/realtime security evidence and full regression; see STAGE02_SECURITY_REVIEW.md. Full M10/domain P0 remains later stages  | [Stage 02](BuildReports/Stage-02-Security-Foundation.md) |
| 03 | DONE | Shared-platform/M10 journeys complete: own profile, field sharing, Couple Profile, preferences, notification center/preferences/Quiet Hours, personalized home, Privacy Inspector, Trash Center, export section artifacts, backup/restore center schemas, notification source ACL. Remaining: domain integration in Stage 13; full export/backup/restore artifact workflows depend on domain modules  | [Stage 03](BuildReports/Stage-03-Shared-Platform.md) |
| 04 | IN_PROGRESS | M02 implementation is recorded complete; formal sign-off remains open for REV-0004/0007/0008 production evidence and reviewer-owned REV-0015 recurring-schedule/monitor/retry evidence. No production schedule/service was configured  | [Stage 04](BuildReports/Stage-04-Media-Library.md) |
| 05 | DONE | Stage 05 completed all 121 Stage 05 and related M01 tasks. Three independent read-only reviewers accepted the 13 previously open task scopes on source `7234373a227655bb63e678c741c4f323352237fa`. All 17 findings are VERIFIED_FIXED, including REV-0034/0035/0036. Local gates passed lint, typecheck, build, 295 unit tests, 18 requirements, 118 PostgreSQL tests (42 M01), both WebSocket probes, 44 authenticated M01 E2E cases (22 desktop and 22 mobile, with two CI-only probes skipped), and 2/2 isolated recovery checks. Quality #728 passed 38/38 on source `7234373a`. CI-tested source checkpoint `5174a37d9b28b15edc6d68a84380199e0a0cedb1` was verified on local and remote master. Quality #732 passed all 39 steps on that exact SHA, including the new Calendar attendance E2E. See [P0 audit](ReviewFindings/Stage-05-P0-Gap-Audit.md). | [Stage 05](BuildReports/Stage-05-Photobooks-Diary.md) |
| 06 | IN_PROGRESS | Quality #736/#737 passed on earlier SHAs. Quality #738 failed on base `4d77958b991fc3619a60f45e802a96cbb3a3f602` when `auth:start` could not bind occupied Mailpit port `55434`; auth suites were skipped. Quality #739 completed with failure on checkpoint `33053c2f5b103f639a18319c3a4488ac3d5e1ed8`: Calendar attendance E2E found duplicate RSVP status text. The current 06.12.1 source adds owner/editor versioned edits and timezone-aware reminder rescheduling with migrations 0296–0298; focused PostgreSQL passed 1/1, Event Detail/DST-fold E2E and attendance E2E each passed desktop and Pixel 7 (2/2), and independent review verified ACL/replay and offset fixes. Lint, typecheck, build, 315 unit tests and 18 requirements checks passed. The duplicate status is removed in the current diff; exact-source Quality must rerun after push. Trash/restore, M03/M04 link lifecycle, search/export and remaining M05 task families are still open. See [Stage 06 P0 audit](ReviewFindings/Stage-06-P0-Gap-Audit.md) and [Stage 06](BuildReports/Stage-06-Couple-Calendar.md). | [Stage 06](BuildReports/Stage-06-Couple-Calendar.md) |
| 07 | NOT_STARTED | M03  | Tạo file khi bắt đầu |
| 08 | NOT_STARTED | M04  | Tạo file khi bắt đầu |
| 09 | NOT_STARTED | M06  | Tạo file khi bắt đầu |
| 10 | NOT_STARTED | M07  | Tạo file khi bắt đầu |
| 11 | NOT_STARTED | M08  | Tạo file khi bắt đầu |
| 12 | NOT_STARTED | M09  | Tạo file khi bắt đầu |
| 13 | NOT_STARTED | Cross-module M10  | Tạo file khi bắt đầu |
| 14 | NOT_STARTED | Full P0, hardening, restore  | Tạo file khi bắt đầu |
| 15 | NOT_STARTED | Deployment preparation and handoff  | Tạo file khi bắt đầu |

## Trạng thái hiện hành

- Môi trường gần nhất được ghi nhận: Windows PowerShell, Node 20.20.2, Python 3.11.1; Docker local access was granted for the synthetic Stage06.8.1 PostgreSQL run and the disposable DB suite completed successfully.
- Stage 04 còn chờ bằng chứng sign-off được nêu trong bảng; Stage 05/M01 đang hoàn thiện các nhóm P0 còn thiếu trong gap audit và kiểm tra từng mốc trên source cuối; Stage 06/M05 remains in progress. OP-01–OP-07 vẫn là đề xuất chưa duyệt.
- Checkpoint đổi tên SQL theo nghiệp vụ và kết quả kiểm kê/nâng cấp cục bộ nằm trong [báo cáo Stage 01](BuildReports/Stage-01-Platform-CI.md); xem [quy tắc SQL](06_OURSPACE_SQL_RULES.md) khi viết migration hoặc truy vấn mới.
- Git branch is `master`; the pushed checkpoint `f3fc73a08fb252e8dd44d5c2862820265023fcba` passed Quality #735 (`50760904841`) across all jobs. The current worktree adds scoped recurrence title/description edits (migration 0290); fresh synthetic PostgreSQL E2E passed desktop/mobile 2/2 after fixing a mobile checkbox hit-target overlap. This worktree has not yet been committed or pushed. RSVP task OS-59N85E is done on exact-source Quality and fresh E2E evidence. Continue Stage 06/M05 tasks only.

## Quy tắc sử dụng chỉ mục và báo cáo stage

- File này giữ trạng thái toàn cục, môi trường, Git, blocker và bước tiếp theo. Nhật ký task, bằng chứng kiểm thử và commit chi tiết nằm trong báo cáo stage được liên kết ở bảng trạng thái.
- Khi bắt đầu một stage chưa có file, tạo `Docs/BuildReports/Stage-XX-<ten-nghiep-vu>.md` theo tiêu đề stage trong Goal, ghi checkpoint đầu tiên vào đó và thêm liên kết vào bảng trên. Không tạo sẵn file rỗng.
- Sau mỗi mốc tính năng đầu-cuối, cập nhật nhật ký stage trong working tree với kiểm thử và SHA đã xác minh. Gom các thay đổi báo cáo vào commit tính năng kế tiếp; nếu stage dừng/kết thúc trước mốc sau, tạo một commit checkpoint tổng hợp. Chỉ sửa bảng/trạng thái ở chỉ mục khi trạng thái toàn cục, stage hiện hành hoặc bước tiếp theo thay đổi.
