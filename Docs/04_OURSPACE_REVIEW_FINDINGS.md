# OUR SPACE — INDEPENDENT REVIEW FINDINGS

## Review Overview

- Last reviewed commit: `a35a17a5f480b4a9535dc10bf8ab9076eaac1dd5` (`docs(m05): record event attendance verification`)
- Last review timestamp: 2026-12-10 (Asia/Saigon)
- Current stage: Stage 05 — M01 Photobook; M02 export reconciliation continues
- Overall assessment: No code findings remain open. REV-0034 is fixed pending review of its retry regression in CI. REV-0033 is verified fixed. Local task acceptance review on 2026-12-11 found REV-0035 (lease session expiry during lock contention); its additive fix has targeted regression evidence and awaits independent review/final gates. Six findings remain fixed pending review/evidence (REV-0004, REV-0007, REV-0008, REV-0015, REV-0034, REV-0035); twenty-nine are verified fixed. REV-0015 has an hourly GitHub Actions cleanup workflow prepared and disabled by default; production secrets, schedule activation, and live monitoring/retry evidence remain outstanding. REV-0004 production bucket provisioning, REV-0007 production worker supervision, and REV-0008 managed runtime memory/concurrency policy also remain deployment evidence gaps. REV-0029's audience ACL, REV-0030's Diary pagination, REV-0031's current-Page template preview/replacement/recovery, and REV-0032's bounded HEIC processing were verified with code and regression coverage. M01 P0 and the full project remain incomplete.
- Open Critical: 0
- Open High: 0
- Open Medium: 0
- Open Low: 0
- Fixed Pending Review: 6 (REV-0004, REV-0007, REV-0008, REV-0015, REV-0034, REV-0035)
- Verified Fixed: 29
- Unreviewed commit count at reviewed target: 0


## Review Coverage

| Review Session | Base SHA | Reviewed Through SHA | Commit Count | Tasks Reviewed | Status |
|---|---|---|---:|---|---|
| 2026-12-10 incremental review | `1768f4e18ebd7d1946acdf1a61e9840d2e6bf3af` | `a35a17a5f480b4a9535dc10bf8ab9076eaac1dd5` | 91 | OS-PSYPXN, OS-7HRAJG, OS-55GKKR, OS-9Y9J84, OS-CTCTJ8, OS-JRKR4F, OS-68K8M2, OS-0R24VX, OS-TD7CCM, OS-GJ9H88, OS-KWJK9P, OS-R6FW5Z, OS-E4R0M2, OS-VZJ8T8, OS-3W0Y2C, OS-797QGY, OS-3TJ4X5, OS-PGDY0J, OS-NMH3YD, OS-S98Z2H, OS-4C2F6D, OS-SBT0RV, OS-CES984, OS-HE7ZNY, OS-HXBW88, OS-8TFAJE, OS-G99V7D, OS-M7BWAS, OS-T5F9HB, OS-GW3T44, OS-3FTK60, OS-YBH230, OS-KSCG70, OS-860E0F, OS-JJR7JW, OS-F73FKA, OS-R5XMH6, OS-CTFRJY, OS-96YG6Z, OS-59N85E | Complete |


## Review History

- 2026-12-10, branch `master`, base `1768f4e`, target `a35a17a`. Reviewed all 91 individual commits in four chronological batches and reconciled the 218-path cumulative diff (16,164 additions / 4,042 deletions) against current Photobook and Calendar code and related Build Report stages.
- Final finding status reconciliation: REV-0033 is `VERIFIED_FIXED`; REV-0034's retry guard is corrected and its regression is awaiting CI verification.
- Reran unit tests (48 files / 247 passed) and `npm run typecheck`. Isolated Chromium harness verified REV-0033 on 1280px and 390px viewports. The same harness found the REV-0034 retry regression after a simulated 503. No DB-backed or full application E2E was run in this review.
- `git diff --check 1768f4e a35a17a` reports generated Knowns task-note EOF whitespace and one Calendar helper EOF whitespace issue. No database or migration was changed by the reviewer.


## Hồ sơ finding hiện hành

Bảng dưới đây là trạng thái tra cứu nhanh. Nội dung đầy đủ, bằng chứng và hướng xử lý được giữ trong hồ sơ stage tương ứng.

| ID | Finding | Stage | Mức độ | Trạng thái | Hồ sơ |
|---|---|---:|---|---|---|
| REV-0001 | Ambiguous finalization response can delete a completed export artifact | Stage 04 | MEDIUM | VERIFIED_FIXED | [Hồ sơ](ReviewFindings/Stage-04-Media-Library.md) |
| REV-0002 | A streamed overlength media response fails the entire export | Stage 04 | MEDIUM | VERIFIED_FIXED | [Hồ sơ](ReviewFindings/Stage-04-Media-Library.md) |
| REV-0003 | Aggregate export limit is checked after reading the next object | Stage 04 | MEDIUM | VERIFIED_FIXED | [Hồ sơ](ReviewFindings/Stage-04-Media-Library.md) |
| REV-0004 | Production export bucket provisioning is not verified | Stage 04 | MEDIUM | FIXED_PENDING_REVIEW | [Hồ sơ](ReviewFindings/Stage-04-Media-Library.md) |
| REV-0005 | Worker lease can expire during a valid export | Stage 04 | MEDIUM | VERIFIED_FIXED | [Hồ sơ](ReviewFindings/Stage-04-Media-Library.md) |
| REV-0006 | Artifact delivery lacks full execution-time ACL E2E verification | Stage 04 | MEDIUM | VERIFIED_FIXED | [Hồ sơ](ReviewFindings/Stage-04-Media-Library.md) |
| REV-0007 | Export worker runner is not wired into a managed runtime | Stage 04 | MEDIUM | FIXED_PENDING_REVIEW | [Hồ sơ](ReviewFindings/Stage-04-Media-Library.md) |
| REV-0008 | Export buffering can multiply peak memory use | Stage 04 | MEDIUM | FIXED_PENDING_REVIEW | [Hồ sơ](ReviewFindings/Stage-04-Media-Library.md) |
| REV-0009 | Export progress listing needs an additive migration | Stage 04 | HIGH | VERIFIED_FIXED | [Hồ sơ](ReviewFindings/Stage-04-Media-Library.md) |
| REV-0010 | Export cancellation path needs race verification | Stage 04 | HIGH | VERIFIED_FIXED | [Hồ sơ](ReviewFindings/Stage-04-Media-Library.md) |
| REV-0011 | Media export omits required album and media metadata | Stage 04 | HIGH | VERIFIED_FIXED | [Hồ sơ](ReviewFindings/Stage-04-Media-Library.md) |
| REV-0012 | Export cannot cover the full authorized media library | Stage 04 | HIGH | VERIFIED_FIXED | [Hồ sơ](ReviewFindings/Stage-04-Media-Library.md) |
| REV-0013 | Batch export jobs cannot include requested variants | Stage 04 | HIGH | VERIFIED_FIXED | [Hồ sơ](ReviewFindings/Stage-04-Media-Library.md) |
| REV-0014 | Expired export jobs remain marked ready | Stage 04 | HIGH | VERIFIED_FIXED | [Hồ sơ](ReviewFindings/Stage-04-Media-Library.md) |
| REV-0015 | Expired M02 export cleanup is not scheduled | Stage 04 | MEDIUM | FIXED_PENDING_REVIEW | [Hồ sơ](ReviewFindings/Stage-04-Media-Library.md) |
| REV-0016 | Photobook create UI silently limits text fields | Stage 05 | MEDIUM | VERIFIED_FIXED | [Hồ sơ](ReviewFindings/Stage-05-Photobooks-Diary.md) |
| REV-0017 | Failed library-part checkpoint can orphan an uploaded ZIP | Stage 04 | MEDIUM | VERIFIED_FIXED | [Hồ sơ](ReviewFindings/Stage-04-Media-Library.md) |
| REV-0018 | Published Photobooks are unreadable to Viewers | Stage 05 | HIGH | VERIFIED_FIXED | [Hồ sơ](ReviewFindings/Stage-05-Photobooks-Diary.md) |
| REV-0019 | Whitespace-only Photobook title has no validation feedback | Stage 05 | MEDIUM | VERIFIED_FIXED | [Hồ sơ](ReviewFindings/Stage-05-Photobooks-Diary.md) |
| REV-0020 | Photobook privacy E2E is not run in CI | Stage 05 | MEDIUM | VERIFIED_FIXED | [Hồ sơ](ReviewFindings/Stage-05-Photobooks-Diary.md) |
| REV-0021 | Soft-deleting a Page changes an existing Published snapshot | Stage 05 | MEDIUM | VERIFIED_FIXED | [Hồ sơ](ReviewFindings/Stage-05-Photobooks-Diary.md) |
| REV-0022 | A restored Page cannot be deleted a second time | Stage 05 | MEDIUM | VERIFIED_FIXED | [Hồ sơ](ReviewFindings/Stage-05-Photobooks-Diary.md) |
| REV-0023 | A disconnected Editor can still publish a Photobook | Stage 05 | HIGH | VERIFIED_FIXED | [Hồ sơ](ReviewFindings/Stage-05-Photobooks-Diary.md) |
| REV-0024 | Page reorder silently stops at 1,000 Pages | Stage 05 | MEDIUM | VERIFIED_FIXED | [Hồ sơ](ReviewFindings/Stage-05-Photobooks-Diary.md) |
| REV-0025 | Revoked collaborator continues receiving live Page updates | Stage 05 | HIGH | VERIFIED_FIXED | [Hồ sơ](ReviewFindings/Stage-05-Photobooks-Diary.md) |
| REV-0026 | Editor can show Saved while a newer update is still pending | Stage 05 | MEDIUM | VERIFIED_FIXED | [Hồ sơ](ReviewFindings/Stage-05-Photobooks-Diary.md) |
| REV-0027 | Expired media blocks the entire Trash Center purge | Stage 03 | MEDIUM | VERIFIED_FIXED | [Hồ sơ](ReviewFindings/Stage-03-Shared-Platform.md) |
| REV-0028 | Media registration SQL call has a parameter-count mismatch | Stage 04 | LOW | VERIFIED_FIXED | [Hồ sơ](ReviewFindings/Stage-04-Media-Library.md) |
| REV-0029 | Diary snapshot can link M02 images the destination audience cannot read | Stage 05 | MEDIUM | VERIFIED_FIXED | [Hồ sơ](ReviewFindings/Stage-05-Photobooks-Diary.md) |
| REV-0030 | Diary timeline silently hides entries after the first 200 | Stage 05 | MEDIUM | VERIFIED_FIXED | [Hồ sơ](ReviewFindings/Stage-05-Photobooks-Diary.md) |
| REV-0031 | PB-08 does not preview applying a template to the current Page | Stage 05 | HIGH | VERIFIED_FIXED | [Hồ sơ](ReviewFindings/Stage-05-Photobooks-Diary.md) |
| REV-0032 | HEIC decoding does not enforce the configured processing timeout | Stage 04 | MEDIUM | VERIFIED_FIXED | [Hồ sơ](ReviewFindings/Stage-04-Media-Library.md) |
| REV-0033 | Page navigation can discard an unsaved canvas draft | Stage 05 | MEDIUM | VERIFIED_FIXED | [Hồ sơ](ReviewFindings/Stage-05-Photobooks-Diary.md) |
| REV-0034 | Layout save retry is blocked by its own pending state | Stage 05 | MEDIUM | FIXED_PENDING_REVIEW | [Hồ sơ](ReviewFindings/Stage-05-Photobooks-Diary.md) |
| REV-0035 | A session can expire while waiting and still change an element lease | Stage 05 | MEDIUM | FIXED_PENDING_REVIEW | [Hồ sơ](ReviewFindings/Stage-05-Photobooks-Diary.md) |

## Nhật ký review

Đọc nhật ký mới nhất trước khi tiếp tục; mỗi file giữ nguyên checkpoint theo ngày và bằng chứng/commit đã ghi nhận.

- [Review 2026-12-02](ReviewFindings/History/2026-12-02.md)
- [Review 2026-12-03](ReviewFindings/History/2026-12-03.md)
- [Review 2026-12-04](ReviewFindings/History/2026-12-04.md)
- [Review 2026-12-08](ReviewFindings/History/2026-12-08.md)
- [Review 2026-12-10](ReviewFindings/History/2026-12-10.md)

## Cách sử dụng

- Khi tiếp tục Goal, đọc chỉ mục này và nhật ký review mới nhất. Đọc đầy đủ hồ sơ chứa finding đang `OPEN` hoặc `FIXED_PENDING_REVIEW`, rồi mở hồ sơ stage liên quan trước khi sửa.
- Khi cập nhật finding, sửa hồ sơ stage tương ứng và đồng bộ trạng thái/count/link tại chỉ mục. Ghi checkpoint mới vào file lịch sử theo ngày hiện tại; không xóa hoặc viết lại log đã ghi.
- Review Findings là bằng chứng kiểm tra, không thay thế BRD, Dxx/DEC hoặc yêu cầu nghiệp vụ đã duyệt.

## Follow-up implementation review — 2026-12-10

- Re-read the Photobook dirty-state reporting and refresh/navigation paths. Compared pending-command retry guards for layout, transform, layer state, image crop, text, typography, background, shape style and element creation. REV-0034 is specific to layout; adjacent retry handlers exempt pending state during retry.
- Cross-checked Calendar Week, Day and Agenda date ranges, overnight event selection and timezone display against the M05 BRD. Traced Event Detail invite/RSVP through authenticated HTTP handlers to attendance SQL. The visible date ranges fit the database query bound, and the RSVP write checks the actor's invitation and current event readability. No additional confirmed issue emerged from this pass.
- These extra paths received static review. The prior isolated Chromium reproduction and unit/typecheck results are listed in Review History. No full application E2E or database-backed suite was run here.
