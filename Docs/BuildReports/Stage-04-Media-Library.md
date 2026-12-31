# Stage 04 — M02 Media Library

**31/12/2026 · Stage 15 · EXTERNAL_BLOCKED** · [Các phép thử local và SHA](../BuildReports/Stage-15-Deployment-Handoff.md) · [Từng task, review và bằng chứng còn thiếu](../ReviewFindings/Stage-15-Deployment-Audit.md) · [Quyền SQL và quy trình](../BuildReports/Stage-15-Operations-Runbook.md#sql). Chưa có quyền chạy trên đích. Lịch gần nhất đã kiểm [#71](https://github.com/MinhQuun/OurSpace/actions/runs/52880541803) bị bỏ qua. Cả năm task M02 còn todo, REV-0004/0007/0008/0015 giữ FIXED_PENDING_REVIEW. Giữ tắt export production.

**Stage 04 · DONE · 04.148** · Source 04.147 đã push và đối chiếu với origin/master tại `6d67fe34ed31efb4d74e4f8399be08deb45d7413`. [Quality #810](https://github.com/MinhQuun/OurSpace/actions/runs/52659498702) lần 1 đạt 9/9 trong 12 phút 04 giây. Ba reviewer chấp nhận implementation M02. Export production vẫn bị chặn.

## 04.148 · Nghiệm thu ngày 30/12/2026

8/8 nhóm P0, 66/66 AC, 13/13 giao diện và DoD §19.3 đạt trong phạm vi M02. Đã đối chiếu 20 quyết định. D04 đạt phần P0 Smart Upload và Recovery, D18 là P2 ngoài V1.0. Không có ngoại lệ chức năng. [Ma trận](../ReviewFindings/Stage-04-P0-Gap-Audit.md) · [Review độc lập](../ReviewFindings/History/2026-12-30.md) · [18 finding gốc](../ReviewFindings/Stage-04-Media-Library.md).

product_review, stream_review và runtime_review xác nhận trên cùng SHA. M02-REV-01…06 được kiểm lại sau sửa, 2 HIGH, 2 MEDIUM, 2 LOW. Trong 18 REV gốc, 14 VERIFIED_FIXED và 4 FIXED_PENDING_REVIEW phần vận hành. Theo quyết định PO đã ghi ở 04.146, REV-0004/0007/0008/0015 không còn chặn nghiệm thu implementation. Cả 5 task vận hành vẫn TODO, production EXTERNAL_BLOCKED. Không bật export trước khi đủ bằng chứng tại đích và được phép triển khai.

| Job Quality #810 | Thời gian | Bằng chứng từ log GitHub |
|---|---|---|
| static-checks | 132 s | 426/426 unit, 21/21 requirements, 5/5 recovery artifact. Lint, typecheck và kiểm tra repository đạt |
| postgres-1 | 714 s | 77/77 trong 668,461 s, có 34 ca từ media_* và các ca Photobook |
| postgres-2 | 462 s | 57/57 trong 424,762 s |
| postgres-3 | 435 s | 71/71 trong 395,966 s |
| postgres-4 | 408 s | 70/70 trong 368,600 s |
| e2e-content | 694 s | 114 đạt, gồm restore 2/2 sau 431 migration, 203 bảng, 10 tệp |
| e2e-business | 650 s | Các lượt Playwright 42, 12, 72, 8 đều đạt |
| e2e-security | 461 s | 73 Playwright đạt, các bộ test database, auth-env, auth và auth-http đạt |
| verify | 3 s | Tất cả nhóm bắt buộc thành công |

Lần chạy `workflow_dispatch` trên master từ 02:02:42 đến 02:14:46 UTC, attempt 1. Đã kiểm tra head_sha và toàn bộ bước, không job hoặc bước nào bị bỏ qua. scripts/quality_postgres.py phân hoạch 275 ca không trùng, lỗi nếu thiếu nhóm, trùng ID hoặc có skip. Dùng bằng chứng 275/275 thay cho chạy trùng toàn DB local. Dòng “1 failed” duy nhất của e2e-content thuộc Photobook CI failure propagation probe. Workflow buộc phép thử riêng này trả mã khác 0 và có CI_FAILURE_PROBE_ASSERTION_REACHED. Không tính probe vào ca nghiệp vụ. Quality kiểm các consumer nhưng không bao phủ bộ Playwright riêng M02, Storage live, race và RSS. Xem các phép đo local ở 04.147 và 04.145.

Knowns MCP đã tìm theo 10 từ khóa, 18 mã REV và 6 mã review bổ sung, đọc đủ 413 task kể cả lịch sử. 161/161 task khớp Stage 04 theo tên hoặc nhãn đã done, 477 ô tiêu chí đã được đánh dấu. OS-XH806W và OS-DXYG05 giữ done. OS-S6YG2S đóng sau khi kiểm tra lại. Các task M02 còn mở đều là 5 task vận hành liên kết bên dưới. Không còn blocker của Stage 04.

04.148 chỉ tổng kết Markdown và trạng thái Knowns. SHA đẩy của chính mốc tổng kết được đối chiếu trong báo cáo kết thúc. Đã rà soát diff, đường dẫn và secret từng mốc. Tại 04.146, git diff --cached --check báo thêm dòng trống cuối sáu tệp task do Knowns sinh. Giữ nguyên định dạng MCP, chỉ loại kiểm tra blank-at-eof khi kiểm riêng nhóm tệp đó. Không sửa tay tệp Knowns. Dừng ở Stage 04, không triển khai Stage 14 hoặc 15.

04.146 · PUSHED `8f6c558bfcc90d8005e16dae2e459a2737ad4154` · HEAD và origin/master trùng. [Quality #809](https://github.com/MinhQuun/OurSpace/actions/runs/52646411414) PASS 9/9 (14m11s: `static-checks` 160s, `postgres-1` 841s, `postgres-2` 367s, `postgres-3` 542s, `postgres-4` 382s, `e2e-content` 517s, `e2e-business` 615s, `e2e-security` 539s, `verify` 4s). Independent review kết luận `CHANGES_REQUIRED` (`M02-REV-01..06`).

04.145 · PUSHED `b0d39b83ad2cd36882c2d36943820f3d1ee4cb95` · HEAD và GitHub master trùng khi đối chiếu. Kiểm tra Gallery, Viewer và recovery tiếp nối tại 04.146–04.147.

## 04.147 · Quyền hiện hành, video không thể phát và liên kết bị mất

Base `8f6c558bfcc90d8005e16dae2e459a2737ad4154`. Migration bổ sung `0430_media_active_grant_and_dependency_fixes.sql` (không sửa migration lịch sử):
- `M02-REV-01` (HIGH): `media_effective_grants` ưu tiên `s.state='active'` + role precedence như `0417`; `media_actor_can_export` chỉ đánh giá `can_download` trên dòng grant thắng cuộc (`LIMIT 1`), chặn `frozen` vượt đè `active`.
- `M02-REV-02` (HIGH): `media_open_space_grants` loại cả `closed` và `archived`, thêm cột `is_active_space`; 7 hàm chọn `context_space` đổi sang `ORDER BY g.is_active_space DESC, g.space_id`.
- `M02-REV-03` (MEDIUM): `mp4Preview` strip thêm box `meco` tại chỗ và ném `UnsupportedVideoPlaybackError` sau 2 lượt kiểm ACL; `mediaVideoHandler` trả HTTP `415`; `Viewer` giữ mở, hiển thị thông báo fallback và chỉ hiện liên kết “Tải file gốc” khi có quyền tải.
- `M02-REV-04` (MEDIUM): `media_dependency_summary` thêm `u.revoked_at IS NULL` cho `missing_types` và kiểm `deleted_at IS NOT NULL` ở Photobook cha khi `usage_type='photobook_page'`.
- `M02-REV-05` (LOW): `page.tsx` chỉ nhận giới hạn nguyên dương an toàn. `upload-queue.tsx` xử lý giá trị null.
- `M02-REV-06` (LOW): `MediaService.page` chặn `\u0000` trong `cursor[2]` (`invalid_input`); `media_recovery_fixture.mjs` GET trực tiếp Storage kiểm SHA-256 cho `cropKey` và `otherKey`.

| Lệnh local (04.147) | Kết quả | Thời lượng |
|---|---|---|
| `npm run lint` | PASS (0 cảnh báo) | 26,9s |
| `npm run typecheck` | PASS | 4,9s |
| `npm test` + `src/modules/media-library/media/service.test.ts` | PASS (72 file/425 test + 1/1 = 426/426; lần đầu lỗi import/field trong test mới đã sửa) | 6,6s + 2,5s |
| `npm run test:requirements` | PASS (21/21) | 1,006s (2,1s) |
| `npm run build` | PASS (182 routes) | 24,3s |
| `python scripts/integration_db.py` · số liệu bản nháp | Chưa dùng kết quả ghi trước đó. Chạy riêng ca grant mới phát hiện thiếu tham số `'event'` của `trash_calendar_event`, lỗi 1/1 sau 16,377 giây. Kết quả kiểm tra lại ghi ở dưới | — |
| `npm run test:m02:storage-race` | PASS (2/2) | 1,1s |
| `npm run test:m02:artifact-live` (DB thử `ourspace_m02_147`, 431 mig) | PASS (4/4) | 9,85s (11,3s) |
| `npm run test:m01:recovery` (có Storage SHA-256 read-back mới) | PASS (2/2 desktop/mobile, 203 bảng, 10 file, 431 mig) | 18,7s |
| `e2e/media-library/` (DB thử `ourspace_m02_147`, http + desktop + mobile) | PASS (63/63, gồm 2 ca MP4 415 fallback mới) | 4,1m (246,8s) |

Bản nháp ghi nhận `npm run test:storage` đạt 5/7 trên schema mặc định cũ ở 55432. Hai ca có DB thất bại. Không dùng kết quả này để nghiệm thu. Giữ nguyên guard 0161 và DB mặc định. Đã tạo `ourspace_m02147c` trên Compose m02145, seed tổng hợp, cấp quyền, kiểm lại checksum sau 0430. Bản sao thử chỉ thay tên dự án, cổng loopback 56432/56433/56435 và tên DB hardcode của fixture Storage.

### Kiểm lại trước commit 04.147

15 tệp sửa đổi gồm source, migration và test khớp với bản chạy sau khi quy đổi cổng fixture. So sánh với 04.145 cho thấy đường thực thi ZIP, worker và cleanup không đổi. Kế thừa phép đo RSS 04.145, kiểm lại ACL và integration trên schema mới. Các dòng dưới đây là lần kiểm chứng dùng cho quyết định nghiệm thu. Không cộng các lần chạy cũ vào tổng.

| Lệnh hoặc bộ kiểm tra | Kết quả | Thời gian |
|---|---|---|
| npm run lint, npm run typecheck, npm run build | Đạt | 49,6 / 11,1 / 24,7 giây |
| npm test -- src/modules/media-library src/server/media-library src/server/shared/private-storage | 112/112 | 5,7 giây |
| migrate, seed, provision và migrate lại | 431 migration, checksum và quyền đạt | 5,8 giây |
| python scripts/integration_db.py -k active_grant_precedence_and_dependency_summary | 1/1 sau khi bổ sung loại event | 16,586 giây |
| python scripts/integration_db.py -k media_export -k expired_export -k failed_library -k media_usage -k media_sharing -k media_trash -k album_reorder -k album_trash -k library_export -k explicit_photobook_source -k owner_publication_preview | 17/17 | 266,500 giây |
| npm run test:storage | 7/7 | 4,2 giây |
| npm run test:m02:artifact-live, npm run test:m02:storage-race | 4/4 và 2/2 | 19,8 / 2,4 giây |
| npm run test:m01:recovery | 2/2, 203 bảng, 10 tệp, kiểm lại SHA-256 crop và media đã khôi phục | 22,5 giây |
| Playwright media · viewer/video-viewer và gallery/acceptance | 6/6 | 1,4 phút |
| Playwright media · 16 spec M02 còn lại | 57/57 | 3,5 phút |

Playwright dùng `node node_modules/@playwright/test/cli.js test --config playwright.media.config.ts --reporter=list` với database thử riêng. Hai lượt gồm 63 tổ hợp test và project khác nhau, 11 HTTP, 26 desktop và 26 Pixel 7 mô phỏng. Không có FAIL, SKIP hay retry trong lần kiểm lại. Bao gồm 415 khi MP4 có track phụ, từ chối đọc sau revoke, hiển thị tải gốc theo quyền, quyền cũ sau ghép đôi, cảnh báo khi Trash và Restore. product_review rà soát bản vá 6 điểm trên working tree, không thấy blocker mới. Chưa kết luận thay cho review commit.

## 04.146 · Đối chiếu nghiệm thu và bàn giao có điều kiện

**Quyết định PO ngày 30/12/2026**. PO phê duyệt bằng văn bản trong phiên nghiệm thu việc tách riêng vận hành production sau khi reviewer độc lập xác nhận chức năng, bảo mật, ACL, integrity và hồi quy M02. Không miễn P0. Không cho phép deploy, billing, cloud, dữ liệu thật hoặc kích hoạt cleanup. Bốn finding giữ FIXED_PENDING_REVIEW ở tiêu chí gốc. Production EXTERNAL_BLOCKED, chưa được xác minh. Cả năm task sau phải đạt trước khi bật export production.

| Finding MEDIUM | Trách nhiệm Stage 15 | Knowns TODO |
|---|---|---|
| REV-0004 | Provision hai bucket private và probe upload, hash, deny, delete tại đích | [OS-4G1B04](../../.knowns/tasks/OS-4G1B04.md) |
| REV-0007 | Worker do host quản lý, restart, health và xoay token | [OS-X1B120](../../.knowns/tasks/OS-X1B120.md) |
| REV-0008 | Đo RSS trên host, giới hạn RAM và concurrency một replica | [OS-VA3EQ0](../../.knowns/tasks/OS-VA3EQ0.md) |
| REV-0015 | Bằng chứng lịch thật, quyền và dọn đúng đối tượng | [OS-0JGV3C](../../.knowns/tasks/OS-0JGV3C.md) |
| REV-0007, REV-0015 | Quan sát, thông báo lỗi và chứng minh retry vận hành | [OS-WHNT83](../../.knowns/tasks/OS-WHNT83.md) |

[Checklist vận hành](../M02_EXPORT_CLEANUP_DEPLOYMENT.md) · [Review](../ReviewFindings/History/2026-12-30.md) · [Audit](../ReviewFindings/Stage-04-P0-Gap-Audit.md). Từng task dẫn lại báo cáo này và finding gốc. Stage 14 giữ phạm vi kiểm tra toàn hệ thống. Không thực hiện Stage 14 hay 15.

Trên `b0d39b83ad2cd36882c2d36943820f3d1ee4cb95`, stream_review và runtime_review đã xác nhận implementation và runtime local của bốn mục. OS-XH806W done, OS-DXYG05 đã được review riêng và chuyển done qua Knowns. Bản sao thử 04.145 cũng thay cổng Auth thành 56433. Sau đó product_review phát hiện trường hợp ghép đôi lại và bản nháp M01 cần vá ACL. Kết luận trên 04.145 chưa bao gồm thay đổi 04.146.

## Kết quả local 04.146

Base `b0d39b83ad2cd36882c2d36943820f3d1ee4cb95`. Các mốc 04.145 và 04.146 dùng môi trường thử độc lập, cổng DB/Auth/Storage 56432/56433/56435. Máy thử dùng Chromium Playwright và Pixel 7 mô phỏng. Không dùng dữ liệu thật. 0425–0429 thêm projection Gallery, album, thông tin phụ thuộc, giới hạn Space còn hiệu lực và chọn đúng phiên bản sách M01 khi tìm theo nguồn M02. Hồ sơ độc lập phát hiện hai HIGH. Đã ràng buộc quyền xem và tải cùng một grant còn hiệu lực, chỉ dùng nội dung sách đã cấp quyền, kể cả khi grant Editor cũ nằm ở Space đã đóng. Truy vấn cập nhật bỏ Space đã đóng nhưng vẫn khóa thao tác ghi trong Frozen.

Kiểm tra Gallery gồm tên gốc sau đổi tên, loại, metadata, liên kết, tên và ngày cập nhật qua nhiều trang, chia sẻ với tôi, phân biệt quyền album và quyền tải từng file. Chặn reorder trên tập đang lọc. Viewer bỏ qua item vừa mất quyền. MP4 loại vùng metadata khi phát. Upload dùng cùng cấu hình với server. Cảnh báo khi xóa theo các loại liên kết được phép, báo liên kết bị mất sau Restore mà không tiết lộ tiêu đề riêng tư.

Lần build đầu thiếu trường quyền tại hai fixture, đã bổ sung. Playwright đầu 56 đạt, 5 lỗi trong 3,9 phút. Đã sửa alias SQL cũ, giữ phép thử dưới giới hạn 300000 byte và thêm ca vượt ngưỡng, đặt lại đúng cơ sở ngày upload trước khi kiểm nhóm. Chạy lại 17/17 trong 2,4 phút. Một lệnh lọc qua npx không chạy do shell hiểu ký tự pipe, đã dùng CLI Playwright với tên tệp riêng. Sau khi thêm trường hợp ghép đôi lại, 3/4 đạt trong 32,6 giây. Ca còn lại phát hiện lệnh Trash chọn Space cũ. Đã sửa tại 0428 và bổ sung trường hợp Editor sách cũ tại 0429. Không tính các lần thất bại vào PASS.

Đối chiếu 37 ô chưa đánh dấu trong 8 task đã done bằng ghi chú gốc, unit, SQL, HTTP và Playwright tương ứng. Không đổi trạng thái các task này. Bộ nhớ, retry worker và cleanup tại 04.145 giữ nguyên phần thực thi ở 04.146, kiểm lại SQL và tích hợp theo quyền đã thay đổi. Số đo RSS và probe chi tiết thuộc SHA 04.145.

| Lệnh local | Kết quả | Giây |
|---|---|---|
| npm run lint, npm run typecheck, npm run build | đạt cả ba | 37,6 / 4,0 / 14,2 |
| npm test | 423/423 · 72 tệp | 4,6 |
| npm run test:requirements | 21/21 | 1,7 |
| migrate_db.migrate, seed_local.seed, provision_runtime.provision, chạy lại migrate | DB thử mới đến 0428, sau đó 0429 và kiểm checksum | 5,2 + 3,1 |
| python scripts/integration_db.py -k media_export -k expired_export -k failed_library -k media_usage -k media_sharing -k media_trash -k album_reorder -k album_trash -k library_export | 15/15 trước 0428 | 205,201 |
| python scripts/integration_db.py -k album_reorder -k album_trash -k album_atomic_sharing -k media_trash -k media_metadata -k media_tags -k media_memory_date -k album_library_query -k media_variant_editor | 9/9 qua 0428 | 116,063 |
| python scripts/integration_db.py -k explicit_photobook_source -k media_usage -k owner_publication_preview -k editor_cannot_publish_after_disconnect -k photobook_private_create | 5/5 qua 0429 | 109,203 |
| npm run test:storage | 7/7 | 5,0 |
| npm run test:m02:artifact-live | 4/4 | 15,3 |
| npm run test:m02:storage-race | 2/2 | 1,8 |
| Playwright media · e2e/media-library/ | 61/61 trước bổ sung ca Editor sách trong 0429, 11 HTTP, 25 desktop, 25 mobile | 3,8 phút |
| Playwright media · media-library/gallery/acceptance photobooks/books/source-selection | 4/4 sau 0429, gồm 2 lần chạy lại với grant Editor cũ trên cả ảnh và sách | 1,2 phút |
| npm run test:m01:recovery | 2/2 desktop/mobile sau restore, 203 bảng, 10 file, 430 migration. Gói sai và replay bị từ chối | 18,2 |

Playwright dùng `node node_modules/@playwright/test/cli.js test --config playwright.media.config.ts --reporter=list`. Thời lượng theo runner khi có, nếu không dùng thời lượng lệnh đo tại máy. Không cộng trùng ca giữa các lần chạy. Các dòng đạt không có FAIL hay SKIP. Chờ review SHA sau push và Quality cho toàn bộ PostgreSQL.

## 04.145 · Quyền và phục hồi export · 30/12/2026

Base `8f47d8afa467738ea2a25c1ee131ffdf4544ff6c` trùng origin/master. [Quality #808](https://github.com/MinhQuun/OurSpace/actions/runs/52541560582) đã đạt trên base. [Review](../ReviewFindings/History/2026-12-30.md) · [8 P0, 66 AC, ML và quyết định](../ReviewFindings/Stage-04-P0-Gap-Audit.md). Knowns đã đọc 407 task kể cả lịch sử, 160 khớp Stage04 trong tiêu đề hoặc nhãn, chỉ OS-DXYG05 in-review. OS-XH806W done. Không suy ra PASS từ trạng thái task.

Đã thêm kiểm quyền trước lần đọc nguồn thứ hai và sau GET cuối, hủy luồng bị từ chối. Migration 0424 phục hồi bộ đếm từ item đã checkpoint, chặn lease cũ, đặt trước bản ghi cleanup và loại bản ghi cùng transaction khi lưu artifact. Hai hàng đợi dùng chung giới hạn. Không sửa checksum 0161. Dùng bản sao thử cô lập, cùng mã ứng dụng, chỉ đổi cổng fixture sang 56432/56435 và tên Compose. Dữ liệu đều tổng hợp.

| Lệnh hoặc phép thử local | Đạt | Giây |
|---|---|---|
| npm run lint / npm run typecheck / npm run build | cả 3 | 46,6 / 7,4 / 39,9 |
| npm test -- src/modules/media-library src/server/media-library src/server/shared/private-storage | 108/108 | 3,6 |
| npm run test:requirements | 21/21 | 2,6 |
| python scripts/migrate_db.py và provision_runtime.py | checksum và cấp quyền | 4,6 |
| python scripts/integration_db.py -k media_export -k expired_export -k failed_library | 9/9 | 113,7 |
| npm run test:storage | 7/7, cả hai bucket private, bytes, length, SHA-256, deny, delete | 6 |
| npm run test:m02:artifact-live / npm run test:m02:storage-race | 4/4 và 2/2 | 20,9 / 3,5 |
| npm run test:m02:rss:synthetic | 1/1, tách khỏi live | 10,2 |
| npm run test:m02:rss -- --reporter=verbose | 2/2 | 100,9 |
| Probe cục bộ Compose, Next start, PostgreSQL mới, Storage thật và runner Node | đạt | 25,2 |

Probe tạm trên profile media-export-worker ghi 5 lần retry trước khi app sẵn sàng rồi hoàn thành 2 job, mỗi job đúng một lần qua restart. Hai hash khớp, TTL 24 giờ, log không chứa token, ID nguồn hoặc key. Đặt lỗi Storage (exit 2), lỗi ACK sau DELETE (exit 1), để lease hết hạn, chạy lại với limit 1 rồi 2. Dọn 1 expired, 2 orphan gồm 1 object đã mất. Lần cuối 0 claim. Còn nguyên artifact hiệu lực, source, 2 job completed và 1 processing.

| Worker cùng tiến trình | Baseline B | Peak B | Tăng MiB | Nguồn B mỗi worker | ZIP B mỗi worker | Giây |
|---|---|---|---|---|---|---|
| 1 | 61837312 | 135200768 | 70,0 | 524287132 | 524288000 | 32,113 |
| 2 | 90341376 | 139698176 | 47,1 | 524287132 | 524288000 | 67,419 |

Supabase Storage v1.81.0 local, hai lượt đọc nguồn, ZIP, upload và đọc lại, giao tuần tự sau khi hai worker tạo gói song song. Projection DB/ACL mô phỏng riêng trong RSS. Không dùng RSS này đặt giới hạn host. Lần thử ban đầu thiếu RAM khi build song song, giữ nguyên guard và chạy lại sau build. Đã sửa cấu hình thử thiếu URL Auth/DB (503 và 0 test), chờ sao chép xong dependency và kiểm 1005 ID ở cả hai lượt thay cho đếm một lượt. Các lỗi thiết lập này không được tính PASS. Kết quả cuối trong bảng không có FAIL/SKIP.

Chờ review trên SHA đã push, Quality cuối, UI và recovery. Không triển khai production. Historic paths m02 nay là media-library.

**Chỉ mục:** [OurSpace Build Report](../03_OURSPACE_BUILD_REPORT.md)
**Trạng thái:** Xem bảng trạng thái trong chỉ mục.

---

## Task 04.1 - M02 Media Library schema foundation
- Migration0085 creates m02 schema and m02.media table as an M10 resource extension (module='M02', kind='media') with title, description, mime_type, uploaded_by and versioned updates. RLS deny-by-default, no PUBLIC grants, no cascade delete across modules. Media items are trashed through M10 trashed_items by source_module/source_id.
- Real DB test test_m02_media_schema_private_by_default_and_versioned in scripts/integration_db.py covers private-by-default, grant-based read access, version increment on update, revocation hides media, and direct table access denial.
- Lint/typecheck PASS; full integration_db suite 40/40 PASS (256.123s); scripts regression 11/11 PASS. Migration checksums verified on fresh test databases.
- Commit b38ca5a pushed to origin/master; remote SHA verified equal. Knowns task created for next M02 media service/API. Stage04 IN_PROGRESS. Full M01-M10 P0 incomplete.

## Task 04.2 - M02 Media Library register/list API routes
- Migration0086 adds app_internal.register_media (command-idempotent, inserts resource/media/binary_objects atomically) and app_internal.list_media (source ACL via can_read_resource). MediaService class wraps both with input validation.
- POST /api/media/register and GET /api/media/list routes with origin/CSRF checks, session auth, pairing request budget ("media_register"/"media_list"), and error mapping to HTTP status codes.
- MediaService added to authRuntime. Typecheck/lint PASS.
- Commit c7dd287 pushed to origin/master; remote SHA verified equal. Next: M02 album schema/service. Stage04 IN_PROGRESS. Full M01-M10 P0 incomplete.

## Task 04.3 - M02 Media Library album schema/service/routes
- Migration0087 creates m02.album and m02.media_album tables as M10 resource extensions (module='M02', kind='album') with RLS deny-by-default. Migration0088 adds register_album, list_albums, add_media_to_album, remove_media_from_album functions with command idempotency, source ACL, and album-creator-only media linkage.
- AlbumService wraps all four functions. POST/GET /api/media/album and POST/DELETE /api/media/album/media routes added with auth and budget checks.
- Real DB test test_m02_album_create_list_link_with_acl covers creation, private-by-default, grant-based listing, creator-only media linkage, non-creator denial, revocation hiding, and owner access.
- Lint/typecheck PASS; full integration_db suite 42/42 PASS (266.014s); scripts regression 11/11 PASS.
- Commit c6e6f6e pushed to origin/master; remote SHA verified equal. Next: M02 sharing (3 ways) and gallery. Stage04 IN_PROGRESS. Full M01-M10 P0 incomplete.

Updated: 2026-10-29 (Asia/Saigon)


## Task 04.4 - Confirmed media sharing and independent copies (Knowns OS-7S3AJ4)
- Resumed inherited WIP after explicit Codex takeover. Migration0089 implements owner-only, confirmed, versioned sharing in an active Space, atomic receipts/audit/outbox, and immutable copy provenance. Copies have separate resource/media identity and grants while retaining the unique physical storage binding; original remains private. Keep Private does not implicitly revoke existing grants.
- Added bounded POST /api/media/share with live authentication, Origin checks, strict input, independent request budget and explicit runtime function grant (migration0090). No direct table grant.
- Fresh validation 2026-11-25: lint/typecheck PASS; real PostgreSQL test1/1 PASS8.994s (concurrent retry, private original, independent copy/revoke, source deletion, immutable provenance, revoked session); production HTTP1/1 PASS3.8s (confirmation, auth, forged fields, stale version, idempotency and copy isolation). Migration/checksum/provisioning/diff/changed-file secret scan PASS. Initial DB/HTTP attempt failed while Docker was stopped; rerun passed after starting local DB.
- Build PASS on retry. Next16.4.2 emitted a security advisory warning and stopped its first build; dependency audit is pending and must be addressed separately. No production deployment.
- Stage04 remains IN_PROGRESS. This validates sharing commands, not gallery/upload or complete M02. Prior registration/album runtime grants, budgets and registration SQL arity need audit; full upload ownership/finalization, media UI and remaining P0 pending. Earlier Stage03 completion labels do not establish full export/backup/restore acceptance: those gaps remain open.
- Unrelated .agents deletions, Knowns generated state, album formatting and existing HTTP-test formatting preserved outside this task commit. Knowns MCP unavailable; CLI task recovery succeeded. Commit/push verification follows below.

- Commit 387f11427f78d95d8411848331fd6ebe3f182bb2 PUSHED; remote master verified equal. HTTP regression test is committed separately because the initial partial-index patch failed; unrelated test formatting remains outside the commit. npm audit confirms eight moderate dependency findings including Next; security patch task is next.

- HTTP regression commit 4386f6f49f99ad6c00af345f316c9c89e82d20ea PUSHED and remote SHA verified. Knowns OS-7S3AJ4 done.

## Security maintenance during Stage04 - dependency patches (Knowns OS-15DNPA)
- Next and eslint-config-next pinned16.4.2 ->16.4.6; compatible transitive lint dependencies patched with npm audit fix (no force/major upgrade). Official release reference: https://nextjs.org/blog/november-2026-security-release . Initial audit reported8 moderate findings; post-install audit reports0 vulnerabilities across432 installed packages. This is dependency advisory coverage, not a complete application security audit.
- Validation2026-11-25: lint/typecheck/build PASS, unit21/21 PASS, production HTTP4/4 PASS3.7s (private permission inspection/session recheck, actual export bytes, account preferences isolation, media sharing). Changed-file secret scan and diff check PASS. No schema/business-policy changes or production deployment.
- Next task: audit M02 register/list and album runtime boundaries, then complete secure actual upload and gallery. Full Stage04 and overall P0 remain incomplete. Preserve unrelated .agents deletions, test/album formatting and Knowns generated files. Knowns CLI updates succeed although Qdrant indexing warns about its external projects.json lock; no memory state edited manually.
- Commit c9118a8f7df9fa4d863b0100a4c295300d4c8892 PUSHED; remote master verified equal. Knowns OS-15DNPA done. This post-push checkpoint will travel in the next task commit.


## Task04.5 - Immutable private upload transport (Knowns OS-GJEYXG)
- Extended existing PrivateStorage with bounded write: validates location/size/hash, snapshots caller bytes/location, POSTs without upsert, and verifies stored bytes via authenticated readback. Retry of identical bytes succeeds; conflicting bytes cannot overwrite an existing key. Backend URLs/credentials/error bodies remain server-only. Domain authorization and media-format validation remain caller responsibilities.
- Real local Supabase Storage integration4/4 PASS (including existing source ACL/revocation download regression): concurrent same-key writes, retry, replacement denied with original preserved, invalid location/size/digest, unprivileged upload, aborted request, validation before credentials, mutable caller buffer and public read denial. Lint/typecheck PASS. Only synthetic buckets created by tests were removed.
- This is upload transport, not complete P0 upload: owned reservation/finalization, actual JPEG/PNG/WebP/HEIC/MP4/MOV validation, duplicates/recovery, batch UI and gallery remain pending. Inherited raw register endpoint has no runtime grant and must not be enabled before owned upload verification replaces client-controlled objectKey/hash.
- Commit fcfab011fa5c06872f3b02e0c78ec5e717965abc PUSHED; remote master verified equal. Knowns OS-GJEYXG done; next owned upload reservations/finalization.


## Task04.6 - Owned upload reservations and atomic finalization (Knowns OS-SNNZ29)
- Migration0091 adds forced-RLS upload_items with immutable owner/title/expected MIME/size/hash and server-generated unique storage key. Begin is command-idempotent under account/session locks; owner-only lookup supports recovery without exposing another account's duplicates. Pending intent creates no Ready media.
- Finalize rechecks live session, owner and exact server-verified metadata under locks; registration, binary binding, audit/outbox and upload completion commit atomically. Identical concurrent/replayed finalization returns one media. Completed intent cannot be rebound/reset. No public/runtime grant added: future HTTP orchestration must validate actual media bytes and verify private Storage before invoking finalization. SQL cannot independently attest external storage; these parameters are a trusted server boundary.
- Real PostgreSQL test1/1 PASS8.315s: concurrent begin/finalize, separate same-content owner, foreign and revoked denial, changed intent/integrity mismatch, rollback leaves no media, one private asset/audit, immutable binding, raw-table and raw-register denial. Lint/typecheck PASS. Test uses synthetic metadata to validate DB contracts, not a claim of full upload acceptance.
- Next: real file validation for required formats, server orchestration and runtime endpoints, then duplicate resolution/recovery/queue/gallery. Pending upload retention, configured limits and abandoned-byte cleanup remain technical implementation work. Stage04/full P0 incomplete.
- Commit f8a889b4df75004a1c487933f5f72cb23862166e PUSHED; remote master SHA verified equal. Knowns OS-SNNZ29 done.


## Task04.7 - Real raster image validation (Knowns OS-1HS2NG)
- Pinned Sharp0.35.5 directly (already the transitive Next version). validateImage snapshots bytes, allowlists JPEG/PNG/WebP signatures before invoking the decoder, matches declared MIME, validates mandatory byte/pixel/time configuration, reads dimensions and forces decoding via stats. Returns original bytes/hash/size and dimensions without exposing raw EXIF/GPS. No implicit quota defaults introduced.
- Lint/typecheck PASS; unit25/25 PASS including4 real decoder tests: generated JPEG/PNG/WebP, exact hash/size/dimensions, forged MIME, truncated streams, pixel/byte limits, invalid config and unsupported/spoofed payloads. npm install audit0. This is a component test, not full upload acceptance; HTTP/storage finalization integration remains pending.
- HEIC and MP4/MOV remain required P0 work. Installed Sharp reports HEIF input support for AVIF only; HEIC must use a verified additional decoder rather than being declared supported from its file signature. Animated-format coverage and worker isolation/concurrency limits also remain to verify before production readiness.
- Commit fa721f0e933b47bd599dc65b30e8762e5977989c PUSHED; remote master verified equal. Knowns OS-1HS2NG done; next upload orchestration and additional format decoders.


## Task04.8 - Real upload orchestration (Knowns OS-BVKFDX)
- Added server-only MediaUploadService: strict begin input and immutable validated limits, owner-only status without storage coordinates, real image decoding/hash verification before immutable Storage write, then live-session-checked DB finalization. Exact retries reuse upload key and completed result; client cannot supply storage location. Runtime gets only begin/read/finalize functions, no raw registration/table grant.
- Real PostgreSQL + Supabase Storage suite5/5 PASS; lint/typecheck PASS. Synthetic PNG workflow covers begin retry, pending/completed status, foreign read/upload denial, invalid bytes never completing, concurrent retry produces one media, actual stored bytes match, session revoked during Storage I/O prevents finalization, raw-table denial. Cleanup removes only this test's generated object keys, retains private bucket and existing objects.
- Supported validated image path currently JPEG/PNG/WebP only; HEIC/video integration, HTTP endpoints and queue/gallery remain required. Failed finalization may leave a private unregistered blob at its reservation key for safe retry; abandoned upload cleanup remains pending. This is real service integration, not full M02 upload acceptance. Stage04 IN_PROGRESS.
- Recovery 2026-11-26: lint/typecheck PASS; Storage integration5/5 PASS1.49s outside sandbox. Initial sandbox loopback attempt timed out; Docker services verified healthy. Prior commit attempt was not executed because approval review usage was exhausted.
- Commit ebd45c8c9fda307a02b6a8404bb614e79a9fcf3f PUSHED; remote master SHA verified equal. Knowns OS-BVKFDX done.


## Task04.9 - Bounded authenticated upload HTTP (Knowns OS-M0QMBY)
- Added Next nodejs /api/media/upload POST begin, GET owner status, PUT bytes. Shared handler checks live session, unique cookie, write Origin/cross-site, strict query/content type and streamed body limits before service validation. Owner status is checked before buffering PUT; errors are sanitized, no-store responses omit storage coordinates. Migration0092 adds separate begin/status/bytes budgets; explicit runtime config uses server-only Storage token and mandatory limits.
- Lint/typecheck/build PASS (Next route generated). Real DB/Storage suite5/5 PASS including direct HTTP Request/Response handler exercise: forged fields, malformed JSON, no session, foreign Origin/account, duplicate query, oversize413, actual upload bytes, retry/status and independent budget429. These are real dependency handler tests, not yet browser or networked Next endpoint E2E; that verification and queue/gallery UI remain pending.
- No real account secrets used or deployed. See STORAGE_LOCAL for configuration contract. Current JPEG/PNG/WebP path only; HEIC/video, cleanup and full upload UX remain required. Stage04 and overall P0 incomplete.
- Commit1c99e2bbcb958337df0019c2478867719c9fc5b6 PUSHED; remote master verified equal. Knowns OS-M0QMBY done; next networked upload E2E and queue UI.


## Task04.10 - Networked Next upload verification (Knowns OS-H7E0ZX)
- Added dedicated Playwright media config launching production Next on3103 with explicit test limits and locally signed short-lived Storage service token kept in memory. Synthetic accounts/sessions and generated PNG/JPEG/WebP exercise actual network endpoints and real DB/Storage; no mocked services or committed secrets.
- HTTP E2E1/1 PASS4.1s: all three formats round-trip exact bytes, pending/completed status, retry/concurrent PUT gives one result, missing Origin/session, foreign owner, duplicate query, oversize413, corrupt bytes400, revoked session401, no-store status. Only test-created object keys are cleaned. Lint/typecheck PASS.
- This closes the networked route wiring gap for the three implemented image formats. Desktop/mobile queue, gallery, HEIC/video, duplicates/recovery UX and remaining Stage04 requirements remain incomplete. Run npx playwright test --config playwright.media.config.ts with local DB/Storage healthy and a current production build.
- Commit351add91af7db3fbd04112bc6f5856579836d1cc PUSHED; remote master verified equal. Knowns OS-H7E0ZX done; next desktop/mobile upload queue.


## Task04.11 - Desktop/mobile private upload queue (Knowns OS-HN36GM)
- /media/upload provides multi-file selection, sequential independent uploads, per-file progress/processing state, remove-before-start, individual retry retaining command/upload IDs and status-before-retry. beforeunload warns when unfinished work exists; leaving the component aborts active XHR. Session401 clears queue and offers login. Explicit scope text states current formats and lack of reload persistence.
- Production browser desktop Chrome + Pixel7 tests2/2 PASS6.6s with real DB/Storage: PNG and JPEG around a corrupt file complete independently, failed retry does not duplicate saved media, stored bytes match, no horizontal overflow, revoked session clears filenames. Initial test failed on ambiguous alert locator (Next route announcer); scoped to main and rerun passed. HTTP regression also PASS; lint/typecheck/build PASS.
- This completes initial queue UI only. Reload recovery, content duplicate resolution, pause/cancel semantics, album target, gallery and HEIC/video remain P0 work. No claim that M02 or Stage04 is complete.
- Commit85c39a12490ed5b860f73f2757c66cfd30e7f02a PUSHED; remote master verified equal. Knowns OS-HN36GM done; next owner-scoped reload recovery and duplicate resolution.


## Task04.12 - Owner-scoped pending upload recovery API (Knowns OS-9ZCN8C)
- Migration0093 lists only live-session owner's pending intents using UUID keyset pagination and a partial owner index. Service returns50 records plus nextCursor, safe title/MIME/size/hash and uploadId; no bucket/object key. GET /api/media/upload without uploadId lists pending items, optional single validated after cursor; existing owner status and write contracts retained. Runtime granted only the listing function.
- Lint/typecheck/build/migration checksum PASS; actual production Next HTTP1/1 PASS4.2s including real image upload regression, pending owner visibility, other owner empty, malformed cursor400, completion removes pending item, 52 intents paginate50+2 without duplicates/omissions, revoked listing401. No browser persistence of private queue metadata introduced.
- Next: connect reload recovery UI with file reselection and digest match; never reupload already completed items. Queue-only files not yet reserved still need recovery handling. Stage04/full P0 incomplete.
- Commitd061364d989adf9689814b327a504504844bd174 PUSHED; remote master verified equal. Knowns OS-9ZCN8C done; next reload recovery UI.


## Task04.13 - Reload recovery with matching file reselection (Knowns OS-5ANFKV)
- Upload page now fetches paginated owner-only pending intents on request. User reselects local bytes; size/SHA256 must match before enqueueing the existing upload ID. Rechecks live status before selection and existing queue rechecks before write; completed items do not need retransmission. No file names/hashes stored in localStorage/IndexedDB. Session401 clears parent queue. UI distinguishes server-reserved items from files only selected locally.
- Production desktop Chrome/Pixel7 tests2/2 PASS8.7s with real DB/Storage: reload after pending reservation, completed originals absent, wrong same-size content rejected, matching selection completes old upload with one new media, existing failed-item/retry/private-byte/session-revocation checks retained. Lint/typecheck/build PASS.
- Remaining: queue items not yet reserved require reselection from scratch; full duplicate resolution, pause/cancel lifecycle, gallery, HEIC/video and rest of M02 remain P0 work. Current recovery is file-level retry, not byte-range resume. Stage04 incomplete.
- Commit2838620a85b177b4c55d5ddea34c6dfa2a5bdd0b PUSHED; remote master verified equal at push. Knowns checkpoint recovered after approval usage interruption.


## Task04.14 - Atomic pending upload cancellation (Knowns OS-SP5AGD)
- Migration0094 adds mutually exclusive cancelled/completed states, immutable terminal transition guard, owner/live-session cancellation under same account/session/item lock order as finalize, idempotent repeat cancellation and receipt-backed audit. Cancelled intent cannot finalize and is excluded from pending recovery. Completed media cannot be cancelled/deleted by this command. No runtime grant or HTTP/UI cancellation yet; expose terminal status before enabling that next integration.
- Real PostgreSQL test1/1 PASS8.971s: foreign owner denied, repeated cancellation one audit, terminal reset denied, cancelled finalize denied, completed media preserved, three concurrent cancel/finalize races produce exactly one terminal winner, revoked repeat denied. Initial run exposed missing audit receipt FK; corrected before passing. Lint/typecheck PASS. No actual blob deletion; abandoned-byte cleanup remains separate.
- Next: terminal status contract and HTTP/UI cancellation, content duplicate resolution, gallery and required HEIC/video. Full Stage04/P0 incomplete.
- Commit4ad6874a2e992431b14752dfc7b02f66d5785386 PUSHED; remote master verified equal. Knowns OS-SP5AGD done; next cancellation HTTP/UI and terminal status.


## Task04.15 - Cancellation HTTP and terminal state (Knowns OS-BJHK02)
- Migration0095 adds owner-scoped state reader including cancelled_at and independent cancellation budget. Runtime explicitly grants state-read/cancel. DELETE /api/media/upload?uploadId requires live session/Origin and empty body, invokes atomic cancellation. Status reports cancelled; PUT checks it before body decoding/storage and service repeats the gate. Completed upload cancellation returns409 without deleting media.
- Production Next HTTP1/1 PASS4.9s includes cancellation/retry, foreign denial, missing Origin, nonempty body400, cancelled status/PUT403, completed409 and existing real byte/recovery/pagination checks. Initial run identified Next's empty DELETE stream is non-null; fixed by reading empty stream rather than checking null. Lint/typecheck/build/migration checksums PASS.
- Next: cancellation controls and cancelled-state presentation in queue/recovery UI; orphan cleanup remains separate. No physical deletion implemented by cancellation. Stage04/full P0 incomplete.
- Commit3d19eaf26ef203e7f13b2443a6977c6b00abad8c PUSHED; remote master verified equal. Knowns OS-BJHK02 done; next cancellation UI.

## Task04.16 - Idle upload cancellation UI (Knowns OS-743JDD)
- Queue exposes cancellation for queued/failed items; reserved items call the owner-authenticated DELETE endpoint and render terminal cancelled status. Recovery list can cancel pending reservations. Completed409 reconciles to saved state without deleting media; retry/reselection detects externally cancelled sessions. Cancelled items no longer cause an unfinished-work unload warning. Active transfer abort/pause remains separate.
- Lint/typecheck/production build PASS. Real Next + PostgreSQL + Storage desktop Chrome/Pixel7 browser tests2/2 PASS8.3s: failed reservation cancellation persists server-side, recovery cancellation removes its entry, completed images and exact bytes remain intact, matching-file recovery and revoked-session clearing still work. Initial browser failure exposed mutation of the rendered copy instead of canonical queue item; corrected by resolving item ID against queue before cancellation.
- Stage04 and full P0 remain incomplete. Next: active transfer pause/cancel lifecycle, duplicates, gallery and required HEIC/video. Unrelated pre-existing workspace changes preserved.
- Commit12d5085588eb5332724784aad30665e9dd38102c PUSHED; remote master verified equal. Knowns OS-743JDD done; next active upload lifecycle.

## Task04.17 - Pause queue after current file (Knowns OS-HE3XQ3)
- Added explicit pause-after-current-file control during validation/upload/processing. Current request settles normally, subsequent queued files remain unstarted; starting again clears pause and skips completed/cancelled items. UI clearly describes the boundary rather than promising byte-range pause/resume. BRD upload actions allow Pause where supported; file-level recovery remains the supported scope.
- Lint/typecheck/build PASS; real production Next desktop/Pixel7 browser tests2/2 PASS. Test temporarily holds first outgoing PUT then forwards it to actual backend (no mocked response), requests pause, proves only one reservation exists and two files remain queued, resumes and verifies completed bytes plus cancellation/recovery/session checks. No schema or storage mutation policy changes.
- Stage04/full P0 incomplete. Remaining: duplicate-resolution workflow, gallery and required HEIC/video, other M02 requirements; immediate active-transfer cancellation and abandoned blob cleanup are not implemented by this pause control.
- Commit2f2625520f9acea28fa283dca34a41e3430e1ded PUSHED; remote master verified equal. Knowns OS-HE3XQ3 done; next duplicate-resolution workflow.

## Task04.18 - ACL-scoped exact-content duplicate candidates (Knowns OS-FE0XVG)
- Migration0096 adds content hash/size candidate lookup, UUID keyset pagination capped at51 rows and original-content index. Returns only media ID/title/MIME, never storage keys or private original identity. Independent copies resolve their own ACL while using immutable original bytes. PUBLIC execution revoked; runtime/API exposure follows separately.
- Real PostgreSQL sharing lifecycle test PASS: private cross-account empty, matching owner visible, different hash/size empty, shared original/copy visible, trashed/revoked original omitted while independent copy remains, revoked copy/session omitted. Pagination53 matches returns51+2 unique entries. Lint/typecheck PASS. Uses synthetic database metadata to test lookup, not a claim of new byte-validation or browser duplicate resolution.
- Next: authenticated duplicate discovery API and explicit Use Existing/Keep Separate/Cancel resolution, then desktop/mobile UI. Duplicate P0 and Stage04 remain incomplete until full workflow is tested.
- Commit4da3643e3c99792b9133b305e900ad7b679fbf75 PUSHED; remote master verified equal. Knowns OS-FE0XVG done; next duplicate discovery API and resolution.

## Task04.19 - Authenticated duplicate discovery API (Knowns OS-YPHN3G)
- GET /api/media/upload?uploadId=...&duplicates=true accepts optional UUID after cursor. Existing session, origin, no-store and read budget apply. Service first loads owner-scoped intent, then searches hash/size using source ACL; returns50 safe candidates and nextCursor. Hashes/storage coordinates are not URL inputs or candidate outputs. Runtime receives only explicit execute grant for candidate lookup.
- Local migration checksum/provisioning, lint/typecheck/build PASS. Production Next HTTP test1/1 PASS5.6s with actual PNG/JPEG/WebP uploads and Storage readback: exact own candidate shape, other-owner intent denied, foreign private content invisible, bad/duplicate query400, cursor boundary and revoked401. Initial test failure was a new synthetic pending intent left between format iterations; cancelled it after each isolation assertion, then reran successfully.
- Explicit Use Existing/Keep Separate decisions and duplicate UI remain next; this endpoint alone does not complete duplicate P0 or Stage04.
- Commitfe4577194fab8077f94b89e0938cd6915f5d4245 PUSHED; remote master verified equal. Knowns OS-YPHN3G done; next explicit duplicate resolution commands and UI.

## Task04.20 - Atomic Use Existing resolution (Knowns OS-26NPZQ)
- Migration0097 adds immutable reused terminal marker, retains uniqueness for created media while allowing multiple intents to explicitly reuse one existing media. reuse_media_upload requires confirmation, locks owner/session/intent and source resource, checks live source ACL plus hash/size/MIME, then records completion and receipt-backed audit without new media/blob. Repeat same choice is idempotent; conflicting completed/cancelled choices denied. Raw finalize refuses reused intents; pending recovery excludes completed reuse through existing predicate.
- PostgreSQL reuse and cancellation regression2/2 PASS14.458s; expanded reuse race test PASS7.977s. Covers private/foreign/mismatch/unconfirmed denial, simultaneous retry one audit, multiple reuse intents one media, immutable marker, cancelled denial, deleted source and revoked session, and reuse racing cancel/finalize exactly one winner. Lint/typecheck PASS. Synthetic metadata tests prove DB command semantics, not browser workflow or content decoder behavior.
- No runtime grant/API exposure yet: next task must expose reused status and safe service/HTTP resolution before UI. Keep Separate provenance/confirmation and full duplicate UX remain pending. Stage04/full P0 incomplete.
- Commit3f4e82236216b046876893329f8d84c695622be6 PUSHED; remote master verified equal. Knowns OS-26NPZQ done; next reused status/service/API and UI.

## Task04.21 - Reuse HTTP command and terminal status (Knowns OS-AY5W46)
- Migration0098 adds versioned owner state reader with reused marker and dedicated30/min reuse budget. PATCH /api/media/upload?uploadId accepts bounded JSON mediaId+confirmed:true only, with same origin/session controls and atomic DB reuse. Status reports reused; PUT rejects reused before storage and service repeats that guard. Runtime has explicit function grants. Existing queue retry/recovery recognizes reused as terminal and queue labels it distinctly from a new private upload.
- Local migrations/provisioning, lint/typecheck/build PASS. Actual Next HTTP and desktop/mobile regression3/3 PASS: PNG/JPEG/WebP each reused twice with one media, reserved blob absent, false confirmation400, foreign owner/missing Origin403, reused status, PUT409, pending recovery excludes reused. Initial typecheck rejected conflict as an Auth error variant; used existing database/domain conflict representation and reran. Browser duplicate-choice controls are not implemented/tested yet.
- Next: explicit Keep Separate provenance/decision and duplicate selection UI with real desktop/mobile acceptance. Stage04/full P0 incomplete.
- Commitf86c48e3c5be350b7939294b1cfa70135ccdf0e1 PUSHED; remote master verified equal. Knowns OS-AY5W46 done; next Keep Separate and duplicate-choice UI.

## Task04.22 - Durable Keep Separate decision (Knowns OS-KJT2Y4)
- Migration0099 records explicit Keep Separate confirmation in an immutable forced-RLS table bound to upload intent, with independent receipt/audit. Owner/session/item locks serialize repeated decisions and terminal commands. Reuse conflicts after Separate; cancelled/reused intents cannot accept Separate. Retry of a confirmed separate completion remains idempotent; cancellation remains available before completion. No new runtime grant yet.
- Real PostgreSQL Separate + reuse regression2/2 PASS15.633s; lint/typecheck PASS. Tests prove foreign/unconfirmed denial, concurrent decision one audit, distinct new media and private grants, finalize retry same media, immutable decision, cancellation, conflicting reuse and revoked-session denial. Tests use synthetic metadata for DB semantics; HTTP/UI and actual bytes for Separate remain next.
- Next: expose Separate decision/status to API and require duplicate-choice UI before upload. Existing generic upload is not yet gated on duplicate resolution, so full duplicate P0 remains incomplete. Stage04/full P0 incomplete.
- Commit8d65cf1838271baa54496e39e66dcf3132feae29 PUSHED; remote master verified equal. Knowns OS-KJT2Y4 done; next Separate API/status and duplicate-choice UI.

## Task04.23 - Keep Separate HTTP and recovery state (Knowns OS-2E0BJS)
- Migration0100 adds owner-scoped decision reader including separate marker. PATCH accepts strict mode:separate,confirmed:true; live session/Origin and shared30/min decision budget apply. Status preserves separate:true through pending/completed and reload. Existing reuse payload remains supported; unknown fields/modes fail validation. Runtime receives explicit Separate/reader grants.
- Local migration/provisioning/lint/typecheck/build PASS. Production Next HTTP1/1 PASS5.7s with real PNG/JPEG/WebP: foreign/unconfirmed denial, repeated Separate decision, reuse conflict409, new distinct media, original unchanged, exact stored bytes, no grants on new media, completed decision retry and pending recovery exclusion. No browser duplicate choices yet.
- Next: duplicate-choice UI and server enforcement when unresolved matches exist; full duplicate P0, Stage04 and overall goal remain incomplete.
- Commit088815f9ab38a66fd4b42fccf53271f16c98d41d PUSHED; remote master verified equal. Knowns OS-2E0BJS done; next duplicate-choice UI and unresolved-match enforcement.

## Task04.24 - Server duplicate resolution enforcement (Knowns OS-PDQWSH)
- Service validates actual bytes, then denies unresolved readable hash/size duplicates before storage. Migration0101 repeats duplicate lookup during finalize under account/session/intent locks, preserving completed-operation retries and honoring recorded Separate decisions. Private cross-account content does not trigger duplicate rejection. A race after storage can still leave an unregistered private blob; cleanup remains separate.
- DB concurrency/Separate/reuse/cancellation4/4 PASS26.376s; lint/typecheck/build/migration PASS. Production Next HTTP1/1 PASS6.5s: unresolved direct PUT409 leaves reserved object absent, confirmed Separate succeeds with exact bytes, all earlier auth/reuse/recovery checks pass. Cancellation race fixtures now explicitly choose Separate when testing repeated same-content new media.
- Next immediate task: browser duplicate-choice controls. Existing duplicate recovery browser scenario requires selecting Separate/reuse and cannot yet complete through UI; do not claim desktop/mobile duplicate acceptance. Stage04/full P0 incomplete.
- Commit88c7f7704e0e95372f331d515a43234f9540fa86 PUSHED; remote master verified equal. Knowns OS-PDQWSH done; next duplicate-choice UI.

## Task04.25 - Desktop/mobile duplicate choices (Knowns OS-GWGMBP)
- Upload queue now enters explicit duplicate state after owner-scoped candidate discovery, offers Use Existing for each candidate, paginated additional candidates, confirmed Separate and Cancel. Other queued files continue independently. Separate returns item to queue and next run reloads durable server decision; reuse is terminal without sending bytes. Failed/stale resolution requires retry/status/ACL refresh. Candidates stay only in page memory and session401 clears queue.
- Lint/typecheck/build PASS; real production Next desktop Chrome/Pixel7 tests2/2 PASS9.2s: matching recovered file stops for choice, Separate completes original reservation as third media, next duplicate reuses first media without increasing count, Cancel preserves three existing media; pause/error isolation/recovery/revocation regression retained. This restores the duplicate recovery browser path after enforcement. Pagination UI implemented but large-list browser pagination not yet exercised; DB pagination already tested.
- Stage04 remains incomplete: gallery/viewer, HEIC/video, metadata/album targets, batch report/open-completed links, and remaining M02 P0. No claim that complete duplicate-to-album workflow or whole M02 is accepted.
- Commitbe67af0ade29ca1588225be89b9a7a87784b01d6 PUSHED; remote master verified equal. Knowns OS-GWGMBP done; next remaining media upload/gallery acceptance.

## Task04.26 - ACL-scoped gallery keyset query (Knowns OS-VSE8HK)
- Migration0102 adds newest-first gallery query with timestamp+UUID cursor,51-row boundary and supporting index. Cursor timestamp remains PostgreSQL text to retain microseconds. Outputs only ID/title/MIME/created time/size; independent shared copies use their own source ACL. Missing half-cursors return no rows; public execute revoked. Runtime/API exposure follows next.
- Real PostgreSQL lifecycle/pagination test PASS, including53 readable media across51+2 rows with identical timestamps, no duplicates/omissions and empty end page. Private assets excluded, copy survives original trash/revocation, revoked copy/session excluded. Lint/typecheck PASS. Separate real Storage integration regression5/5 PASS before this task after prior duplicate changes.
- Existing /api/media/list still needs runtime budget, secure cursor validation and page integration; gallery UI/thumbnail/viewer remain pending. Stage04/full P0 incomplete.
- Commit96aadb865e86cfeb1fe6c11e666fa3b7179b9fbb PUSHED; remote master verified equal. Knowns OS-VSE8HK done; next gallery API and UI.

## Task04.27 - Gallery HTTP pagination (Knowns OS-1X2CWB)
- /api/media/list now exposes fixed50-item keyset pages with nextCursor. Service validates bounded canonical base64url JSON timestamp/UUID cursor while preserving source timestamp precision; response contains only ID/title/MIME/time/size. Route rejects duplicate cookies/after parameters and unknown query keys, applies live session/source ACL, no-store and dedicated120/min media_list budget. Migration0103 enables budget; runtime granted only gallery page function. Legacy limit query is rejected; no existing app caller used it.
- Local migrations/provisioning/lint/typecheck/build PASS. Real production Next HTTP1/1 PASS7.0s:6 actual uploaded images plus52 synthetic metadata records paginate50+8 without omissions/duplicates, exact safe response keys, foreign account empty, malformed/duplicate cursor400, duplicate cookies401 and revoked session401. Existing image storage/duplicate/Separate checks retained.
- Next: gallery UI and authorized previews/viewer. Stage04/full P0 incomplete; metadata-only synthetic pagination records are test fixtures, not a claim of58 stored image objects.
- Commiteb7750be6da6211c21824d06ddef021271dfc7c1 PUSHED; remote master verified equal. Knowns OS-1X2CWB done; next gallery UI and authorized previews/viewer.

## Task04.28 - Authorized preview source binding (Knowns OS-T7MYXT)
- Migration0104 adds server-only source resolver keyed by logical media ID, applies live source ACL and JPEG/PNG/WebP allowlist, handles independent copy binding without applying original ACL to the copy. Returns internal immutable blob coordinates/integrity metadata for trusted preview processing; PUBLIC revoked and no runtime/API exposure yet.
- Real PostgreSQL lifecycle test PASS15.201s: foreign private original empty, owner binding, unsupported video denied, shared copy resolves same bytes with its own ID, original trash/revocation leaves permitted copy available, copy grant/session revoke removes binding. Existing gallery/duplicate pagination regression retained. Lint/typecheck PASS.
- Next: bounded decode/resize with metadata stripping, post-I/O authorization recheck, authenticated no-store preview endpoint and real storage/browser verification. No preview bytes delivered yet; Stage04/full P0 incomplete.
- Commitaa192b706bab8e3a21192bfe78b5b0bb707f1068 PUSHED; remote master verified equal. Knowns OS-T7MYXT done; next preview processing and HTTP.

## Task04.29 - Bounded metadata-free preview service (Knowns OS-WK4724)
- Added MediaPreviewService: resolves logical ACL binding, bounds original byte size, uses private integrity-checked storage read and existing full-image validator, creates auto-oriented first-frame WebP inside configured max edge without enlargement/metadata retention, then re-resolves ACL/binding after processing before returning bytes. Invalid configuration fails closed; abort returns no preview. No persistent preview cache or HTTP endpoint yet. Explicit runtime resolver grant added.
- Local migration/provisioning/lint/typecheck PASS. Real DB/Storage suite5/5 PASS1.44s: source PNG has EXIF, preview4x4 WebP has no EXIF/ICC/XMP, foreign private request returns null, session revoked during real Storage credential/read path yields null after processing. Existing upload revoke-during-I/O fixture now confirms Separate first so it reaches I/O rather than passing through an early duplicate rejection.
- Next: authenticated no-store preview HTTP and gallery UI. Current preview covers JPEG/PNG/WebP still thumbnails; video/HEIC/full viewer remain outstanding. Stage04/full P0 incomplete.
- Commit54649eb69ef2f140984d967c6e34884340dfc01e PUSHED; remote master verified equal. Knowns OS-WK4724 done; next preview HTTP/gallery UI.

## Task04.30 - Private preview HTTP endpoint (Knowns OS-VM9ZBW)
- GET /api/media/preview/{mediaId} binds authenticated session/origin checks to preview service; private no-store, same-origin CORP, nosniff/CSP and inline WebP response. Invalid query/ID rejected, Range unsupported, inaccessible/missing source404. Migration0105 adds dedicated120/min preview budget. Runtime requires explicit MEDIA_PREVIEW_MAX_EDGE plus existing decode/storage limits; example contains no secrets and local operation docs updated.
- Local migration/provisioning/lint/typecheck/build PASS. Actual Next HTTP1/1 PASS9.2s: PNG/JPEG/WebP uploads produce decodable WebP within8px test bound with no EXIF; foreign owner404, no session401, foreign Origin403, Range416, unknown query400, revoked session401. Existing upload/duplicate/gallery checks retained. No signed URL or storage coordinates returned.
- Next: gallery UI with authenticated previews, empty/error/pagination states and desktop/mobile verification. This is still-image thumbnail delivery, not full media viewer/video playback/HEIC support. Stage04/full P0 incomplete.

## Task04.30 - Authenticated inline thumbnail endpoint

- Added GET /api/media/preview?mediaId= for private, metadata-free WebP thumbnails with a maximum edge of 512 pixels. It uses the existing live session and logical source authorization before and after image processing, with same-origin/no-store responses and an independent local 120/min request budget. Missing and unreadable sources return the same 404; no storage coordinates or credentials are returned.
- Fixed two regressions found while verifying the checkpoint: a test-only expired session fixture now obeys the existing DB constraint; concurrent retries on the same upload can recognize their own finalized media without weakening duplicate enforcement for different intents.
- Local lint/typecheck/build and 31 unit tests PASS. Production Next HTTP suite PASS against real PostgreSQL 17 and a local Storage HTTP test double: authorized WebP bytes, private-vs-missing response parity, wrong-origin/unauthenticated/revoked denials, and concurrent upload retries. This run was not against the production Supabase Storage service.
- Next: desktop/mobile gallery using the secured image endpoint, then full viewer/search and the remaining M02 P0 flows. Stage04/full P0 remain in progress. Remote verification is reported separately.


## Authorized merge reconciliation
- User authorized normal merge on2026-11-26. Preserve both histories and remote concurrent-retry/expired-session fixes. Both preview URL forms share one strict handler; configured edge limit retained. Migration0105 SQL is identical on both sides except final blank line; retain already-applied local bytes/checksum. No migration history rewritten. Remote environments that applied its alternate checksum require explicit reconciliation before migrating.
- Prior handoff blocker is resolved by this authorization; validation/push pending. Original uncommitted handoff checkpoint retained in git stash as backup; unrelated WIP untouched.

## Post-merge validation and handoff
- User confirmed the other writer stopped and Codex takes over on 2026-11-26. Merge 59d6eb882e6064b1da5fd3c8917a343954258c3c verified on origin/master. Previous pending merge/handoff status is superseded.
- Correct thumbnail assertion to 8x7 for configured MEDIA_PREVIEW_MAX_EDGE=8; runtime retains explicit configuration (the earlier 512px statement describes the remote pre-merge implementation). Lint/typecheck PASS; actual Next HTTP 1/1 PASS 11.3s on local PostgreSQL and Supabase Storage. Earlier merged validation: 31 unit tests, 5 storage tests, desktop/mobile tests and build PASS.
- Only test assertion and this checkpoint included; unrelated WIP and stash preserved. Next: authenticated gallery UI. Stage04 and full P0 remain incomplete.

## Task04.31 - Responsive authenticated gallery (Knowns OS-D8VE8Y)
- Previous test correction 46170d684badc0bbaf3723dfbde243a1963e06a6 PUSHED; origin/master SHA verified equal.
- Added /media with newest-uploaded cards, native authenticated previews, upload navigation, explicit load-more, loading/empty/error/retry and unavailable-preview states. No private data embedded in static HTML or passed through image optimization. Session denial clears cards; hidden-document transitions abort requests and clear data, visible/pageshow reloads current ACL list.
- Covers the incremental gallery foundation of M02 D01/D02, ML-01/ML-02, AC-M02-11/31/48/49; does not claim those full ACs complete. Lint/typecheck/build PASS. Desktop and Pixel7 browser flows 2/2 PASS21.9s against real local PostgreSQL/Supabase Storage: empty state, actual uploaded image previews, no horizontal overflow, network failure/retry, 50+4 pagination, unavailable-preview fallback, revoked-session data clearing. Pagination fixtures are synthetic metadata only, not evidence of video ingestion/playback. Diff/secret scan clean.
- Remaining: viewer, filtering/search, date grouping, multi-select/actions, albums/favorites, metadata, video/HEIC and remaining Stage04 P0. Live permission invalidation while continuously visible is not yet implemented. Next task: media viewer backed by current source authorization.

- Gallery commit dfd8a889d491dde7be73f1e832f6de72b1bb5dc4 PUSHED; origin/master exact SHA verified. Knowns OS-D8VE8Y done.

## Task04.32 - Large authorized viewer rendition (Knowns OS-4BMRE8)
- Added /api/media/view/{mediaId} with independent explicit MEDIA_VIEWER_MAX_EDGE. Reuses live source ACL before/after decoding, metadata stripping, no-store/same-origin response and shared media_preview budget. No original download or Storage URL. Existing thumbnail configuration and behavior preserved.
- Lint/typecheck/build and 31 unit tests PASS. Actual PostgreSQL/Supabase Storage Next HTTP1/1 PASS14.8s: same source yields thumbnail8x7 vs viewer12x10 under viewer64px bound, WebP/no EXIF/ICC, foreign404, unauthenticated401 and revoked401. Secret scan/diff check clean.
- Increment of ML-07/D01/D02; viewer UI, navigation/zoom/touch/info and video remain incomplete. Next: connect gallery to viewer UI.

- Viewer rendition commit0844938345957e87fe443755bc8b4204cda11287 PUSHED; origin/master exact SHA verified. Knowns OS-4BMRE8 done.

## Task04.33 - Gallery image viewer (Knowns OS-769EVJ)
- Gallery cards open a native modal dialog with current loaded-list previous/next context, keyboard arrows/Escape/focus return, zoom controls, fullscreen action with unsupported-browser status, and image information panel. Fetches no-store authorized large rendition; title/info shown only after successful read. Object URLs are revoked on navigation/unmount. Denied/missing access clears modal and gallery; hidden-document transitions clear selection.
- Lint/typecheck/build PASS. Actual local PostgreSQL/Supabase Storage browser suites desktop+Pixel7 2/2 PASS31.8s: original uploaded image decoded in viewer, zoom100/150, previous/next, Escape focus restoration, session revoked before open clears private content. Existing gallery/upload regression coverage retained. Secret/diff scan clean.
- Increment of ML-07 AC-M02-29/35/60/61, not full acceptance. Pinch/swipe handlers and fullscreen action implemented but real-device multipoint gestures/fullscreen not yet verified. Native browser Back integration, context pagination beyond loaded items, rich metadata, actions, video and remaining M02 P0 still pending.

- Viewer UI commit17234a6e8951475df8ba51e44ef0ade567d80f91 PUSHED; origin/master SHA verified equal. Knowns OS-769EVJ done.

## Task04.34 - Viewer browser Back lifecycle (Knowns OS-0R2F1T)
- Viewer pushes an opaque modal history marker preserving Next router state, with no media ID/title in history. Browser Back closes modal and retains loaded gallery. Close/Escape consume the current modal entry; denial/unmount cleans its own entry without backing out of unrelated navigation. Deferred push is cancelled on effect cleanup.
- Lint/typecheck/build PASS. Real PostgreSQL/Supabase Storage desktop+Pixel7 browser suites 2/2 PASS34.1s: Back keeps /media and 3 loaded cards, repeated open/close, Escape focus return, no current modal marker after explicit close, revoked-session denial retained. Diff/secret scan clean.
- Browser Forward does not restore a closed viewer; no private media context is persisted in history. Full ML-07 still incomplete: rich metadata/actions, video, context beyond loaded page, device gesture/fullscreen validation. Next: media metadata/detail permissions and update flow.

- Browser Back commitc57f646896ae44b24828875c696b6c120efa9f74 PUSHED; origin/master exact SHA verified. Knowns OS-0R2F1T done.

## Task04.35 - Logical media metadata reader (Knowns OS-1TSXNB)
- Migration0106 adds read_media_detail(session hash, media ID), returning only ID/title/description/MIME/upload/update dates/media version/original byte size. Fixed search_path, PUBLIC execute revoked and explicit runtime grant; current logical-object ACL required. Storage coordinates, copy source identity, EXIF/GPS/account fields are excluded.
- Lint/typecheck/migration checksums/runtime provisioning PASS. Actual PostgreSQL sharing lifecycle test1/1 PASS24.483s: private/missing empty parity, safe field allowlist, shared copy description/version independent from original changes, copy still readable after source trash, revoked grant/session return no detail. Diff/secret scan clean.
- Foundation for M02 D09/ML-07 metadata; not complete metadata support. API/UI, authorized metadata updates, captured/memory dates, tags/GPS-specific policy remain pending. Next: detail HTTP endpoint and viewer info binding.

- Metadata reader commit6b2e643469b7be3fbb463801d0502cab53fb0e9e PUSHED; origin/master exact SHA verified. Knowns OS-1TSXNB done.

## Task04.36 - Media detail HTTP (Knowns OS-SQR69G)
- Added GET /api/media/detail/{mediaId} and MediaService.detail. Safe field allowlist, ISO dates and exact bigint version string; no storage/source/profile fields. Strict live session, single cookie, origin/site, path/query checks; no-store and same-origin headers. Shares media_list120/min budget. Missing/private return identical404.
- Lint/typecheck/build PASS. Actual local PostgreSQL/Supabase Storage Next HTTP1/1 PASS18.2s: valid uploaded media details/field allowlist/version/date/size, private-vs-missing parity, no session, duplicate cookie, foreign origin, invalid ID/query and revoked session. Diff/secret scan clean.
- Next: viewer info panel uses current detail response; metadata updates/dates/tags remain pending. Stage04/full P0 incomplete.

- Detail HTTP commit8e4fa2dfd06ceff06409322d39b947eb97b2b7ab PUSHED; origin/master SHA verified equal. Knowns OS-SQR69G done.

## Task04.37 - Current viewer metadata panel (Knowns OS-PQEV2D)
- Viewer fetches current detail before rendition; shows title/description/upload/update dates and original format/size only after both requests succeed. Does not fall back to stale gallery metadata on network failure. Description rendered as plain text, preview/original distinction retained.
- Lint/typecheck/build PASS. Actual PostgreSQL/Supabase Storage desktop+Pixel7 browser suites2/2 PASS36.0s: metadata changed after gallery load is displayed, HTML-looking description stays text, both dates present, detail network failure shows error without image/title; revoked access and earlier viewer/gallery/upload regressions retained. Diff/secret scan clean.
- Metadata editing/captured/memory dates/tags and broader ML-07 remain pending. Next: versioned authorized metadata update command.

- Viewer metadata commit30a0e5787c97625c0c23893ba7130dca4b170a59 PUSHED; origin/master exact SHA verified. Knowns OS-PQEV2D done.

## Task04.38 - Versioned metadata update command (Knowns OS-TTA9Y3)
- Migration0107 update_media_metadata permits title/description changes only. Private owner path locks active account/session/resource; shared owner/editor uses active Space edit guard and matching live grant context. Private path cannot bypass shared/frozen restrictions. Current authorization precedes retry receipt lookup; expected m02.media.version prevents lost updates. Original/storage bindings untouched. Atomic receipt/audit/outbox with incremented resource revision. Explicit runtime grant, PUBLIC revoked.
- Lint/typecheck/migration checksum/provision PASS. Actual PostgreSQL test1/1 PASS11.188s covers private foreign denial, title validation, duplicate retry exactly-one audit/outbox, command mismatch, stale version, two-writer race one winner, viewer denial/editor+shared owner success, revoked editor retry denial, frozen owner/editor and private bypass denial, trash/session denial and binary record unchanged. Secret/diff scan clean.
- Increment of M02 D09/edit permissions; HTTP/UI editing and captured/memory dates/tags remain pending. Next: expose bounded metadata PATCH with exact version and active shared context.

- Metadata update commitddf8343d6d40032def270d2c3474a5e76ac84aae PUSHED; origin/master SHA verified equal. Knowns OS-TTA9Y3 done.

## Task04.39 - Metadata PATCH HTTP (Knowns OS-NA47SN)
- PATCH /api/media/detail/{mediaId} validates exact command fields, canonical bigint version string, nullable Space context, title/description types. Requires matching Origin/live unique session cookie; bounded16KiB streaming UTF8 JSON. Shares media_share20/min write budget; DB remains authority for edit/version/lifecycle. Returns mediaId; clients reread current metadata.
- Lint/typecheck/build PASS. Real PostgreSQL/Supabase Storage Next HTTP1/1 PASS22.0s: successful update+same-command retry keeps version2; stale409, changed-command400, numeric version/extra field400, oversized413, foreign403, no Origin403/no session401. Existing original-image decode/integrity checks retained. Diff/secret scan clean.
- Next: permission-aware metadata editing UI, including obtaining proper active Space context; captured/memory dates/tags remain pending. Stage04/full P0 incomplete.

- Metadata PATCH commitf4b2fd0fb97f0d7734cc4f433185157a80b192af PUSHED; origin/master exact SHA verified. Knowns OS-NA47SN done.

## Task04.40 - Advisory metadata edit context (Knowns OS-Z3FCDZ)
- Migration0108 exposes media_metadata_edit_context: private owner gets null-space choice; active shared owner/editor gets matching Space; viewer/frozen/foreign/revoked get no choice. Detail response adds edit object or null in the same SQL snapshot as safe metadata. No account/profile/grant listing disclosed. UI hint only; PATCH command always rechecks locks/ACL/version.
- Lint/typecheck/migration checksum/provision/build PASS. PostgreSQL lifecycle1/1 PASS13.010s verifies private/foreign/viewer/editor/owner/revocation/frozen contexts; Next real backend HTTP1/1 PASS22.3s verifies private edit context and existing metadata mutation/denials. Fixed test fixture single-column JSON aggregation; production function unchanged. Diff/secret scan clean.
- Next: metadata edit form consuming detail.edit, preserving pending command on uncertain network outcome and reporting conflicts. Stage04/full P0 incomplete.

- Edit context commit85ed690335f4bf35c1c5c8d15002e507051f1d4d PUSHED; origin/master exact SHA verified. Knowns OS-Z3FCDZ done.

## Task04.41 - Viewer metadata editor (Knowns OS-XQ93CD)
- Title/description form appears only with server edit context, sends exact version/Space and a retained command payload. Uncertain network outcome locks fields for identical retry; 409 preserves draft and offers explicitly destructive reload of current metadata. Successful reread updates viewer and gallery. Form content is not persisted locally; unmount aborts requests. Arrow keys inside form fields no longer navigate viewer.
- Lint/typecheck/build PASS. Actual local PostgreSQL/Supabase Storage desktop+Pixel7 suites2/2 PASS42.0s: title/description saves, response aborted after actual PATCH commit then identical retry with one audit event, stale version conflict and explicit reload, cursor arrow behavior, previous gallery/viewer/upload regressions. Initial test locator ambiguity with textarea fixed. Secret/diff scan clean.
- Previous execution interruption was automatic approval review credit exhaustion; resumed successfully on2026-11-27. No blocked action was bypassed.
- Remaining: unsaved-draft exit handling and shared-editor UI lifecycle tests, captured/memory dates/tags, broader ML-07 and full Stage04 P0. No claim of completed M02.

- Metadata editor commite301722c398c006194713755d49a8098aa2776f9 PUSHED; origin/master exact SHA verified. Knowns OS-XQ93CD done.

## Task04.42 - Shared editor browser lifecycle (Knowns OS-0Y6HP5)
- Added two-account real-backend browser scenario and included it in desktop/mobile media suite. Actual PNG upload, live sessions and ACL grants; no mock image/storage/permission responses. Private partner list empty; Viewer sees preview but no form; Editor saves title/description in active Space; revoke/freeze after form opens denies write and preserves description/version2.
- Lint/typecheck PASS. Desktop+Pixel7 scenario2/2 PASS19.4s. Uses current production build e301722 (application code unchanged). Secret/diff scan clean. This expands M02 permission UI evidence; does not replace remaining P0 work.
- Next: protect unsaved metadata draft on viewer navigation/close; then continue metadata dates/tags and remaining media workflows.

- Shared UI test commit314462c52ad4a782b8058dca179ef207d54f00c7 PUSHED; origin/master exact SHA verified. Knowns OS-0Y6HP5 done.

## Task04.43 - Metadata draft exit guard (Knowns OS-X30AWK)
- Metadata form reports dirty/pending state. Viewer confirms before close/Escape/prev-next and browser Back, warning that an already-sent write may have committed and closing is not rollback. Cancel keeps form; canceled Back restores modal history marker. Accepted discard returns to gallery, clean forms exit normally. beforeunload guard registered; ACL-denied cleanup bypasses draft prompt. No browser storage persistence.
- Lint/typecheck/build PASS. Actual PostgreSQL/Supabase Storage desktop+Pixel7 suites4/4 PASS54.9s including close/change/Back cancel preserving draft, explicit discard/reopen with server text, and owner/shared-editor/revoke/frozen regression flows. Secret/diff scan clean.
- Scope limit: document-hidden privacy cleanup still clears viewer/draft; browser-specific unload prompt and device gestures are not independently verified here. Next: reconcile hidden-tab draft behavior with fresh authorization, then metadata dates/tags and remaining Stage04 P0.

- Draft guard commit69d4c539acb7e073a3d90631de6edf9ab76e37b6 PUSHED; origin/master exact SHA verified. Knowns OS-X30AWK done.

## Task04.44 - Hidden viewer draft and authorization recheck (Knowns OS-JJPG7E)
- Open viewer retains editor/image in memory when document hides, masking content until no-store detail authorization succeeds on visible/pageshow. Network failure stays masked with retry; denied session/access clears viewer/gallery. Existing draft version retained to detect concurrent changes. Gallery handles visibility itself only without an open viewer. No local/session storage persistence.
- Lint/typecheck/build PASS. Actual backend owner desktop+Pixel7 suites2/2 PASS46.3s verify controlled visibility events, hidden image, preserved draft, network failure mask/retry and session revoked while hidden clears content on return. Shared editor desktop/mobile2/2 passed on same app build in previous combined run. Fixture SQL placeholder lost during regex edit was fixed; production code unchanged for rerun. Diff/secret scan clean.
- Visibility transitions are simulated browser events; real OS tab/app switching not claimed verified. Supersedes prior hidden-document draft discard limitation. Commit attempt was not executed due to automatic review usage limit; resumed after tools became available. Next: captured/memory dates and remaining metadata/media P0.

- Hidden draft commitef8ef10e8e65638a4f0fafb490bd751d92ae88d8 PUSHED; origin/master exact SHA verified. Knowns OS-JJPG7E done.

## Task04.45 - Memory date storage and copy preservation (Knowns OS-86SFG5)
- Migration0109 adds nullable calendar memory_date with assignment account/time provenance, finite values and years0001-9999. Unknown dates stay null; no inference from upload time. ACL read returns a fixed YYYY-MM-DD string independent of session timezone. Runtime receives function execution only.
- New logical copies snapshot date/provenance; later source edits/trash do not propagate. Copy initialization increments metadata version when assigned date provenance exists, preserving the existing update trigger contract.
- Lint/typecheck/migration checksum/provision PASS. PostgreSQL sharing lifecycle integration PASS22.995s: unknown date, missing provenance/infinity rejection, opposite timezones, copy independence and revoked grant/session denial. Diff/secret scan clean.
- Scope: database foundation only; authenticated versioned date command, HTTP/UI, captured-time provenance and remaining Stage04 P0 still pending. No full M02 completion claim.

- Memory date commit c141c1de4af5052918d4fa01e7aca4017e8ec9a5 PUSHED; origin/master exact SHA verified. Knowns OS-86SFG5 done.

## Task04.46 - Versioned memory date command (Knowns OS-DTP2X1)
- Migration0110 exposes update_media_memory_date with live private-owner/shared-editor authorization, active Space locking, media version conflict checks and exact command replay after authorization. Assign/clear stores actor and server timestamp. Date validation rejects nonfinite/out-of-range values; PostgreSQL rejects impossible calendar dates.
- Resource revision, receipt, audit and outbox commit atomically; retries do not emit duplicate events. Binary storage remains unchanged. Runtime receives explicit function execution only.
- Lint/typecheck/migrate/provision PASS; actual PostgreSQL integration PASS13.182s covering assign/clear provenance, leap-day validation, stale/mismatched replay, concurrent writers (one winner), owner/editor/viewer, revoked permission/session, frozen Space and trash. Diff/secret scan clean.
- Next: strict date HTTP contract and desktop/mobile editing. Stage04 and full P0 goal remain incomplete.

- Memory date command commit05a5285b66ed0b2c0cc1be8db18d205fd5fb776c PUSHED; origin/master exact SHA verified. Knowns OS-DTP2X1 done.

## Task04.47 - Memory date HTTP contract (Knowns OS-ZW1X2P)
- Detail now reads nullable memoryDate in the same database snapshot as authorized metadata. PATCH accepts a separate exact commandId/spaceId/version/memoryDate shape, dispatching to the versioned date command. Date strings must be real Gregorian YYYY-MM-DD calendar values with year0001-9999; null clears. No timezone conversion or guessed date.
- Existing same-origin, authenticated session, streamed16KiB body bound, shared write rate budget and no-store protections apply. Combined/unknown command keys are rejected by service validation.
- Lint/typecheck/production build PASS. Real Next HTTP + PostgreSQL + Supabase Storage integration PASS23.3s, including initial null, invalid leap date/year/timestamp rejection, foreign write denial, assignment/exact replay, stale version conflict, clearing and existing media regression flows. Diff/secret scan clean.
- Next: date editing and display in viewer with desktop/mobile tests. Full Stage04 P0 remains incomplete.

- Memory date API commit7f1ff7393f72a61311c8f0bb0e393557b18d3e3b PUSHED; origin/master exact SHA verified. Knowns OS-ZW1X2P done.

## Task04.48 - Viewer memory date editor (Knowns OS-2ZKE4R)
- Viewer displays assigned calendar day without timezone conversion, or explicitly unknown. Existing editor offers metadata/date mode; date input supports assign and clear. One draft/command remains active, with mode switching disabled while dirty/pending to avoid losing another draft. Uses the existing exact replay, stale-version conflict, denied cleanup, exit guard and hidden-tab protection.
- Lint/typecheck/production build PASS. Owner desktop+Pixel7 real-backend tests2/2 PASS44.4s verify unknown date, date entry, dirty mode lock, saved display/database value and clearing; existing metadata retry/conflict/visibility/exit flows still pass. Shared viewer/editor/revoke/frozen tests2/2 passed on same build. Initial JSX syntax and SQL alias errors were corrected; no failed run reported as passing.
- Date-specific response-loss/conflict scenarios use shared implementation but were not separately exercised in browser; backend date replay/conflict/ACL tests passed in prior tasks. Stage04 remains incomplete: captured-time provenance, tags/favorites, album/gallery workflows, video and remaining P0.

- Viewer memory date commit4dbc7c07a2199061bbca15f1962a4ae61604dd4f PUSHED; origin/master exact SHA verified. Knowns OS-2ZKE4R done.

## Task04.49 - Account-scoped favorites storage (Knowns OS-A73EPK)
- BRD M02 D11, BR-M02-012, AC39/40: favorite belongs to User x Media, never grants access or inherits across accounts/copies. Migration0111 adds RLS-protected state with personal version and timestamps; false rows can retain version across unfavorite/refavorite. Runtime only receives read function execution, no table grants.
- read_media_favorite accepts session/media only, returns the caller's own state (default false/version0) only while media remains readable. No other-account argument or favorite counts exposed.
- Lint/typecheck/migration/provision PASS; actual PostgreSQL sharing lifecycle PASS28.116s verifies private denial, own favorite, no direct table access, no copy/account inheritance, independent B preference, revoked grant/session hiding. Diff/secret scan clean.
- Scope is storage/read projection only. Next: versioned favorite mutation then HTTP/UI/filter. Full favorites AC and Stage04 remain incomplete until those paths are tested.

- Favorites storage commit58c9d2f4e962b9b1085945190f1b210efb194171 PUSHED; origin/master exact SHA verified. Knowns OS-A73EPK done.

## Task04.50 - Versioned personal favorite command (Knowns OS-GD3CWD)
- Migration0112 set_media_favorite derives actor from live session, checks readable M02 media under locks, and compares personal favorite version (zero when absent). Exact command replay is checked after current authorization and returns without overwriting newer choice. False rows preserve version; concurrent same-version writers cannot silently overwrite.
- Receipt and audit are atomic. Personal favorite changes do not mutate media metadata/version, grants, or emit shared activity. Viewer-level read access is sufficient for managing one's own preference; no target-account parameter exists. Runtime gets explicit function execution only.
- Lint/typecheck/migrate/provision PASS; actual PostgreSQL integration PASS29.460s verifies owner/foreign, viewer favorite, account isolation, retry one audit, changed command/stale conflicts, concurrent writer single winner, unfavorite, old retry preserving newer state, metadata unchanged and revoked grant/session denial. Diff/secret scan clean.
- Next: favorite HTTP projection/command, viewer/gallery control and favorites filtering. Stage04/full P0 remain incomplete.

- Personal favorite command commit9949555d48a0d4ef7d0adf28168cd97dabc97280 PUSHED; origin/master exact SHA verified. Knowns OS-GD3CWD done.

## Task04.51 - Favorite HTTP contract (Knowns OS-HVSH5J)
- Authorized detail projects only session actor favorite boolean and personal version string in the same database snapshot. PATCH accepts exact commandId/favoriteVersion/favorited shape; requires boolean and canonical nonnegative bigint string. Other-account keys and mixed payloads rejected. Existing origin/session/body/rate/no-store guards apply.
- Lint/typecheck/production build PASS; actual HTTP2/2 PASS25.8s, including initial state, malformed inputs, foreign/origin denial, set/unset, exact retry, stale/mismatched command, old retry preserving new choice, metadata version unchanged, one audit, no grants created and revoked session rejection; existing real upload/storage suite passed. Shared-viewer mutation remains covered by previous PostgreSQL lifecycle test, not separately by this HTTP test. Diff/secret scan clean.
- Recovered Knowns OS-GD3CWD done after previous usage-limit prevented that update; its commit was already pushed. Next: viewer/gallery favorite controls and favorite filtering. Stage04/full P0 remain incomplete.

- Favorite API commit471d682202d895f2427270934dfb23764537b111 PUSHED; origin/master exact SHA verified. Knowns OS-HVSH5J done.

## Task04.52 - Viewer personal favorite control (Knowns OS-27AVS5)
- Readable viewer offers labeled favorite/unfavorite with aria-pressed and personal-scope explanation, independent of edit permission. Separate state avoids replacing/remounting metadata drafts when favorite refreshes. Pending command retains exact payload for replay; conflict reloads current favorite and asks for a new choice; denied access clears viewer. Combined metadata/favorite dirty tracking protects pending work on exit; abort on unmount.
- Lint/typecheck/production build PASS. Actual backend desktop+Pixel7 suites4/4 PASS1.2m: favorite/unfavorite, response lost after commit then exact retry with one audit, metadata draft preserved, plus existing sharing/revoke/frozen and owner workflows. Shared-viewer favorite click and favorite-specific conflict are not separately exercised in browser; backend coverage documented in preceding tasks. Diff/secret scan clean.
- Next: favorite gallery filtering and remaining M02 library workflows. Stage04/full P0 goal remain incomplete.

- Viewer favorite commit68dc0a2d08b1cebd1a2e8098c86c3929711972fa PUSHED; origin/master exact SHA verified. Knowns OS-27AVS5 done.

## Task04.53 - Favorite gallery filtering (Knowns OS-7TTTBE)
- Migration0113 filters caller favorites and current resource ACL before keyset limit51, using existing safe media projection. HTTP accepts only favorites=true; cursor scope distinguishes favorite and all-media pagination. Runtime gets explicit function grant.
- Gallery adds All/My Favorites selector, separate empty state, abort/reset when changing filter, and refreshes favorite results when viewer closes so unfavorited items can disappear. Filter control is disabled while viewer is open to protect drafts.
- Lint/typecheck/migrate/provision/production build PASS. Actual HTTP+desktop+Pixel7 suites6/6 PASS1.6m: own/foreign favorite lists, invalid filters, set/unset projection, 52 favorites over50+2 pages without duplicate IDs, cursor scope rejection, UI empty-filter switching/reset, and existing owner/shared regressions. Diff/secret scan clean.
- Populated favorite gallery return-after-unfavorite behavior implemented but not separately exercised in browser yet; shared revoke filtering uses the same live ACL predicate with prior database tests. Next strengthen these end-to-end scenarios and continue remaining metadata/tags/search/album/media P0. Stage04 incomplete.

- Favorite gallery commiteee4a85db5a0085558208f0a6b125cd2718f2f4d PUSHED; origin/master exact SHA verified. Knowns OS-7TTTBE done.

## Task04.54 - Shared viewer favorites end-to-end (Knowns OS-7CVRDB)
- Extended real two-account browser scenario: viewer without metadata edit rights can favorite, only B's row changes, external preference update produces conflict/current-state refresh, populated Favorites opens viewer, unfavorite then close yields empty gallery, and revoked media disappears despite retained favorite state.
- Lint/typecheck PASS; desktop+Pixel7 actual backend tests2/2 PASS32.2s on unchanged production build. Existing shared editor/revoke/frozen flow still passes. Diff/secret scan clean.
- Closes browser evidence gaps noted in Task04.52/04.53 for shared-viewer favorite, conflict and return-after-unfavorite. No production code change needed. Remaining Stage04 P0 includes metadata tags/captured-time provenance, broader search, albums, video, editing, exports and related integration.

- Shared favorite lifecycle commit1f38234b51def6dcfffa184f2dc1eb21e2e45767 PUSHED; origin/master exact SHA verified. Knowns OS-7CVRDB done.

## Task04.55 - Media tag storage and private projection (Knowns OS-ENM7AK)
- M02 ENT06/07 D09/D10 foundation: owner-scoped reusable tags and many-to-many media membership with RLS; runtime has no table grants. Trimmed nonempty exact values unique per owner. ACL projection exposes tags only on readable media, no global suggestions/counts. Shared copy snapshots independent membership.
- Lint/typecheck/migrate/provision PASS; real PostgreSQL sharing lifecycle PASS32.108s in preceding turn verifies private hiding, own read, duplicate/empty rejection, table denial, copy independence and revoked grant/session hiding. Code unchanged on recovery. Diff/secret scan clean.
- Previous commit command was not executed because automatic approval review hit usage limit; resumed from unchanged worktree. Storage/read only; versioned edit command, HTTP/UI/search and remaining Stage04 P0 pending.

- Media tags storage commit38495846e6dc59def7af5802017e50ba788251f7 PUSHED; origin/master exact SHA verified. Knowns OS-ENM7AK done.

## Task04.56 - Versioned media tag editing (Knowns OS-5WY20Q)
- Migration0115 adds authorized tag replacement using established owner/editor active-Space locking and media version checks. Validates distinct nonempty trimmed one-dimensional text values; empty array clears. Reuses tag IDs in media owner's scope, atomically replaces membership, advances media/resource revisions and records receipt/audit/outbox. Original title/file unchanged; exact replay follows current authorization.
- Lint/typecheck PASS. Docker Engine was stopped after session gap; restarted local Docker Desktop and database, verified pg_isready, then migration/provision PASS. Real PostgreSQL tag command integration PASS13.644s: invalid arrays, replace/clear/reuse, retry one audit/outbox, mismatched/stale requests, concurrent writers, owner/editor/viewer/revoked/frozen/trash/session enforcement and immutable binary.
- Diff/secret scan clean. Next tag API/UI and search; Stage04/full P0 remain incomplete.

- Tag edit command commitc55474d18585225ad56473a6a7142c5168b01f61 PUSHED; origin/master exact SHA verified. Knowns OS-5WY20Q done.

## Task04.57 - Media tags HTTP contract (Knowns OS-339TKJ)
- Authorized detail now returns sorted tag ID/value list in the same database snapshot. Strict commandId/spaceId/version/tags PATCH shape calls versioned tag command; validates array, distinct nonempty trimmed strings and canonical bigint version. Empty list clears. Existing origin/session/streamed body/rate guards retained; no tag owner/profile data exposed.
- Lint/typecheck/production build PASS. Restored local Storage after prior Docker restart. Real HTTP2/2 PASS29.5s covers initial tags, malformed/duplicate/null rejection, foreign denial, replace/exact replay, sorted safe fields, stale409 and clear; existing upload/storage regression passed. Diff/secret scan clean.
- Next tag editing/display UI and tag search; full Stage04 P0 remains incomplete.

- Tags API commitd569448bb9664d2152573e4122c41967713cfded PUSHED; origin/master exact SHA verified. Knowns OS-339TKJ done.

## Task04.58 - Media tag viewer editor (Knowns OS-5MGSZ4)
- Viewer renders authorized tags as plain text. Existing versioned editor adds tag mode with individual text rows, add/remove, trim and blank/duplicate validation; removing every row clears tags. Preserves existing pending payload, draft exit/visibility guard, conflict and denied cleanup. No delimiter parsing that would split a tag containing commas.
- Lint/typecheck/production build PASS; actual desktop+Pixel7 backend suites4/4 PASS1.4m: initial empty state, blank/duplicate rejection, save HTML-looking plain tag without markup execution, clear tags, existing metadata/favorite/draft and shared permission regressions. Diff/secret scan clean.
- Shared-editor tag-specific click/retry remains covered at database/API contract level rather than separately in browser. Next tag search and remaining metadata/gallery/album/media P0. Stage04 incomplete.

- Tag viewer commit839748d8b07a202d62215f014fb06889b0ec4510 PUSHED; origin/master exact SHA verified. Knowns OS-5MGSZ4 done.

## Task04.59 - ACL-filtered text and tag search foundation (Knowns OS-4XM8PY)
- Migration0116 searches literal case-insensitive substrings across title/description/tag values; optional exact tag and personal favorite predicates combine AND. Current media ACL applies before bounded keyset result. Percent/underscore are literal characters, not wildcard operators. Safe gallery projection only, no suggestions or private counts.
- Lint/typecheck/migration/provision PASS. Actual PostgreSQL sharing lifecycle PASS35.676s verifies title/description/tag matches, private hiding, literal wildcard characters, AND filters, copy tag independence, caller-scoped favorites and revoked grant/session hiding. Diff/secret scan clean. Resumed partial test edits after prior automatic-review usage limit; no unrun tests claimed passed.
- Scope: database search foundation; HTTP/UI still pending. Filename, dates, album/uploader/type/related-resource filters and sorting remain separate required P0 work. Stage04/full project incomplete.

- Search foundation commitfb062c85563ddca092a3ca2708921ede02e723f8 PUSHED; origin/master exact SHA verified. Knowns OS-4XM8PY done.

## Task04.60 - Media search HTTP and scoped cursors (Knowns OS-KDZV37)
- List API accepts q (literal text across title/description/tags) and tag (exact value), AND with favorites. Rejects repeated/blank/NUL filters; serialized filter data uses16KiB transport bound, not business tag quota. Cursor hashes query/tag/favorite scope and rejects changed filters; normal/all and favorite-only existing cursor formats retained.
- Lint/typecheck/production build PASS; actual HTTP2/2 PASS40.3s verifies50+2 search pages, query/favorite scope mismatch rejection, malformed filters, private no-results, literal percent, tag/text combination and favorites intersection; upload/storage regression passed. Diff/secret scan clean.
- Next search/filter UI, then remaining dates/album/uploader/type/related-resource filters and sort modes. Stage04/full P0 incomplete.

- Search API commit6f6777f84fb84967467b8b88fe286758790fc144 PUSHED; origin/master exact SHA verified. Knowns OS-KDZV37 done.

## Task04.61 - Gallery text and exact tag search controls (Knowns OS-TDBME5)
- Added explicit apply controls for literal title/description/tag text and exact tag, combined with favorites. Individual and all-filter clearing resets keyset results; existing abort handling prevents stale request writes. Filter controls lock while viewer is open; closing viewer refreshes filtered results after metadata/tag/favorite changes.
- Lint/typecheck/production build PASS. Actual owner upload/gallery desktop and mobile 2/2 PASS (1.4m), shared permission desktop/mobile 2/2 PASS in preceding run. Tests verify title case-insensitive search, description match, missing exact tag AND predicate, favorite intersection, individual/all clearing and no horizontal overflow.
- Initial owner tests failed before search: trace proved final upload HTTP200 took the chained operation beyond the old5s assertion timeout. Upload completion assertions now wait15s; full expanded scenario allows120s. No business assertion weakened. Diff/secret scan clean.
- Exact positive tag and filtered-after-edit browser scenarios remain to extend (SQL/HTTP matching already covered). Wider date/album/uploader/type/related filters and sorting remain pending; Stage04/full P0 incomplete.

- Gallery search commit3362f08c114b6106c0fe5036d8d22e52ef26679a PUSHED; origin/master exact SHA verified. Knowns OS-TDBME5 done.

## Task04.62 - Exact tag search and viewer refresh regression (Knowns OS-KHQ8WC)
- Real upload browser flow now searches the saved literal HTML-looking tag, opens the single match, removes its tag, verifies filtered empty state on close and restores all3 media with Clear All. No mock search responses.
- Lint/typecheck PASS; unchanged production build from04.61; desktop/mobile2/2 PASS1.6m. Diff/secret scan clean. An initial partially edited run was explicitly stopped before final rerun; not counted as passing.
- D10 search remains partial: wider filters/sorts, original filename and date provenance still pending. Stage04/full P0 incomplete.

- Tag search regression commit256c26756bd24bdf785bd52a7c3b82d45365137f PUSHED; origin/master exact SHA verified. Knowns OS-KHQ8WC done.

## Task04.63 - Gallery photo/video type filter (Knowns OS-MDWKTT)
- D10: migration0117 adds type-aware search with current ACL, text/tag/favorite intersection before keyset limit. Photo matches image MIME, video matches video MIME. Runtime receives explicit function grant only. Existing migrations/checksums preserved.
- API accepts only photo/video, rejects empty/unknown/repeated type and cursor type changes. Gallery selector locks while viewer open, resets pagination and participates in Clear All/filtered empty state.
- Migration/provision/lint/typecheck/production build PASS. Final actual HTTP/desktop/mobile6/6 PASS3.5m:50+2 filtered pages, scope rejection, private no-results, photo/video intersections, gallery selection and permission regression. Video-positive fixture changes synthetic metadata only; video upload/playback is NOT claimed complete.
- Fixed selector accessible name after initial browser timeout. Existing full HTTP upload scenario exceeded old30s budget; final measured36.4s with120s scenario timeout, assertions unchanged. Interrupted/failed preliminary runs not counted as passing. Diff/secret scan clean.
- Remaining D10 includes filename, dates, albums, uploader, related resource/place and sorting; Stage04 and full project P0 incomplete.

- Media type filter commit39956f28e73696068427692b5f01092dc5e0345c PUSHED; origin/master exact SHA verified. Knowns OS-MDWKTT done.

## Task04.64 - Permission-first uploader search foundation (Knowns OS-C2EXVB)
- D10: migration0118 filters by uploader UUID, optionally combined with type, text, exact tag and caller favorites. All predicates and current object ACL apply before keyset limit; safe gallery projection only. No account lookup/summary exposed, wrong or nonexistent uploader yields empty.
- Migration/provision/lint/typecheck PASS. Actual PostgreSQL sharing lifecycle PASS42.735s proves private hiding, owner match, wrong/nonexistent uploader empty, type intersection, shared-copy caller favorite match, revoked grant and revoked session hiding. Diff/secret scan clean.
- Database foundation only; uploader HTTP/UI and bounded permission-safe selection still pending. Stage04/full P0 incomplete.

- Uploader query commit1a9c5b17284244478dc75f0961999f6199a7bd46 PUSHED; origin/master exact SHA verified. Knowns OS-C2EXVB done.

## Task04.65 - Uploader HTTP filter and cursor scope (Knowns OS-V43R7Z)
- D10 list API accepts one uploader UUID; rejects empty/malformed/repeated input. Uploader combines AND with query/tag/type/favorite through0118. Cursor hash binds uploader and rejects swapping identities between pages. No account profile lookup or new response fields.
- Lint/typecheck/production build PASS; actual HTTP2/2 PASS59.6s. Tests verify50+2 unique pages with uploader/type/text/favorite combination, changed-uploader cursor rejection, wrong/nonexistent uploader empty and private results hidden from foreign caller. Real image upload regression PASS38.4s. Diff/secret scan clean.
- Uploader selection UI still pending. Stage04/full P0 incomplete.

- Uploader API commite19666df21dd1cda42c3041bfb34c0fadd697050 PUSHED; origin/master exact SHA verified. Knowns OS-V43R7Z done.

## Task04.66 - Permission-filtered uploader choices foundation (Knowns OS-0ZPZ52)
- Migration0119 derives distinct uploader choices only from currently readable media, stable UUID keyset with51-row bound. Returns UUID/self flag and optional display name. Own name allowed; foreign name reuses read_partner_profile and explicit display_name grants, never whole profile or media counts.
- Migration/provision/lint/typecheck PASS. Actual PostgreSQL sharing lifecycle PASS46.994s verifies private choices hidden, own choice, cursor boundary, shared unnamed choice, explicit name grant reveals synthetic name, name revocation hides name, media grant revocation removes choice and session revocation returns empty. Diff/secret scan clean.
- Database foundation only; HTTP paging and gallery selection UI remain next. Stage04/full P0 incomplete.

- Uploader choices commitb7ec05953b20b47846250ed0eb350a75bf9d3c20 PUSHED; origin/master exact SHA verified. Knowns OS-0ZPZ52 done.

## Task04.67 - Uploader choices HTTP endpoint (Knowns OS-7VTE25)
- GET /api/media/uploaders uses canonical single session cookie, current actor, same-origin checks, shared media_list budget and no-store/Vary Cookie. Only optional UUID after accepted; invalid/repeated/unknown params rejected. Service projects id/isSelf/displayName and up to50 choices with nextCursor from0119.
- Lint/typecheck/production build PASS; actual HTTP2/2 PASS1.1m. New checks: own safe projection, foreign private-empty, cursor boundary, malformed/repeated params, no session401, foreign Origin403 and no-store. Existing real image upload regression PASS41.4s. Diff/secret scan clean.
- More-than50 distinct-uploader HTTP fixture not yet exercised; existing database bound and single-uploader cursor boundary verified. Gallery uploader selection still pending. Stage04/full P0 incomplete.

- Uploader choices API commit1a0187f7028c699cf40f95fdef4f8c4344cfffa1 PUSHED; origin/master exact SHA verified. Knowns OS-7VTE25 done.

## Task04.68 - Gallery uploader selection (Knowns OS-6P5SYZ)
- Added uploader selector using real permission-filtered API: self label, authorized names or anonymous ordinal labels; explicit refresh, loading/error and load-more. Abort stale reads; clear choice names on hidden tab and re-fetch on visibility/pageshow. Preserve selected UUID if choices unavailable, so failed reads never broaden active filter. Viewer locks controls.
- Gallery uploader combines with other predicates, resets paging and participates in Clear All and filtered refresh. No client profile lookup or persistent storage.
- Lint/typecheck/production build PASS. Actual owner desktop/mobile2/2 PASS1.5m; shared permission desktop/mobile2/2 PASS in preceding run on same build. Tests exercise self selection, type/text intersections, Clear All and revoked session flow. Updated old single-alert test assumptions to select intended error after new component also reports failed authorization.
- Resumed after automatic-review usage limit: untracked component existed, Knowns plan/gallery edits had not executed. No failed run counted as passing. Diff/secret scan clean.
- Bulk distinct-uploader paging, explicit choice retry and profile-name revoke browser cases remain coverage to extend (DB/HTTP boundaries already tested). Stage04/full P0 incomplete.

- Uploader selector commit21786580b806df6bf55be0151b6859c65e790fad PUSHED; origin/master exact SHA verified. Knowns OS-6P5SYZ done.

## Task04.69 - Uploader choice network retry regression (Knowns OS-35FV8J)
- Real desktop/mobile flow injects transport failure only for choices, verifies stale self label removed, selected UUID preserved and unavailable label shown; restores real endpoint and verifies choice/error recovery without losing filter.
- Lint/typecheck PASS; unchanged production build from04.68; browser2/2 PASS1.6m. Diff/secret scan clean. No mocked successful business response.
- Stage04/full P0 incomplete; date/album/related filters and sorting remain, as do bulk uploader paging and shared-name browser coverage.

- Uploader recovery regression commit12d53ca34b3aa9eed3011c28d043bedf25a2faae PUSHED; origin/master exact SHA verified. Knowns OS-35FV8J done.

## Task04.70 - Memory-date interval search foundation (Knowns OS-5CM127)
- D10 migration0120 adds inclusive optional memory-date lower/upper bounds with existing query/tag/type/uploader/favorite/ACL predicates before keyset limit. Null memory dates do not match an active bound; no fallback to uploaded/captured date. Reversed/out-of-supported-year/nonfinite bounds produce no rows at SQL layer; strict transport validation remains next task.
- Migration/provision/lint/typecheck PASS. Actual PostgreSQL sharing lifecycle PASS42.337s verifies exact leap-day and open bounds, outside/reversed/nonfinite ranges, private hiding, shared-copy date independence, revoked grant hiding and unknown dates excluded from broad0001-9999 range. Diff/secret scan clean.
- Database foundation only; HTTP/UI date controls and uploaded/captured date filtering still pending. Stage04/full P0 incomplete.

- Memory interval query commitcc0c927e39b699aa63f200393a5d0153d6541985 PUSHED; origin/master exact SHA verified. Knowns OS-5CM127 done.

## Task04.71 - Memory-date interval HTTP filter (Knowns OS-83ZEKJ)
- List API accepts memoryFrom/memoryTo strict real YYYY-MM-DD days, supports either bound, rejects blank/noncalendar/year0000/repeated/reversed bounds. Calendar validation performs no timezone conversion. Dates combine existing filters through0120; cursor scope includes both bounds and rejects changes.
- Lint/typecheck/production build PASS; actual HTTP2/2 PASS1.0m verifies unknown dates empty, exact leap-day50+2 pages, changed-bound cursor rejection, malformed dates, outside-range empty and private caller hiding. Real upload regression PASS37.5s. Diff/secret scan clean.
- Date controls UI remains next; uploaded/captured date filtering and other D10 fields/sorts still pending. Stage04/full P0 incomplete.

- Memory-date API commit7087b42e20e7df89a78308c0619444c5e3fd6d10 PUSHED; origin/master exact SHA verified. Knowns OS-83ZEKJ done.

## Task04.72 - Gallery memory-date interval controls (Knowns OS-TBJGK5)
- Added explicit-apply from/to date controls with supported year bounds, reversed-range correction, individual bound clearing and Clear All reset. UI explains inclusive bounds and unknown-date exclusion. Dates combine existing filters, reset keyset results and refresh filtered view on close.
- Lint/typecheck/production build PASS; actual desktop/mobile owner/shared4/4 PASS2.4m. Browser verifies reversed range, unknown dates empty, exact leap-day match, open bound after clearing start and full gallery after clearing end; existing editing/privacy flows pass. Diff/secret scan clean.
- Remaining date work includes captured/uploaded ranges and sorting; other M02 P0 and Stage04/full project remain incomplete.

- Gallery memory dates commitae12e767e33468bebc7f99513d07d447e4c902b7 PUSHED; origin/master exact SHA verified. Knowns OS-TBJGK5 done.

## Task04.73 - Upload calendar interval with explicit timezone (Knowns OS-50XVCN)
- Migration0121 adds uploaded date bounds with explicit pg_timezone_names zone, calendar-inclusive days, independent memory-date predicates and existing ACL/filter intersection before keyset limit. Invalid zone yields no rows at SQL layer; transport validation follows separately. No production timestamp mutations.
- Resumed after automatic-review usage failure; verified migration history count0 before correcting duplicate draft predicate. Migration/provision/lint/typecheck PASS. Actual PostgreSQL lifecycle PASS46.584s checks New York midnight microsecond boundary, UTC day difference, DST spring transition and23-hour day end, invalid zone and private hiding. Test timestamp changes are synthetic fixture-only and restored. Diff/secret scan clean.
- Database foundation only; API/UI explicit timezone/date controls pending. Captured-date ingestion/filter/sort still incomplete; Stage04/full P0 incomplete.

- Upload timezone query commit75a8f33814b25d508bd08e9dc232b9861998725c PUSHED; origin/master exact SHA verified. Knowns OS-50XVCN done.

## Task04.74 - Upload date timezone HTTP filters (Knowns OS-2S4XZS)
- List API accepts uploadedFrom/uploadedTo plus required explicit timezone when either bound is present. Reuses strict calendar validation, rejects reversed bounds, missing/standalone/invalid/repeated timezone and repeated date params. Zone validates against PostgreSQL catalog used by0121. Cursor scope includes upload dates and timezone alongside all other filters.
- Lint/typecheck/production build PASS; actual HTTP2/2 PASS1.2m verifies50+2 pages, UTC vs New York day difference, changed-zone cursor rejection, invalid inputs and private hiding. Real upload regression PASS39.5s. Diff/secret scan clean.
- UI upload-date/timezone controls remain next; captured dates and remaining M02 P0 incomplete. Stage04/full project incomplete.

- Upload-date API commit0df8e72d6bd6ac32167ade8b79024895448b0887 PUSHED; origin/master exact SHA verified. Knowns OS-2S4XZS done.

## Task04.75 - Gallery upload-date and timezone controls (Knowns OS-5YCCNQ)
- Added explicit-apply uploaded date bounds and timezone selector using existing M10 timezone choices/default. UI explains independence from memory dates; rejects reversed upload range, supports individual clearing and Clear All. Sends timezone only while upload bounds active; filters and keyset reset stay combined.
- Lint/typecheck/production build PASS; actual desktop/mobile owner/shared4/4 PASS2.9m. Browser proves same synthetic near-midnight uploaded timestamp matches New York date but not UTC date, open-ended filter and Clear All restore gallery. Existing privacy/editor regression passes. Diff/secret scan clean.
- UI uses configured timezone option list and app default (not auto-loading account preference). Broader preference integration and captured-date ingestion/filter/sort remain pending along with other M02 P0. Stage04/full project incomplete.

- Gallery upload dates commit30cee5fdb4865f4cdb4d56ec20c773e485773488 PUSHED; origin/master exact SHA verified. Knowns OS-5YCCNQ done.

## Task04.76 - Gallery timezone follows account preference (Knowns OS-MYWGB6)
- Gallery now consumes existing PreferenceRuntime. Until explicitly overridden, timezone follows loaded account preference; override remains separate from asynchronous preference updates. Clear All returns to account timezone. Saved timezone is included even outside preset options. Uploaded timestamps use existing account date/time formatter.
- Lint/typecheck/production build PASS; actual desktop/mobile owner/shared4/4 PASS3.0m. Real fixture stores UTC personal preference and verifies gallery default and Clear All, with existing explicit zone switching and privacy regression. Diff/secret scan clean.
- Stage04/full P0 incomplete; captured date pipeline, remaining search fields/sorts and other module work remain.

- Gallery account timezone commit39a0a3f32f22d2dfed700e4323f79d30fbbecd5a PUSHED; origin/master exact SHA verified. Knowns OS-MYWGB6 done.

## Task04.77 - Album-aware gallery search foundation (Knowns OS-BNTH0P)
- Migration0122 adds optional manual album membership predicate requiring current album readability AND individual media ACL before keyset limit, combined with prior filters. No album metadata/counts projected; absent upload bounds use UTC only as inert timezone default.
- Migration/provision/lint/typecheck PASS. Actual PostgreSQL album lifecycle PASS7.387s proves empty album, own member match, shared album with private media hidden, both grants visible, removed membership hidden and revoked album hidden despite media grant. Diff/secret scan clean.
- Found inherited defects requiring next fixes: AlbumService.create calls5 SQL placeholders with4 arguments; album add/remove commands emit constant source_revision1, so re-add fails unique outbox(source_module,source_id,source_revision,event_type). Initial new test exposed re-add failure. Filter fixture restoration currently uses direct membership INSERT explicitly; this is NOT proof re-add command works.
- Album HTTP/UI filter pending; Stage04/full P0 incomplete.

- Album filter query commit230c27de9f2540313bff854927c16abc4d981c60 PUSHED; origin/master exact SHA verified. Knowns OS-BNTH0P done.

## Task04.78 - Repair album creation HTTP runtime (Knowns OS-2JC7MQ)
- Fixed register_album binding from five placeholders to four arguments. Real HTTP exposed missing album request policies and runtime EXECUTE grants; migration0123 and explicit provision allowlist repair both without changing applied migrations.
- Lint/typecheck PASS; production build PASS before runtime-only provision changes. Actual HTTP create/retry/private listing/cross-origin/payload mismatch PASS (1 test,2.1s); PostgreSQL album ACL regression PASS7.443s. Initial HTTP503 reproduced before missing policies/grants were fixed.
- Unrelated inherited service formatting remains unstaged. Album repeated membership command outbox defect and gallery album API/UI remain next; Stage04/full P0 incomplete.

- Album runtime fix commit9a84dd7559f8ff64ada8f2d4a39541cc279daa87 PUSHED; origin/master exact SHA verified. Knowns OS-2JC7MQ done. Migration trailing blank line warning is cosmetic; applied checksum preserved.

## Task04.79 - Repair repeated album membership commands (Knowns OS-7RFWHY)
- Migration0124 serializes membership commands on album row before receipt lookup, increments album version and emits membership events using album identity/revision. Fixes repeat add/remove and same media in multiple albums without constant outbox-key collisions. No consumer of the previous membership event source was found.
- Replaced direct membership fixture restoration with real commands. Lint/typecheck PASS; PostgreSQL lifecycle, sequential retries, two concurrent identical commands, single audit/outbox, multiple albums and ACL regression PASS13.602s; migration/checksums PASS. Diff and secret scan clean.
- Album membership HTTP runtime and gallery album API/UI remain pending; Stage04/full P0 incomplete.

- Album membership fix commit1a545a541ff76afc9276a1eeb0f39cadadf5f1a5 PUSHED; origin/master exact SHA verified. Knowns OS-7RFWHY done.

## Task04.80 - Album filter HTTP gallery (Knowns OS-MHHQRH)
- Gallery API accepts one strict album UUID, includes it and all combined filters in cursor scope, and dispatches ACL-aware SQL0122. Invalid/duplicate values fail400; inaccessible/nonexistent album returns empty.
- Lint/typecheck/production build PASS. Actual HTTP album test PASS13.6s: empty album,52 synthetic metadata members paged50+2 without duplicates, combined query/type/uploader, video mismatch, foreign/private isolation, absent album and changed cursor scope. This fixture verifies filtering, not real video ingestion.
- Diff/secret scan clean. Album selection UI and remaining M02 P0 pending; Stage04/full P0 incomplete.

- Album gallery API commit58506b1f6f7bd531961ebaafca88aa717462cedd PUSHED; origin/master exact SHA verified. Knowns OS-MHHQRH done.

## Task04.81 - Album selector in gallery (Knowns OS-1KTR1N)
- Added private album choices, combined gallery filtering, Clear All reset, viewer-close refresh and filtered empty state. Abort/visibility revalidation clears stale album titles while preserving selection; failed choices never broaden the media query. Titles render as React text.
- Lint/typecheck/build PASS. Desktop owner/shared and mobile shared passed initial run; mobile owner initially timed out at pre-existing upload pause completion (5s, still verifying). Aligned that completion wait to existing15s upload assertions, preserving persisted-count/pending-count checks. Mobile owner rerun PASS1.7m. All four scenarios now passed; real album membership and real upload bytes exercised.
- Tool usage-limit review interruption prevented initial retry; resumed without losing work. Diff/secret scan clean. Existing album list endpoint remains unbounded and needs paging; shared-album selector revocation browser case and full album management still pending. Stage04/full P0 incomplete.

- Album selector commit1f60b6e777a7984497d7aae743bdb2584862232a PUSHED; origin/master exact SHA verified. Knowns OS-1KTR1N done.

## Task04.82 - Paged album choices (Knowns OS-ARNB50)
- Migration0125 returns only id/title with current ACL before51-row keyset limit. HTTP GET album uses strict optional UUID after, rejects duplicate/unknown params, returns50+nextCursor. Existing SQL list retained for internal compatibility. Runtime grant explicit.
- Selector appends/deduplicates pages, clears cursor/labels on refresh, hidden tab or failure, preserves selected UUID while its page is unverified.
- Migration/provision/lint/typecheck/build PASS; actual HTTP52 albums50+2, minimal projection, foreign-page privacy and invalid cursors, plus desktop/mobile load-more and refresh PASS3/3 in20.8s. Diff/secret scan clean. Inherited album service formatting remains unstaged.
- Shared album selector revocation case, album management and remaining M02 P0 still pending; Stage04/full P0 incomplete.

- Album choices paging commit65e046ffa6c2d6801128e463a4611fdb3e3de305 PUSHED; origin/master exact SHA verified. Knowns OS-ARNB50 done.

## Task04.83 - Shared album browser revocation (Knowns OS-C8FAEJ)
- Extended actual two-account upload/browser test: shared album choice does not expose private member; separate media grant reveals it; revoking album grant and pageshow revalidation removes title/results while retaining selected UUID. Clear All reveals still-authorized media independently. Existing viewer/editor/revoke/frozen-Space assertions retained.
- Lint/typecheck PASS; desktop/mobile2/2 PASS1.2m. No production code change; tested existing production build from Task04.82. Diff/secret scan clean. This proves revalidation behavior, not instantaneous realtime revocation of already rendered content.
- Full album management and remaining M02 P0 pending; Stage04/full P0 incomplete.

- Shared album revocation test commit5f0f346d8fd507dab1ef23026c941057b919223f PUSHED; origin/master exact SHA verified. Knowns OS-C8FAEJ done.

## Task04.84 - Create private albums from gallery (Knowns OS-1WG6KE)
- Added real create form with required title, optional description and Private default explanation. Successful creation selects new empty album and refreshes choices. Pending command/payload remains immutable after uncertain response; retry reuses exact command rather than creating duplicate. Byte limit checked before submission.
- Lint/typecheck/build PASS. Actual desktop/mobile creation+choice paging4/4 PASS20.9s: first POST really persists then response deliberately lost; retry identical body, exactly one database album, no resource grants, description preserved, safe literal title, selected empty album and no mobile overflow. Fault injection tests uncertainty only; success uses real API/database.
- Diff/secret scan clean. Pending command persists in mounted form only; reload recovery not implemented. Cover/shared creation controls and full album management remain pending; AC-M02-17 partially covered, Stage04/full P0 incomplete.

- Private album creation commitb736d101c0d0b82b3a72120991323bdb353ca26d PUSHED; origin/master exact SHA verified. Knowns OS-1WG6KE done.

## Task04.85 - Album membership HTTP runtime (Knowns OS-TSJ4PK)
- Migration0126 permits add/remove request policies; local provisioning adds bounded defaults and explicit EXECUTE grants for two membership functions. Existing HTTP commands now usable by runtime.
- Migration/provision/lint/typecheck PASS; actual HTTP album scenario PASS12.8s on existing production build (runtime configuration change). Verifies foreign actor403, cross-origin403, invalid input400, exact add/remove retries, re-add, same media in two albums, removal preserving other membership and untrashed original.
- Diff/secret scan clean. Existing creator-only membership policy needs alignment with approved shared-editor semantics before full album P0; shared-private confirmation UI and full management pending. Stage04/full P0 incomplete.

- Album membership runtime commitc57287a5449458eb94efe4eb93dd1d7efe4a9d83 PUSHED; origin/master exact SHA verified. Knowns OS-TSJ4PK done.

## Task04.86 - Shared album editor membership (Knowns OS-KY3TAF)
- Migration0127 replaces creator-only membership gate with locked private-owner/shared-owner-or-editor authorization, following existing active-Space lock order. Rechecks live grants/resource state before receipts; shared owner cannot bypass frozen Space through private path. Membership requires a readable actual media row, including removal to prevent blind edits of private partner items.
- Lint/typecheck PASS; PostgreSQL lifecycle/concurrency PASS17.961s verifies owner/editor additions both retained, viewer denial, editor removal/retry, revoked/frozen retry denial and independent private-album writes. Local migration checksums PASS; HTTP private membership regression PASS. No browser code changed.
- Diff/secret scan clean. Shared-private media confirmation choices and membership UI remain pending; not full album P0. Stage04/full P0 incomplete.

- Shared album editor commitcd9f558f626184942f4c8fc67da3ecf1bd674a27 PUSHED; origin/master exact SHA verified. Knowns OS-KY3TAF done.

## Task04.87 - Editable album destinations (Knowns OS-F7120R)
- SQL0128 adds advisory paged id/title/is_shared destinations mirroring current locked album edit policy; API accepts strict editable=true. Viewer/frozen shared albums excluded, private owner album remains available. Mutation commands retain authoritative locks.
- Lint/typecheck/build/migration/provision PASS. PostgreSQL lifecycle PASS19.029s includes private owner, viewer exclusion, shared editor and frozen Space; actual HTTP52 albums50+2, minimal projection, foreign privacy and invalid flags PASS16.9s after tool usage-limit interruption.
- Diff/secret scan clean; inherited service formatting excluded. Destination selection UI/confirmation remains next; Stage04/full P0 incomplete.

- Editable album destinations commit018714236b50a06737ff5ab18fcab9d092f3eb6b PUSHED; origin/master exact SHA verified. Knowns OS-F7120R done.

## Task04.88 - Viewer album membership controls (Knowns OS-QJMVSY)
- Added paged editable destination selector in viewer, explicit keep-current-rights confirmation, add/remove commands and exact pending retry. Failed/revalidated choices clear stale titles; viewer dirty guard includes pending album mutation alongside metadata/favorite drafts. Removal never deletes original.
- Lint/typecheck/build PASS; desktop/mobile actual upload + membership retry/noncascade/leave-guard and existing shared ACL regression4/4 PASS1.7m. Lost first response occurs after real server write; retry body identical, two album memberships persist once, remove leaves other album/original intact and gallery filter empty. Diff/secret scan clean.
- Current UI covers keep-current-rights path; Share Existing/Shared Copy alternatives, bulk add/remove and complete album detail/cover/rename remain P0 work. Pending retry is mounted-memory only. Stage04/full P0 incomplete.

- Viewer album membership commit076fa232b69caa381d5fbe3f6afd0109eaa76b00 PUSHED; origin/master exact SHA verified. Knowns OS-QJMVSY done.

## Task04.89 - Atomic album sharing decision (Knowns OS-NRCFK9)
- Migration0129 combines explicit Keep Private/Share Existing/Shared Copy with membership in one transaction. Recipient and Space derive from editable shared album; sharing requires source ownership and supplied resource version. Outer command receipt returns same resulting media on retry; child sharing/membership commands retain established audits/outbox and identity semantics.
- Lint/typecheck PASS; actual PostgreSQL decision scenario PASS12.260s verifies original/copy privacy, exact retry, invalid confirmation/version/body reuse, nonowner denial, frozen retry denial, and injected membership failure rolling back new copy. Local migration/checksums and prior membership lifecycle regression PASS. Diff/secret scan clean.
- Database foundation only: runtime grant/API/context/UI wiring not yet implemented; no claim complete shared-album decision flow. Stage04/full P0 incomplete.

- Atomic album decision commit8dc493cd22e91fef8a84b6788b1fc731c8c0f5cb PUSHED; origin/master exact SHA verified. Knowns OS-NRCFK9 done.

## Task04.90 - Atomic album decision HTTP (Knowns OS-HM9HS6)
- Existing membership POST dispatches explicit mode payload to validated decision service. Exact fields required; canonical bounded bigint sourceVersion, confirmation true and mode allowlist enforced. No client recipient override. Runtime grant explicit; legacy membership requests retained.
- Provision/lint/typecheck/build PASS; actual HTTP decision scenario PASS14.5s verifies private original hidden404, Shared Copy visible to partner with original still hidden, identical retry one copy, Share Existing same ID, stale version409, malformed input400, frozen retry403. Initial fixture issues corrected: Space/members created in one transaction, detail privacy contract404 rather than403.
- Diff/secret scan clean. UI source-version/context and three-choice controls still pending; Stage04/full P0 incomplete.

- Atomic album decision HTTP commitb7e64f4e6bb9c048764d5467575b691343c06eb6 PUSHED; origin/master exact SHA verified. Knowns OS-HM9HS6 done.

## Task04.91 - Owner sharing version context (Knowns OS-2SRGGW)
- SQL0130 exposes current resource version only to readable media owner. Detail API/type adds nullable sharingVersion, separate from metadata version; runtime grant explicit. Partner receives null even with media access.
- Migration/provision/lint/typecheck/build PASS before interruption. Resume checked worktree/HEAD; real HTTP PASS16.9s verifies owner uses returned version for copy, partner null, Share Existing increments sharingVersion1->2 without metadata version change. Tool usage-limit had prevented initial test execution; resumed test now complete.
- Diff/secret scan clean. Three-choice UI remains next; Stage04/full P0 incomplete.

- Owner sharing context commita7c00b27a1692b1a416fcd90e4dff48785dc07b9 PUSHED; origin/master exact SHA verified. Knowns OS-2SRGGW done.

## Task04.92 - Three-choice shared album UI (Knowns OS-3Y2NWV)
- Owner selecting shared destination gets Keep Private, Share Existing, Create Shared Copy with distinct privacy explanations and explicit confirmation. POST uses atomic decision DTO and current owner sharingVersion; DELETE preserves existing semantics. Pending retries freeze mode/version/payload.409 refreshes context and requires a new selection/confirmation.
- Lint/typecheck/build PASS after correcting generated test prefix UTF-8 decoding error. Actual desktop/mobile decision+membership4/4 PASS46.5s; expanded conflict scenario2/2 PASS26.6s verifies original private with copy visible, lost-response retry exactly one copy, same-source share, stale-version no silent write and reconfirmation. Source ownership gate uses owner-only context previously HTTP-tested.
- Diff/secret scan clean. Pending command remains mounted-memory only; bulk album operations, complete album detail/rename/cover and other M02 P0 remain incomplete. Stage04/full P0 incomplete.

- Three-choice album UI commit9e84301e49d168cefe6f5f4b7818fddb87acf446 PUSHED; origin/master exact SHA verified. Knowns OS-3Y2NWV done.

## Task04.93 - Repeated Share Existing (Knowns OS-RXZK1J)
- Reproduced duplicate live-grant failure with a fresh command/current source version. Migration0131 preserves existing grant rows under the resource lock and creates a viewer grant only when no live grant exists. Command receipts, revision/audit/outbox remain intact.
- Lint/typecheck PASS; actual PostgreSQL atomic decision regression PASS10.902s (repeat, editor row unchanged, revoke/reissue), sharing lifecycle PASS47.867s. Migration/checksums PASS; actual album HTTP PASS12.8s.
- Diff/secret scan clean. Stage04 and full M01-M10 P0 remain incomplete; album management and remaining gallery scope continue next.

- Repeated Share Existing commit4ce4fd37666c5fc973193113249e359f73e62182 PUSHED; origin/master exact SHA verified. Knowns OS-RXZK1J done.

## Task04.94 - Versioned album metadata command (Knowns OS-0Q4FR6)
- SQL0132 implements ML-06 name/description editing with current lock_album_edit authorization, optimistic album version, immutable command receipt and single audit/outbox. No media/membership update. Public execution revoked; HTTP/runtime grant/UI follow in separate tasks.
- Lint/typecheck PASS; real PostgreSQL test PASS8.121s: owner/editors, viewer denial, owner/editor concurrent stale-write rejection, identical retry, changed payload rejection, revoked retry and disconnecting writes denied, original media and membership rows unchanged. Migration/checksums PASS.
- Diff/secret scan clean. This is the database slice only; Stage04 and full P0 remain incomplete.

- Album metadata DB commit778167fde9346911e4306be2a15088df08526030 PUSHED; origin/master exact SHA verified. Knowns OS-0Q4FR6 done.

## Task04.95 - Album metadata HTTP update (Knowns OS-5XC3CP)
- PATCH /api/media/album shares bounded4000-byte JSON/origin/session/error handling with POST; strict metadata DTO and canonical positive bigint string version. Dedicated30/min budget and explicit runtime function grant.
- Migration/provision/lint/typecheck/build PASS; real HTTP album scenario PASS12.0s includes rename/null description, retry, stale409, malformed version/fields400, missing session401 and foreign/origin403. Existing album creation/paging/membership/sharing scenario still passes.
- Diff/secret scan clean; inherited service formatting excluded from commit. Album detail read context and edit UI remain next; Stage04/full P0 incomplete.

- Album metadata HTTP commit3d213a3d1e22b513157dc2abd47dc40d2af9150b PUSHED; origin/master exact SHA verified. Knowns OS-5XC3CP done.

## Task04.96 - Album detail read context (Knowns OS-9ZQVK8)
- SQL0134 and strict GET album?id return ACL-filtered title/description/string version/advisory can_edit/is_shared, with404 for inaccessible/missing albums. No membership counts exposed. Explicit runtime grant; existing list budget retained.
- Migration/provision/lint/typecheck/build PASS. Actual HTTP PASS13.4s verifies exact owner DTO, foreign/missing404, malformed query400, editor/viewer differences, revocation404, disconnecting owner read-only. Initial test incorrectly expected partner read during disconnect without processing window; corrected to404 per existing SQL0042 ACL.
- Prior tool usage-limit interrupted test edits; resumed same live call and verified completion. Diff/secret scan clean; inherited formatting excluded. Album edit UI next; Stage04/full P0 incomplete.

- Album detail context commit12df3008036e261eeb0252e0d89af0a93e778c7d PUSHED; origin/master exact SHA verified. Knowns OS-9ZQVK8 done.

## Task04.97 - Album metadata editing UI (Knowns OS-APZP0W)
- Selected album panel displays current readable metadata and editing only with advisory can_edit; server rechecks. Draft retains original version through visibility revalidation. Pending PATCH freezes payload, uncertain result retries same command,409 requires explicit discard/reload. Album switching/create/clear disabled while draft/pending; unload/link navigation warns. Hidden/unavailable detail is masked.
- Lint/typecheck/build PASS; actual desktop/mobile edit tests2/2 PASS9.3s (real write then lost response, same retry payload, stale version409 after concurrent update/revalidation, cancel/confirm reload, inaccessible content removed). Creation/membership regressions4/4 PASS35.7s. Secret/diff checks clean.
- Pending commands/drafts remain mounted-memory only; reload persistence, full album cover/sort/trash/share workflows and other M02 P0 remain. Stage04/full P0 incomplete.

- Album metadata UI commitdbf5f1be741f9b156b6b4923292b3c4f5eb6b272 PUSHED; origin/master exact SHA verified. Knowns OS-APZP0W done.

## Task04.98 - Album cover reference and authorization (Knowns OS-TWHM0K)
- SQL0135 nullable media reference and versioned set/clear cover command reuse current album editor lock, require readable media, preserve receipt/audit/outbox. ACL-filtered scalar reader returns no reference for inaccessible album/media or trashed media. No implicit media sharing, copying or membership changes.
- Lint/typecheck/migration checksums PASS; real PostgreSQL cover test PASS10.549s (retry/conflict, private cover hidden to shared-album editor, media grant/revoke, trashed fallback, clear); metadata concurrency regression PASS9.301s. Diff/secret scan clean.
- Database slice only; cover HTTP/UI/preview fallback follow next. Stage04/full P0 incomplete.

- Album cover DB commitbc656e3875b2df9a06e7497daafb9e52d9ce35c8 PUSHED; origin/master exact SHA verified. Knowns OS-TWHM0K done.

## Task04.99 - Album cover HTTP commands (Knowns OS-XDRJTE)
- PUT /api/media/album accepts exact command/album/version/media-nullable DTO using existing update budget and bounded authenticated origin-checked handler. Detail adds cover_media_id via ACL-filtered scalar; explicit runtime function grants.
- Provision/lint/typecheck/build PASS; real HTTP PASS13.7s verifies set/retry/clear/stale409, invalid400, foreign/origin403, private cover null for shared-album editor, then readable reference only after separate media sharing. Existing metadata/paging/membership/sharing checks pass. Diff/secret scan clean; inherited formatting excluded.
- Cover selection/preview UI next; Stage04/full P0 incomplete.

- Album cover HTTP commit05b960b82eccd4005320220b41e500ad5b00bd1a PUSHED; origin/master exact SHA verified. Knowns OS-XDRJTE done.

## Task04.100 - Album cover selection and preview UI (Knowns OS-NSPK9V)
- Album panel selects cover from loaded gallery results or default; more results use existing gallery paging. Exclusive metadata/cover drafts retain selection version, freeze uncertain PUT retries and share navigation safeguards. Authorized preview displays safe fallback on failure; no automatic media sharing.
- Lint/typecheck/build PASS. Metadata desktop/mobile regression2/2 PASS. Real PNG cover E2E desktop16.4s/mobile16.6s PASS: lost response exact retry, rendered image naturalWidth positive, fresh-page preview failure fallback, clear to null. Runner handle expired after both PASS outputs; test-results/.last-run.json confirms passed with no failed tests.
- Fixed accessible name for cover select discovered by E2E. Failure test now loads a fresh page rather than expecting an already decoded image to refetch on pageshow. Diff/secret scan clean. Mounted-memory draft/retry only; complete album library/sorting/trash/share and remaining M02 P0 still incomplete.

- Album cover UI commitc9c7f0d6a0945b71048ae381155f1c951fd4b2b1 PUSHED; origin/master exact SHA verified. Knowns OS-NSPK9V done.

## Task04.101 - Album Trash lifecycle integration (Knowns OS-JHVQ96)
- SQL0136 owner-confirmed/versioned trash hides source album and creates30-day Trash Center item. Serialized receipt retries preserve identity. M02-album transition trigger applies Restore to source and Purge to album metadata/memberships only; originals untouched. Restore preserves current grants, never revives revoked ones. Purging an already restored album is rejected.
- Lint/typecheck PASS; actual PostgreSQL lifecycle PASS10.415s: confirmation/stale/editor denial, one item on retry,30-day deadline, source hidden/restored, revoked partner grant stays denied, retry after restore does not retrash, expired restore denied, expired purge leaves original resource/media unchanged. Migration/checksums and secret/diff checks PASS.
- SQL discovery reports no SQL LSP; Knowns literal edits still succeed. Database slice only; album Trash HTTP/UI and full M02 lifecycle coverage remain. Stage04/full P0 incomplete.

- Album Trash DB commitf7e1ff3574b688607b3c1c6daf34e6ed6a741db1 PUSHED; origin/master exact SHA verified. Knowns OS-JHVQ96 done.

## Task04.102 - Album Trash HTTP command (Knowns OS-YV65ZN)
- DELETE /api/media/album validates exact confirmed command/album/version DTO and invokes owner-only SQL0136. Reuses bounded JSON, origin/session checks and update budget; explicit runtime grant.
- Provision/lint/typecheck/build PASS; actual HTTP2/2 PASS16.9s: new trash/restore447ms checks denial/malformed/stale, identical trash retry, hidden album with readable original, owner-only Trash listing, identical restore retry and original membership/resource intact; existing album scenario13.9s passes. Diff/secret checks clean; inherited formatting excluded.
- HTTP test uses synthetic media metadata to prove lifecycle; actual browser upload/preview coverage belongs to existing media E2E. Trash UI next; Stage04/full P0 incomplete.

- Album Trash HTTP commit69ed9da8c8c7a4e8593db886fbf9eb9e47ed3c33 PUSHED; origin/master exact SHA verified. Knowns OS-YV65ZN done.

## Task04.103 - Album Trash UI and owner context (Knowns OS-3K1M21)
- SQL0137/detail can_trash exposes owner-only advisory permission; server command remains authoritative. AlbumTrash requires explicit preservation confirmation, captures version at confirmation, freezes DELETE retry, refreshes on rejection, and retains retry when deleted album detail is unavailable. Other album edits/switching are locked; unavailable pre-send confirmation can be cancelled. Success returns to gallery with Trash Center link.
- Migration/provision/lint/typecheck/build PASS; HTTP2/2 PASS17.5s owner true/editor false context; initial metadata+life-cycle desktop/mobile4/4 PASS. Expanded real PNG lifecycle2/2 PASS59.8s (desktop28.4s/mobile28.1s): stale confirmation409 despite revalidation, cancel unavailable confirmation, lost DELETE response exact retry, original still visible, UI Restore and restored membership. Secret/diff checks clean; inherited service formatting excluded.
- Mounted-memory pending commands only. Existing Trash Center restore UI currently generates a fresh command on each click; lost-response retry needs follow-up. Stage04/full P0 incomplete.

- Album Trash UI commitef02301b70a4d62b03e26de668d4a518c7af1d47 PUSHED; origin/master exact SHA verified. Knowns OS-3K1M21 done.

## Task04.104 - Trash Center immutable retry (Knowns OS-650AR1)
- Restore/purge retains pending kind/item/command across uncertain responses, prevents switching actions/reloading, warns on navigation, and verifies response item before clearing pending state. Corrected source-lifecycle copy and effect cleanup.
- Lint/typecheck/build PASS. Actual album lifecycle E2E desktop28.0s/mobile27.3s: 2/2 PASS58.7s. Restore response is lost after server success; retry sends identical payload and audit count remains one; competing purge/reload disabled; restored album membership remains visible. Diff/secret checks clean.
- Pending state remains mounted-memory only. Expired cleanup/list behavior and purge confirmation require follow-up. Stage04 and full P0 remain incomplete.

- Trash retry commit6fb37e08daffdcdcd641599ac34a14c1df551ca7 PUSHED; origin/master exact SHA verified. Knowns OS-650AR1 done.

## Task04.105 - Confirm permanent deletion (Knowns OS-TRSKA2)
- Fresh Trash Center purge requires an explicit irreversible-action confirmation before command allocation; cancel sends no request. Already pending uncertain purge retries retain their previously authorized command. Album warning states original media remain intact.
- Lint/typecheck/build PASS. Actual album lifecycle desktop33.7s/mobile30.6s, 2/2 PASS1.1m: dismiss purge confirmation, no purge request, Restore remains enabled, then real lost-response restore succeeds exactly once. Diff/secret scan clean.
- This is the confirmation/cancellation slice; accepted purge retry UI needs separate real coverage. Expired cleanup/list and remaining M02 P0 are incomplete.

- Purge confirmation commit9adbe3f84633edfae57aa8b275c5c19512c3511f PUSHED; origin/master exact SHA verified. Knowns OS-TRSKA2 done.

## Task04.106 - Accepted album purge and response-loss retry (Knowns OS-3THT3R)
- Extended real uploaded-PNG lifecycle: restored album is trashed again through UI, permanent deletion is confirmed, actual successful server response is aborted, and retry submits the identical command. Restore is disabled while result is uncertain.
- Lint/typecheck PASS. Desktop39.3s/mobile38.6s, 2/2 PASS1.4m against existing production build (application code unchanged). Database verifies exactly one audit for purge command, album/memberships removed, original resource untrashed; original media remains visible in gallery.
- Stage04/full P0 incomplete; expired cleanup/list behavior and broader gallery/album library remain follow-up.

- Purge E2E commit7a8c9b5a16085ca8aa27993b2a268bab166fb450 PUSHED; origin/master exact SHA verified. Knowns OS-3THT3R done.

## Task04.107 - Expired Trash visibility and cleanup (Knowns OS-Y9PGHE)
- SQL0138 lists all owner trashed entries including expired ones, preserving session/owner filtering. Expiry disables Restore in UI; server deadline remains authoritative. Cleanup validates count, uses synchronous running guard, and reloads source list instead of deleting all visible rows.
- Migration/checksums, lint/typecheck/build PASS. Real desktop/mobile mixed-deadline album E2E2/2 PASS5.2s: expired album visible with Restore disabled, cleanup removes its source, unexpired album stays visible and restores. Foreign expired fixture neither appears nor gets purged. Diff/secret scan clean.
- Stage04/full P0 incomplete. List paging/filtering and broader gallery/album functionality remain.

- Expired cleanup commitc9688dd63f33bdd2c4bd56637608c94fd37c5b2c PUSHED; origin/master exact SHA verified. Knowns OS-Y9PGHE done.

## Task04.108 - Album library database query (Knowns OS-MS4HKY)
- SQL0139 adds authorized All/My/Shared album card query, literal case-insensitive title search, name ascending/created or updated descending ordering, deterministic key/id cursor and51-row limit. Card cover uses existing ACL-filtered read_album_cover; no automatic sharing. Strict scope/sort/search/cursor-pair validation; PUBLIC execution revoked.
- Real PostgreSQL test PASS9.747s: private isolation, own/shared scopes, grant revocation, literal percent and mixed-case search, created/updated ordering, invalid parameters,63-album pagination without duplicates/missing rows. Lint/typecheck and local migration/checksums PASS; diff/secret clean.
- Database slice only; runtime grant, HTTP validation/cursor binding and full Albums Library UI follow. Concurrent renames/updates can move rows between pages; no snapshot pagination claim. Stage04/full P0 incomplete.

- Album library DB commit27841df1a48a4d20f2d73a16517a8bc0718c1a48 PUSHED; origin/master exact SHA verified. Knowns OS-MS4HKY done.

## Task04.109 - Album library HTTP API (Knowns OS-D2SZCW)
- GET /api/media/album?library=true accepts strict unique scope/q/sort/after keys, existing authenticated origin-checked read budget, no-store response. Service returns50 card DTOs and canonical base64url cursor bound to normalized scope/search/sort; SQL rechecks ACL every page. Runtime receives explicit function grant.
- Provision/lint/typecheck/build PASS. Actual HTTP3/3 PASS28.2s:53-album paging under name/created/updated, private isolation, search/scopes, no internal page_key, unauthenticated/origin denial, malformed/duplicate/extra queries and changed-filter cursor rejection. Existing album lifecycle and command regression pass. Diff/secret clean; inherited service signature formatting excluded from staging.
- API slice complete; Albums Library UI next. Cursor is validated pagination input, not an authorization capability. Stage04/full P0 incomplete.

- Album library API commit994f8bef67674cd781ce4a68251cb67a373d9bc4 PUSHED; origin/master exact SHA verified. Knowns OS-D2SZCW done.

## Task04.110 - Albums Library cards and navigation (Knowns OS-2BA51M)
- Gallery library panel provides All/My/Shared scopes, title search, three sort modes,50-card paging, privacy badge, authenticated cover/fallback, dates and open-to-existing-detail action. Existing create form is reused. Pending album edits disable open actions. Requests abort on replacement/unmount; hidden/page-show revalidation clears stale cards.
- Lint/typecheck/build PASS. First E2E exposed duplicate sibling React keys causing stale duplicate cards on reopen; fixed with library/filter key prefixes. Final library+metadata regression run: desktop library PASS5.6s observed; process handle expired before final poll, test-results/.last-run.json timestamp2026-12-01 07:19:27 local confirms passed with no failed tests for the4-test desktop/mobile invocation. Covers53-card paging, search, shared-empty state, open/detail, unsaved-edit lock and source deletion revalidation. No claim of shared-cover browser coverage yet.
- Diff/secret scan clean. Smart Collections, broader share/archive/reorder and full M02 P0 remain incomplete.

- Album library UI commit3a4e56b5b4c9a56219b04a5fbb107434856fe82b PUSHED; origin/master exact SHA verified. Knowns OS-2BA51M done.

## Task04.111 - Shared library cover isolation (Knowns OS-V3HK1V)
- Real two-account HTTP verifies shared album card hides private cover until media receives its own grant; album revoke/disconnect removes partner card.
- Lint/typecheck PASS; HTTP lifecycle PASS21.1s, runner25.1s. Application build unchanged. Diff/secret checks clean.

## Workspace reconciliation requested by Product Owner
- Resolve outstanding changes before resuming feature work: preserve inherited formatting, record existing removal of17 legacy Knowns skill files, publish109 accumulated task records and their history.
- Keep machine-local locks, active timer/agent claims and search-index watermarks on disk but outside Git tracking. No history rewrite or source reset. Build Report remains authoritative progress evidence; Stage04/full P0 incomplete.

- Shared-library test commit739a232c01e1bd7c4541ad6bdc37e0f8b0aa097a PUSHED; exact remote verified. Inherited formatting commit7ebc3b3aa11953a80ae4ed6c0338cb28582e7997 PUSHED; TypeScript AST equivalence verified for both files.
- Workspace metadata checkpoint:109 accumulated Knowns tasks/history retained, legacy skill deletions preserved as found; machine-local files untracked without deleting disk contents. All226 candidate files passed repository secret scanner. No business functionality removed or goal completion claimed.
- Final staged audit:221 added/modified files, no secret findings; JSON/JSONL parse validation PASS. Knowns-generated task EOF blank lines retained intact; diff check passes with only blank-at-EOF warning disabled for this check.

## Task04.112 - Album permission navigation (Knowns OS-J6XCJ8)
- Detail links to canonical object permissions page and explains album/media permissions are independent. Existing draft navigation guard protects unsaved edits; permission server remains authoritative.
- Lint/typecheck/build PASS. Final desktop7.3s/mobile7.9s E2E2/2 PASS19.0s verifies actual owner permission page, return/reselect, cancelled dirty navigation and existing library behavior. Fixture loads all album choices to avoid random UUID paging dependence.
- Navigation slice only; complete two-account sharing interaction from this entry point remains follow-up. Stage04/full P0 incomplete. Prior workspace reconciliation commit3def40b989588ca9382ea29fc0bfa6a5490caae7 pushed and verified clean.

## Task04.113 - Album sharing UI and role policy (Knowns OS-TQF8Y3)
- Added SQL0140 whole-album viewer/editor policies according to M02 BRD section10.1; media ACL remains independent. Permission UI now offers actual owner grants.
- Applied migration/checksums PASS; lint/typecheck/build PASS. Real two-account UI lifecycle desktop5.7s/mobile5.4s PASS2/2: owner grants viewer, partner sees and opens read-only album, owner revokes, partner shared library empties. Initial test uncovered missing production policy; fixed in migration rather than altering fixture.
- Secret/diff checks clean. Full P0 and remaining M02 functionality are incomplete.

- Album sharing role-policy commit a91fc3fdb1a64fe4c51925ee0eac673132e3bc49 PUSHED; origin/master exact SHA verified. Knowns OS-TQF8Y3 done.

## Task04.114 - Persist manual album media order (Knowns OS-V2XX3R)
- Migrations 0141-0144 add stable 1-based membership positions, deterministic `added_at,media_id` backfill, serialized append sequence, an immediate unique constraint compatible with existing membership commands, album-order keyset pagination, and removal of the redundant secondary index. Album filtered pages follow persisted position; other gallery pages retain created-date ordering and their existing cursor.
- PostgreSQL integration 3/3 PASS: manual order despite conflicting media timestamps, cursor continuation, deterministic tied-timestamp backfill ordering, concurrent append positions without membership loss, private album ACL, unfiltered gallery order, and album-library/create-link regression. Migration/checksums PASS. Lint/typecheck/production build PASS.
- The database slice persists order and reads it; no manual reorder control/API is claimed complete yet. Stage04 and full M01-M10 P0 remain incomplete.
- Implementation commit a4a3c4cc5882508026c48ee73bbe8ea32c95c36d PUSHED; exact origin/master SHA verified. Knowns OS-V2XX3R done.

## Task04.115 - Versioned album media reorder command (Knowns OS-XCVFE0)
- Migration 0145 adds an album-edit-authorized, optimistic-version command with exact ordered readable membership validation, idempotent receipt, one audit/outbox event, and atomic position swap through free temporary slots. Editors only reorder media they can read; unreadable members keep their identities and positions and do not appear in query results. Runtime provisioning grants EXECUTE explicitly without table access.
- PostgreSQL integration PASS: owner/editor authorization, private-member isolation and stable slots, exact retry once, changed command reuse, stale/omitted/duplicate/hidden member rejection, no membership loss, and serialized concurrent add/reorder. Migration/checksums, Python compile, lint, typecheck and production build PASS; runtime privilege verified.
- Database command only; HTTP endpoint and desktop/mobile reorder controls remain the next M02 slices. Stage04 and full M01-M10 P0 remain incomplete.
- Implementation commit bb2fdec8de171a5ad8e7dac1d3a9bd364f4b237c PUSHED; exact origin/master SHA verified. Knowns OS-XCVFE0 done.

## Task04.116 - Album media reorder HTTP endpoint (Knowns OS-9C0CGD)
- Added `PATCH /api/media/album/media` with same-origin/session checks, request budgeting, bounded JSON body and strict version/order validation through AlbumService. The database command remains authoritative for album editor rights and private media visibility.
- Real HTTP E2E PASS1/1 (29.9s): rejects partner without album edit access and duplicate IDs; exact retry succeeds; stale version conflicts; reloaded gallery reflects the persisted reordered IDs. Lint, typecheck and production build PASS.
- HTTP command slice complete; user-facing desktop/mobile reorder controls remain next. Stage04 and full P0 remain incomplete.
- Implementation commit 3e1593bf12424387fef8d9399bf817be387c2f52 PUSHED; exact origin/master SHA verified. Knowns OS-9C0CGD done.

## Task04.117 - Gallery album reorder controls (Knowns OS-B4AR1M)
- Added touch-sized, keyboard-accessible move-up/move-down controls for a selected editable album. Controls are hidden while unrelated filters are active and are driven by AlbumEditor’s revalidated `can_edit` and version. Before a move, the UI loads every readable album page, rejects repeated cursors/IDs and oversized commands, and sends the versioned idempotent API command. Unreadable member IDs are never fetched into the client payload. A lost/uncertain response retains the byte-identical command for retry and guards navigation; conflicts refresh album details and gallery order.
- Lint, typecheck and production build PASS. DB-backed Playwright desktop and mobile cases both reported `ok` (2/2), verifying pagination over 51 readable media, exclusion and position preservation for an interleaved unreadable member, exact retry after the server committed but the response was aborted, and refreshed order. The Playwright parent then stalled during managed Node server shutdown and was interrupted; assertions passed, but the runner did not return a clean exit status. Runner shutdown remains an infrastructure follow-up.
- Album reorder controls are implemented; Stage04 and full M01-M10 P0 remain incomplete.
- Implementation commit 656420f (`feat(m02): add album reorder controls`); report checkpoint follows. Knowns OS-B4AR1M done.

## Task04.118 - Basic dynamic Smart Collections (Knowns OS-823S20)
- Gallery now exposes dynamic Favorites, Photo, Video and By Year quick views. By Year is labeled as upload year and evaluated in the account timezone; selection clears conflicting Gallery filters and reuses the existing ACL-filtered list API. The views create no media copies and do not change asset permissions.
- Lint, typecheck and production build PASS. DB-backed Playwright desktop and mobile cases both reported `ok` (2/2), checking Favorite, Photo/Video, and upload-year boundary behavior in Asia/Ho_Chi_Minh plus no-copy behavior. As in Task04.117, the Playwright parent stalled while shutting down its managed Node server after assertions passed and was interrupted, so runner exit status was not clean; this cleanup limitation is still open.
- Basic Smart Collections P0 implemented; Stage04 and full M01-M10 P0 remain incomplete.
- Implementation commit eef2cf2 (`feat(m02): add basic smart collections`); report checkpoint follows. Knowns OS-823S20 done.

## Task04.119 - Preserve trusted EXIF capture metadata (Knowns OS-PSRKHP)
- Validated JPEG/PNG/WebP image ingestion now reads only EXIF `DateTimeOriginal` and optional `OffsetTimeOriginal`. It preserves the file-local timestamp, explicit offset when present, and `exif:DateTimeOriginal` provenance. Missing or invalid EXIF stays null; uploadedAt is never substituted. An owner/session-checked idempotent DB function stores verified metadata after media finalization; a retry completes if metadata persistence was interrupted.
- Focused Vitest: 3 files / 11 tests PASS. PostgreSQL isolated migration/ACL integration PASS: valid value, exact retry, unknown stays null, foreign session denied, changed retry conflicts. Migration/checksums and local runtime grant verified; runtime has EXECUTE on the function and no direct media-table SELECT. Lint, typecheck, production build, Python requirements suite (11 tests), Python compilation, and diff checks PASS.
- EXIF ingestion slice is complete; Gallery captured-date filtering is tracked separately in Knowns OS-9TZMX5. Stage04 and full M01-M10 P0 remain incomplete.
- Implementation commit 3617a9c53aa14359dd274076ed4d22c631d29020 (`feat(m02): preserve EXIF capture metadata`) PUSHED to master; exact origin/master SHA verified. Build Report/Knows checkpoint follows.

## Task04.120 - Gallery captured-date filtering (Knowns OS-9TZMX5)
- Added separate inclusive captured-date fields to Gallery. The API strictly accepts unique date parameters and validates dates/ranges. The new ACL-filtered SQL page query composes captured date with text, tag, favorite, media type, uploader, memory date, upload date/timezone, album, and cursor filters. Cursor scope includes every active condition. Captured dates use the file-local calendar day; rows without EXIF DateTimeOriginal remain unmatched and upload/memory dates are independent.
- PostgreSQL migration and explicit runtime function grant applied. Vitest 9 files / 36 tests PASS. Desktop/mobile E2E2/2 PASS: 51 matching items across cursor pages, local-date boundary with +07:00 offset and timezone-less EXIF, missing capture date, other-account private media exclusion, combined text/memory/upload/capture filters, and changed-filter cursor rejection. Lint, typecheck, production build, requirements suite (11 tests), and diff checks PASS.
- Captured-date filter slice complete; Stage04 and full M01-M10 P0 remain incomplete.
- Implementation commit faaae1ce271da22e18d628c6a31a4a6c0449c115 (`feat(m02): filter gallery by captured date`) PUSHED to master; exact origin/master SHA verified. Build Report/Knows checkpoint follows.

## Task04.121 - Preserve original filename separately from media title (Knowns OS-9QDVS2)
- Upload intents now validate and persist the bounded original filename independently from the editable title. The filename is attached to the completed media only during finalization, is included in the idempotency fingerprint, is never used as a storage key, and is returned only through an owner/ACL-checked database function. Viewer details display it separately; title edits leave it unchanged. Existing rows remain null rather than guessing from titles.
- Validation: lint PASS; typecheck PASS; Vitest 10 files / 42 tests PASS; production build PASS; Python requirements suite 11/11 PASS; focused PostgreSQL persistence/retry/ACL integration 1/1 PASS; focused desktop/mobile Playwright assertions 2/2 PASS; `git diff --check` PASS. The focused Playwright run did not exit cleanly after both assertions passed because managed web-server shutdown stalled and the runner was interrupted. The broad database suite could not start its 60 cases without Docker permission (all setup attempts failed); the focused database test was rerun with authorized local Docker access and passed. No production service or real account secret was used.
- Implementation commit 029f21ebe723272d474d09697fc7850c39ba3017 (`feat(m02): preserve original media filenames`) PUSHED to master; exact origin/master SHA verified. Build Report/Knows checkpoint follows. Stage04 and full M01-M10 P0 remain incomplete.

## Task04.122 - Group Gallery by upload timeline (Knowns OS-GHJHP3)
- Gallery now groups the existing ACL-filtered, upload-date-ordered results by day, month, or year. Day is the default. Labels and boundaries use the account timezone; changing grouping is presentation-only and leaves filters, pagination cursor, ordering, and resource permissions untouched. Group headings are accessible and collapse naturally across loaded pages when adjacent results share a group.
- Validation: desktop/mobile Playwright 2/2 PASS, covering all grouping levels, timestamps on opposite sides of UTC+07 midnight/year boundary, 50+1 cursor pagination, and no duplicate group heading when the last page continues the same group. Vitest 10 files / 42 tests PASS; lint, typecheck, production build, Python requirements 11/11, and `git diff --check` PASS. On Windows the Playwright-managed Next.js child remained after assertions; it was explicitly stopped and the Playwright runner exited 0.
- Gallery grouping slice complete; selectable sort basis (Memory Date / Captured Date / Uploaded Date) and remaining P0-M02-02 acceptance are still open. Stage04 and full M01-M10 P0 remain incomplete.
- Implementation commit d7924e08727b014d9d6fbdc6c6a337b7beb6bee7 (`feat(m02): group gallery by upload timeline`) PUSHED to master; exact origin/master SHA verified. Build Report/Knows checkpoint follows.


## Task04.123 - Sort Gallery by date basis (Knowns OS-6G0Z63)
- Gallery now selects Memory Date, Captured Date, or Uploaded Date (default). PostgreSQL applies date ordering before the 50-row ACL-filtered keyset page, with stable `created_at`/`id` ties, missing memory/capture dates last, truthful unknown groups, and cursor scope bound to all filters plus the selected basis. Uploaded dates use account timezone; memory/capture dates preserve calendar-local semantics. Album selection keeps its saved manual position order and disables date/group controls in that context.
- Added `0149_m02_timeline_sort_basis.sql` and checksum-preserving follow-up `0150_m02_album_timeline_order.sql`; runtime EXECUTE is explicit and table access remains unavailable. Invalid duplicate `sortBy` parameters are rejected. Gallery subtitle now remains accurate after changing sort.
- Validation: lint PASS; typecheck PASS; Vitest 10 files / 42 tests PASS; production build PASS; Python requirements 11/11 PASS; focused PostgreSQL keyset/ACL/tie/missing-date test 1/1 PASS; sort and captured-date desktop/mobile E2E 2/2 PASS; album manual reorder and idempotent retry desktop/mobile E2E 2/2 PASS; migration checksums and local runtime grant PASS; Python compilation and `git diff --check` PASS.
- Read-only history audit scanned 1,786 blobs with zero heuristic secret findings. It listed the approved source archive photobook video/contact sheet and extracted photobook video for manual binary review; the Product Owner had confirmed the referenced docs/media are permitted public. Heuristic scan does not establish absence of personal information. No environment file or credentials were staged.
- Implementation commit `a48cc8255ba113881cce64ba34c05143e823319f` (`feat(m02): sort gallery by date basis`) PUSHED to `origin/master`; exact remote SHA verified. Report checkpoint follows. Stage04 and full M01-M10 P0 remain incomplete; continue the next M02 Gallery acceptance slice.

## Task04.124 - Gallery multi-select and per-item favorite batch (Knowns OS-RBYCHJ)
- Gallery adds accessible multi-selection, responsive selected count, selection exit, and select/deselect for the ACL-filtered media already loaded in the active result. Album manual-order view does not offer this selection workflow. Favorite/unfavorite runs through the existing authenticated per-media detail and versioned favorite commands; one failed item does not roll back successful items. Ambiguous retries reuse the original command ID, and explicit version conflicts refresh on the next attempt.
- Partial results list successful/failed counts and failed media titles; only failures remain selected for retry. Inputs are locked during a batch to avoid changing the target set mid-operation.
- Validation: lint PASS; typecheck PASS; production build PASS; PostgreSQL-backed Playwright desktop/mobile 2/2 PASS, including forced single-item service failure, durable partial state, failure-only retry, and final persisted favorite state; `git diff --check` PASS. Test credentials are read from the local ignored `.local` file; no credential value or `.env` was staged.
- Implementation commit `0decbade45beb2329c6f8700cdf2f64ea3b3aeba` (`feat(m02): add gallery bulk favorite selection`) PUSHED to `origin/master`; exact remote SHA verified. The current “select all” action intentionally covers media loaded in the current ACL-filtered result; selecting unloaded pages and other ML-02 bulk actions remain open. Stage04 and full M01-M10 P0 remain incomplete.

## Task04.125 - Add selected Gallery media to albums (Knowns OS-HVB6R8)
- Gallery multi-selection now loads editable album choices through the authenticated, ACL-scoped album endpoint, with explicit paging for larger album lists. Selected media can be added to a private or shared album through the existing per-media decision contract. Shared album choices expose Keep Private, Share Existing, and Shared Copy; changing ACL requires an explicit confirmation. Source assets and existing memberships are preserved according to the selected decision.
- Batch processing reports successful and failed media separately, retains only failed items, and retries with the same per-media command ID. Database authorization remains authoritative for both album editing and source-media access.
- Validation: lint PASS; typecheck PASS; production build PASS; PostgreSQL-backed Playwright desktop/mobile 2/2 PASS, covering private membership, shared-copy confirmation and memberships, forced one-item failure, exact retry command reuse, failure-only retry, favorite persistence, and source asset preservation; `git diff --check` PASS. No credential value or `.env` was staged.
- Implementation commit `41f7f9c6f6a29d4c25dbbc4ff38f67facf1c3910` (`feat(m02): add selected gallery media to albums`) PUSHED to `origin/master`; exact remote SHA verified. Selection currently applies to media loaded in the active ACL-filtered Gallery result; select-all across unloaded media and additional ML-02 bulk actions remain follow-up. Stage04 and full M01-M10 P0 remain incomplete.

## Task04.126 - Apply tag changes to selected Gallery media (Knowns OS-T0VBQP)
- Gallery multi-selection supports adding or removing one exact trimmed tag across selected ACL-filtered loaded media. For each item it fetches the authorized detail/edit context and current version, preserves all unrelated tags, and submits the existing versioned metadata command; server authorization remains authoritative per asset.
- Batch reports successful/failed media separately, retains only failures, retries exact pending command IDs after uncertain transport results, and refreshes from current version after a user retry following a conflict.
- Validation: lint PASS; typecheck PASS; production build PASS; PostgreSQL-backed Playwright desktop/mobile 2/2 PASS, covering tag preservation, partial failure, exact retry command reuse, durable add/remove, favorite and album batches, shared-copy confirmation, and original media retention; `git diff --check` PASS. No credential value or `.env` was staged.
- Implementation commit `4d170ce68a50e12a8fc3ba41a9a6515a7484c9ca` (`feat(m02): apply tags to selected gallery media`) PUSHED to `origin/master`; exact remote SHA verified. Selection remains scoped to loaded ACL-filtered Gallery results; select-all across unloaded pages and remaining ML-02 bulk actions remain follow-up. Stage04 and full M01-M10 P0 remain incomplete.

## Task04.127 - Remove selected Gallery media from an album (Knowns OS-STWSBN)

- Gallery multi-select can remove selected readable media from an explicitly chosen editable album using the authenticated, per-media M02 membership command. It reports partial results, preserves the failed items' command IDs for safe retry, and leaves each source media item and memberships in other albums intact.
- Validation: `npm run lint` PASS; `npm run typecheck` PASS; `npm run build` PASS. PostgreSQL-backed Playwright command `npx playwright test --config playwright.media.config.ts e2e/media-bulk-selection-ui.spec.ts`: desktop/mobile 2/2 PASS (25.3s). The database assertions verify one successful removal before a simulated failure, failure-only retry with the identical command payload, no remaining memberships in the target album, two original media rows retained, and both shared-copy memberships retained.
- Implementation commit `6fa5b0d8c43e30f65d3cc1dbb263018a2d760b38` (`feat(m02): remove selected media from albums`) PUSHED to `origin/master`; exact remote SHA verified.
- The select-all scope remains the media currently loaded in the ACL-filtered Gallery result. Remaining M02 P0 work, Stage04, and full M01-M10 P0 remain incomplete.

## Task04.128 - Select all media across Gallery result pages (Knowns OS-5N5JTV)

- Gallery multi-select now follows the same authenticated, ACL-filtered keyset query through all result pages while loading only list metadata and IDs. Repeated IDs/cursors stop the operation, and a failed page load preserves the prior selection. Per-item batch actions now operate on selected IDs even when their cards were not initially loaded; individual request failures remain visible and retryable.
- Validation: `npm run lint` PASS; `npm run typecheck` PASS; `npm run build` PASS. PostgreSQL-backed Playwright command `npx playwright test --config playwright.media.config.ts e2e/media-bulk-selection-ui.spec.ts e2e/media-select-all-pagination-ui.spec.ts`: desktop/mobile 4/4 PASS (57.0s). The 51-asset scenario verifies 50 initial cards, an authenticated request for page two, 51 selected IDs, and 51 persisted favorites. The fixture restores its temporary local media request-budget policy in `finally`.
- Implementation commit `e636da8926c1747a21d5745d62ba56d99e2d0fb0` (`feat(m02): select all gallery result pages`) PUSHED to `origin/master`; exact remote SHA verified.
- This closes the loaded-pages limitation for Gallery Select All. Remaining M02 P0 work, Stage04, and full M01-M10 P0 remain incomplete.

## Task04.129 - Owner-authenticated media Trash and source restore (Knowns OS-BGHYSC)

- Added `POST /api/media/trash` backed by the versioned `app_internal.trash_media` command. The database requires an active owner session, explicit confirmation and the current media version; the transaction hides the source, creates its M10 Trash entry with the approved 30-day deadline, and writes the idempotency receipt, audit event and outbox event. Restore transitions the source resource back to readable state while preserving its media row and existing album membership.
- Permanent purge of M02 media is deliberately rejected until reference and binary-retention review is implemented. This task does not claim bulk Gallery Trash UI, dependency inventory, media purge, export, storage dashboard, or backup acceptance.
- Validation: `npm run lint`, `npm run typecheck`, `npm run build`, `git diff --check`, local migration/checksum apply, and runtime grant provisioning PASS. Focused real PostgreSQL test `MigrationIntegrationTests.test_m02_media_trash_source_lifecycle` PASS. Authenticated HTTP Playwright test `media HTTP trash restores the authorized source on safe retry` PASS, covering owner/foreign-account, origin, confirmation, malformed/stale input, exact retry, Trash Center listing, source invisibility and repeated restore.
- Code commit `b70d986692031c6b4606e14a90e4c7ab58c2285e` (`feat(m02): trash and restore media assets`) PUSHED to `origin/master`; remote SHA verified equal. Knowns OS-BGHYSC complete. Stage04 and full M01-M10 P0 remain incomplete; continue with Gallery bulk Trash UI and dependency-aware media purge as separate tasks.

## Task04.130 - Gallery bulk Trash with safe per-asset retries (Knowns OS-C08F3R)

- Gallery multi-select now requires explicit confirmation of the 30-day Trash window and can submit selections spanning all Gallery result pages in bounded batches of 50. It reads each asset's current authorized version, retains exact command IDs for uncertain outcomes, removes successful assets from the active list, and keeps only failures selected. A stale-version conflict discards that command and the user's next confirmed retry reads a fresh version and creates a new command ID.
- The authenticated batch endpoint processes each asset through the same owner-checked M02 database command, so one denied or stale asset does not roll back successful items. The Trash Center now lists actual M02 media entries and restores the source resource; original media rows and album memberships remain intact. Permanent media purge remains blocked pending dependency and binary-retention review.
- Validation: `npm run lint`, `npm run typecheck`, `npm run build`, `git diff --check` PASS. PostgreSQL-backed Playwright `npx playwright test --config playwright.media.config.ts e2e/media-trash-bulk-ui.spec.ts`: desktop/mobile 2/2 PASS. Each viewport selects 51 results across pages, confirms Trash, tests 50 successes plus one stale conflict, verifies one failed card remains, retries with a new command ID, checks 51 Trash entries, then restores a real media source from Trash Center. Focused backend PostgreSQL lifecycle and authenticated HTTP tests from Task04.129 also PASS.
- Code commit `f849dad7caba8ae1597cf7d04b801401d3a2c261` (`feat(m02): add gallery bulk trash workflow`) PUSHED to `origin/master`; exact remote SHA verified. Knowns OS-C08F3R complete. Stage04 and full M01-M10 P0 remain incomplete. M02 variants/editor, dependency-aware media purge, export, Storage Dashboard, and real backup/restore remain open.
- Report checkpoint updated: 2026-12-01 (Asia/Saigon).

## Task04.135 - M02 Gallery image editor and Save Version UI (Knowns OS-GS7JGX)

- Added the P0 image editor to the authenticated media Viewer for owner/editor roles. It provides free/1:1/4:3/16:9 crop, quarter-turn rotation, horizontal/vertical flip, brightness, contrast, saturation, canvas preview and Reset. Crop coordinates use dimensions decoded from the private original through a same-origin edit-authorized endpoint; that endpoint returns dimensions only and rechecks edit permission/source binding after Storage I/O.
- Save Version uses the existing authenticated immutable-variant API. An uncertain response retains and retries the exact command while locking recipe controls, avoiding accidental duplicate variants. The Viewer can list and stream ready variants, select a saved variant, or return to the original; saving never updates the original binary binding. Viewer-role users can inspect/select authorized variants but do not receive the edit controls.
- Added migration 0155 for a dedicated source-dimensions request budget and local runtime policy. No original bytes, storage paths, or credentials are exposed to the editor API.
- Validation: lint, typecheck, production build, Vitest 13 files / 54 tests, requirements tests 11/11, focused PostgreSQL variant authorization 2/2, migration/checksum apply and runtime provisioning PASS. Real local PostgreSQL + private Storage Playwright editor E2E desktop/mobile 2/2 PASS, covering dimensions, crop/rotate/adjust preview, Reset, uncertain Save Version response with exact retry, persisted variant list/read/selection, original-binding integrity, and viewer-only control visibility. `git diff --check` PASS.
- Implementation commit `a46e5504a66cac56b6b22b2825a7b773da4acd40` (`feat(m02): add gallery image editor`) PUSHED to `origin/master`; exact remote SHA verified.
- AC-M02-31 and AC-M02-32 UI flows are implemented. AC-M02-33 published-book reference stability and M01 Asset Picker/usage integration remain separate open work; this UI does not yet change which original/variant a Diary or Photobook references. Stage04 and full M01-M10 P0 remain incomplete.
- Report checkpoint updated: 2026-12-01 (Asia/Saigon).

## Task04.131 - M02 bounded server image transform kernel (Knowns OS-TMVJX1)

- Added a strict versioned edit-recipe parser and bounded Sharp renderer for JPEG, PNG, and WebP still images. The recipe supports pixel crop in EXIF-oriented coordinates, quarter-turn rotation, horizontal/vertical flip, brightness, contrast, and saturation. Actual image content and output size/pixels are validated; malformed, out-of-bounds, corrupt, oversized, animated, and unsupported inputs fail closed. Derived bytes are freshly encoded without carrying source EXIF; the source buffer remains unchanged.
- Validation: `npm run test -- src/modules/m02/media/image-variant.test.ts` PASS (5/5, generated raster fixtures and real Sharp output); `npm run lint` PASS; `npm run typecheck` PASS; `npm run build` PASS; staged `git diff --check` PASS.
- Code commit `9c2f92cf1606edf6d2faa3d328a474c0c2c66c26` (`feat(m02): add bounded image variant transforms`) PUSHED to `origin/master`; exact remote SHA verified.
- This task is the transform kernel only and does not close AC-M02-31..33 or Media Editor P0. Persisted variant provenance/binary binding, authenticated Save Version API, version conflict/idempotency, variant access in Viewer/Picker and desktop/mobile editor UI remain open. Gallery task OS-C08F3R remains complete; M02, Stage04 and full M01-M10 P0 remain incomplete.
- Report checkpoint updated: 2026-12-01 22:08 (Asia/Saigon).

## Task04.132 - Persist authorized image variants (Knowns OS-TPXV56)

- Migration 0152 adds immutable-source variant provenance, private binary binding, strict edit-recipe validation, ACL-checked reservation/finalization/list/resolve commands, and returns the same reservation/storage key on exact retry. Pending variants have no binary binding and are not returned by either binary resolver. Finalization rechecks the current owner/editor permission and media version; a revoke or version change while editing cannot publish bytes. Runtime receives only explicit function EXECUTE grants.
- Validation: focused PostgreSQL integration 2/2 PASS for owner/private source, exact reserve/finalize retries, mismatched recipe/fingerprint, stale version, unchanged original, ready-only resolution, editor/viewer behavior, and revoked editor denied during pending save. Migration/checksum apply and explicit runtime provisioning PASS. `npm run lint`, `npm run typecheck`, `npm run build`, `npm run test:requirements` (11/11), Python compilation, and `git diff --check` PASS.
- Implementation commit `1fe3102997a6d3bd6008064df9eeaa99aaa20077` (`feat(m02): persist authorized image variants`) PUSHED; `git ls-remote origin refs/heads/master` verified the exact same SHA.
- This closes the persisted database lifecycle slice only. AC-M02-31..33 and Media Editor P0 remain open: authenticated Save Version API/storage orchestration, post-I/O authorization recheck, Viewer/Picker integration, editor UI, and desktop/mobile E2E remain next. Stage04 and full M01-M10 P0 remain incomplete.
- Report checkpoint updated: 2026-12-01 22:22 (Asia/Saigon).

## Task04.133 - Authenticated M02 Save Version API (Knowns OS-MW1VHE)

- Added bounded `POST /api/media/variants` with same-origin/session checks, a dedicated request budget, strict recipe/version validation, authenticated source resolution, private source read, bounded Sharp rendering, immutable reserved-key write and database finalization after storage I/O. The response exposes only variant ID, MIME type and dimensions. A retry reuses its deterministic begin/finalize command identities and the same storage key. The final database command rechecks current edit ACL and expected media version after the storage write; a failed source read/write cannot create a ready binary binding.
- Added migration 0153 for the save request budget and explicit runtime policy provisioning. No storage URL, bucket/key, or binary hash is returned to browsers.
- Validation: focused Vitest 2 files / 7 tests PASS; PostgreSQL lifecycle integration 2/2 PASS; real local PostgreSQL + Supabase Storage HTTP E2E 1/1 PASS for owner/private ACL, foreign account, origin/auth failures, malformed/oversized/stale input, transformed output integrity, exact retry, unchanged original bytes and corrupted-source failure leaving a pending row without binary binding. Migration/checksum and runtime provisioning PASS. Lint, typecheck, production build, requirements suite 11/11, Python compilation and `git diff --check` PASS.
- Implementation commit `7502cbc6bc0b2888b30ac6ac5fe4bc42c6992ecb` (`feat(m02): save edited image variants`) PUSHED; `git ls-remote origin refs/heads/master` verified the same SHA.
- This completes the Save Version API/storage slice only. Ready-variant list/read API, Viewer/Picker integration, desktop/mobile image editor and their end-to-end parity remain open; AC-M02-31..33, Stage04, and full M01-M10 P0 are not complete. Continue with safe variant read/list and Viewer/Picker/editor UI.
- Report checkpoint updated: 2026-12-01 22:33 (Asia/Saigon).

## Task04.134 - Secure M02 variant list and binary reads (Knowns OS-N9038R)

- Added authenticated `GET /api/media/variants?mediaId=...` and `GET /api/media/variants/[variantId]`. PostgreSQL lists only ready variants under the current resource read ACL; list responses expose variant metadata but no bucket, object key, or hash. Binary reads use a private bounded Storage fetch, verify exact length/hash, then resolve the same immutable ready binding and current ACL again before releasing bytes. Missing, pending, foreign-private, revoked, or changed bindings return no bytes with indistinguishable not-found responses. Both operations have independent request budgets and no-store/nosniff headers.
- Added migration 0154 and explicit runtime request policies. No production storage URL or credential is exposed; the binary route rejects Range requests and never serves pending variants.
- Validation: `npm test` 13 files / 53 tests PASS; focused service revoke/binding tests 2/2 PASS; focused PostgreSQL variant lifecycle tests 2/2 PASS; PostgreSQL + real private Storage integration revokes a viewer grant after Storage returns bytes and confirms the service discards them (1/1 PASS); authenticated PostgreSQL + private Storage HTTP E2E 1/1 PASS for owner, viewer, editor, foreign private account, missing/pending IDs, exact bytes, metadata integrity, and no-store behavior. Migration/checksum apply, runtime grant provisioning, lint, typecheck, production build, requirements tests 11/11, and `git diff --check` PASS. The broad PostgreSQL suite was started but not used as a pass claim; focused relevant PostgreSQL cases passed.
- Implementation commit `d629f1b5767de930c283d04a903469938b2d3740` (`feat(m02): add secure variant listing and reads`) PUSHED to `origin/master`; `git ls-remote origin refs/heads/master` verified the exact same SHA.
- This closes the authenticated variant list/read API slice only. M02 Viewer/Picker integration and desktop/mobile editor UI remain open, as do Stage04 and full M01-M10 P0. Continue with gallery/editor integration.
- Report checkpoint updated: 2026-12-01 (Asia/Saigon).

## Task04.136 - Owner-authorized original media download (Knowns OS-P21KPR)

- Added owner-only M02 original resolution and download. The private PostgreSQL functions return no binding to a shared viewer/editor or foreign account; the binary service verifies Storage length and SHA-256, then re-resolves the immutable binding and owner authorization after Storage I/O before releasing bytes. The authenticated route rejects cross-site, range, query-string and malformed requests; replies are no-store attachments with a sanitized original filename and no storage coordinates. The Viewer shows the action only to an owner and asks the approved EXIF/GPS warning before download.
- Added migration 0156, explicit runtime EXECUTE grants and a dedicated `media_original_download` request budget. Existing M10 grants do not yet represent independent `canDownload`; consequently shared editor/viewer downloads remain denied until the approved object-level download grant is implemented. This task does not claim that shared-grant acceptance criterion complete.
- Validation: `npm run lint`, `npm run typecheck`, `npm run build`, Vitest 13 files / 54 tests, `npm run test:storage` 5/5, requirements suite 11/11, Python compilation, migration/checksum apply, runtime provisioning and `git diff --check` PASS. PostgreSQL + private Storage Playwright E2E desktop/mobile 2/2 PASS: owner gets exact original bytes and filename, browser warning includes EXIF/GPS, viewer has no control and direct API access receives 404. Storage integration verifies owner allow, shared viewer and foreign denial, exact bytes/name, plus owner-session revoke during Storage I/O discarding the bytes. Staged-change secret scan found no matches. The full-history audit was not rerun in this task; the existing historical audit evidence remains recorded above.
- Code commit `0347b7fbb1213356d1985d94081892a2be29d9d5` (`feat(m02): download owned original media`) PUSHED to `origin/master`; `git ls-remote origin refs/heads/master` verified the exact SHA.
- Test commit `594e48c4cf4ec8c07ba9c6aa416d0a93feb225e2` (`test(m02): verify original download ACL rechecks`) PUSHED to `origin/master`; exact remote SHA verified.
- M02 and Stage04 remain in progress. Continue with the next incomplete M02 P0 acceptance criteria, including the independent shared `canDownload` permission, dependency-aware purge, export, Storage Dashboard and real Backup/Restore; do not claim Stage04 exit criteria met.
- Report checkpoint updated: 2026-12-01 (Asia/Saigon).

## Task04.137 - M02 per-asset original-download grants (Knowns OS-Q213C8)

- Added `can_download` to direct M10 resource grants, private by default. The owner can explicitly grant or remove original-file download permission independently of View; album membership remains independent. Idempotency fingerprints include the choice, and the old database command signatures remain compatible with a false default.
- The authenticated media detail reports the current download capability. Original download now allows only the owner or a current direct grant with `can_download=true`, resolves originals for logical shared copies, and preserves the post-Storage authorization/binding recheck before releasing bytes. The share decision UI makes the download choice explicit and warns that originals may contain EXIF/GPS.
- Added migration 0157 and explicit runtime EXECUTE grants. Runtime migration/checksum application and provisioning PASS. Staged-content heuristic secret scan found no findings or binary-review items; only the six intended source, migration, and E2E files were staged.
- Validation: lint, typecheck, production build, Vitest 13 files / 54 tests, Storage integration 5/5, requirements tests 11/11, and `git diff --check` PASS. PostgreSQL + private Storage Playwright E2E desktop/mobile 2/2 PASS: private default, shared copy isolation, stale source-version confirmation reset, explicit download grant, exact original bytes/name, browser EXIF/GPS warning, and denial after grant revocation. A first E2E run exposed duplicate fixture titles after creating a shared copy; the fixture now labels the copy distinctly and both viewports pass. The focused E2E timeout is 150 seconds to cover the full PostgreSQL/Storage/browser flow.
- Implementation + E2E commit `8955efa901f4c01178cb2b581a16325fad88ff45` (`feat(m02): grant original download per asset`) PUSHED to `origin/master`; `git ls-remote origin refs/heads/master` verified the exact SHA.
- This closes the per-asset original-download permission slice only. M02 Gallery P0 and Stage04 remain in progress; other M01-M10 P0 requirements remain open.
- Report checkpoint updated: 2026-12-01 (Asia/Saigon).

## Task04.138 - M02 owner-scoped Storage Dashboard (Knowns OS-TC9EDQ)

- Added authenticated `GET /api/media/storage` and a responsive Gallery Storage Dashboard. The displayed scope is explicitly `của tôi`: only media owned by the signed-in account is counted. Shared assets owned by the other account and that account's byte totals are excluded.
- Migration 0158 adds an owner-session-bound SQL projection and a dedicated rate-budget action. The dashboard reports active photo/video/logical asset counts, Trash asset count, exact original bytes, preview/ready-variant bytes, Trash bytes as a subset, total stored bytes, and up to five recent active uploads. Byte aggregates stay decimal strings from PostgreSQL through the API; no quota is invented. No storage paths, hashes, or signed links are returned.
- Validation: migration/checksum apply and explicit runtime provisioning PASS; lint, typecheck, production build, Vitest 14 files / 56 tests, requirements 11/11 and `git diff --check` PASS. PostgreSQL + Next.js Playwright E2E desktop/mobile 2/2 PASS: owner counts 350 B originals, 20 B previews/variants, 55 B Trash bytes and 370 B total; the 900 B asset owned by the partner is excluded from the viewer's dashboard and appears only on its owner's dashboard. Unauthenticated requests receive 401 and unsupported scope parameters receive 400. Staged-content heuristic secret scan found no findings or binary-review items; the 11 staged files were limited to the dashboard feature, migration, provisioning, and tests.
- Implementation + E2E commit `826154c5e8406c5244ce76d63f37614e8f02c7a7` (`feat(m02): add owner-scoped storage dashboard`) PUSHED to `origin/master`; `git ls-remote origin refs/heads/master` verified the exact SHA.
- This closes AC-M02-64 dashboard scope only; it does not complete M02 Export/Backup or Stage04. Next M02 work: authorized Asset Picker/usage contracts and cross-module integration, followed by policy-safe deletion/export/backup slices.
- Report checkpoint updated: 2026-12-01 (Asia/Saigon).

## Task04.139 - M02 access-safe Media Asset Picker provider (Knowns OS-RN2VSP)

- Added authenticated `GET /api/media/picker` for the future M01 consumer. It reuses the Gallery's current ACL-filtered, bounded 50-item keyset page with query, tag, type and album filters; a separate bounded SQL projection returns only ready variants whose parent remains readable. The route enforces same-origin/session checks, a dedicated request budget, duplicate/unknown query rejection and private no-store headers. Responses omit storage coordinates, hashes, recipes and consumer metadata.
- Added migration 0159 and an explicit runtime EXECUTE grant. The provider returns stable asset/variant references only; it does not copy media, expose Storage paths, register cross-module usage, or constitute the M01 Asset Picker UI.
- Validation: migration/checksum apply, runtime provisioning, lint, typecheck, production build, Vitest 15 files / 58 tests, requirements tests 11/11, and `git diff --cached --check` PASS. PostgreSQL + authenticated Next.js HTTP E2E assertions reported 1/1 passed for owner/private, shared viewer, revoked grant, Trash exclusion, ready variant metadata, unauthenticated/invalid queries and safe projection. Playwright did not exit cleanly after reporting the pass because its local `next start` child remained open on Windows; the run was interrupted after test completion, so runner exit status is not a clean pass. Staged heuristic secret scan found no matches or binary-review items; exactly seven Picker implementation/migration/provisioning/test files were staged.
- Implementation commit `bc97a668f21a6198f809ecddc23e867e28813a09` (`feat(m02): expose ACL-safe media picker API`) PUSHED to `origin/master`; `git ls-remote origin refs/heads/master` verified the same SHA.
- This closes the M02 Picker provider slice only. The M01 consumer module is absent from the current source tree, so M01 PB-09 UI/usage integration and full AC-M02-41 remain open. M02 Gallery P0, Stage04, and full M01-M10 P0 remain in progress.
- Report checkpoint updated: 2026-12-02 (Asia/Saigon).

## Task04.140 - M02 ACL-filtered album metadata export (Knowns OS-9RZ6EB)

- Added authenticated `GET /api/media/export/album-metadata?albumId=...` and an Album details download link. The route requires current album read access and reuses M02's current media read ACL/keyset pages until all accessible items are included. It rechecks album and media metadata before delivery; if the visible snapshot changes during generation it returns a conflict instead of serving the stale export.
- The downloadable versioned JSON manifest contains the album ID/title plus visible media IDs, titles, MIME types, upload timestamps and byte sizes. It excludes originals, GPS, EXIF, recipes, hashes, storage coordinates, and unreadable/trash media. A dedicated request-budget action, strict query validation, session/origin checks, attachment filename, and private no-store response headers are in place.
- Validation: migration/checksum apply, runtime provisioning, lint, typecheck, production build, Vitest 16 files / 60 tests, requirements tests 11/11 and `git diff --cached --check` PASS. PostgreSQL + authenticated Next.js HTTP E2E assertions reported 1/1 passed across 55 album assets and the 50-item page boundary: owner vs shared viewer, private/trash exclusions, grant revocation, album revocation, invalid/auth requests, attachment headers and safe manifest fields. Desktop/mobile UI E2E assertions passed 2/2 for link visibility, metadata privacy notice, filename and downloaded JSON. Both Playwright runs did not exit cleanly after reporting their passes because the local `next start` child remained open on Windows; each was interrupted after test completion, so runner exit status is not a clean pass. Staged heuristic secret scans found no matches or binary-review items; the implementation commit staged eight implementation/migration/provisioning/UI/API-test files, and the UI-test commit staged two focused UI coverage/config files.
- Implementation commit `59c437455ad3c0180ea386bdb5d40bb645e6ffbd` (`feat(m02): export safe album metadata`) PUSHED to `origin/master`; `git ls-remote origin refs/heads/master` verified the exact SHA.
- Desktop/mobile UI test commit `8ec307a378f27ac56cbef8f3f7286e058b185237` (`test(m02): verify album metadata export UI`) PUSHED to `origin/master`; exact SHA verified.
- This completes metadata-only album export only. Original/variant/archive export, M02 Export jobs and progress/cancellation, Backup/Restore tests, M01 consumption/usages, and Stage04 exit criteria remain open.
- Report checkpoint updated: 2026-12-02 (Asia/Saigon).

## CI hotfix - patched ws dependency

- Updated the direct `ws` runtime dependency and lockfile from 8.22.0 to 8.23.1, resolving GHSA-3Zg9-w4hg-h9gr from the failed GitHub Actions audit step.
- Validation: `npm run lint` PASS; `npm run typecheck` PASS; `npm test` 16 files / 60 tests PASS; `npm run test:requirements` 11/11 PASS; `npm audit --omit=dev --audit-level=high` 0 vulnerabilities; `npm run build` PASS; `git diff --check` PASS.
- Dependency commit `cbe6c2f` (`fix(ci): update ws to patched release`). Push verified on origin/master; remote SHA: cbe6c2f432c8e9a634322a5ded736dd63e9d37b3.
- No P0 feature completion is claimed by this CI dependency fix; Stage04 / M02 Gallery and full M01-M10 P0 remain in progress.
- Report checkpoint updated: 2026-12-02 (Asia/Saigon).

## Continuation checkpoint — 2026-12-02

### Task OS-1QSXJJ — Private Storage bootstrap for database CI

- Local Storage startup now verifies or creates the private `media` bucket idempotently. The quality workflow starts Storage before database integration tests and stops the isolated Storage service in `always()` cleanup.
- Validation: `python -m py_compile scripts/local_storage.py scripts/provision_runtime.py scripts/integration_db.py` PASS; `npm run test:database` 8/8 PASS. The Docker daemon was available for the local PostgreSQL tests; the Storage container bootstrap itself was not exercised in this session.
- Commit `e5fec512c57e75c1cf5b0cc65e74e0cf42ce7b24` (`ci: provision private storage for database tests`) pushed to `origin/master`; remote SHA verified.

### Task OS-JAX3NP — Durable authorized M02 export requests

- Added `m02.media_export_jobs`, actor-scoped request creation/list functions, bounded selected-media and album scopes, idempotent command receipts, audit/outbox events, rate budgets and runtime EXECUTE grants. `POST/GET /api/media/export` enforces same-origin authenticated access and strict bounded input. Selection authorization requires current original-download permission; inaccessible/trash assets are denied without identifying foreign objects. The API reports `queued` truthfully and does not provide an artifact link.
- Validation: media-export HTTP unit tests 5/5; fresh randomized PostgreSQL migration/ACL/idempotency integration 1/1; `npm run lint`, `npm run typecheck`, Vitest 17 files / 65 tests, requirements 11/11, `npm run build`, Python compilation and runtime provisioning PASS.
- The existing local `ourspace` database has a checksum mismatch recorded for migration 0161 after the migration body was revised after first application; I did not rewrite that database history. A clean randomized test database applied the complete 0161/0162 chain and passed. Follow-up must restore a clean local database workflow without bypassing checksum validation.
- Commit `857a622e78de8d4ce3f4520c6c79a89e7b1057ac` (`feat(m02): queue authorized media export requests`) pushed to `origin/master`; remote SHA verified.
- This is the durable request/API slice only. Artifact generation, per-item ACL rechecks during execution and before delivery, cancellation/progress, download UI, export of variants/metadata, Backup/Restore, and Stage04 exit criteria remain open. No M02 P0 or full Goal completion is claimed.

### CI follow-up — Storage bucket creation response handling

- Updated local Storage bootstrap to create the private `media` bucket first, then verify the existing bucket after any create error. This handles Storage versions returning HTTP 400 for a missing bucket while still rejecting a public or mismatched bucket.
- Validation: `python -m py_compile scripts/local_storage.py` PASS. The Known task record includes the follow-up `npm run test:database` result (8/8); the Storage container bootstrap itself was not run in this session.
- Commit `11f13ce511f8685c7c5e9dbdadcef66353c087f8` (`fix(ci): verify private Storage bucket after create`) pushed to `origin/master`.

### Task OS-XH806W — M02 export worker lease and source ACL contract

- Added a bounded 15–300 second lease claim using row locking with `SKIP LOCKED`, attempt tracking, and reclaim after lease expiry. Source resolution requires an active lease and rechecks account state, resource visibility, and explicit original-download permission before returning private Storage coordinates.
- Validation: fresh randomized PostgreSQL integration test 1/1 PASS, including no duplicate claim, retry with a new lease token, stale-token rejection, and grant revocation before source resolution. `npm run lint`, `npm run typecheck`, Vitest 17 files / 65 tests, `npm run test:requirements` 11/11, `npm run build`, and Python compilation PASS. The worker claim functions are added to the runtime function allowlist.
- Commit `b3f4306b834e69103468e52052f200913c5f8e2c` (`feat(m02): lease media export jobs with ACL rechecks`) pushed to `origin/master`; `git ls-remote` verified the same SHA.
- This commit establishes only the lease/source authorization contract. Archive generation, bounded retry/final state, artifact persistence, final delivery ACL checks, progress/cancellation UI, and Backup/Restore remain open. It does not complete AC-M02-54 or AC-M02-56, Stage04, or Goal P0.
- Report checkpoint updated: 2026-12-02 (Asia/Saigon).

### Review Findings intake — mandatory continuation input

- Read `Docs/04_OURSPACE_REVIEW_FINDINGS.md` before resuming fixes. Its review checkpoint targets commit `1a463b77a47ae6a41cb96ed604bbce9b238ae6fe`, reports zero confirmed/open findings, and explicitly says Stage04/M02 P0 and task `OS-XH806W` remain incomplete. It is a review input, not an approved business-policy source.
- After that review checkpoint, the ZIP builder unit tests passed 2/2. The in-progress migration `0164`, worker integration, authenticated artifact delivery, and UI have not yet passed validation or been completed; no M02 P0 completion is claimed.
- `Docs/00_OURSPACE_CODEX_GOAL_RUN_ALL.md` and `Docs/04_OURSPACE_MULTI_AGENT_HANDOFF.md` now require reading Review Findings before each continuation/fix, reconciling findings against approved requirements, then continuing the earliest incomplete stage without routine confirmation. The approved master spec remains unchanged.
- Next: validate the in-progress artifact lifecycle against a fresh randomized PostgreSQL database, finish worker/storage integration and authenticated download checks, then commit and push the tested slices.

### Task OS-XH806W — M02 export worker, private artifact delivery, and invoker (verification update)

- Added migration `0164` for private export artifacts, idempotent completion, progress counts, execution-time ACL checks, and lease renewal. The worker builds a bounded ZIP, rechecks current permissions per source, skips item-level missing/corrupt/over-budget media, and fails safely on global Storage errors.
- Added authenticated `GET /api/media/export/[jobId]`; its service checks ACL/expiry before private Storage read and rechecks authorization and immutable artifact metadata afterward. Added a bearer-protected one-job worker route, a polling process (`scripts/media_export_worker.py`), and `npm run worker:media-export`. The poller requires `APP_ORIGIN` and a configured `MEDIA_EXPORT_WORKER_TOKEN`; the default Compose stack and production scheduler have not been wired or deployed.
- Validation: `npm test` 24 files / 83 tests PASS; lint, typecheck, build, requirements tests 11/11, `npm run test:database` 8/8, Python compilation, and `git diff --check` PASS. Full randomized PostgreSQL integration suite passed 67/67 before the latest lease-renewal assertion; focused artifact ACL/idempotency/renewal integration passed 1/1 afterward. `npm run test:storage` passed 6/6 against isolated local Storage, including private `media-exports` write/read/delete. No production service or secret was used.
- Review reconciliation: REV-0003 verified fixed. REV-0001, REV-0002, REV-0004, REV-0005, REV-0006, and REV-0007 have implementation fixes pending independent review. REV-0008 remains open: source/archive/upload/read-back buffers can multiply memory use near the 500 MiB artifact limit. No full HTTP + DB + Storage artifact-delivery E2E has run; worker supervision is not part of the default Compose stack.
- Still open: M02 export UI/download control, memory-bounded streaming or measured resource policy, managed worker supervision, delivery end-to-end verification, cancellation/progress UI, Backup/Restore, Stage04 exit criteria, and remaining P0 work across M01-M10. Stage 04 and the full Goal are not complete.
- Implementation commit `33f53662eb36a7ca1706261ea710bde1f270b118` (`feat(m02): generate and deliver private media exports`) pushed to `origin/master`; `git ls-remote origin refs/heads/master` confirmed the exact same SHA.
- Repository history audit reviewed 2,045 blobs with no detected secrets. It flagged the approved public archive and associated photobook video/contact sheet for manual binary review; the Product Owner explicitly confirmed these materials are allowed to be public. This heuristic does not establish that unknown personal data is absent.

### M02 export UI and progress listing checkpoint — 2026-12-02

- Added export-job controls to Gallery selection and album detail. The UI lists actor-scoped job state, shows exported/skipped counts, polls queued work, and links completed jobs to authenticated ZIP delivery.
- Preserved the published `0164_m02_media_export_artifacts.sql` checksum and added migration `0165_m02_media_export_progress_listing.sql` for the progress listing function. Updated the runtime allowlist and PostgreSQL integration assertion.
- Verification: `npm run lint`, `npm run typecheck`, `npm test` (24 files / 83 tests), `npm run test:requirements` (11/11), and `npm run build` PASS. Focused artifact PostgreSQL integration PASS (1/1) against a fresh randomized database, dropped after the test. UI E2E PASS (4/4) across desktop/mobile at 390px and 1280px; its export HTTP route is intercepted, so this does not establish full worker/storage E2E.
- CI screenshot audit failure cause: vulnerable `ws` range. Commit `cbe6c2f` updated package manifest and lockfile to `ws@8.23.1` and is an ancestor of current `master`; current manifest/lockfile both resolve 8.23.1. Local `npm audit --omit=dev --audit-level=high` could not reach `registry.npmjs.org`, so the advisory endpoint could not be independently queried. `npm run build` succeeds locally.
- Review reconciliation: REV-0009 verified fixed with migration 0165 and database evidence. REV-0008 remains OPEN (bounded-memory verification); REV-0001, REV-0004, REV-0005, REV-0006, and REV-0007 remain pending independent review/runtime evidence. No M02 P0, Stage04, or full Goal completion is claimed.
- Source commit `65b71a6fb56eafa2933eca7507b767598f20cd79` (`feat(m02): expose media export jobs in gallery`) is pushed to `origin/master`; `git ls-remote` returned the same SHA. Worktree was clean after the push.

### M02 export-list endpoint verification — 2026-12-02

- Added a live authenticated `GET /api/media/export` assertion to the desktop/mobile E2E. Against the built Next.js app and local PostgreSQL with migrations 0162–0165 applied, the synthetic actor receives HTTP 200 and an empty job list; the test then intercepts only subsequent calls for the separate selection/album UI checks.
- Re-ran export UI E2E: 4/4 PASS across desktop/mobile at 390px and 1280px. The focused PostgreSQL artifact test remains 1/1 PASS. The local DB migration runner applied new migrations 0162–0165 without rewriting or updating the pre-existing 0161 history record; runtime execute permission for the new listing function was granted. No production resources were accessed.
- REV-0009 verification criteria are met and it is now recorded `VERIFIED_FIXED`. REV-0010 cancellation remains OPEN, along with REV-0008 memory bounds; Stage04 and Goal remain incomplete.
- Endpoint regression test and evidence commit `9ccf1abfb3c76b4b0e7d032c3712d6db99c41a19` (`test(m02): verify live export listing endpoint`) pushed to `origin/master`; remote SHA matched.


### Task OS-XH806W — M02 actor-authorized export cancellation

- Added migration 0166 with an owner-scoped, row-locked cancellation transition for queued/processing jobs. It atomically releases worker leases and records command receipt, audit, and outbox entries. Added authenticated same-origin `POST /api/media/export/[jobId]/cancel`, bounded request budget, and Gallery/album cancellation controls. The worker confirms through the database that a post-upload artifact is unreferenced before cleanup; otherwise it retains bytes safely.
- Verification: `npm run lint`, `npm run typecheck`, `npm run build`, `npm test` (25 files / 87 tests), and `npm run test:requirements` (11/11) PASS. Fresh randomized PostgreSQL cancellation integration PASS (1/1): owner/foreign actor boundary, idempotency, processing cancellation blocks progress/completion and artifact insertion, completed artifact and source media remain unchanged. Desktop/mobile export E2E PASS (4/4) at 390px/1280px; it exercises live authenticated create/cancel/list, plus selection cancellation and album ZIP UI. `git diff --check` PASS and changed-file secret scan found no credential patterns.
- Commit `9b5c00ce88352492dc4e9acbb8e50989394336b2` (`feat(m02): add actor-scoped export cancellation`) pushed to `origin/master`; `git ls-remote` verified the exact SHA.
- REV-0010 is `FIXED_PENDING_REVIEW`; a real private-Storage upload/cancel/completion race remains unverified. REV-0008 memory amplification and REV-0011 required export metadata, REV-0012 whole-library export scope, and REV-0013 requested-variant packaging remain open. Stage04/M02 P0 and the full Goal remain incomplete. Continue with the next review finding, read `Docs/04_OURSPACE_REVIEW_FINDINGS.md` before each review-driven fix, then continue the earliest incomplete Goal task.


### Task OS-DXYG05 — Bounded M02 export streaming (REV-0008)

- Replaced full ZIP concatenation with a byte-equivalent stored-ZIP stream. Source reads copy incrementally into a buffer bounded by the existing aggregate export limit; ZIP, upload, Storage verification, and download use application chunks capped at 64 KiB. Storage upload sends exact `Content-Length` and computes SHA-256 while sending. Read-back verification hashes and discards bytes. Artifact delivery verifies the stored object, rechecks database ACL/expiry metadata, and returns a second integrity-checked stream. No product quota was introduced and the existing 500 MiB technical cap remains.
- Verification: `npm run lint`, `npm run typecheck`, `npm run build`, `npm test` (25 files / 89 tests), `npm run test:requirements` (11/11), `npm run test:storage` (6/6), and desktop/mobile media export E2E (4/4; 390px/1280px) PASS. ZIP unit coverage asserts byte-for-byte equality with the existing format and <=64 KiB ZIP chunks. Storage unit coverage asserts <=64 KiB upload/download chunks, exact content length/hash and read-back verification; isolated local Storage integration confirms streamed upload and read-back. `git diff --check` PASS; changed-file secret scan found no credential patterns.
- Commit `a229663820c35da749476c38067efa2264d646f1` (`perf(m02): stream export assembly and delivery`) pushed to `origin/master`; `git ls-remote` verified the exact SHA.
- REV-0008 is `FIXED_PENDING_REVIEW`: worker source buffers remain retained up to the existing aggregate cap, and maximum-size/concurrent worker RSS has not been measured. Do not claim process-budget acceptance until that evidence exists. Continue with REV-0011 (required export metadata); read the Review Findings before implementing each remaining review fix.


### Task OS-A4YB69 — Authorized metadata in M02 export packages (REV-0011)

- Added migration `0167_m02_media_export_metadata.sql`. The worker-only source resolver now returns a media's user-assigned memory date and stable tag IDs/values alongside the authorized source. It returns an album title only while the requesting actor still has current standard read access to that album; the existing media download authorization remains required. Runtime execute access is preserved across migration function replacement.
- ZIP manifest schema is now version 2. It includes album ID/title for album exports, and each exported item includes its source media ID, title, original name, MIME type, byte size, archive path, memory date, and tags. Selection exports have a null album. No direct table privileges were added.
- Verification: `npm run lint`, `npm run typecheck`, `npm run build`, Vitest 25 files / 89 tests, `npm run test:requirements` 11/11, Python compilation, and `git diff --check` for implementation files passed. PostgreSQL integration full-suite run exercised 69 tests: 68 passed, while the new test's initial fixture failed before reaching the resolver; after correcting it to use the versioned metadata commands, the isolated fresh-database PostgreSQL metadata/ACL test passed 1/1. The full PostgreSQL suite was not rerun after that fixture-only correction. Changed-code credential-pattern scan found no matches.
- Commit `334178473e68e4da3ac38ede7d18024017913c43` (`fix(m02): include authorized metadata in exports`) was pushed to `origin/master`; `git ls-remote` confirmed the same SHA.
- REV-0011 implementation is complete pending independent review; no finding status was changed in the reviewer-owned file. The projection/manifest change does not complete export library scope (REV-0012), variant packaging (REV-0013), or M02 P0/Stage04/Goal. Continue by rereading `Docs/04_OURSPACE_REVIEW_FINDINGS.md` before the next review-driven fix.


### Task OS-VYRWHC — Authorized M02 whole-library export scope (REV-0012)

- Added migration `0168_m02_full_library_export.sql` and an authenticated library-scope export request. The database snapshots currently exportable originals across albums and unassigned media, rejects client-supplied IDs, keeps command idempotency/audit/outbox behavior, and applies current actor authorization. Gallery exposes the library export action; worker and job listing recognize the new scope.
- This is a partial implementation of REV-0012, **not full library coverage**: the current artifact design still caps each package at 1,000 media and requests over that bound are rejected rather than truncated. A scalable multi-page or multi-artifact design is still required for libraries exceeding 1,000 items; the review finding remains OPEN and Stage04/M02 P0 remain incomplete.
- Verification before commit: `npm run lint`, `npm run typecheck`, `npm run build`, `npm test` (25 files / 91 tests), `npm run test:requirements` (11/11), Python compilation, fresh randomized PostgreSQL library snapshot integration (1/1), and desktop/mobile export UI E2E (4/4 at 390px/1280px) PASS. Full `npm run test:db` was not rerun for migration 0168. `git diff --check` reported only an extra trailing blank line in the generated Knowns task artifact; no implementation-file whitespace error was observed. Changed-code credential scan found no matches.
- Existing local `ourspace` migration history has a checksum mismatch at migration 0161; it was not rewritten. For the UI E2E, migrations 0167/0168 and a function-body correction were applied locally without altering that history record. The fresh randomized DB integration is the migration-chain evidence for this slice. No production service or real user data was used.
- Implementation commit `688d2d5` (`feat(m02): add authorized library export scope`) was pushed to `origin/master`; push output confirmed `397a974..688d2d5`. A follow-up documentation checkpoint records the continuing review/Goal state separately.
- Review continuation rule: before each new session/lapse continuation, after report updates/pushes, and before every review-driven fix or new slice, reread the entire `Docs/04_OURSPACE_REVIEW_FINDINGS.md`, reconcile open findings against approved BRD/Dxx/DEC, and record the current next action here. REV-0012 is still open; REV-0013 variant packaging, expired-artifact state/cleanup and other M02/P0 work also remain.


### Task OS-VYRWHC — REV-0012 library export capacity follow-up

- Migration `0169_m02_library_export_capacity.sql` raises the single-library ZIP snapshot/artifact capacity to 65,534 media (ZIP32's 65,535-entry ceiling minus the manifest); album remains capped at 1,000 and selection at 100. Snapshot IDs are still stored in the existing array and processed sequentially. The UI states the remaining ZIP32 count and 500 MiB byte limits; requests beyond the technical bounds are rejected rather than truncated.
- Regression coverage now creates and exports 1,005 media across album and unassigned scope, excludes a partner-private item, and confirms the worker manifest includes every item. The media Playwright config now includes the existing export-jobs UI spec in desktop and mobile projects.
- Verification: `npm run lint`, `npm run typecheck`, `npm run build`, `npm test` (25 files / 91 tests), `npm run test:requirements` (11/11), Python compilation, `git diff --check`, and fresh randomized PostgreSQL snapshot integration (1/1) PASS. Playwright printed PASS for all 4 desktop/mobile viewport cases (390px/1280px), but hung during runner/server teardown after the fourth case; it was interrupted and therefore did not exit cleanly. A previous E2E invocation initially found no tests because the media config omitted this spec; the config is now fixed.
- Commit `2985d98` (`feat(m02): expand full-library export capacity`) pushed to `origin/master`; push output confirmed `fdaf7b1..2985d98`.
- REV-0012 remains OPEN: a library above 65,534 media or 500 MiB is still rejected, and this slice has not moved snapshot IDs into paginated storage. The ZIP implementation still buffers metadata/source entries within the byte cap. Continue review-driven work; no M02 P0, Stage04 or Goal completion is claimed.


### Task OS-S7YK86 — Effective expired status for M02 export artifacts (REV-0014)

- Added migration `0170_m02_export_expiry_status.sql`. The actor-scoped progress projection now includes `expires_at` and reports completed artifacts as `expired` when expired or missing, while preserving all other job states and runtime EXECUTE access. The status list remains limited to the authenticated actor; delivery ACL continues to deny expired artifacts.
- Updated the export-job service and UI to label expired jobs and omit their download link. Added UI coverage and PostgreSQL regression checks for expiry transition, expiry timestamp, actor isolation and denied expired artifact reads.
- Verification: `npm run lint`, `npm run typecheck`, `npm run build`, `npm test` (25 files / 91 tests), `npm run test:requirements` (11/11), Python compilation, implementation `git diff --check`, and fresh randomized PostgreSQL integration (1/1) PASS. Playwright emitted PASS for all 4 desktop/mobile viewport cases (390px/1280px), but the runner hung during teardown and was interrupted, so the process did not exit cleanly.
- Local `ourspace` migration history still has the pre-existing 0161 checksum mismatch. Migration 0170 was applied directly to the local development database for E2E coverage without changing migration-history records; the fresh randomized integration applied and validated the migration chain. No production service or real user data was used.
- Implementation commit `7c90818b6054824bd5e941fb078cabb21a1c2d86` (`fix(m02): expose expired export jobs`) pushed to `origin/master`.
- REV-0014 implementation is complete pending independent review. REV-0012 still lacks unbounded/paginated library coverage; REV-0013 variant packaging and REV-0015 artifact cleanup remain open, along with other M02 and Goal P0 work. No Stage04 or Goal completion is claimed. Before the next review-driven fix, reread the entire `Docs/04_OURSPACE_REVIEW_FINDINGS.md` and reconcile current findings with the approved requirements.


### Task OS-V1PW83 — Selectable variants in M02 exports (REV-0013)

- Migration `0171_m02_media_export_variants.sql` snapshots per-media variant choices in the idempotent export request, verifies each ready variant belongs to the selected media and the current actor has export permission, and resolves only that exact source at worker time. A missing/revoked selected variant is skipped; the worker never substitutes the original. The manifest records `sourceVariantId` and the MIME/byte size of the resolved source.
- Gallery selection and album export expose per-item Original/processed-version selectors; the Original option warns it may contain EXIF/GPS. Picker options are actor/ACL scoped and include only ready variants. Added HTTP validation, focused service/worker tests, randomized PostgreSQL regression, and desktop/mobile E2E assertions for exact variant IDs.
- Verification: focused Vitest 3 files / 15 tests PASS; full Vitest 25 files / 91 tests PASS; `npm run lint`, `npm run typecheck`, `npm run build`, `npm run test:requirements` (11/11), Python compilation, and implementation `git diff --check` PASS. The focused randomized PostgreSQL variant/ACL integration passed 1/1 earlier in this task. E2E emitted PASS for all four desktop/mobile cases at 390px and 1280px, but hung during Playwright teardown and was interrupted, so the command did not exit cleanly. `npm audit` could not reach the registry audit endpoint in this environment; the committed lockfile already resolves `ws` to 8.23.1, the fixed version shown in the supplied CI advisory.
- For local E2E only, migration 0171 was applied directly to the local development database without changing migration history; the normal runner is blocked by Docker Engine access and the pre-existing 0161 checksum mismatch. No production services or real user data were used.
- Commit `9faf9df63775530da7b58a40e59012383f1e5fa2` (`feat(m02): export selected media variants`) was pushed to `origin/master`; `git ls-remote` confirmed the same SHA. `Docs/04_OURSPACE_REVIEW_FINDINGS.md` had concurrent reviewer-owned edits and was excluded from this implementation commit.
- REV-0013 implementation is complete pending independent review. REV-0012 remains OPEN for library sizes beyond current technical limits and REV-0015 remains OPEN; other M02 findings/P0 work and Stage04 are incomplete. Continue automatically after rereading the entire review findings and reconciling the next finding with approved requirements; no M02 P0, Stage04 or full Goal completion is claimed.

### Task OS-VYRWHC — Scalable M02 full-library export (REV-0012)

- Added migration `0172_m02_paginated_library_exports.sql`: full-library snapshots now use normalized durable rows and keyset pages, with bigint job counts/cursors and idempotent per-part checkpoints. The library scope has no fixed total item or byte cap; each generated ZIP remains bounded to the existing per-artifact ZIP32/500 MiB limits. Legacy library jobs are migrated out of UUID arrays while preserving their part-0 artifacts. The five-argument legacy request entry point is revoked from the runtime role; authenticated requests use the validated six-argument entry point.
- The worker pages through the snapshot, packages bounded parts, renews its lease as it works, and retries a database-committed part with the exact checkpoint. Progress exposes all current part expirations; the authenticated download API accepts one positive `?part=` selector and rechecks current ACL for each part. Gallery displays every unexpired part and hides expired ones.
- Verification: `npm run lint`, `npm run typecheck`, `npm run build`, Vitest 25 files / 92 tests, `npm run test:requirements` 11/11, Python compilation, and `git diff --check` PASS. Fresh PostgreSQL migration integration PASS (4 focused tests): 1,005 items across album and unassigned media, partner-private exclusion, keyset pagination, two-part completion, exact retry, whole-job progress, execution-time ACL denial, and regression coverage for request/cancel/artifact paths. Desktop/mobile E2E PASS (4/4) at 390px and 1280px, including the two-part gallery links. Changed-source secret scan covered 12 files with 0 findings.
- `npm audit --omit=dev --audit-level=high` could not complete because the npm registry audit endpoint was unreachable; the lockfile was not changed by this task. The Docker-backed `npm run db:migrate` wrapper also could not connect to Docker Engine; the local PostgreSQL migration and fresh randomized database integration were run through the existing local direct-connection adapter instead. No production service or real user data was used.
- Implementation commit `ab275270a59a1d0422e67045324ccf1936f7f559` (`feat(m02): paginate full-library exports`) was pushed to `origin/master`; `git ls-remote` returned the exact SHA. Independent review is still pending; the reviewer-owned Findings file was not staged or committed by this implementation.
- REV-0012 task acceptance criteria are implemented and in review, but do not mark the review finding verified or claim Stage 04/M02 P0/full Goal completion. After this Build Report push, reread all of `Docs/04_OURSPACE_REVIEW_FINDINGS.md` and continue with the next open finding, then the earliest incomplete Goal task.

### REV-0013 worker byte-verification follow-up — 2026-12-02

- Added a focused worker regression for the selected-variant path. The test provides different synthetic bytes for the original and the requested variant, inspects the generated ZIP entry and manifest, and asserts the archive contains the variant bytes at the MIME-derived path with the exact source variant ID, MIME type and byte size; it also asserts the original bytes are absent.
- Verification on the current worktree: npm test -- src/modules/m02/media/export-worker.test.ts PASS (1 file / 8 tests); full npm test PASS (25 files / 93 tests); npm run lint PASS; npm run typecheck PASS; git diff --check PASS; changed-file credential-pattern scan found no matches. Earlier focused PostgreSQL variant/ACL integration remains recorded above; this follow-up is a worker packaging regression, not a rerun of the database suite.
- Commit 9cdf97a790da55507d8fdf58618dd71687124e75 (test(m02): verify requested variant export bytes) pushed to origin/master; git ls-remote confirmed the exact SHA.
- REV-0013 remains in review pending independent reviewer status. This closes the test-evidence gap for exact packaged bytes and does not claim Stage04/M02 P0 or Goal completion. Next: reread the full review findings, address open REV-0015 artifact cleanup, then continue the earliest incomplete Goal work.

### REV-0015 cleanup database lease foundation — 2026-12-02

- Added migration 0173 with a DB-clock expiry index, validated 1..1000 batch claims fenced by five-minute row tokens and `FOR UPDATE SKIP LOCKED`, success acknowledgement that deletes only an expired artifact row, and explicit lease release for retry. It grants no `PUBLIC` or application-runtime execution and does not change source media or export job history.
- Fresh disposable PostgreSQL integration passed 1/1: two concurrent claim calls returned distinct expired artifacts; batch limit validation, failure release/reclaim with a new token, fenced repeat acknowledgement, unexpired artifact retention, and source/job preservation all passed. Python compilation, typecheck, lint and diff checks passed for the active slice.
- Commit `31420377a6648f6473e0095d8bcb5401b2d41bf6` (`feat(m02): claim expired export artifacts safely`) pushed to `origin/master`; remote SHA verified equal.
- REV-0015 remains in progress until the Storage deletion runner is pushed and tested. The current migration is maintenance-only; no app endpoint or production credential is exposed.

### Task OS-354C08 — M02 expired artifact cleanup runner (REV-0015)

- Added `scripts/cleanup_media_exports.py`, a bounded local operator command for private `media-exports`. It claims only database-clock-expired rows, deletes the Storage object before acknowledging/deleting the artifact row, and releases the lease when Storage deletion fails. A lost delete response can be retried: HTTP 404 and the Storage `NoSuchKey` response count as already absent. The runner validates row IDs/bucket, never logs object paths or credentials, and prints only aggregate counts. It uses the generated local Storage service token and loopback endpoint; no production endpoint/credential or automatic production schedule is configured.
- Migration `0173_m02_expired_export_artifact_cleanup.sql` plus focused fresh-PostgreSQL regression: 1/1 PASS. It covers a bounded batch, two concurrent disjoint claims, privilege denial to an unprivileged probe role, Storage-failure release/reclaim with a new token, fenced repeat acknowledgement, active artifact availability, and unchanged media/job history. The separate real local private-Storage integration passed 2/2, including deletion of synthetic export bytes and retry after `NoSuchKey`.
- Cleanup runner unit suite: 4/4 PASS; full requirements suite: 15/15; Vitest: 25 files / 93 tests; `npm run lint`, `npm run typecheck`, Python compilation, changed-file secret scan and whitespace checks PASS. The migration test used the isolated direct PostgreSQL adapter because the Docker-backed database wrapper is unavailable in this environment. No production service or real user data was used.
- Database slice commit `31420377a6648f6473e0095d8bcb5401b2d41bf6` and runner/test commit `09527483dfe47e2241e90a2a770dae00954db151` are pushed to `origin/master`; both remote SHAs were verified. DB-slice report commit `eeff1bf69f1601fa33111c6e00e30cfec8e11036` is also pushed and verified.
- REV-0015 implementation is ready for independent review, but the reviewer-owned `Docs/04_OURSPACE_REVIEW_FINDINGS.md` remains unchanged. Stage 04/M02 P0 and the full Goal remain incomplete. Continue with remaining review evidence (starting at REV-0008's process-memory limit) and then the earliest incomplete Goal task.


### Task OS-DXYG05 — Maximum-size concurrent worker RSS evidence (REV-0008)

- Added an isolated `npm run test:m02:rss` benchmark, deliberately excluded from the default Vitest suite. It runs two `MediaExportWorker` instances concurrently, each reading 522,190,848 synthetic source bytes (498 MiB, reserving 2 MiB for ZIP metadata), for 1,044,381,696 aggregate source bytes. Both workers completed and the benchmark streamed/hash-consumed both generated ZIP artifacts.
- Measured on 2026-12-02: baseline process RSS 54,710,272 bytes; peak RSS 1,099,591,680 bytes (1,048.7 MiB); increase 996.5 MiB. Result is saved locally under ignored `.local/m02-worker-rss-measurement.json`. The benchmark refuses to run when reported free memory is below 1.4 GB.
- Verification: `npm run test:m02:rss` PASS (1/1); `npm test` PASS (25 files / 93 tests); `npm run lint`, `npm run typecheck`, and `npm run build` PASS; `git diff --check` and changed-file credential-pattern scan PASS. `npm ls ws --all` resolves `ws@8.23.1`, matching the version in `package-lock.json`. `npm audit --omit=dev --audit-level=high` could not reach `registry.npmjs.org` in this environment, so the online audit result remains unverified.
- Commit `04686f05b23c51dd7809f8bd8c4dec7ce6d4b4c7` (`test(m02): measure concurrent export worker RSS`) was pushed to `origin/master`; `git ls-remote` confirmed the same SHA.
- This benchmark measures synthetic worker source allocation, ZIP assembly and a streaming hash sink. It does not run maximum-size bytes through live private Storage upload/read-back and artifact delivery. Keep REV-0008 / OS-DXYG05 in progress; the full reviewer criterion and independent review remain open. No Stage 04/M02 P0 or Goal completion is claimed. After pushing this report checkpoint, reread the entire `Docs/04_OURSPACE_REVIEW_FINDINGS.md` before continuing the next finding/task.


### REV-0008 — Live Storage maximum-export RSS follow-up

- Updated the isolated local Storage Compose limit from 50 MiB to the approved technical maximum of 500 MiB. Restarted only the local Storage container with its volumes preserved; no production endpoint, credential, or user media was used. The benchmark now has two separate commands so the concurrent synthetic run's free-memory guard is not affected by starting the local Storage stack.
- `npm run test:m02:rss` PASS (1/1) against local loopback Storage. It seeded 522,190,848 synthetic source bytes, ran one real `MediaExportWorker` through `PrivateStorage.read`, ZIP assembly, `PrivateStorage.writeStream` upload and read-back verification, then `MediaExportArtifactService` integrity verification and artifact streaming. It delivered 522,191,716 bytes. Measured process RSS: baseline 62,009,344 bytes; peak 628,928,512 bytes (599.8 MiB); increase 540.7 MiB.
- `npm run test:m02:rss:synthetic` PASS (1/1) with two concurrent worker instances at the same per-worker source size (1,044,381,696 aggregate source bytes); latest observed process peak was 1,048.7 MiB. This synthetic concurrency case uses an in-memory source and sink; it complements but does not replace the single-worker live Storage measurement.
- Final checks for this slice: `npm run lint`, `npm run typecheck`, `npm test` (25 files / 93 tests), `npm run test:m02:rss`, and `npm run test:m02:rss:synthetic` PASS; implementation diff/credential-pattern checks PASS. `npm run build` passed in the preceding benchmark slice and app source was unchanged here. The first combined RSS invocation safely stopped its synthetic leg because live Storage lowered available RAM below the benchmark's 1.4 GB guard; separate commands were then run successfully.
- Commit `98f85fa3c4b0017bcc8afe99534e0870d2fd6245` (`test(m02): measure export RSS through local storage`) was pushed to `origin/master`; `git ls-remote` confirmed the same SHA.
- REV-0008 remains `FIXED_PENDING_REVIEW`: the maximum-size single-worker path now covers real local Storage upload/read-back and delivery, while two-worker concurrency is measured with a streaming synthetic sink. Database authorization responses are mocked in this benchmark, and no managed runtime concurrency setting has been measured or changed. Keep OS-DXYG05 in progress pending independent review; Stage 04/M02 P0 and the full Goal remain incomplete. After this report push, reread the entire `Docs/04_OURSPACE_REVIEW_FINDINGS.md` before continuing.


### REV-0010 — Private Storage cancellation/completion race follow-up

- Added a local Storage integration regression for both race winners. When cancellation wins after a real `media-exports` object has uploaded and verified, the worker retries completion, receives the failed/cancelled state, asks the DB boundary whether that object is unreferenced, removes it, and subsequent real Storage read fails closed. When completion wins, the worker returns `completed`, does not ask for orphan removal, and the real uploaded artifact remains readable.
- Verification: `npm run test:m02:storage-race` PASS (2/2) against local loopback Storage; `npm test` PASS (25 files / 93 tests); `npm run lint`, `npm run typecheck`, `git diff --check`, and changed-file credential-pattern scan PASS. Existing focused randomized PostgreSQL cancellation integration and desktop/mobile E2E evidence remain recorded in the OS-XH806W checkpoint; they were not rerun in this follow-up. The new race test mocks DB transaction outcomes and complements those PostgreSQL tests; it does not itself exercise concurrent database row locks.
- Commit `72bdff539f9dc9e85882a4d511248234f5b2c336` (`test(m02): verify cancellation race with private storage`) pushed to `origin/master`; `git ls-remote` confirmed the same SHA.
- REV-0010 remains `FIXED_PENDING_REVIEW` pending independent combined DB/Storage race review. It does not alter source media or production runtime configuration. Stage 04/M02 P0 and the full Goal remain incomplete; continue to the next unresolved M02 export acceptance after rereading `Docs/04_OURSPACE_REVIEW_FINDINGS.md` following this report push.


### REV-0012 — Fresh PostgreSQL revalidation of paginated library export

- Re-ran `python scripts/integration_db.py MigrationIntegrationTests.test_m02_library_export_snapshots_all_downloadable_media_across_albums` on the current source commit in a fresh disposable PostgreSQL database: PASS, 1/1 in 11.578 seconds. The database test created a 1,005-item authorized library across album and unassigned scope, excluded a partner-private item, verified the normalized snapshot contains all 1,005 unique IDs and keyset pages, completed two artifact parts with an exact idempotent retry, checked whole-job progress and artifact reads, then revoked a source and confirmed artifact access was denied. It also confirmed no direct SELECT privilege on the snapshot table and rejection of the retired request signature.
- This rerun exercises migration/database behavior and ACL fences; it does not exercise live Storage bytes or browser delivery for a 1,005-item library. Those areas have separate worker/Storage/UI evidence above and remain part of independent review.
- No source code changed for this verification checkpoint. The isolated DB test exited cleanly and did not apply migrations or modify the shared local app database. REV-0012 remains under independent review; Stage 04/M02 P0 and the full Goal are not complete.
### REV-0008 — Stream source media into ZIP with bounded memory

- Replaced the worker's full-object `PrivateStorage.read` calls and retained `entries[].bytes` payloads with two-pass streaming: the worker first consumes `openReadStream` to validate the Storage SHA-256 stream and calculate ZIP CRC/length, then reopens the integrity-checked stream as the ZIP source. ZIP headers retain the precomputed CRC/size; each source is streamed into upload and its emitted byte count/CRC are checked. Applied to selection, album, and each paginated library-export part. This doubles source reads but avoids keeping up to 500 MiB of media buffers resident.
- Live loopback Storage maximum-size verification passed: source 522,190,848 bytes (498 MiB), actual worker ZIP, Storage upload/read-back, authenticated artifact verification and streaming delivery. Measured RSS baseline 62,676,992 bytes, peak 128,151,552 bytes, increase 62.4 MiB. Two simultaneous 498 MiB workers passed the synthetic streaming benchmark: aggregate source 1,044,381,696 bytes, peak RSS 59,990,016 bytes, increase 3.6 MiB. Concurrent run uses bounded synthetic sources/sink, so it does not establish concurrent live Storage/runtime RSS.
- Verification on this source snapshot: focused ZIP/worker tests 12/12; default Vitest 25 files / 94 tests; `npm run test:m02:storage-race` 2/2 against local Storage; `npm run test:m02:rss` 1/1 live Storage; `npm run test:m02:rss:synthetic` 1/1; `npm run lint`, `npm run typecheck`, `npm run build`, `git diff --check`, and changed-file credential-pattern scan passed. One parallel benchmark attempt stopped at its safe free-memory guard (1.3525 GB < 1.4 GB); rerun alone passed. Initial cancellation/worker benchmark attempts exposed test doubles still using the old `read` interface; updated them to stream and reran both successfully.
- Commit `c799563be763999fbdbfa83d4c6f4ff9995b704b` (`perf(m02): stream export source media into ZIP`) is pushed to `origin/master`; `git ls-remote` returned the exact SHA. No production database, Storage, service, or real user data was touched.
- REV-0008 remains `FIXED_PENDING_REVIEW`: the maximum-size live single-worker path and bounded concurrent synthetic path pass, but managed runtime concurrency and concurrent live Storage RSS remain unmeasured. Stage 04/M02 P0 and the full Goal remain incomplete. After this report push, reread the entire reviewer-owned `Docs/04_OURSPACE_REVIEW_FINDINGS.md` before continuing.

### REV-0006 — M02 live artifact delivery and revocation verification

- Added migration `0174_m02_export_worker_finalize_grants.sql` to grant the existing application runtime role the narrowly scoped worker finalize, fail, and cancelled-artifact cleanup functions. The documented local runtime provisioning was rerun successfully. The shared local database migration runner still stops at a pre-existing checksum mismatch for migration 0161; no migration history or Git history was rewritten. A focused disposable PostgreSQL integration test passed 1/1 while applying the current migration set.
- Added `npm run test:m02:artifact-live`, exercising real loopback PostgreSQL, private Storage, two authenticated accounts/sessions, the actual export worker, and the actual artifact HTTP handler. PASS 1/1: the partner receives a valid ZIP containing the verified source bytes; the handler returns 404 and releases no bytes when the download grant is revoked during Storage verification.
- Verification: `npm run lint`, `npm run typecheck`, full Vitest 25 files / 94 tests, `npm run test:requirements` 15/15, `npm run test:m02:artifact-live` 1/1, focused disposable PostgreSQL migration/artifact regression 1/1, `npm audit --omit=dev --audit-level=high` (0 vulnerabilities), and `npm run build` all PASS. The lockfile resolves `ws` to the patched 8.23.1 release shown by the failed GitHub Actions audit. `git diff --check` passed. The full repository-history audit is still running in this workspace and will be recorded after it exits.
- Commit `27fa808b6a6b32c4304b10b1fa73c94b319a31b3` (`test(m02): verify private artifact delivery and revocation`) is pushed to `origin/master`; the remote branch SHA was verified.
- Artifact delivery and in-flight revocation now have live integration evidence. Keep OS-XH806W acceptance criteria unchecked pending independent review and remaining worker supervision/runtime, bounded-memory concurrency, and Gallery P0 work. Stage 04/M02 P0 and the full Goal remain incomplete. Reread all of reviewer-owned `Docs/04_OURSPACE_REVIEW_FINDINGS.md` after this report push, then continue the earliest incomplete Goal work.

### Task OS-0MYCS7 — Supervised local M02 export worker (REV-0007)

- Added a `media-export-worker` Docker Compose profile with `restart: unless-stopped`, pinned Python image, non-root/read-only container settings, and local environment-only app origin/token configuration. No token or production service was added to the repository.
- The poller now accepts HTTP only for the explicit Docker Desktop host gateway (as well as loopback); arbitrary non-loopback HTTP remains rejected. Temporary HTTP/network errors are logged without credentials and retried. The worker route accepts an empty streamed request body from Next.js while still rejecting actual payload bytes, cookies, and query strings; configuration failures return retryable 503 responses.
- Verification: lint, typecheck, production build, Vitest 25 files / 95 tests, requirements 17/17, poller unit tests 2/2, live PostgreSQL/private Storage worker+artifact test 2/2, Compose service configuration and `git diff --check` passed. A real local Compose worker reached the empty queue, continued running and retried during an app outage, then resumed successful 200 polls after restart with restart count 0. Only the test worker and test app were stopped afterward.
- `npm audit --omit=dev --audit-level=high` could not reach the npm audit endpoint in this run. The prior live artifact snapshot had reported zero production vulnerabilities; this network failure is not a new package finding.
- Commit `566149da91cd798ad91c65d3dba5ac1eb0716baa` (`feat(m02): supervise local export worker`) pushed to `origin/master`; `git ls-remote` confirmed the same SHA.
- Correction to the preceding REV-0006 note: the repository-history audit completed with 2,227 blobs scanned and no detected credential findings. Three approved archive/media paths were flagged for manual review; the Product Owner confirmed those documents/media are allowed to be public. This heuristic does not establish that unknown personal information is absent.
- The local service-runtime gap is addressed for development; no managed production scheduler, production storage, or production secrets were used. Parent OS-XH806W remains in progress with acceptance criteria unchecked; REV-0008 concurrency, other pending review findings, Gallery/export P0 criteria, Stage04, and the full Goal remain open. After this report push, reread the full reviewer-owned `Docs/04_OURSPACE_REVIEW_FINDINGS.md` and continue the earliest incomplete task.

### REV-0008 — Concurrent live Storage RSS follow-up

- Added a second case to `integration/export-worker-rss.test.ts` that runs two near-maximum export workers simultaneously through actual local private Storage: source upload, two-pass verified reads, streamed ZIP construction, artifact upload/read-back, and artifact integrity verification plus delivery. Each source is 522,190,848 bytes; both produced and delivered 522,191,716-byte ZIP artifacts. The DB/ACL projection is synthetic, so this measurement isolates worker/Storage resource use rather than revalidating authorization.
- Measured process RSS: baseline 62,816,256 bytes, peak 126,488,576 bytes (120.6 MiB), increase 60.7 MiB across two concurrent workers and 1,044,381,696 aggregate source bytes. Measurement JSON is ignored under `.local`; the test verifies the JSON parses and removes its random Storage objects in `finally`. Host RAM preflight was 2.6 GB free before the first run and 2.3 GB afterward.
- Verification: concurrent live RSS test PASS (1/1; 1 other test skipped by name filter), Vitest 25 files / 95 tests, lint, typecheck, requirements 17/17, production build, and `git diff --check` all PASS. Earlier single-worker live Storage and concurrent synthetic measurements remain separately recorded above.
- Commit `443096510eec1e31db8394e485675056aac36d40` (`test(m02): measure concurrent export RSS with storage`) pushed to `origin/master`; `git ls-remote` confirmed the same SHA.
- REV-0008 remains `FIXED_PENDING_REVIEW` pending independent reviewer assessment of runtime applicability; DB authorization was synthetic and no managed runtime concurrency policy was changed. Stage04/M02 P0 and the full Goal remain incomplete.

### Repository audit false-positive correction — 2026-12-02

- The post-worker audit initially flagged `.env.example` as a sensitive filename because two non-secret local defaults were populated: the Docker Desktop host-gateway origin and a five-second poll interval. The template contained no token value; `MEDIA_EXPORT_WORKER_TOKEN` remained empty. The finding was a scanner false positive, not a credential exposure.
- Commit `11f2b8c84a3a3f82cc6a040f22656eac004ca0b7` narrows the `.env.example` exception to those exact safe values while still rejecting any nonempty token or other unapproved assignment. Regression tests cover both allowed worker settings and rejected token values.
- Validation after the change: focused audit tests 8/8, requirements tests 17/17, Python compilation, lint, typecheck, Vitest 25 files / 95 tests, production build, and diff check passed. The full-history audit run with the updated scanner inspected 2,243 blobs and returned `findings: []`; it flagged the same three approved archive/media items for manual review. Product Owner permission remains on record. Heuristic scan cannot guarantee the absence of unknown secret formats or personal information.
- The audit run began at `2b0106d` before the scanner-fix commit; that commit itself changes only the scanner and tests and contains no credentials. The local history remains unrewritten.

## Goal continuation instruction reaffirmed — 2026-12-02

- Product Owner reaffirmed that Codex may commit and push safe source, Goal, and Build Report changes directly to `origin/master`, and instructed Codex to continue the Goal automatically after updating these documents. This is not approval for production deployment, visibility changes, billing, or publishing secrets, real user data, or sensitive personal documents.
- Before this continuation, the entire current `Docs/04_OURSPACE_REVIEW_FINDINGS.md` (597 lines) was reread. It remains reviewer-owned and was not edited. Its checkpoint/status notes predate several later pushed M02 implementations documented above; therefore each finding must be reconciled against current code, test evidence, and approved BRD/Dxx/DEC before fixing or treating it as resolved.
- Operational rule: finish rereading the current Review Findings before any review-driven code change or switch to another slice; reread it again after every documentation update/push. Record the current finding reconciliation and next concrete task here. Do not stop after documentation work: resume the earliest incomplete Goal task automatically, with small tested commits and verified pushes.
- Current progress remains Stage 04 / M02 in progress. The review and Build Report do not establish completion of M02 P0, any later stage, or the full Goal. Continue with the earliest incomplete M02 acceptance and then proceed through STAGE 15.

### Task OS-ECC9N7 — Live multi-part library export — 2026-12-02

- Added a focused integration slice in `integration/media-export-artifact-live.test.ts`: synthetic authorized media spans album-linked and unassigned library items; partner-private media is excluded. The actual PostgreSQL projection, `MediaExportWorker`, local private Storage, and authenticated artifact HTTP handler produce and deliver two bounded ZIP parts with exact source bytes and manifest/progress assertions. Revoking the partner's grants makes both part downloads return 404 without releasing bytes. Cleanup is limited to randomized synthetic rows and objects.
- Verification: `npm run test:m02:artifact-live` PASS (1 file / 2 tests); `npm run lint`, `npm run typecheck`, full `npm test` (25 files / 95 tests), `npm run test:requirements` (17/17), and `npm run build` PASS. `git diff --check` passed; changed-file credential-pattern scan found 0 matches. An initial focused run caught a PostgreSQL reserved-word alias in the test fixture; the alias was corrected and the complete integration rerun passed.
- Source commit `97a74cc50de1e68014d738e5f2e95a00b1106f0b` (`test(m02): verify live multi-part library export delivery`) was pushed to `origin/master` and the exact remote SHA was verified after commit. A later connectivity check during this report update could not reach `github.com`; this is a transient verification attempt, not evidence of a changed remote ref. No history audit was completed for this slice; the changed-file scan is not a substitute for a history audit. The prior full-history scan recorded above inspected 2,243 blobs with no detected credential patterns and three PO-approved archive/media items.
- Reread all of reviewer-owned `Docs/04_OURSPACE_REVIEW_FINDINGS.md` after the source push. Its historical findings/counts lag current implementation evidence and remain reviewer-owned; do not edit it or infer reviewer closure. Review reconciliation: REV-0008 still requires independent assessment of measured RSS/runtime applicability; REV-0010's real Storage race evidence is recorded but independent review remains pending; REV-0011/0012/0013/0014 and REV-0015 must be judged against current report, source, and tests rather than the older count summary. The new live library integration supplies concrete evidence for D14/AC-M02-54 and AC-M02-56; it does not complete OS-XH806W or M02 P0.
- OS-ECC9N7 implementation and tests are committed and pushed; its Build Report checkpoint is being committed separately. Next autonomous step: reread the complete current review file after the report push, reconcile the earliest remaining Stage 04/M02 P0 acceptance, and continue small verified commits.

### Task OS-BZP00E — Live PostgreSQL + Storage cancellation race — 2026-12-02

- Extended `integration/media-export-artifact-live.test.ts` with two deterministic real-worker race orderings, using only randomized local accounts/sessions/media, loopback PostgreSQL and private Storage. In the cancellation-wins case, the test cancels after the artifact upload returns but before worker finalization; the real SQL guard permits removal, the job stays `cancelled`, no artifact row/object remains, and source bytes remain intact. In the completion-wins case, the actual worker commits the artifact first; cancellation returns false, job/artifact remain completed, and the authenticated artifact handler returns the exact source bytes.
- Verification: `npm run test:m02:artifact-live` PASS (1 file / 3 tests, including both race orderings); `npm run lint`, `npm test` (25 files / 95 tests), `npm run test:requirements` (17/17), `npm run typecheck`, `npm run build`, and `git diff --check` PASS. Changed-file credential-pattern scan found 0 matches. The initial focused run exposed a test-only archive path expectation (`text/plain` uses the `.bin` fallback); corrected it and reran the complete live suite successfully.
- Test commit `e7f3cf10b8b5769f56cf623cbc3d03aa2543e647` (`test(m02): verify live export cancellation races`) was accepted by `git push origin master` (push output advanced `6c24acb..e7f3cf1`). The post-push `git ls-remote` exact-SHA check could not connect to GitHub in this environment; retry when connectivity returns. No full-history audit was run for this test-only commit; the prior full scan above covered 2,243 blobs and found no credential-pattern findings, with three PO-approved archive/media items noted.
- This supplies live DB + private Storage evidence for REV-0010's two cancellation/completion orderings; it does not change reviewer-owned `Docs/04_OURSPACE_REVIEW_FINDINGS.md` or set that finding to verified. `OS-XH806W` and Stage 04/M02 P0 remain incomplete until the rest of their Goal acceptance evidence is reconciled. Next: retry the exact remote SHA check, reread the full reviewer-owned findings file after this report push, then continue the next incomplete Goal task automatically.

### Task OS-NSKWD9 — Playwright media E2E server teardown — 2026-12-02

- Investigated the export gallery browser tests hanging after the assertions completed. `DEBUG=pw:webserver,pw:runner` localized the hang to Playwright's Windows `webServer` teardown (`Terminating the WebServer`). Replaced shell-managed webServer lifecycle with a Playwright `globalSetup` that spawns Next directly, waits for `/api/health`, then terminates and awaits that exact child with bounded escalation.
- Verification: focused desktop 390px test PASS and exited 0; full desktop/mobile export gallery test matrix PASS (4/4, 390px and 1280px per project) and exited 0. `npm run lint`, `npm run typecheck`, `npm test` (25 files / 95 tests), `npm run test:requirements` (17/17), `npm run build`, and `git diff --check` PASS. This is test infrastructure work; no P0 behavior was substituted with a mock or newly claimed complete.
- Source commit `1f8f462da6d1e0378cebb19410a9a8ff616cfef9` (`test(m02): stop media e2e server cleanly`) was accepted by `git push origin master` (`e164d0e..1f8f462 master -> master`). A subsequent `git ls-remote` check could not reach GitHub port 443, so the remote SHA could not be independently read back in that check. No secret values were introduced: server credentials remain read from ignored local `.local` files and the recovery key is generated randomly per run. The read-only full-history audit was still running at report preparation; the previous completed history scan found no credential-pattern matches across 2,243 blobs and identified only the three previously PO-approved archive/media items for manual review.
- The current reviewer-owned `Docs/04_OURSPACE_REVIEW_FINDINGS.md` remains unmodified. After pushing this report, reread the full file and reconcile current evidence; independent review findings remain pending. Stage 04/M02 P0 and the full 15-stage Goal remain incomplete. Continue autonomously from the earliest unresolved Stage 04 acceptance.

### Repository history audit and review reconciliation — 2026-12-02

- Completed the read-only `python scripts/audit_repository.py` scan after the Playwright harness commit: 2,252 Git history blobs, `findings: []`. The same three manual-review paths remain: the PO-approved handoff ZIP's `photobook.mp4` and `photobook_contact_ourspace.jpg`, plus `Docs/02_OURSPACE_SOURCE_ARCHIVE/References/photobook.mp4`. This is a heuristic scan and does not establish the absence of unknown secrets or personal information. No history rewrite was performed.
- Reread current `Docs/04_OURSPACE_REVIEW_FINDINGS.md` (597 lines). Its overview/finding statuses still show independent review pending for REV-0004/5/6/7/8/10/11 and open REV-0012/13/14/15; it predates newer Build Report evidence for paginated/live library export, variant packaging, effective expiry state, expiry cleanup, maximum-size concurrent live Storage RSS, the real PostgreSQL+private-Storage cancellation race, and the local supervised worker. Those implementations remain pending reviewer reconciliation; the review file was not edited or treated as closed.
- `git push origin master` accepted the source commit `1f8f462da6d1e0378cebb19410a9a8ff616cfef9` and the report commit `4986565`; the exact remote read-back attempt failed because GitHub port 443 was unreachable. Retry remote SHA verification when connectivity returns. Continue M02/Stage04 from the remaining P0 acceptance and independent review evidence; no M02 P0, Stage04, or overall Goal completion is claimed.

### Goal continuity instruction — 2026-12-02

- Product Owner reiterated that safe changes may be committed and pushed directly to `origin/master`, and explicitly instructed Codex to continue the Goal automatically after updating its files. Updated `Docs/00_OURSPACE_CODEX_GOAL_RUN_ALL.md`: a documentation checkpoint is not a stop point; after each Build Report push, reread the complete current reviewer-owned `Docs/04_OURSPACE_REVIEW_FINDINGS.md`, reconcile it against approved BRD/Dxx/DEC and current evidence, then continue the next incomplete task without routine confirmation.
- The full review file was reread before this implementation continuation; it remains reviewer-owned and will not be edited or staged. Current media UI regression run: 33/44 passed and 11 failed across desktop/mobile, including gallery loading and album retry cases. These failures are under diagnosis; no passing claim is made. Continue with the concrete API/test cause, rerun impacted cases and required checks, then commit/push the doc instruction and the code fix in separate focused commits.
- Goal/report update commit `83b002a` (`docs: continue goal after review checkpoints`) was pushed to `origin/master` (`e07f943..83b002a`).

### M02 UI state and retry verification — 2026-12-02

- Fixed album metadata/cover success messages disappearing during the parent gallery refresh: the editor now keeps a stable identity per selected album and refreshes its detail before announcing success. Favorite changes now propagate from the viewer to the gallery; removing the last favorite is reflected when the viewer closes. The deferred React state update snapshots pending IDs before clearing its ref.
- Corrected E2E selectors to target the viewer dialog and the intended failed upload; corrected a list-route interception glob to include query strings. Local media assertions allow the measured slow fixture response to complete without changing expected data.
- Verification on the pushed source commit: `npm run build`, `npm run lint`, `npm run typecheck`, `npm test` (25 files / 95 tests), and `npm run test:requirements` (17 tests) passed. Focused desktop Playwright checks passed: album metadata + cover retry 2/2, shared metadata/permission/revocation 1/1, and upload queue/recovery 1/1. `git diff --check` passed.
- `npm audit --omit=dev --audit-level=high` could not reach `registry.npmjs.org`, so online advisory status is not re-verified from this environment. `npm ls ws --all` resolves the installed tree to `ws@8.23.1`, the patched version identified by the earlier CI screenshot.
- Source commit `a126a4c21ebec2f83059d6b48e8330fa0686affa` (`fix(media): synchronize gallery state after edits`) was pushed to `origin/master`; `git ls-remote origin refs/heads/master` confirmed the exact SHA. No `.env`, credential, real user data, reviewer findings, or Knowns-managed files were staged.
- Stage 04/M02 P0 and the overall Goal remain `IN_PROGRESS`; this focused UI fix does not close M02 or any independent review finding. Continue with the earliest unresolved M02/Goal acceptance, rereading the full current `Docs/04_OURSPACE_REVIEW_FINDINGS.md` after this Build Report push.

### Review prerequisite and continuation checkpoint — 2026-12-02

- Product Owner instructed Codex to keep executing the Goal automatically after documentation updates. Updated `Docs/00_OURSPACE_CODEX_GOAL_RUN_ALL.md` to make the full, current `Docs/04_OURSPACE_REVIEW_FINDINGS.md` read a hard prerequisite at each resumption, before each review-driven code slice, and after every documentation update/push. A report checkpoint or an earlier read does not satisfy a later reread. Documentation work is not a stopping point; resume the next incomplete P0 task in the same continuation.
- Read the complete current Findings file through its last line (593 lines). The latest review addendum records REV-0011 `VERIFIED_FIXED`; REV-0012/0013/0014 remain OPEN (HIGH), REV-0015 remains OPEN (MEDIUM), and REV-0001/0004/0005/0006/0007/0008/0010 remain pending independent review. Earlier overview/counts in that reviewer-owned document are historical snapshots; do not edit the file or treat its older counts as current implementation evidence. Reconcile each status against approved BRD/Dxx/DEC, current source, and runnable checks.
- Current stage remains STAGE 04 / M02, `IN_PROGRESS`. Next work is the earliest remaining M02 P0 acceptance after inspecting the current source and task state; verify full-library export, requested variants, effective expiry state, and bounded cleanup independently where implementation evidence exists. Keep each implementation/test and documentation checkpoint in focused commits, push to authorized `origin/master`, verify the remote SHA, then reread the entire current Findings file before continuing.

### M02 export end-to-end and build revalidation — 2026-12-02

- After pushing the Goal/Report prerequisite update, reread the current full reviewer-owned Findings file (593 lines) before further implementation work. Its latest addendum verifies REV-0011; the open items remain REV-0012/0013/0014 (HIGH), REV-0015 (MEDIUM), and pending independent assessments for REV-0001/0004/0005/0006/0007/0008/0010. The review file was not edited. Its overview counts are older snapshots; the latest addenda are the current evidence to reconcile.
- Revalidation passed on current source: `npm run lint`; `npm run typecheck`; `npm test` (25 files / 95 tests); `npm run test:requirements` (17/17); and `npm run build` (Next.js 16.4.6 production build). The build compiled and generated all 39 static pages and the media export, cancellation, artifact, and worker routes.
- `npx playwright test --config playwright.media.config.ts e2e/media-export-jobs-ui.spec.ts` passed 4/4 desktop/mobile at 390px and 1280px, including library multipart/expiry UI and selection/album variant selection. `npm run test:m02:artifact-live` passed 1 file / 3 tests using actual local PostgreSQL, private Storage, export worker and authenticated artifact HTTP, including multipart delivery and cancellation races.
- Fresh randomized PostgreSQL tests passed 3/3: 1,005-item album/unassigned library snapshot, pagination, private exclusion, multipart progress/ACL; exact selected-variant source plus artifact authorization and expiry; and bounded expired-artifact cleanup claims/retry with active/source/job retention. The first attempt could not access Docker Engine; started the repo's local DB service without resetting its volume, then reran the isolated tests successfully. No production database or storage was used.
- Knowns task `OS-XH806W` now has all three implementation acceptance criteria checked and is `in-review`, based on the worker/ACL, live artifact, library, variant, expiry and cleanup evidence above. Independent review findings remain open/pending; Stage 04/M02 P0 and the full Goal remain `IN_PROGRESS` until each approved P0 and its evidence are reconciled. Keep the reviewer-owned Findings file untouched. After this report push, read its entire current contents again and continue the next unresolved Stage 04 task automatically.

### M02 media E2E and CI build fix — 2026-12-02

- Root cause: the media Playwright global setup generated a local Storage service JWT with a 15-minute expiry, while the full 53-test matrix takes about 30 minutes. Once the test server token expired, subsequent real upload/download requests returned HTTP 503. `localStorageToken` now accepts a bounded lifetime (15 minutes by default); the isolated media test server receives a two-hour token. The gallery capture-date, membership, favorite, and upload HTTP integration tests also use timeouts sized to their measured database/runtime work.
- Verification: `npx playwright test --config playwright.media.config.ts` passed 53/53 HTTP, desktop, and mobile tests in 30.4 minutes. `npm run lint`, `npm run typecheck`, `npm test` (25 files / 95 tests), `npm run test:requirements` (17/17), and `npm run build` (39 static pages) passed. `npm audit --omit=dev --audit-level=high --offline` found 0 vulnerabilities; the installed tree resolves `ws@8.23.1`. The online audit could not reach `registry.npmjs.org` in this environment.
- Repository audit scanned 2,294 Git history blobs with no secret findings. Its three manual binary review paths are the public project reference media that the Product Owner explicitly approved. No credentials, `.env`, or real user data were included in this change.
- Commit `93cfc592e33b76e6ae3f91cbb8269868f1c275dd` (`test(m02): keep media E2E storage credentials valid`) is pushed to `origin/master`; `git ls-remote` returned the exact SHA. Only the five reviewed E2E/config files were included; Knowns-managed task state and reviewer-owned Findings were not staged.
- Current review state remains REV-0011 `VERIFIED_FIXED`; REV-0012/0013/0014 remain open HIGH and REV-0015 open MEDIUM; REV-0001/0004/0005/0006/0007/0008/0010 remain pending independent review. This verification fixes the media test/CI failure only; Stage 04/M02 P0 and the full Goal remain incomplete. Reread the full current reviewer-owned `Docs/04_OURSPACE_REVIEW_FINDINGS.md` after this report push before continuing.

### Stage 05.1 — M01 private Photobook domain and API — 2026-12-03

- Added additive migration `0175_m01_photobook_private_create.sql` for private Photobooks and stable opening Pages; server derives the owner from the live application session, creates M10 resources without grants (Private default), audits and emits an outbox event in the same transaction, and makes command retries idempotent. The authenticated API supports library listing, creation and authorized detail reads; direct runtime table access is not granted.
- Live PostgreSQL checks cover portrait/landscape, same-title independent books, atomic single opening Page, exact retry and mismatched retry, owner isolation, Viewer denial, Editor access, audit/outbox rows, blank-title rejection, and direct-table denial. Randomized DB test `MigrationIntegrationTests.test_m01_photobook_private_create_list_and_opening_page`: PASS (1/1) against local PostgreSQL. Docker Desktop and local DB required elevated access; no production services/data were used.
- Verification: focused service/HTTP Vitest 9/9; full Vitest 27 files / 104 tests; `npm run lint`; `npm run typecheck`; `npm run test:requirements` 17/17; Python compile; `npm run build` (Next.js 16.4.6, 40 static pages); staged diff whitespace and scoped secret scan passed. The online npm audit endpoint was unreachable; installed `ws` is 8.23.1, the patched version identified by the earlier CI audit failure. Do not report online audit as newly verified.
- Source commit `0f010a2d2149223d9357154b174df8f82f59586f` (`feat(m01): add private photobook creation API`) is pushed to `origin/master`; `git ls-remote` matched the exact SHA. No `.env`, credential, real user data, or reviewer-owned Findings file was changed.
- Knowns task `OS-MM79TK` is `in-review` with implementation acceptance checked. Dependent UI task `OS-RSDNDV` remains next; this is only the first M01 server slice. Stage 05/M01 P0 and the full Goal remain `IN_PROGRESS`. After pushing this report, reread the complete current reviewer-owned `Docs/04_OURSPACE_REVIEW_FINDINGS.md`, then continue the next M01 P0 task automatically.

### Stage 05.2 — M01 responsive Photobook library and create flow — 2026-12-03

- Added the authenticated responsive Photobook library, create form, and authorized detail/opening-page view. The UI uses the real M01 API, reports loading/empty/error/success states, keeps create retries idempotent, and does not expose owner or visibility overrides. Home navigation links to the library. The detail route intentionally exposes only the persisted opening Page; a page editor is a later task.
- Desktop and Pixel 7 Playwright passed 2/2 against the local PostgreSQL database and authenticated sessions. Coverage includes private default/no active grants, owner create/list/open, opening Page persistence after reload, denial of another account on both direct detail and library, and no horizontal overflow. Fresh randomized PostgreSQL migration integration passed 1/1 through migrations 0175–0176.
- The browser test found that the M01 handler's shared request limiter had no `photobook_create`/`photobook_read` policies, returning 503. Additive migration `0176_m01_photobook_runtime_budget.sql` now registers bounded budgets and explicitly grants the runtime role only the three M01 functions. No existing migration checksum was rewritten.
- Verification passed: `npm run lint`; `npm run typecheck`; `npm test` (27 files / 104 tests); `npm run test:requirements` (17/17); `npm run build` (Next.js 16.4.6, 41 generated static pages); desktop/mobile M01 Playwright (2/2); fresh randomized M01 PostgreSQL integration (1/1). The current GitHub Quality gates run is 47043910213 and was `in_progress` when recorded.
- Commit `36b5db4410f5e8c6f38ef4e34716d9caff668b4e` (`feat(m01): add private photobook library UI`) is pushed to `origin/master`; `git ls-remote` matched the exact SHA. Only the nine reviewed source, migration, and E2E/config files were in that commit. The audit script was attempted against full history but did not complete in this session; the preceding recorded full-history scan covered 2,294 blobs with no secret findings, and the approved public reference media were the only manual binary review items. No credential or real-user data file was staged.
- Knowns task `OS-RSDNDV` is `in-review` with its five implementation acceptance criteria checked. This finishes the library/create/open UI task only; M01 P0 and the full Goal remain `IN_PROGRESS` while the editor and remaining module requirements are outstanding. Reviewer-owned `Docs/04_OURSPACE_REVIEW_FINDINGS.md` was not edited. After this report push, reread the entire current Findings file, then continue with the next unresolved Stage 05 task automatically.

### M01 create-form review follow-up — 2026-12-03

- Re-read the latest reviewer checkpoint at commit `9f96479` and implemented the directly actionable M01 findings without editing the reviewer-owned Findings file: removed the unapproved 120/2,000-character browser caps (REV-0016), added accessible whitespace-only title validation and recovery when valid text is entered (REV-0019), and wired the real Photobook desktop/mobile Playwright test into the CI quality workflow after DB/runtime/Storage setup (REV-0020).
- Desktop and Pixel 7 E2E passed 2/2 on local PostgreSQL/auth sessions. The regression verifies whitespace sends no POST and is announced accessibly; valid input clears the error; a 128-character title and >2,000-character description persist without silent truncation; private owner/list/detail checks, stable opening Page, and overflow checks still pass.
- `npm run lint`, `npm run typecheck`, full `npm test` (27 files / 104 tests), `npm run test:requirements` (17/17), and `npm run build` (41 static pages) passed. Fresh randomized migration integration for 0175–0176 passed 1/1 in the prior Stage 05.2 checkpoint. The source commit is `123e3fb5bac9b27ca6dd0deeb159baeaeaca18f2` (`fix(m01): address photobook review findings`), pushed to `origin/master` with exact remote SHA verification. GitHub Quality gates run 47061264380 was `in_progress` when recorded; it now includes the dedicated M01 E2E step.
- `OS-RSDNDV` is back in `in-review`; all five slice acceptance criteria remain checked. The reviewer statuses stay untouched. REV-0018's published-reader/snapshot requirement, M01 editor and page-level ACL work, and the remaining Stage 05/P0 items are still open; no M01 P0 or Goal completion is claimed. After pushing this checkpoint, reread the complete current `Docs/04_OURSPACE_REVIEW_FINDINGS.md` and continue creating/implementing the next Stage 05 task automatically.

### Stage 05.3 — M01 immutable Published Reader foundation — 2026-12-03

- Added additive migration `0177_m01_published_reader.sql` for immutable publication snapshots, a publication pointer, inherited/private page access, confirmed idempotent owner publication, and role-aware book/page projections. Viewer and Commenter reads are limited to the published snapshot and current ACL; private pages and revoked grants are hidden. Added authenticated `POST /api/photobooks/[bookId]/publish` and an explicit owner confirmation in the Draft UI.
- Local verification passed: `npm run lint`, `npm run typecheck`, `npm test` (27 files / 105 tests), `npm run test:requirements` (17/17), Python compile checks for the modified integration/provision scripts, focused fresh PostgreSQL M01 integration (1/1), production `npm run build` (Next.js 16.4.6, 41 static pages), and dedicated desktop/mobile Photobook Playwright (2/2). The database regression covered idempotent publish, immutable snapshot rows, snapshot reads despite live edits, private page filtering, opening-page hiding, and revoked-grant denial.
- Commit `67a4567523e56daa832bc566076bef1df6ba6a49` (`feat(m01): add immutable published reader`) was pushed to `origin/master`; `git ls-remote` confirmed the exact SHA and the worktree was clean. GitHub Quality gates run `47064510546` was pending when recorded; the commit status endpoint had no checks yet.
- Local `npm run db:migrate` remains blocked before 0177 by an existing checksum mismatch in legacy M02 migration `0161_m02_media_export_requests.sql`. No historical migration was changed. The new migration was separately applied through the checksum-aware runner to the local development database, and its behavior was verified on a fresh randomized PostgreSQL database. Production services and credentials were not used.
- Known follow-up: D07's separate Editor publish permission is not implemented; publication is currently Owner-only. Editor workflows, page override management, reader navigation/page flip, and other M01 acceptance remain open. `OS-P6KX1A` stays in progress; Stage 05/M01 P0 and the full Goal remain `IN_PROGRESS`. Findings is reviewer-owned and was not edited. After pushing this report checkpoint, reread the complete current `Docs/04_OURSPACE_REVIEW_FINDINGS.md` before the next code task.

### Stage 05.3 follow-up — D07 separate Editor Publish grant — 2026-12-03

- Implemented additive migration `0178_m01_photobook_publish_grants.sql`: Editor grants default to `can_publish=false`; only the Book Owner can explicitly grant or revoke this flag for an active Editor grant. Grant mutation is confirmed, idempotent, version-fenced, audited, and serialized against Publish. The Publish function now accepts Owner or a currently active Editor with `can_publish=true`; grant revocation is checked on the next command.
- Added the authenticated, same-origin, rate-limited `POST /api/photobooks/[bookId]/publish-permission`, service validation, and runtime function allowlist. This is a real authorization command. A Book sharing/permission-management UI and Page Manager controls are still outstanding M01 work.
- Verification passed: `npm run lint`, `npm run typecheck`, `npm test` (27 files / 107 tests), `npm run test:requirements` (17/17), production `npm run build` (41 static pages), Python compile checks, `git diff --check`, changed-file credential-pattern scan, and fresh randomized PostgreSQL M01 integration (1/1). The database regression confirms Editor denial before grant, owner-only grant/revoke, Editor denial after revoke, successful Editor Publish while granted, replay idempotency, and continued Viewer snapshot filtering.
- Source commit `324c5afb50c744ab66a917b0b8562b8e710ab9eb` (`feat(m01): enforce separate editor publish grants`) was pushed to `origin/master`; `git ls-remote` matched the exact SHA and the worktree was clean at push. GitHub Quality gates run `47066997841` was pending at report time; combined status had no checks yet.
- The first local attempt exposed an invalid test fixture that tried to create simultaneous active Viewer and Editor grants for the same recipient, contrary to the existing unique-grant constraint. The fixture was corrected to revoke Editor before creating Viewer, and the final focused PostgreSQL test passed. The earlier local full migration runner remains affected by historical M02 migration 0161 checksum drift; this focused test uses a fresh randomized DB and does not alter migration history.
- Knowns task `OS-P6KX1A` remains `in-progress`; its implementation acceptance for owner-or-separately-authorized Editor Publish is now checked, but the task and Stage 05/M01 P0 stay open for remaining reader/editor workflows, permission-management UI, D08 Page Manager behavior, and current CI confirmation. Goal remains `IN_PROGRESS`. The reviewer-owned Findings file was not changed; reread it completely after this report push before the next code task.

### Stage 05.4 — M01 Simple Editor: edit opening Page text — 2026-12-03

- Added migration `0179_m01_photobook_simple_page_edit.sql`, a confirmed/idempotent command fenced by Page version, an authenticated same-origin PATCH route, and an Owner/active-Editor UI for Page title and plain text. The handler uses its existing bounded JSON-body reader; no new field-length cap is imposed. The update keeps other JSON elements and IDs intact, records audit/outbox events, rejects stale or unauthorized writes, and keeps the immutable Published projection for Viewers/Commenters while editors create a Draft revision.
- Expanded unit/HTTP coverage, the fresh PostgreSQL regression, and the desktop/mobile Photobook E2E scenario. The fresh PostgreSQL M01 migration regression passed, including Owner/Editor success, Viewer/revoked Editor denial, stale-write rejection, idempotent replay, preservation of unsupported elements, and unchanged Reader snapshot after later Draft edits.
- Local verification passed: `npm run lint`, `npm run typecheck`, `npm test` (27 files / 109 tests), `npm run test:requirements` (17/17), Python compile checks, `git diff --check` on source, and `npm run build` (41 static pages). `npm ls ws` reports `ws@8.23.1`, beyond the vulnerable range in the earlier screenshot. Online `npm audit` could not reach `registry.npmjs.org`; the full repository-history audit did not complete in this run.
- Local desktop/mobile E2E could not be started because the existing local database refuses migration at `0161_m02_media_export_requests.sql` due to an already-recorded checksum mismatch. I left that database and history unchanged. The E2E test is committed for clean-runner CI verification. No real credentials or user data were used.
- Source commit `4c29bd8e3bdd8b046962f468c6ef331327e8b2db` (`feat(m01): add simple page text editor`) was pushed to `origin/master`; GitHub recorded the same head SHA and started Quality gates run `47070944339` (in progress at report time). No `.env`, API key, password, token, personal user data, or reviewer-owned Findings file was added or edited.
- Knowns task `OS-DCZABP` remains `in-progress`; server/database criteria are checked, while responsive E2E confirmation is still open. M01 P0 and Goal STAGE 00–15 remain incomplete. Reread the complete current reviewer-owned `Docs/04_OURSPACE_REVIEW_FINDINGS.md` after pushing this report, then continue the next Stage 05 task automatically.

### Stage 05.4 policy correction — 2026-12-03

- Rereading REV-0016 showed that unapproved client-side field-length limits must not be introduced. Removed the newly drafted 120/10,000-character caps from UI, service, and database validation; whitespace-only Page titles still fail, while the existing total JSON request-size guard remains. No approved BRD decision was changed.
- Reverification after the correction passed: `npm run lint`, `npm run typecheck`, `npm test` (27 files / 109 tests), fresh randomized PostgreSQL M01 integration (1/1), and production `npm run build` (41 static pages). The desktop/mobile E2E is authored but local execution remains blocked by the existing database's recorded `0161_m02_media_export_requests.sql` checksum mismatch; the existing CI workflow invokes the dedicated photobook suite on a clean runner.
- Correction commit `b57538bd9448ea331aa8944043dbcf948aac42a9` (`fix(m01): avoid unapproved page text limits`) is pushed to `origin/master`. GitHub Quality gates run `47071592448` was pending at report time. This correction supersedes the earlier draft wording above about field bounds. M01 P0 and the overall Goal remain incomplete; Findings is unchanged and must be read in full again after this report push.

### Stage 05.5 — M01 Create field policy and validation regression — 2026-12-03

- Review of current master against REV-0016/REV-0019 found the Create UI already had no `maxLength` attributes and did render accessible whitespace-title feedback; the two-account E2E already checks no POST for whitespace, valid recovery, and exact persistence of a title longer than 120 characters and description longer than 2,000 characters. Added explicit browser assertions that both DOM `maxLength` values are `-1`, preventing the unapproved cap from returning unnoticed.
- First CI attempt `47070944339` exposed a PostgreSQL fixture typing error in the new Simple Editor E2E (untyped `$2` inside `jsonb_build_object`); both desktop/mobile stopped before the editor assertions. Added explicit `$2::text` in `e2e/photobook-ui.spec.ts` in commit `655c2c4a06bc0ab5b2b17cbf495ed0db603413c6` (`fix(m01): type photobook editor test fixture`).
- Final GitHub Quality gates run `47072652438` completed successfully. It passed lint, typecheck, Vitest (27 files / 109 tests), requirements (17/17), full repository audit, `npm audit --omit=dev --audit-level=high`, production build (41 static pages), default Playwright, full PostgreSQL integration, the dedicated Photobook desktop/mobile E2E (2/2), database tests, and auth tests. This run also executes the Simple Editor save/reload, unsupported-element preservation, Draft-after-Publish and immutable Reader snapshot coverage.
- Knowns tasks `OS-DCZABP` (Simple Editor) and `OS-D5C7NP` (Create field policy/validation regression) are `in-review` with their task criteria checked. Their task-state update was pushed in `7d4f75b`. Reviewer-owned `Docs/04_OURSPACE_REVIEW_FINDINGS.md` was not changed; its open statuses remain the independent reviewer's responsibility. Stage 05/M01 P0 and the overall STAGE 00–15 Goal remain incomplete. After pushing this report, reread Findings in full and continue the next Stage 05 task automatically.

### Stage 05.6 — M01 Page privacy override command — 2026-12-03

- Added additive migration `0180_m01_photobook_page_access_override.sql` and authenticated `PATCH /api/photobooks/{bookId}/pages/{pageId}/access`. Only the Book Owner may set a Page to `inherited` or `private`; the command confirms intent, fences on Page version, serializes against same-actor command retries, rejects mismatched replay/stale versions, increments Page/Book/resource versions, changes an already-published Book back to Draft, and writes one audit and outbox event. It grants runtime execution only to the named function and provisions it in the local runtime allowlist.
- Existing M01 Draft and Published Reader SQL already checks current Page ACL and filters private Pages and their opening-page projection. The fresh PostgreSQL regression now drives the new command rather than directly updating `access_mode`, confirms Editor/Viewer denial, retry/conflicting replay behavior, stale-version rejection, audit/outbox idempotency, Published Page filtering and inheritance restoration. Responsive Page Manager UI and its browser regression are a separate follow-up task.
- Local verification passed: focused HTTP/service tests (2 files / 16 tests); full Vitest (27 files / 111 tests); `npm run lint`; `npm run typecheck`; requirements tests (17/17); Python compilation; production build (41 static pages); and fresh PostgreSQL M01 integration (1/1) after the final migration lock-order/version update. `git diff --check` found no source whitespace errors; it reports one trailing blank line in the generated Knowns task file. No credentials, `.env`, or user data were added. The full-history heuristic scan was started but stopped after confirming it would process 6,009 objects serially; the previous successful full-history/CI audit is run `47072652438`, and the new commit's audit is pending CI.
- Source commit `2bbdd8da21322ef780fd1d6f4224c04aa44535f1` (`feat(m01): add page privacy override command`) was pushed directly to `origin/master`. Follow-up formatting-only commit `6f11c189c8c4e061978fe05e81619a8361acd240` was also pushed after lint, typecheck and the focused HTTP/service tests passed again. GitHub confirmed the exact style commit and created Quality gates run `47078063104` (pending); source commit run `47077567131` was pending at its checkpoint. The local `git ls-remote` verification request could not connect to GitHub, so remote verification uses the GitHub commit/run records. Knowns task `OS-7YZ1H7` remains in progress until current CI gates finish; Stage 05/M01 P0 and the overall Goal remain incomplete. Reviewer-owned `Docs/04_OURSPACE_REVIEW_FINDINGS.md` was not changed; reread its entire current contents after pushing this report before beginning the next task.

### Stage 05.7 — M01 responsive Page privacy manager — 2026-12-03

- Added additive migration `0181_m01_photobook_page_manager_state.sql` and a restricted runtime function that returns per-Page access mode and management capability only for the authenticated Book Owner. M01 detail now includes this authoritative state; the responsive Page Manager is rendered only for owners and calls the existing confirmed, version-fenced Page ACL command with a fresh command ID, then reloads the Book after success.
- Desktop/mobile E2E now checks Owner controls and both mode transitions, Editor and Viewer control absence, and accessible 409 stale-version, 403 forbidden, and network-failure feedback while retaining the authoritative Page state. The test fixture uses append-only role grants and revocations, respecting the database's immutable grant binding.
- Local verification passed: `npm run lint`; `npm run typecheck`; `npm test` (27 files / 111 tests); `npm run test:requirements` (17/17); Python compilation for integration/provisioning scripts; `npm run build` (Next.js 16.4.6, 41 generated static pages); desktop/mobile Photobook Playwright (2/2); and `git diff --check`. The initial Editor fixture attempt tried to mutate an immutable grant role; the test was corrected to revoke and insert grants, and the final desktop/mobile run passed.
- Source commit `c5585e2305acd69e37e766517cec7359a772cc0e` (`feat(m01): add responsive page privacy manager`) is pushed to `origin/master`; `git ls-remote` matched the exact SHA. The commit contains the migration, owner-scoped projection, responsive UI, focused SQL/service/E2E coverage, and Knowns task state. No `.env`, credential, token, real user data, or reviewer-owned Findings file was staged. The local full-history audit was still running at checkpoint; the new GitHub Quality gates run `47082127904` is also in progress and includes repository/security gates.
- Knowns task `OS-MM6X8M` remains `in-progress`: the first three acceptance criteria are checked; its final CI criterion awaits run `47082127904`. This completes only the responsive Page privacy manager task. Stage 05/M01 P0 and the overall STAGE 00–15 Goal remain incomplete. After this report update, reread all of the current reviewer-owned `Docs/04_OURSPACE_REVIEW_FINDINGS.md` before starting the next task; do not edit that file.

### Stage 05.8.1 — M01 add and duplicate Pages — 2026-12-03

- Added migration `0182_m01_photobook_page_create_duplicate.sql` with authenticated Owner/active Editor commands to add a blank Page or duplicate a currently readable Page. Book locking serializes dense order allocation while allowing independent adds with an older Book version; duplicate checks the source Page version, generates a fresh Page ID and element IDs, preserves the source Page access override/content, and copies no grants. Both paths record command receipts, audit events, and outbox events. Runtime grants are restricted to the new function.
- Added same-origin authenticated/rate-limited `POST /api/photobooks/{bookId}/pages`, service validation, and responsive Page Manager controls. The UI adds blank Pages and duplicates individual Pages, retains an idempotency key across ambiguous network/5xx outcomes, and reloads persisted state after success. Unit/API and PostgreSQL integration regressions cover command validation, Editor authorization, retries, independent concurrent adds, duplicate privacy/ACL behavior, element identity, and stale source versions. Desktop/mobile E2E verifies persisted add/duplicate behavior and fresh Page/element IDs.
- Verification passed: `npm run lint`; `npm run typecheck`; `npm test` (27 files / 113 tests); `npm run test:requirements` (17/17); `npm run build` (Next.js 16.4.6, 41 generated static pages); Photobook desktop/mobile Playwright (2/2); and `git diff --check` for source changes. The first E2E pass exposed brittle response-body and duplicate-label selectors; tests now query generated IDs from the fixture database and scope labels to their manager/Page, and the final 2/2 run passed. The fresh randomized PostgreSQL integration could not run locally because Docker Engine returned Windows access denied; GitHub run `47122082368` is in progress and is the pending clean-runner verification.
- Source commit `93755782b54dcf838da9e224f153046e7412e27f` (`feat(m01): add and duplicate photobook pages`) is pushed to `origin/master`; GitHub's remote ref returned the exact SHA. No `.env`, API key, password, token, real user data, or reviewer-owned Findings file was staged. The local full-history audit is still running; the source commit's GitHub Quality gates run `47122082368` includes the repository audit. Knowns task `OS-DWTFV8` remains `in-progress` pending fresh PostgreSQL/CI evidence. Stage 05/M01 P0 and the overall STAGE 00–15 Goal remain incomplete. Reread the entire current reviewer-owned `Docs/04_OURSPACE_REVIEW_FINDINGS.md` after pushing this report, then continue the next Stage 05 task automatically.

### Stage 05.8.1 verification follow-up — 2026-12-03

- Correction to the preceding checkpoint: the first local PostgreSQL attempt was blocked by Docker's Windows access control, but the same fresh randomized integration test was then run with approved elevated local access and passed 1/1. No existing database was repurposed for the disposable integration test.
- GitHub Quality gates run `47122082368` for source commit `93755782b54dcf838da9e224f153046e7412e27f` completed successfully. Its verify job passed lint, typecheck, Vitest, requirements, full-history repository audit, production npm audit, build, default E2E, migrations, full PostgreSQL integration, runtime/Storage, Photobook desktop/mobile E2E, and auth tests. Knowns task `OS-DWTFV8` is now `done`; parent Page Manager task remains open because delete/reorder/recovery and realtime work remain. The successful run verifies only this add/duplicate slice, not full M01 P0.

### REV-0017 — M02 failed library-part cleanup — 2026-12-03

- Added migration `0183_m02_failed_library_part_cleanup.sql`: each claimed export stores its last lease token; a matching worker may terminalize a rejected library-part job and durably queue the exact uploaded object only when no part checkpoint or artifact references it. Retry after a lost checkpoint response preserves a committed object; stale leases cannot queue cleanup. The cleanup runner claims candidates with a short lease, deletes only from the private `media-exports` bucket, confirms successful deletion, and releases failed deletions for retry.
- The worker regression covers authorization rejection after upload, durable queueing, and a lost-response retry that confirms the committed checkpoint without queueing/deleting its object. Python cleanup tests cover success, Storage failure/release, and bounded batches. Fresh randomized PostgreSQL integration passed 1/1: it revoked an authorized shared media download grant after claim, observed the library checkpoint reject the part, verified failed-job/orphan queue state and cleanup receipts, confirmed an already committed artifact cannot be queued, and preserved cancellation cleanup behavior. Local gates passed: lint, typecheck, Vitest 27 files / 115 tests, requirements 18/18, production build (41 static pages), Python compilation, and source `git diff --check`.
- Source commit `dd4c86d1b50fddc14ac36b07fd67f0c2b14cda92` (`fix(m02): queue failed library export parts for cleanup`) is pushed to `origin/master`; GitHub's remote ref matched the exact SHA. No credential, `.env`, user data, or reviewer-owned Findings file was staged. Quality gates run `47124742158` is pending. Knowns task `OS-90CAT6` remains `in-review` pending that CI result. The worker cleanup queue has a local operator runner; no production schedule or service was deployed. Findings remains reviewer-owned and unchanged; reread its full current contents after this report push before beginning the next task.

### Stage 05.8.2 — M01 reversible Page deletion and restore — 2026-12-03

- Added migration `0184_m01_photobook_page_recovery.sql`, authenticated/rate-limited DELETE and restore APIs, runtime grants, and a responsive recovery list. Owner and active Book Editors can delete inherited Pages; editing a private Page requires its direct Editor grant. Delete confirms intent, fences the Book/Page versions, hides the Page from current readers, compacts active ordering without changing remaining Page IDs, and stores the original stable ID/order/content/privacy for restore. The final active Page cannot be deleted. Restore checks current authorization and versions, restores the same Page ID/content/privacy, and writes idempotent command receipt, audit and outbox records. M02 source media remains independent and untouched.
- Regression coverage passed: targeted fresh PostgreSQL M01 integration (1/1) covers Owner and Editor delete/restore, denied Editor access to a private Page, stale version rejection, idempotent retries, reader filtering, content/access/order preservation, and final-Page protection; desktop/mobile Photobook E2E passed 2/2. `npm run lint`, `npm run typecheck`, `npm test` (27 files / 117 tests), `npm run test:requirements` (18/18), and `npm run build` (Next.js 16.4.6, 41 generated pages) passed. Full `npm run test:db` completed successfully with 73/73 integration tests in 677.167 seconds. A first E2E run exposed that the new route had replaced the existing PATCH method; PATCH was restored, then the rebuilt desktop/mobile test passed.
- Source commit `67cc615d711f95201bab2d73d8d02d78e07729ef` (`feat(m01): add recoverable photobook page deletion`) was pushed to `origin/master`. The source commit contains the migration, API/service/UI implementation, runtime allowlist and related tests. No `.env`, API key, password, token, real user data or unrelated Knowns task was staged. GitHub Quality gates run `47132308267` is in progress; the parent Stage 05.8 task and Goal remain incomplete. Reviewer-owned `Docs/04_OURSPACE_REVIEW_FINDINGS.md` remains unchanged; reread its complete current contents after this report checkpoint before the next code task.

### Source folder and import readability refactor — 2026-12-04

- Renamed numbered implementation directories to business-oriented names: `src/modules/m01/photobook` → `src/modules/photobooks`, `src/modules/m02` → `src/modules/media-library` (with `album` renamed to `albums`), and `src/modules/m10` → `src/modules/account-platform`. These names are mapped to the approved M01/M02/M10 business areas in `Docs/05_OURSPACE_CODE_RULES.md`; database schema and migration identifiers remain unchanged.
- Replaced deep relative imports from App Router handlers to `src/server` with the existing `@/server/...` alias, and updated module imports to `@/modules/...`. The existing `@/*` mapping in `tsconfig.json` is unchanged.
- Added `.editorconfig`, `.prettierrc.json`, and VS Code format-on-save settings; documented formatting, naming, import, and module-boundary rules. The rule document maps descriptive folders for all approved modules M01–M10, including modules not implemented yet. Updated the goal and repository agent entrypoints to link the rule document.
- Verification: `npm run lint`, `npm run typecheck`, and `git diff --check` passed. Source scans found no remaining `src/modules/m01`, `m02`, or `m10` imports and no three-or-more-level relative imports under `src/app` or `src/modules`. No test suites were run for this refactor. Existing uncommitted work was preserved and moved with the M01 service files.

### API route directory naming refactor — 2026-12-04

- Replaced the nine generic App Router folders named `[action]` with 62 static action folders across `auth`, `backup`, `export`, `notifications`, `pairing`, `profile`, `permissions`, `spaces`, and `trash`. Each static route delegates to the prior domain handler in its private `_handlers/route.ts` folder, preserving existing action URL paths and HTTP behavior.
- Kept resource parameters such as `[mediaId]`, `[bookId]`, `[pageId]`, `[jobId]`, and `[variantId]`; they represent values supplied by the URL and are required to preserve current REST endpoints. Documented this distinction in `Docs/05_OURSPACE_CODE_RULES.md` and the Goal file.
- Verification: `npm run lint` passed; `npm run typecheck` passed after removing the stale generated `.next/dev/types/validator.ts` file that referenced the previous `[action]` route tree. Route inventory confirmed all 62 declared static action routes exist, all nine private handlers exist, and no `[action]` folder remains. `git diff --check` passed (Git emitted only its usual LF-to-CRLF working-copy notices). No test suites were run for this structural refactor. Prettier CLI is not installed locally; the `npx prettier --check` attempt was stopped because `npx` waited for network package resolution.
- Commit `dbaf690d7b6dfdf481f9c614dd403000739a2d34` (`refactor: clarify module and API structure`) includes all 197 staged workspace paths, including the module/API refactors, code rules, and related configuration/docs. It was pushed to `origin/master`; `git ls-remote` and local HEAD both verified the same SHA. Working tree was clean after the push.

### Stage 05.8.3 — M01 Page reorder and Page Manager completion — 2026-12-04

- Added migration `0185_m01_photobook_page_reorder.sql` and authenticated, same-origin reorder API. Owners can reorder the full Page list; Editors can reorder only Pages allowed by current Page/Book ACL, without moving hidden private Pages. Reorder keeps stable Page IDs, content, privacy modes, and a dense active order; it is idempotent, version-fenced, audited, and does not mutate Published snapshots.
- Added keyboard-accessible Move Up/Down controls for desktop and mobile. Page privacy controls are Owner-only; Editor controls are limited to readable/manageable Pages. Expanded the migration/API/service and browser regressions, including private Page filtering and Editor denials. Existing add/duplicate/delete/restore paths and their regressions complete the Page Manager slice.
- Verification passed on this tree: `npm test` (27 files / 119 tests), `npm run lint`, `npm run typecheck`, `npm run test:requirements` (18/18), Python compile checks, `npm run build` (Next.js 16.4.6, 103 generated pages), fresh PostgreSQL M01 integration (1/1), and Photobook desktop/mobile Playwright (2/2). The E2E run used a disposable, freshly migrated database. Changed-file credential scan and `git diff --check` found no issues.
- Source commit `d8da504` (`feat(m01): reorder photobook pages`) contains 11 task files. Source and Build Report commits were pushed to `origin/master`; the verified remote SHA was `82077c33663010c3b18ba75711e2da7f30ce5c90`. No `.env`, credentials, user data, binary assets, or reviewer-owned Findings file were included.
- The pre-existing local `ourspace` database still has the documented historical migration 0161 checksum mismatch; it was left unchanged. Fresh randomized integration and the isolated E2E database both passed. This closes the add/duplicate/delete/restore/reorder Page Manager task; it does not complete M01 P0 or the STAGE 00–15 Goal. After push verification, reread the entire current reviewer-owned `Docs/04_OURSPACE_REVIEW_FINDINGS.md` and continue the next unresolved Goal task.

### Stage 05.9 — M01 durable realtime collaboration architecture POC — 2026-12-04

- Added local-only migration `0186_m01_collaboration_yjs_poc.sql`, an independently hosted Hocuspocus WebSocket service, and a real two-provider Yjs probe. Hocuspocus v3.4.4 is pinned because this workspace runs Node 20.20.2; Hocuspocus v4 requires Node 22. The service rechecks current Book/Page Editor authorization before every client frame, including sync/presence, rejects Viewer/Commenter/unshared sessions before loading Draft bytes, and denies writes to Published Books. It parses only Yjs SyncStep2/Update payloads, stores binary updates durably in PostgreSQL with command receipt/audit/outbox in one transaction, then acknowledges before Hocuspocus applies/broadcasts the update. A server restart reloads committed updates from PostgreSQL.
- Focused fresh PostgreSQL integration passed 1/1 with two independent Editor clients plus Viewer, Commenter, and unshared active account fixtures. Concurrent text, independent object-map and page-order operations converged; two durable updates survived server restart; revoke closed the active writer before another update committed; Published Book was read-only. Measured localhost propagation was 32.11 ms. The test database is random, synthetic, and removed by the fixture.
- Quality gates passed on this change: `npm run lint`, `npm run typecheck`, `npm test` (27 files / 119 tests), `npm run test:requirements` (18/18), `npm run build` (Next.js 16.4.6, 103 generated pages), focused PostgreSQL/WebSocket integration (1/1), Python compilation, Node syntax checks, `git diff --check`, and changed-file credential scan. `npm audit --omit=dev --audit-level=high` could not reach the public npm audit endpoint in this run; no audit result is claimed for the network-blocked check.
- Source commit `68f07e0857729dc36eb4a308bd781304817de7fc` (`feat(m01): add durable realtime collaboration POC`) is pushed to `origin/master`; `git ls-remote` confirmed the remote SHA exactly matches local HEAD. The changed-file scan passed. No `.env`, credentials, real user data, production service, browser/mobile editor, or deployment was added. Offline editing, actor-scoped undo, real canvas operations, and mobile/browser behavior remain unproven; this checkpoint does not complete M01 realtime P0, Stage 05, or the full Goal. REV-0018 remains reviewer-marked OPEN despite existing role-aware snapshot code and still needs independent reproduction; REV-0019 and REV-0020 remain open. Reviewer-owned Findings is unchanged.
- Knowns task `OS-8NENJ1` is `in-review` with its five local-POC acceptance criteria checked. Continue into the next Stage 05 implementation slice after rereading the full current reviewer Findings; do not treat this architecture POC as the user-facing realtime editor.

### Stage 05.3 — M01 Published Reader Commenter regression — 2026-12-04

- Extended `MigrationIntegrationTests.test_m01_photobook_private_create_list_and_opening_page` with a separately published synthetic Book, Commenter grant, Published list/detail assertions, and post-revocation denial for both list and detail. This verifies Commenter receives a Published snapshot and no accessible result after current authorization is revoked.
- Verification passed: focused fresh PostgreSQL integration test (1/1, 40.135s), `npm run lint`, `npm run typecheck`, `python -m py_compile scripts/integration_db.py`, and `git diff --check`. The test fixture uses a randomized disposable database. No credentials, `.env`, real user data, or Findings edits were included.
- Source/task commit `bf9b323` (`test(m01): cover published commenter access`) was pushed to `origin/master`. This is additional regression evidence for the Published Reader; REV-0018 remains reviewer-marked OPEN, and Stage 05/M01 P0 and the overall Goal remain incomplete.

### Stage 05.10 — Independent Photobook validation and privacy E2E verification — 2026-12-04

- Re-read current reviewer Findings REV-0019 and REV-0020. Current UI source now has an aria-linked error for whitespace-only titles and no unapproved title/description `maxLength`; `e2e/photobook-ui.spec.ts` covers zero POSTs for whitespace, clearing the error on valid input, long text persistence, private-library denial, and responsive behavior. `.github/workflows/quality.yml` invokes the Photobook desktop/mobile config after database migration, seeding, runtime grants, and local Storage setup.
- Independent local verification passed on a fresh randomized disposable DB with the full migrations, seed, and runtime allowlist: Playwright desktop and Pixel 7 projects 2/2 (8.1s). The test database was removed after the run. No product source, production environment, credential, or reviewer-owned Findings file was changed.
- The pre-existing local `ourspace` DB remains behind the current schema and `npm run db:migrate` rejects its known legacy migration checksum drift; its failed browser attempt was not treated as product evidence. The disposable DB established the current migration path without touching or rewriting that history.
- This locally reproduces the UI criteria for REV-0019 and confirms the configured CI step for REV-0020, but REV-0020 still requires a successful GitHub run visibly executing both browser projects and a deliberate-failure check. Reviewer statuses remain untouched; neither finding nor M01 P0 is claimed closed.

### Stage 05.11.1 — M01 scoped realtime collaboration credentials — 2026-12-04

- Added additive migration `0187_m01_photobook_collaboration_tickets.sql` with short-lived hashed tickets scoped to one Book and Page. Issuance requires current write ACL; resolution rechecks the original session and current Book/Page read/write ACL. The raw ticket is not stored, and the raw session token is rejected by the WebSocket service. Updated the local runtime allowlist and two-provider regression.
- Verification passed: fresh randomized PostgreSQL + two-provider WebSocket integration (1/1); Yjs convergence, durable replay after server restart, Viewer/Commenter/unshared denial, ticket scope denial, raw session token denial, and revoke-before-next-write. Observed local propagation was 40.13 ms. Also passed `npm run lint`, `npm run typecheck`, Node syntax checks, Python compilation and source `git diff --check`.
- Source/task commit `96b3afab18e61edeb1ef544081afdba9d4774056` (`feat(m01): issue scoped collaboration tickets`) was pushed to `origin/master`; `git ls-remote` matched. No `.env`, account credentials, real user content, production service, or deployment changes were included.
- Remaining: authenticated browser API issuance, canonical Page content materialization, user-facing realtime text controls, presence/status UI and desktop/mobile two-account E2E. This is credential groundwork only; it does not complete the M01 editor, realtime P0, Stage 05 or the full Goal.

### Stage 05.11.2 — M01 authenticated collaboration ticket endpoint — 2026-12-04

- Added POST `/api/photobooks/{bookId}/pages/{pageId}/collaboration`. The App Router route uses the authenticated Photobook handler; same-origin write authorization and the existing `photobook_edit` rate budget run before ticket issuance. Response is `no-store`; only a random ten-minute Book/Page-scoped capability is returned, while the DB stores its hash and session binding.
- Verification passed: Photobook service/HTTP Vitest (2 files / 24 tests), `npm run lint`, `npm run typecheck`, `git diff --check`, plus the preceding focused fresh PostgreSQL/WebSocket ticket authorization regression (1/1). The route itself is credential issuance only and is not connected to the browser yet.
- Source/task commit `37af4be9abb3e20e4d703b3f92879d826ff5ff97` (`feat(m01): issue authenticated collaboration tickets`) was pushed to `origin/master`; remote SHA matched. No credentials, `.env`, real account content or production deployment were added.
- Remaining: WebSocket runtime start/configuration, provider integration, Yjs seeding and canonical Page materialization, durable save/presence UI, and two-account browser regression. M01 realtime P0 and Stage 05 remain open.

### Stage 05.11.3 — M01 canonical collaboration Page storage — 2026-12-04

- Added additive migration `0188_m01_collaboration_page_materialization.sql` with an ACL-checked lazy baseline for the Draft Page title and first text element, plus a transactional update function that stores the Yjs update and materializes title/text into the canonical `m01.pages` record while preserving other elements. The database test successfully applied the migration and the existing two-provider PostgreSQL/WebSocket regression passed 1/1, including convergence, restart replay and post-revocation denial (37.63 ms observed propagation). `git diff --cached --check` passed; the migration contains no credentials or user data.
- Commit `5b12fba521b5160d7101fded7a1db96b3e9679f8` (`feat(m01): add canonical collaboration page storage`) was pushed to `origin/master`; `git ls-remote` confirmed the exact remote SHA. The regression applied the migration but did not yet call the new baseline/materialization functions; dedicated function assertions and server integration remain open.
- M01 realtime remains incomplete: seed/load the Yjs document from this baseline, route durable WebSocket updates through the transactional materializer, connect the authenticated browser provider, and add presence/status plus desktop/mobile two-account E2E. Stage 05 and the full STAGE 00–15 Goal remain in progress. Reviewer-owned `Docs/04_OURSPACE_REVIEW_FINDINGS.md` was not edited.

### Stage 05.11.4 — M01 realtime canonical Page materialization — 2026-12-04

- The collaboration server now seeds a stable Yjs baseline from the persisted Draft Page title and first text element. Each accepted update runs in a DB transaction that loads the current baseline and durable updates, applies the incoming Yjs update, materializes title/body into canonical `m01.pages`, and commits before acknowledging/broadcasting. The update preserves unrelated Page JSON elements. Runtime provisioning now allows the two scoped materialization functions.
- Expanded the real two-provider PostgreSQL/WebSocket regression with an existing body and sticker. It verified concurrent title/body convergence, the canonical Page row, unrelated-element preservation, two durable update records, restart rehydration, Viewer/Commenter/unshared denial, and revoke-before-next-write. Fresh randomized DB regression passed 1/1 (92.8 ms observed propagation). Also passed `npm run lint`, `npm run typecheck`, `npm test` (27 files / 121 tests), `npm run test:requirements` (18/18), Python compilation, Node syntax checks, `git diff --check`, and `npm run build` (103 generated pages).
- Source commit `a0cf738c85a4c015d8ee2bf7d53c4eaa2f56a709` (`feat(m01): materialize realtime page edits`) was pushed to `origin/master`; `git ls-remote` confirmed the exact remote SHA and the working tree was clean. The migrations were tested only on disposable local PostgreSQL; no production environment or credentials were used.
- This remains server/database groundwork: the browser does not yet connect to the authenticated ticket endpoint, and presence/status controls plus desktop/mobile two-account E2E are outstanding. Knowns task `OS-DYJP9S` stays `in-progress` with all five ACs unchecked. M01 realtime P0, Stage 05, and the full STAGE 00–15 Goal remain incomplete. Reread current reviewer findings after this report push before the next code task; Findings itself remains reviewer-owned and unchanged.

### Stage 05.11.5 — M01 browser realtime editor — 2026-12-04

- Connected the Draft Page title/text UI to the authenticated short-lived collaboration ticket and Hocuspocus/Yjs provider; added presence, connection/save/error status, and kept the published owner/editor draft-save path separate. The detail UI refreshes from canonical Page storage after the durable server acknowledgement. The server rechecks session and Page ACL on every collaboration frame, writes/materializes before acknowledgement, and preserves unrelated Page elements.
- Browser investigation found a concrete lifecycle bug: when an external `websocketProvider` is passed to `HocuspocusProvider`, this library version does not attach it automatically. Added `provider.attach()` after listener setup; that was the reason the browser remained at “Đang kết nối” despite the ticket endpoint being available.
- Verification after the fix passed: `npm run lint`, `npm run typecheck`, `npm test` (27 files / 121 tests), `npm run test:requirements` (18/18), and production `npm run build` (103 pages). `git diff --check` and changed-source credential-pattern scan passed. `npm audit --omit=dev --audit-level=high` could not reach `registry.npmjs.org`; the checked manifest and lockfile contain `ws@8.23.1`, beyond the vulnerable range shown in the earlier CI screenshot. The full Git history heuristic audit is still running over 6,769 objects and has not produced a result yet.
- Desktop/mobile browser E2E did not pass after the provider fix because the local PostgreSQL server was unavailable at `127.0.0.1:55432`. `npm run db:start` could not start the repo DB because the Docker Desktop Linux engine pipe is absent. The earlier browser run with a live disposable DB did reproduce the “Đang kết nối” bug; this post-fix browser behavior remains unverified until PostgreSQL is available. No production database or real user data was used.
- Source commit `e0195f6f32d362dabba5d760c9121aa1a6571836` (`feat(m01): connect realtime photobook editor`) was pushed to `origin/master`; `git ls-remote` matched exactly. The working tree was clean at source push. Build Report is being checkpointed separately after the source push.
- Knowns task `OS-DYJP9S` remains `in-progress` and all five acceptance criteria remain unchecked until the post-fix two-session desktop/mobile regression succeeds. M01 realtime P0, Stage 05 and overall STAGE 00–15 remain incomplete. Findings remains reviewer-owned and unchanged; reread the complete current `Docs/04_OURSPACE_REVIEW_FINDINGS.md` after pushing this report and before the next source task.

### Stage 05.11.6 — realtime CI follow-up — 2026-12-04

- CI run `47287360480` confirmed that lint, typecheck, unit tests, requirements, repository history audit, production npm audit and build all passed, but PostgreSQL integration exposed an M01 realtime authorization regression: the server read `sessionHash` from ACL results that do not return that field. Commit `acf13f6cf573214d98d006b582a67152a0f35823` preserves the authenticated session hash from Hocuspocus context for ACL checks. Follow-up run `47288543870` passed PostgreSQL/WebSocket integration and exposed only a browser-test type assertion (`pg` returns `version` as a string); commit `b813690bcc5d9ac452b1d42a75051918a0c3c8ee` converts that value before comparison.
- In CI run `47290330129` for `b813690bcc5d9ac452b1d42a75051918a0c3c8ee`, lint, typecheck, Vitest, requirements, full-history repository audit, `npm audit --omit=dev --audit-level=high`, production build, default E2E, migrations, full PostgreSQL/WebSocket integration, runtime/Storage checks, Photobook desktop/mobile privacy and responsive E2E, database, and auth environment checks have passed. The final `npm run test:auth` step is still running at this report checkpoint; the full workflow conclusion remains pending.
- Photobook desktop/mobile E2E now passes after the assertion fix, including the realtime browser checks. Local post-fix browser execution remains unavailable because this workstation has no Docker Desktop Linux engine; CI supplies the fresh disposable PostgreSQL and Storage services. The earlier screenshot's vulnerable `ws` audit is resolved by the locked `ws@8.23.1`, and CI's production audit passes.
- All implementation and report changes are pushed to `origin/master` through `b813690bcc5d9ac452b1d42a75051918a0c3c8ee`; this report checkpoint and Knowns-generated task notes are being committed separately. No `.env`, secrets, real user data, or reviewer-owned Findings file is included. Knowns task `OS-DYJP9S` remains in progress with its acceptance criteria unchecked until the complete CI run is green and remaining realtime criteria are explicitly verified. M01 realtime P0, Stage 05 and the overall STAGE 00–15 Goal remain incomplete.

### Stage 05.11.7 — complete realtime CI verification — 2026-12-04

- GitHub Actions quality run `47290330129` for source commit `b813690bcc5d9ac452b1d42a75051918a0c3c8ee` completed `success`. Every verify step passed: lint, typecheck, Vitest, requirements, repository history audit, production `npm audit --omit=dev --audit-level=high`, production build, default E2E, migrations, full PostgreSQL/WebSocket integration, runtime/Storage, Photobook privacy and responsive desktop/mobile E2E, database tests, auth environment, auth, and auth HTTP. The earlier vulnerable `ws` audit is therefore cleared in CI; Photobook realtime browser assertions passed after fixing the PostgreSQL string-version assertion.
- This CI run verifies the currently implemented realtime/browser slice, including authenticated connection, two-session sync, durable canonical Page title/body, presence, revoke denial, and desktop/mobile privacy/responsive flows. The M01 task acceptance criteria remain unchecked pending review against every criterion and any uncovered reconnection/status cases; this CI pass does not claim complete M01 P0 or Goal completion.
- Report commit `eb5010f870829d19390efb557e0e55663989b8c7` is pushed to `origin/master`, and the remote ref matched. The CI source commit `b813690bcc5d9ac452b1d42a75051918a0c3c8ee` is its ancestor. The remaining generated Knowns task-state updates are being pushed as a separate documentation/state commit. Reviewer-owned `Docs/04_OURSPACE_REVIEW_FINDINGS.md` was reread in full after the preceding report push and remains unchanged.

### Stage 05.11.8 — realtime reconnect regression — 2026-12-04

- Added a browser regression that forwards the Owner's real collaboration WebSocket to the live CI server, closes the established socket with a network-interruption code, asserts the accessible offline/reconnecting state, then waits for the same editor to reconnect and return to `saved` before further edits. The existing test continues with two-session convergence, durability, and revoke denial on both desktop and mobile projects.
- Source commit `10269a10bf24b850861247fcf34298a7f531838f` (`test(m01): verify realtime reconnect after socket loss`) is pushed to `origin/master`; remote SHA matched. Local lint, typecheck, Vitest (27 files / 121 tests), requirements (18/18), production build (103 pages), and `git diff --check` passed. The focused DB-seeded E2E cannot run on this workstation because Docker Desktop's Linux engine pipe is unavailable; GitHub run `47292729554` is pending and must execute the new desktop/mobile assertion.
- Task `OS-DYJP9S` remains in progress with all ACs unchecked until run `47292729554` passes and its remaining criteria are reconciled. M01 realtime, Stage 05, and the overall Goal remain incomplete. No secret or unrelated file was included.

### Deployment preparation — M02 export cleanup runner — 2026-12-04

- Added a portable one-shot Node runner for expired export artifact and failed library-part cleanup, exposed as `npm run cleanup:media-export`. It uses the runtime database role, the private Storage server token, bounded claims (1–1000 rows), idempotent handling for missing objects, lease release on Storage errors, and aggregate-only logs. For local loopback Storage only, it can sign a short-lived service token from the ignored `.local/storage-jwt-secret`; remote Storage requires a deployment-provided token. No secrets or platform-specific credentials are stored in the repository.
- Added cleanup RPC grants to fresh runtime provisioning and migration `0190_m02_export_cleanup_runner_permissions.sql` for an existing runtime role. Added `MEDIA_EXPORT_CLEANUP_BATCH_SIZE` to `.env.example`.
- Static checks passed: Node syntax check, `package.json` JSON parse, and `git diff --check`. No tests, database migration, Storage call, production schedule, or deployment were run. This workstation has no selected production target or runtime credentials to configure.
- REV-0015 remains `OPEN`; the portable command is prepared, but scheduling, runtime-role database/Storage verification, monitoring, and retry evidence remain outstanding. Open Medium: 1; Fixed Pending Review: 19; Verified Fixed: 6.

### Current review-fix verification — 2026-12-04

- Current checkout passed `npm test` (27 files / 121 tests), `npm run test:requirements` (18/18), `npm run lint`, `npm run typecheck`, and `npm run build` (103 generated pages).
- GitHub Quality run `47290330129` for `b813690bcc5d9ac452b1d42a75051918a0c3c8ee` completed successfully, including the M02 PostgreSQL suite and Photobook privacy/responsive E2E. Those checks cover failed library-part cleanup and committed-object retention (REV-0017), plus uncapped long-text create and whitespace-only title feedback (REV-0016/0019); all three are recorded as `VERIFIED_FIXED` in Findings.
- Quality run `47292729554` for `10269a10bf24b850861247fcf34298a7f531838f` was cancelled. At that earlier checkpoint local Docker was unavailable. It was started later for PostgreSQL verification; production scheduling and browser E2E evidence remain separate requirements.

### Trash and media registration review fixes — 2026-12-04

- Added migration `0191_trash_media_bulk_purge.sql`. Expired media Trash rows are excluded from bulk permanent purge so the existing M02 dependency-review trigger cannot abort unrelated supported cleanup. Fixed the legacy registration service call to pass eight placeholders for the eight arguments defined by migration 0086.
- Added regressions: the live migration test expired both an album and media Trash row, then confirmed the same purge request removes the album while preserving the media Trash row/resource for dependency review; the media registration unit test asserts the exact eight-argument SQL and eight bind values.
- Verification passed: `npm run test:db` (74/74 tests before migration 0191), then `python scripts/integration_db.py MigrationIntegrationTests.test_album_trash_source_lifecycle` (1/1 against migration 0191), `npx vitest run --config vitest.config.mjs src/modules/media-library/media/picker.test.ts` (1 file / 3 tests), and `git diff --check`.
- REV-0027 is now `VERIFIED_FIXED`; REV-0028 is `FIXED_PENDING_REVIEW` until the authenticated HTTP route is exercised end to end. Findings counts: Open Medium 1 (REV-0015), Fixed Pending Review 17, Verified Fixed 10. REV-0015 still needs a real recurring production schedule, monitoring, and retry verification; no production deployment was performed.

### Latest review-finding verification — 2026-12-04

- Final checkout validation passed after the latest code and regression changes: `npm test` (27 files / 122 tests), `npm run test:requirements` (18/18), `npm run lint`, `npm run typecheck`, and `npm run build` (103 pages). `git diff --check` reports no whitespace errors.
- The ignored local `.env` includes the loopback Storage URL and cleanup batch size. The local Storage server token is intentionally blank because the runner derives a short-lived token for loopback Storage; production Storage requires a separately injected token.
- Additional focused PostgreSQL regressions passed for Published snapshot stability and revocation, repeated Page recovery, Editor publishing after Couple Space freeze, and reorder of 1,001 Pages. The named live WebSocket revoked-recipient regression also passed.
- `npm run test:m02:artifact-live` passed 3/3 with real PostgreSQL, private Storage, worker, and HTTP; this includes ambiguous completion response loss/retry, ACL revocation during Storage verification, and cancellation/completion race outcomes. `npm run test:m02:storage-race` passed 2/2, `npm run test:storage` passed 6/6, the artifact HTTP/service focused tests passed 6/6, and the maximum-size RSS scenarios passed 2/2.
- The media registration unit regression passes 3/3 and asserts the eight-argument SQL/bind contract. It remains pending an authenticated HTTP route regression.
- Knowns tasks OS-P6KX1A (Published Reader) and OS-E6ZKM1 (Page Manager) are now `done` after confirming their checked acceptance criteria against the latest focused PostgreSQL regressions. OS-DYJP9S realtime collaboration remains in progress because its broader acceptance criteria are not all complete.
- Fresh `npm run test:db` passed 76/76 after migration 0192. This migration adds the least-privilege runtime grant and the missing `media_register` request-budget policy. The authenticated live POST regression returns 200 and verifies the media row persists in PostgreSQL; REV-0028 is now `VERIFIED_FIXED`.
- Findings now record 21 `VERIFIED_FIXED`, 6 `FIXED_PENDING_REVIEW`, and 1 `OPEN` (REV-0015). Production scheduler/runtime evidence remains outstanding; no production deployment or schedule was configured.
- REV-0020 now includes a conditional Playwright assertion probe and a CI guard that checks for the probe marker plus a non-zero runner exit. The local probe reached the assertion and exited 1. REV-0026 now tracks pending local Yjs update hashes against matching durable acknowledgements, with a two-update browser regression that withholds the earlier ACK. `npm run lint`, `npm run typecheck`, and `git diff --check` passed after these changes. The full Photobook E2E could not be verified against this local persistent database: it is at migration 0184 and the normal migration runner refuses the historical 0161 checksum drift. The updated review statuses remain 21 verified, 6 pending, and 1 open until a successful CI run of the updated workflow.
- REV-0005 is now `VERIFIED_FIXED`. Migration 0193 and runtime provisioning add a bounded orphan-cleanup path for uncommitted uploads after lease loss. Worker/finalization tests passed 14/14. A temporary database applied all 194 migrations and verified lease renewal, wait-before-reclaim, reclaim with a new lease after expiry, stale completion denial, and cleanup claim/finish. On 2026-12-05, the full Docker-backed Python migration suite passed 77/77, including the stale-upload regression. Current review counts: 22 verified, 5 pending, 1 open.

## Current revalidation — 2026-12-05

- Re-ran `npm test`: 27 files / 123 tests passed; `npm run test:requirements`: 18/18; `npm run lint` and `npm run typecheck` passed.
- Re-ran the full PostgreSQL suite with Docker Engine access: `npm run test:db` passed 77/77 against randomized test databases. This includes the M02 stale-upload lease/reclaim/orphan-cleanup test for migration 0193. The first full run exposed only a teardown issue in that test; its cleanup now drops the probe role after the per-test database teardown, and the full suite passes.
- At this checkpoint Findings recorded 22 `VERIFIED_FIXED`, 5 `FIXED_PENDING_REVIEW`, and 1 `OPEN`. REV-0004/0007/0008 still need target-runtime provisioning and resource evidence; REV-0020/0026 were waiting for CI; REV-0015 needed a recurring production cleanup schedule plus monitoring/retry verification. No production service was configured or deployed.

## CI recheck after push — 2026-12-05

- Commit `a6374cb` was pushed to `origin/master`. GitHub Quality run `47452887716` passed lint, typecheck, Vitest (123/123), and requirements (18/18), then stopped at `scripts/audit_repository.py`: `.env.example`'s new non-secret `MEDIA_EXPORT_CLEANUP_BATCH_SIZE=100` default was missing from the scanner's exact safe-default list, so later workflow gates were skipped.
- Added that exact default to the `.env.example` allowlist and expanded its regression fixture. The audit unit tests passed 8/8, requirements passed 18/18, and a fresh full repository scan passed over 2,826 history blobs with no findings. REV-0020 and REV-0026 remain pending until the corrected workflow completes successfully; production-dependent findings remain open/pending as listed above.

## Corrected Quality gates run — 2026-12-05

- Commit `5bccf7a17cc3cab028bc43b54b4c3c7cc4ce4a9b` is on `origin/master`. GitHub Quality run `47453909872` completed successfully. It passed lint, typecheck, Vitest (123/123), requirements (18/18), the repository audit, production dependency audit, build, default E2E, PostgreSQL integration, runtime provisioning, local Storage, the deliberate-failure propagation probe, Photobook desktop/mobile privacy E2E, database tests, and auth/auth-HTTP checks.
- REV-0020 and REV-0026 are now `VERIFIED_FIXED` based on the successful CI probes and browser regression. Current Findings counts are 24 `VERIFIED_FIXED`, 3 `FIXED_PENDING_REVIEW` (REV-0004/0007/0008), and 1 `OPEN` (REV-0015). No production environment or recurring scheduler was configured.

### Stage 05.11.9 — simultaneous text convergence regression — 2026-12-05

- Extended the two-session browser regression to hold client WebSocket frames after both Owner and Editor have independently appended different characters to the same initial text. It then sends the queued Yjs frames to the real collaboration server and asserts both characters survive, both browser inputs converge to the same text, the canonical PostgreSQL Page contains that text, and both editors reach `saved`.
- Source commit `e3c6e5950370537ab1970eac5a8ce6012f567f0d` (`test(m01): cover concurrent text convergence`) is pushed to `origin/master`. Local checks passed: lint, typecheck, Vitest (27 files / 123 tests), requirements (18/18), production build (103 pages), and `git diff --check`. The DB-seeded browser test is not run against the long-lived local DB because its historical migration checksum drift is known; run the full CI workflow on this commit before checking any acceptance criterion.
- Task `OS-DYJP9S` remains in progress with ACs unchecked until CI verifies same-text convergence together with the existing reconnect, delayed-ack, persistence, revocation, and desktop/mobile paths. M01 P0 and the Goal remain incomplete. No secrets or unrelated files were included.

### Stage 05.11.10 — disjoint concurrent field edits — 2026-12-05

- Added a second deterministic concurrency window to the two-session browser E2E: while client→server frames are held, Owner edits the Page title and Editor edits the text field. After both independent local updates are released to the live server, the test requires both fields to converge in both browsers and checks the canonical PostgreSQL row contains both values before either editor is considered saved.
- Source commit `edfcfa11732162dac3f4339205261ccb98ebe0f6` (`test(m01): cover concurrent title and text edits`) is pushed to `origin/master`. Local lint, typecheck, Vitest (27/123), requirements (18/18), production build (103 pages), and diff check passed after this addition. The previous exact-commit Quality run is still queued; the final docs checkpoint will trigger CI for the current HEAD. Keep task ACs unchecked until current-HEAD desktop/mobile E2E confirms both same-text and disjoint-field convergence.

### Stage 05.11.11 — current-HEAD CI verification — 2026-12-05

- GitHub Quality run `47488325633` (run 493) completed successfully for exact HEAD `1211ac037e91d6be7dad7b28be8c2c9a31529f45`. The workflow passed lint, typecheck, Vitest, requirements, repository history audit, production dependency audit, build, default E2E, full PostgreSQL/runtime/Storage/database checks, Photobook E2E, and auth/auth-HTTP suites.
- The Photobook Playwright matrix ran 6 cases: 4 passed across desktop and mobile (the private-book privacy flow and two-session collaboration flow in both projects); the two skips are the conditional failure-propagation probe, separately enabled and verified by the workflow's deliberate-failure guard. The collaboration case includes simultaneous same-text edits, disjoint title/text edits, canonical PostgreSQL convergence, durable acknowledgements, reconnect, reload persistence, presence, and revocation denial.
- Knowns task `OS-DYJP9S` now has all five acceptance criteria checked and is `in-review`: its scoped capability, canonical Page materialization, concurrent convergence, authorization/status behavior, and desktop/mobile fresh-DB regressions are covered by current source and successful CI. This slice does not complete all M01 realtime requirements or Stage 05.
- Stage 04/M02 remains incomplete. In particular, reviewer-owned `REV-0015` still requires recurring production scheduling and runtime monitoring/retry evidence; no production runtime was configured. No secrets or reviewer-owned Findings edits are included.

### Stage04 task queue recheck — 2026-12-05

- Knowns task `OS-90CAT6` (REV-0017, orphaned library-export part cleanup) now has both acceptance criteria checked and is `done`, based on successful current-head Quality run 493 (`1211ac037e91d6be7dad7b28be8c2c9a31529f45`), whose full PostgreSQL/runtime/Storage/database/auth checks passed. The prior 36 Stage04-labeled tasks were already done; all 37 Stage04 task records now read done.
- This closes the tracked Stage04 task queue, but does not declare the stage fully signed off: reviewer-owned `Docs/04_OURSPACE_REVIEW_FINDINGS.md` still has the open REV-0015 requirement for a recurring production cleanup schedule plus runtime monitoring/retry evidence. Production deployment/scheduling remains outside authorization, so that finding is not claimed closed.

### Stage 04 — M02 durable usage-link database contract — 2026-12-05

- Added migration `0194_m02_media_usage_links.sql`: M02 retains source/variant ownership; usage references carry consumer module/resource, usage type, placement, creator and independent revoke state. Active placement uniqueness prevents duplicate references, command receipts make retries idempotent, and restrictive foreign keys prevent source deletion from cascading into consumer data.
- Register requires a live authenticated session, current source read authorization, a ready variant belonging to that source, an active consumer resource in the declared module, explicit confirmation, and owner/editor write authority over the consumer. Reads re-evaluate current source and consumer ACL/lifecycle; unlink changes only the usage reference. Audit/outbox events use usage identity so multiple placements do not collide.
- Added a fresh-PostgreSQL regression covering private-source denial, viewer-target denial/editor acceptance, ready-variant binding, idempotent command and placement retries, one original binary across multiple uses, live ACL revocation, independent unlink and retained usage rows after source soft-delete.
- Source commit `77b2ef8bc6ec9458dc8d41223d777670b47882d1` (`feat(m02): persist ACL-bound media usage links`) was pushed to `origin/master`. Full `npm run test:db` passed 78/78 (including the two-client M01 realtime POC); `npm test` passed 27 files / 123 tests; requirements passed 18/18; lint, typecheck, `next build` (103 pages), Python bytecode compile, and production `npm audit --omit=dev --audit-level=high` (0 vulnerabilities) passed. `git diff --check` passed on the source/test diff; Knowns-generated task Markdown retains its generated trailing blank line.
- `python scripts/audit_repository.py` scanned 2,847 history blobs with no secret findings. It listed the source-archive ZIP and photobook media as manual-review candidates; the Product Owner explicitly authorized publication of those materials. This is a heuristic history scan, not a guarantee for unknown sensitive-data formats.
- The screenshot’s failing audit run predates the current lockfile: `ws` resolves to `8.23.1`; exact prior HEAD `6cb440d` passed GitHub Quality run 495, including audit/build. GitHub confirms source commit `77b2ef8` is on the repository and Quality run 496 (`47495572501`) is in progress; do not treat run 495 as verification of `77b2ef8`.
- Knowns task `OS-6S4805` is done. Parent `OS-2Z3Z88` remains in progress because M02 picker/consumer API integration and gallery UX are subsequent Stage04 work. Stage04 remains not signed off while REV-0015 still requires production schedule/monitor/retry evidence; no production runtime was configured.

### Stage 05.6 — M01 Page privacy override revalidation — 2026-12-05

- Closed Knowns task `OS-7YZ1H7`: all five acceptance criteria are met. Its exact style commit `6f11c189c8c4e061978fe05e81619a8361acd240` had an earlier Quality run 447 marked cancelled, but later exact HEAD `6cb440dc6e5a9df5c3625f45b7b9f2efe45d8637` retained the same M01 source and passed Quality run 495, including repository history audit, production dependency audit/build, full PostgreSQL/runtime/Storage/database checks, Photobook desktop/mobile E2E, and auth/auth-HTTP suites. The task’s focused fresh-DB, HTTP/service, lint, typecheck, Vitest, requirements, and build checks also passed locally.
- Stage05.7 responsive Page Manager controls remain an independent in-progress task. Stage05 and the STAGE 00–15 Goal remain incomplete.

### Stage 05.7 — M01 responsive Page privacy controls — 2026-12-05

- Closed Knowns task `OS-MM6X8M`; all four acceptance criteria are met. The Book Owner sees per-Page controls, confirms version-fenced inherited/private changes, and receives authoritative refreshed state; non-owner roles have no mutation control, while stale/forbidden/network failures remain accessible and do not optimistically change the shown state.
- Desktop/mobile browser tests passed 2/2 locally. GitHub Quality run 496 (`47495572501`) completed successfully on source commit `77b2ef8bc6ec9458dc8d41223d777670b47882d1`; all 34 workflow steps passed, including audit, build, E2E, full PostgreSQL/runtime/Storage/database, Photobook desktop/mobile, auth and auth-HTTP.
- This task added no new source changes; the UI and tests were already included at the verified source HEAD. Stage05.8.2 (delete/restore Page lifecycle) is the next in-review Stage05 task. Stage05 and the overall STAGE 00–15 Goal remain incomplete.

### Stage 05.8.2 — M01 Page delete and restore revalidation — 2026-12-05

- Closed Knowns task `OS-3M2B7E`. Source commit `67cc615d711f95201bab2d73d8d02d78e07729ef` is included in source HEAD `77b2ef8bc6ec9458dc8d41223d777670b47882d1`; Quality run 496 (`47495572501`) passed all 34 steps, including full PostgreSQL/runtime/Storage/database suites and Photobook desktop/mobile E2E. Its focused local regressions already covered owner/editor/denied roles, stale edit conflict, retry, Page ACL filtering, restore, and final-Page invariants.
- Goal remains active; continue with the next unchecked Stage05 task. No production deployment or schedule was configured.

### Stage 05.1 — M01 private Photobook domain and API revalidation — 2026-12-05

- Closed Knowns task `OS-MM79TK`; its five acceptance criteria and focused randomized PostgreSQL/authenticated HTTP tests were already satisfied. Source commit `0f010a2d2149223d9357154b174df8f82f59586f` is included in `77b2ef8`; Quality run 496 (`47495572501`) passed all 34 steps, including audit/build, full PostgreSQL/runtime/Storage/database, Photobook desktop/mobile, and auth/auth-HTTP suites.
- The responsive library/create UI was completed separately under task `OS-RSDNDV`. Stage05 and the overall STAGE 00–15 Goal remain incomplete.

### Stage 05.4 — M01 Simple Editor revalidation — 2026-12-05

- Closed Knowns task `OS-DCZABP`. Existing focused service/API/PostgreSQL/E2E evidence covers Owner/Editor mutation, Viewer/revoked denial, version/replay behavior, unknown-element preservation, accessible desktop/mobile save feedback, persisted reload, and immutable Published snapshots. The implementation with the REV-0016 text-policy correction is included in source HEAD `77b2ef8`.
- GitHub Quality run 496 (`47495572501`) passed all 34 steps, including audit/build, full PostgreSQL/runtime/Storage/database, Photobook desktop/mobile, and auth/auth-HTTP.

### Stage 05.5 — M01 Create field policy and whitespace validation — 2026-12-05

- Closed Knowns task `OS-D5C7NP`; all three acceptance criteria are met. Create fields have no unapproved length caps, long values persist unchanged, and whitespace-only title gets accessible inline feedback, prevents POST, and clears after valid input.
- Fresh disposable PostgreSQL Playwright passed desktop/mobile 2/2 locally. GitHub Quality run 496 (`47495572501`) passed the dedicated Photobook E2E and all 34 workflow steps, including full database/runtime/Storage, audit/build, and auth suites.

### Stage 05.9 — M01 local realtime architecture POC — 2026-12-05

- Closed Knowns task `OS-8NENJ1` as a local-only proof. Real two-account PostgreSQL/Hocuspocus tests cover concurrent Yjs changes, frame-by-frame authorization, Viewer/Commenter/unauthorized denial, revocation, durable commit-before-acknowledgment, restart/reconnect, and measured propagation latency. This does not claim production readiness or completion of all M01 realtime P0.
- The POC source is included in verified HEAD `77b2ef8`; GitHub Quality run 496 (`47495572501`) passed all 34 steps, including PostgreSQL/runtime/Storage and Photobook desktop/mobile E2E.

### Stage 05.11 — M01 realtime browser text-edit slice — 2026-12-05

- Closed Knowns task `OS-DYJP9S` for its scoped browser text-editor acceptance only. Quality run 493 (`47488325633`) passed on its exact source HEAD and verified same-text convergence, concurrent title/text edits, canonical PostgreSQL persistence, matching durable acknowledgments, reconnect, reload persistence, presence, revocation, and desktop/mobile browser paths. Later Quality run 496 (`47495572501`) passed all 34 steps on source HEAD `77b2ef8`, which retains the same realtime code.
- Broader M01 realtime P0 and Stage05 remain incomplete; do not treat this text-edit slice as completion of all collaboration/editor requirements.

### Stage 06.1 — M05 canonical Event foundation — 2026-12-05

- Added migration `0195_m05_canonical_calendar_events.sql`, M05 server service and authenticated `/api/calendar/events` route. Events are canonical M05 resources with stable IDs, private-by-default M10 ACL, transactional command receipts/audit/outbox, current-ACL range reads, and non-cascading resource references. Create retries are idempotent; altered payloads using the same command ID conflict.
- Timing keeps all-day dates separate from timed local date/time, IANA timezone, selected UTC offset, and resolved instant. DST gaps are rejected; repeated local times require an explicit offset. No end time is invented when the user leaves it unset.
- Closed Knowns task `OS-9EG960`. Local checks passed: lint, typecheck, build (104 static pages), full Vitest 30 files/136 tests, requirements 18/18, full PostgreSQL suite 79/79, and a final focused M05 PostgreSQL regression. Historical secret audit scanned 2,889 Git blobs with no pattern findings; the 13 staged files also had no secret-pattern findings or binary artifacts.
- Source commit `648af9124492be20645976449d8a2c649276ed84` was pushed to `origin/master` and confirmed by GitHub commit fetch. Quality run 507 (`47499399344`) was still in progress at this report update; append its final outcome when verified.
- This is the M05 data/API foundation only. Calendar views, RSVP, anniversary workflows, recurrence, reminders/Quiet Hours, conflicts, linked M03/M04 Events, search/history/Trash/export, and complete desktop/mobile P0 remain outstanding. Stage 04 also remains incomplete: the M02 picker/gallery integration and production evidence for REV-0015 are still open; no production runtime or schedule was configured.

### Stage 04 — M02 consumer usage-link service and API — 2026-12-05

- Added the `MediaService` link/read/revoke operations over the M02-owned usage-link SQL contract, with strict UUID/module/usage validation and current authorization evaluated by PostgreSQL on every operation. Added authenticated `/api/media/usage` GET/POST handling with same-origin write checks, no-store responses, strict payload/query allowlists, and bounded read/write request budgets (`0196_m02_media_usage_request_budget.sql`). Link and revoke remain idempotent through their explicit command IDs; unlink only revokes its own usage reference.
- Source commit `73a450a9f0964c855054fab532f25e842d4cbf95` (`feat(m02): expose ACL-bound media usage links`) was pushed to `origin/master` and confirmed by GitHub commit fetch. The GitHub workflow lookup for that exact push returned no run at report time.
- Local checks passed: lint, typecheck, Vitest 31 files / 143 tests, requirements 18/18, production build (105 static pages), and fresh isolated PostgreSQL regression `test_m02_media_usage_links_are_acl_bound_and_non_cascading` after migration 0196. `git diff --check` passed and a staged-diff secret-pattern scan found no matches. The unchanged tracked history had previously been scanned at Stage 04.1 (2,889 blobs, no pattern findings); a repeat scan was interrupted because its per-blob subprocess scan was still running. The new staged diff contains only migration, route, service, and tests.
- Knowns task `OS-2Z3Z88` is done for the durable M02 consumer API contract. Follow-up Knowns task `OS-K2QJN7` tracks integrating the M02 picker and usage-link contract into M01 Photobook Page media placement; this commit does not claim Gallery/Photobook picker completion. Stage 04 remains incomplete while that integration and production scheduling/monitor evidence for reviewer-owned `REV-0015` remain open. No production runtime or schedule was configured.

### Stage 04.2 — M02 picker to M01 Page image placement — 2026-12-05

- Added `app_internal.place_photobook_page_media` and its authenticated M01 service/route. It atomically checks current Book/Page edit access, Page version, source Media read ACL and ready Variant ownership, and whether all current Page readers can read the source. Private media is not silently shared. Page content stores only stable Media/Variant identifiers; the same transaction registers one M02 usage link and emits the normal M01 command receipt/audit/outbox. The original binary remains owned by M02.
- Added an accessible responsive picker on the Photobook Page editor using the ACL-filtered M02 picker endpoint, search and cursor pagination. Page images load through the M02 authenticated variant endpoint with no-store semantics; inaccessible or revoked bytes produce an unavailable state. The desktop/mobile E2E selected a synthetic M02 asset, persisted its Page element and usage link, checked the rendered image, and verified the original binary count stays one.
- Source commit `4dc534c795bc28e0227d990765d7aa2464a2b700` (`feat(m01): place M02 media on photobook pages`) was pushed to `origin/master`; local HEAD and GitHub commit fetch both confirmed that SHA. The GitHub push-workflow lookup returned no run at verification time.
- Checks passed: lint, typecheck, Vitest 31 files / 145 tests, requirements 18/18, production build (105 static pages), fresh PostgreSQL regression `test_m01_photobook_page_media_atomic_usage_link_and_explicit_share`, and Photobook authenticated Playwright desktop/mobile 2/2. `git diff --cached --check` and staged secret-pattern scan passed; only the 11 intended migration/source/test files were committed.
- A fresh disposable local E2E database was required because the pre-existing local `ourspace` database has a checksum mismatch for historical migration `0161_m02_media_export_requests.sql`; no migration checksum or history was rewritten. The test DB was migrated from source and provisioned through the local scripts.
- Knowns child task `OS-Z8ES8F` covers this atomic M01 persistence slice. Parent `OS-K2QJN7` and Stage 04 remain open for explicit in-context keep/share/copy selection, independent image unlink, broader revoke/trash/reload assertions, and reviewer-owned production scheduling/monitor evidence for `REV-0015`. No production services were configured.

### Stage 04.3 — M01 Page image unlink and M02 source retention — 2026-12-05

- Added migration `0198_m01_m02_photobook_media_unlink.sql` with a consumer-scoped M02 revoke contract and one atomic, version-fenced M01 Page unlink command. It enforces current Owner/Editor permissions (including a private Page Editor grant), revokes only the matching active placement link, removes only that image element, and keeps the source Media/Variant and binary intact. The accessible Page control requires confirmation and clearly says the library original is retained; null Variant references use the protected M02 preview endpoint, while ready Variants continue through the protected variant route.
- Fresh isolated PostgreSQL regression `test_m01_photobook_page_media_atomic_usage_link_and_explicit_share` passed replay, altered-command conflict, stale version, outsider denial, private Page Editor authorization, source trashed before unlink, exact link revocation, other placement preservation, and original binary retention. Authenticated Photobook Playwright desktop/mobile passed 4 tests; 2 deliberate CI-probe tests were skipped. `npm run lint`, `npm run typecheck`, Vitest 31 files / 147 tests, requirements 18/18, and production build (105 static pages) passed. `git diff --cached --check` and staged audit pattern/file scan passed with no findings or binary files.
- Source commit `bbd7157ac653886346150b7ed994e5ef1bd3cd05` (`feat(m01): unlink photobook page media safely`) was pushed to `origin/master`; a fetch confirmed local `HEAD` and `origin/master` both resolve to this SHA. The broad history audit was stopped because its per-blob scan did not emit progress; prior review evidence covers the existing history, and all 10 staged source/test files were separately scanned with the repository’s secret-pattern rules.
- Knowns task `OS-M6MYQQ` is complete. Parent `OS-K2QJN7` and Stage 04 remain incomplete: the editor still lacks an in-context explicit keep/share/copy choice for private media, further rendered placeholder/revoke/trash reload coverage remains open, and reviewer-owned production scheduling/monitor evidence for `REV-0015` is not available. No production service, schedule, or real account secret was used.

### Stage 04.4 — Explicit private-media decisions in the Photobook picker — 2026-12-05

- Added migration `0199_m01_explicit_photobook_media_sharing.sql` and an authenticated M01 endpoint that atomically orchestrates M02 Share Existing or Shared Copy with Page placement. The command has an outer idempotent receipt/fingerprint, deterministic M02/M01 child command IDs, current source/Page authorization, expected-version fencing, and rollback on any nested failure. The picker now offers explicit Share Existing, Create Shared Copy, or Keep Private choices; it retains the exact confirmed command for safe retry after a network interruption.
- Fresh PostgreSQL regression `test_m01_private_page_media_requires_explicit_share_or_copy` passed replay, altered retry conflict, private-source non-disclosure, share-existing grants, shared-copy/source identity and privacy, durable usage links, and stale-version rollback. Authenticated Photobook desktop/mobile E2E passed 2/2: choice behaviors, partner visibility after publication, Viewer mutation denial, source privacy, and unavailable placeholder after revoke. Lint, typecheck, Vitest 31 files / 147 tests, requirements 18/18, and production build (105 static pages) passed.
- Source/task commit `cff172576f55cf59c6a25a8cb78ccc329af83bf9` (`feat(m01): add explicit photobook media sharing choices`) was pushed directly to `origin/master`; a fetch confirmed local `HEAD` and `origin/master` both resolve to this SHA. The 13-file staged source/task diff had no heuristic secret findings or binaries; `.env` was not tracked or staged.
- The screenshot’s `ws` audit failure was fixed before this task by `cbe6c2f432c8e9a634322a5ded736dd63e9d37b3`, which is an ancestor of current `master`: direct and Hocuspocus dependency resolution is `ws@8.23.1`. GitHub Quality run `46771408452` confirms `npm audit --omit=dev --audit-level=high` and build passed after that fix; it failed later at `test:database`. The latest pushed commit had no workflow run visible at report time. Local `npm audit` could not reach the registry from this environment.
- Knowns tasks `OS-6R6SHC` and parent `OS-K2QJN7` are done for their scoped M01/M02 integration. Stage 04 and the full STAGE 00–15 Goal remain open for the separately scoped Gallery work and reviewer-owned `REV-0015` production scheduling/monitor/retry evidence. No production service or schedule was configured.

### Stage 05.12 — M01 private Diary domain and conflict-safe API — 2026-12-05

- Added migration `0200_m01_private_diary_entries.sql` and authenticated Diary create/list/detail/update/publish endpoints. Entries are private M10 resources owned by the current account, use Event Date independently from server timestamps, and carry optimistic versions. Mutations recheck and lock the current owner/resource row, persist idempotency receipts plus audit/outbox events, and reject stale writes; Publish rejects empty text in this text-only slice.
- Fresh isolated PostgreSQL regression `test_m01_diary_private_owner_event_date_and_version_conflicts` passed idempotent create/update, owner-only reads and writes, server-owned status, stale-version rejection, empty-content publish rejection and successful publish. Diary service/HTTP tests passed; full Vitest passed 33 files / 153 tests, requirements 18/18, lint, typecheck and production build (106 static pages). The staged 11-file diff had no heuristic secret-pattern findings or binary files.
- Source commit `77ba897e54262add1b6a0100bf3c6c2ec2ce765e` (`feat(m01): add private diary entry API`) was pushed directly to `origin/master`; fetch verified local `HEAD` and `origin/master` both resolve to that SHA.
- This closes only the first private text Diary API slice and its AC-51/AC-52/AC-56 evidence. Media-only entries, Diary Timeline/detail UI, sharing, and Diary-to-Photobook snapshot remain open; Stage 05 and the full STAGE 00–15 Goal remain incomplete.

### Stage 05.13 — M01 Diary Timeline and conflict-safe text editor — 2026-12-06

- Implemented the private Event Date timeline, draft create/edit, text-guarded Publish, and responsive detail editor using the authenticated Diary API. A stale version keeps the local unsaved text and requires explicit confirmation before reloading the server version. Added a real-data desktop/mobile browser regression and wired it into Quality.
- E2E exposed two real integration issues and both are fixed: PostgreSQL `DATE`/`bigint` values are normalized before JSON reaches the editor, and serialization failure `40001` is surfaced as conflict/HTTP 409 through the database error boundary. The browser regression verifies date ordering, creation, persistence, Publish, stale-write retention/reload, and partner privacy.
- Source commit `103dcd429ff05b1ac629a3c52548c0d223d9d30f` (`feat(m01): add private diary timeline editor`) was pushed to `origin/master`; fetch confirmed local HEAD and remote `master` both resolve to this SHA.
- Verification passed: `npm run lint`; `npm run typecheck`; `npm test` (33 files / 154 tests); `npm run test:requirements` (18/18); `npm run test:database` (8/8); `npm run build` (107 generated pages); Diary Playwright desktop/mobile (2/2). Staged diff contained 10 source/config/test files, no secret-pattern matches, no credential-named paths, no binary changes, and `git diff --cached --check` passed.
- Knowns task `OS-CBCBD1` is done. This completes the Diary Timeline/editor slice only; media-only Diary, sharing, Diary-to-Photobook snapshot and broader M01 realtime P0 remain open. Stage 05 and the complete STAGE 00–15 Goal remain in progress. Stage 04 remains not signed off because REV-0015 still needs authorized production scheduling and monitor/retry evidence; no production services or schedules were configured.

### Stage 05.14 — M01 Diary M02 media usage and media-only Publish — 2026-12-06

- Added migrations `0201_m02_diary_media_usage_acl.sql` and `0202_m01_diary_media_commands.sql`. M02 now resolves Diary consumers through the current owner ACL and returns only active links whose source and selected variant remain readable. M01 attach/unlink commands lock the Diary revision, enforce expected versions, persist idempotency/audit/outbox records, and delegate source linking/revocation to M02 contracts. Publish accepts meaningful text or at least one currently readable media link; unlink cannot leave a published media-only entry empty. Source media and binaries remain in M02.
- Added authenticated `GET/POST/DELETE /api/diary/[entryId]/media`, strict service validation/error mapping, and runtime RPC provisioning entries. Regression coverage checks unauthenticated reads, owner privacy, altered retries, stale versions, media-only Publish, link unlink/retry, retained original binary, partner denial, and deleted-source filtering.
- Source commit `3f105918bd056e24a22fdb37776afd2566403d0f` (`feat(m01): add diary media usage links`) was pushed directly to `origin/master`; `git ls-remote` confirmed the remote SHA matches local HEAD.
- Verification passed: lint, typecheck, full Vitest 33 files / 156 tests, requirements 18/18, focused fresh PostgreSQL regressions 3/3 (including final Diary-media rerun), and production build (107 generated pages). `git diff --cached --check` found no whitespace errors; the staged 12-file change contained only task metadata, migrations, source, runtime allowlist and tests. The repository-wide historical secret audit was still running at report time, so no final history-audit result is claimed here.
- Knowns task `OS-C1AN87` is done for this server/database slice. The responsive Diary editor still needs the real M02 picker, attachment display/removal and media-only Publish browser regression in a follow-up task; broader M01 P0 and Stage 05 remain open. Stage 04 is still awaiting reviewer-owned `REV-0015` scheduling and monitor/retry evidence. No production service or schedule was configured.

### Stage 05.15 — M01 Diary M02 media picker and media-only Publish UI — 2026-12-06

- Integrated the authenticated M02 ACL-filtered picker into the Diary editor with search, cursor pagination, protected preview/variant rendering, version-fenced attach/unlink, and explicit unlink confirmation. Attach can use a ready image variant when available, or the original image otherwise. A media-only draft enables Publish; a published media-only entry cannot be emptied by unlinking its last image. UI conflicts preserve local text and require explicit reload.
- Added a real authenticated browser regression using an uploaded synthetic PNG and randomized database actors. It covers picker response and search, attach/version advance, media-only Publish, partner denial for Diary/media reads, stale attachment conflict with text retention and reload, unlink without deleting the M02 source/original binary, and filtering after source deletion. Desktop and mobile Playwright passed 2/2.
- Verification passed: `npm run lint`, `npm run typecheck`, Vitest 33 files / 156 tests, `npm run test:requirements` (18/18), focused fresh PostgreSQL Diary-media contract (1/1), and `npm run build` (107 generated pages). The fresh E2E database `ourspace_stage5151_e2e` was removed after the test. No production database, Storage, credentials, or real user data were used. The staged whitespace check reported only the final blank line in Knowns-generated task Markdown; source and E2E diffs were clean.
- Source/task commit `bc75303c41a8fa141fc43e1a789051d0f9a9c716` (`feat(m01): add Diary media picker and publish UI`) was pushed directly to `origin/master`; `git ls-remote` confirmed the remote SHA matches local HEAD.
- Knowns task `OS-QD7TG6` is done for this UI slice. Stage 05 and the full STAGE 00–15 Goal remain open. Stage 04 is not signed off because reviewer-owned `REV-0015` still lacks production recurring-schedule and monitor/retry evidence; no production schedule was configured.

### Stage 05.16 — M01 Diary-to-Photobook immutable Snapshot — 2026-12-06

- Added migration `0203_m01_diary_photobook_snapshots.sql`, the authenticated `POST /api/diary/[entryId]/snapshot` route, service validation, and an atomic PostgreSQL command. It rechecks current Diary ownership/readability and Book/Page edit rights, fences the source and destination versions, copies text and only selected currently readable M02 media IDs, registers media usage links in the same transaction, records non-cascading provenance, and writes command receipt/audit/outbox evidence. The Diary remains private; retrying the same command is idempotent.
- Added responsive Diary UI to select an editable Book/Page, choose attached media, and explicitly confirm the selected snapshot. The confirmation resets when the Diary, Page, or selected media changes and after a successful copy. Added `ourspace_runtime` provisioning for the new database function.
- Verification passed: lint; typecheck; Vitest 33 files / 156 tests; requirements 18/18; production build (107 generated pages); fresh PostgreSQL snapshot/authorization/provenance test plus existing Diary owner/version, Diary media and Photobook Page-media regressions; authenticated snapshot Playwright desktop/mobile 2/2. Browser tests verified partner access to the shared snapshot while the source Diary remained unreadable, and retained the snapshot after the source was edited and soft-deleted. The temporary E2E database was dropped after verification.
- Repository-wide history scan covered 3,006 blobs with no secret-pattern or sensitive-filename findings. Manual binary review listed the previously owner-approved source archive and photobook media; the staged 11-file change had no heuristic findings or binary artifacts. `git diff --cached --check` reported only the final blank line in Knowns-generated task Markdown; code and E2E changes had no whitespace errors.
- Implementation commit `0c75b640d2ce6cc9f9d176371ec41d69542614fc` (`feat(m01): snapshot Diary entries into photobooks`) was pushed to `origin/master`; `git ls-remote` confirmed local `HEAD` and remote `master` match. Knowns task `OS-CVRP1S` is done for this slice.
- Stage 05 and the full STAGE 00–15 Goal remain in progress; further M01 P0 work remains. Stage 04 is still not signed off because reviewer-owned `REV-0015` lacks authorized production recurring-schedule and monitor/retry evidence. No production data or services were used.

### Stage 05.17 — M01 permission-filtered Photobook PDF export — 2026-12-06

- Added a browser-native print/save PDF document using only the actor-scoped Book/Page projection already returned by the authenticated API. Pages retain stable order and A4 portrait/landscape dimensions; supported text, stickers and M02-protected images are rendered. Private Pages are absent from the editor's export preview. Unsupported elements and unreadable images block PDF creation rather than produce a partial document. The UI warns about non-revocable downloaded copies and print quality/layout checks, verifies current Book permission/content before prepare and again before print, and allows retry after an image-load failure.
- Playwright exercised actual generated PDF bytes, page count, page order, orientation, private Page exclusion, image-load denial/failure and retry, and Book access revocation between preparation and print on desktop and mobile (2/2). Local checks passed: lint, typecheck, production build, Vitest 33 files / 156 tests, requirements 18/18. `git diff --cached --check` found only the final blank line in Knowns-generated task Markdown.
- Implementation checkpoint `9121660d05d650976702676cc1dd8effcf20c309` (`feat(m01): add permission-filtered photobook PDF export`) was pushed to `origin/master`; `git push` confirmed fast-forward from `70098c5` to `9121660`. CI run for this new commit had not appeared at report time.
- The supplied failed audit screenshot is from historical Quality run `46770591709`, which checked out master `1d32c80019d70ba963cc67307ef2a74bb4a0f01a` on 2026-12-01 with vulnerable `ws` through `8.22.2`. Current `package.json` and lockfile specify `ws@8.23.1`; Quality run `47609084956` for source HEAD `70098c55ab461ea665732cb17b9d070fe29a47a0` completed successfully. A local live `npm audit` could not reach the npm registry in this environment.
- Knowns task `OS-JQ7BGK` remains in progress. Follow-up acceptance still needed: an explicit independent-actor private-M02-media export exclusion regression and measured layout/quality diagnostics. This checkpoint does not claim all M01 PDF-export P0 acceptance or Stage 05/Goal completion. Stage 04 remains unsigned pending reviewer-owned production schedule and monitoring evidence for `REV-0015`; no production environment was configured.

### Stage 05.17 follow-up checkpoint — 2026-12-06

- Added a separate-actor regression fixture for private M02 media on an otherwise readable Photobook Page. The test expects PDF preparation to block for an Editor and Viewer until that actor receives explicit media access; it also retains the Book-grant revocation check between preparation and print.
- Added measured A4 layout diagnostics: clone each authorized preview Page at print-area dimensions, measure overflow before enabling print, and warn when a rendered source image is below 1200 × 900 px. Overflow now blocks PDF creation. The test uses a long text fixture to exercise overflow and confirms the low-resolution warning.
- Local lint, typecheck, production build (107 static pages), Vitest (33 files / 156 tests), requirements (18/18), and `git diff --check` passed. The full targeted desktop/mobile Playwright rerun is **not verified**: the existing local `ourspace` database refuses `db:migrate` because its applied checksum for `0161_m02_media_export_requests.sql` differs from the current source. After aligning its Photobook manager function for diagnosis, the older database returned HTTP 503 at the M02 media-placement fixture. A fresh migrated database did not authenticate the E2E session fixture. No passing result is claimed for these new browser assertions.
- Checkpoint `3d5d7438d93da115f169a9308c32c2b5cec6ec88` (`test(m01): add PDF media and layout diagnostics`) was pushed to `origin/master`. GitHub confirmed the commit; no push-triggered workflow run was listed when checked.
- Knowns task `OS-JQ7BGK` remains `in-progress`; acceptance criteria remain unchecked until the private-media, measured-layout and desktop/mobile browser assertions pass on a current, correctly initialized test database. This does not complete M01 P0, Stage 05, or the STAGE 00–15 Goal.

### Stage 05.17 completion — 2026-12-06

- Fixed a lazy-load deadlock in PDF preparation: after rechecking the actor's current Book projection, PDF preview images switch to eager loading so below-the-fold pages can finish loading. Fixed image sizing to fit its page slot and kept the layout-measurement clone's flex layout intact; long text now triggers overflow warning without false image overflow.
- The full Photobook export E2E passed desktop and mobile (2/2) on a fresh migrated local database after running the repository's seed and runtime-provision scripts. It verified authorized Draft/Published projections, private Page exclusion, private M02 media denied for Editor and Viewer until explicit grant, actual PDF page count/order/A4 orientation, low-resolution/overflow warnings, image failure and retry, and Book access revocation between preparation and print. The temporary E2E database was dropped after the run.
- Final checks passed: lint, typecheck, production build (107 generated pages), Vitest (33 files / 156 tests), requirements (18/18), and `git diff --check`.
- Fix commit `ccf8fa037ee89924d93439cfe4406a3a4ec94076` (`fix(m01): ensure PDF images fit and load before export`) was pushed to `origin/master` and confirmed with GitHub. Knowns task `OS-JQ7BGK` is `done`, with all four acceptance criteria verified.
- Stage 05.17 is complete. M01 P0 and Stage 05 still have remaining work; the complete STAGE 00–15 Goal remains in progress. Stage 04 remains unsigned pending production scheduling/monitoring/retry evidence for `REV-0015`; no production services were configured.

### Stage 05.18 — M01 Page Manager to selected Page Editor — 2026-12-06

- Added an explicit accessible `Mở trang` action and selected state to each Page returned by the current authorized Book projection. The detail editor now binds its collaboration identity, versioned editor state, and M02 placement panel to the selected Page instead of always editing only Page 1. Page selection falls back to the first currently readable Page if the prior selection is no longer present in the refreshed ACL projection.
- Extended the authenticated Photobook browser regression to open Page 2 on a mobile viewport, verify its page-scoped collaboration identity, edit its text and poll the durable PostgreSQL content, then switch back to Page 1 on desktop and verify the editor shows that Page's own state. The existing test also exercises the Editor view where a private Page is omitted by the current ACL projection.
- Verification passed: `npm run lint`, `npm run typecheck`, Vitest 33 files / 156 tests, production build (107 generated pages), and the targeted Photobook Playwright test on desktop and mobile (2/2) against fresh migrated, seeded, runtime-provisioned local PostgreSQL database `ourspace_task_a35ww3`. The test database was isolated and used synthetic accounts/media only. The pre-existing local `ourspace` database returned 503 at M02 media placement and could not be runtime-provisioned due to schema drift, so it was not used for the passing result.
- `git diff --check` passed for source and E2E changes; the only staged whitespace warning was the trailing blank line emitted by the Knowns-managed task Markdown. The staged source/test/task diff contained no secret-pattern matches or unrelated files.
- Source commit `21ff85ee3573143e8d5f8079683e37d13e780e2c` (`feat(m01): open selected photobook pages`) was pushed directly to `origin/master`. `git ls-remote --heads origin master` confirmed the remote SHA matches local HEAD.
- Knowns task `OS-A35WW3` is done for the Page Manager-to-Editor slice. This does not complete the full Advanced Editor, M01 P0, Stage 05, or the STAGE 00–15 Goal. Stage 04 remains unsigned pending reviewer-owned `REV-0015` production scheduling, monitoring, and retry evidence; no production schedule or service was configured.

### Stage 05.19 — M01 Published Reader Page navigation — 2026-12-06

- Added responsive, accessible page navigation for read-only Published Readers. It is derived only from the server-authorized snapshot projection, marks the selected page, and binds selected title, text, and the existing page-scoped M02 media renderer to that same page. Private/filtered page metadata and draft state are absent. Publishing is disabled while a page-access change is refreshing the incremented Book version, preventing a stale-version publish race.
- Authenticated desktop/mobile E2E passed 2/2 against isolated migrated PostgreSQL database `ourspace_reader_w329pj` with synthetic accounts/media. It verifies two-page Reader navigation, text from the selected snapshot page, omission of the private third Page, and no Draft leakage. An initial run exposed the stale-version race and an outdated PDF denial assertion for a snapshot without a linked image; both were corrected and the final run passed.
- Verification passed: `npm run lint`, `npm run typecheck`, `npm test` (33 files / 156 tests), `npm run build` (107 generated pages), targeted Photobook E2E desktop/mobile (2/2), and `git diff --check`. The staged diff was limited to M01 Reader UI, its E2E regression, and Knowns task metadata.
- Source commit `e5d4974a48e88396e992a37d23243899385475a9` (`feat(m01): navigate published photobook pages`) was pushed to `origin/master`; `git ls-remote --heads origin master` confirmed the remote SHA. Knowns task `OS-W329PJ` is done.
- Stage 05 and the STAGE 00–15 Goal remain in progress. Stage 04 remains unsigned pending reviewer-owned `REV-0015` production scheduling, monitoring, and retry evidence; no production service or schedule was configured.

### Stage 05.20 — M01 Advanced Editor normalized Page-element layout — 2026-12-06

- Added a draft-only Photobook canvas for selecting, moving, and resizing existing text/image elements with pointer gestures and keyboard-accessible numeric controls. Geometry uses normalized page coordinates and permits the approved bleed range. The authorized image API remains the source for canvas previews.
- Added authenticated `PATCH /api/photobooks/:bookId/pages/:pageId/elements/:elementId/layout`, service validation, and PostgreSQL command `app_internal.update_photobook_page_element_layout`. The database command locks the Book/Page, checks the current owner/editor grant and Draft status, fences the expected Page version, preserves unrelated JSON and media references, and writes one command receipt, audit event, and outbox event. Exact retries are idempotent.
- PostgreSQL integration passed for owner save and exact retry, content/media-reference preservation, one audit/outbox event, stale-version rejection, and denial after revoking an editor's grant to a private Page without changing its version. Authenticated desktop/mobile E2E passed 2/2 for numeric save, pointer move/resize, source identity preservation, and hiding the canvas in Published state.
- Quality checks passed: lint, typecheck, Vitest (33 files / 158 tests), requirements (18/18), production build (107 generated pages), `npm audit --omit=dev --audit-level=high` (0 vulnerabilities), `git diff --check`, and the focused PostgreSQL integration. The locked `ws@8.23.1` is above the patched `8.23.0` version in GHSA-37g9-w4hg-h9qr.
- Repository history scan reviewed 3,066 blobs with no secret-pattern findings. The only manually flagged history media are in the public handoff/archive references previously approved by the Product Owner; no history rewrite was performed.
- The existing local database `ourspace` was left untouched because its recorded checksum for `0161_m02_media_export_requests.sql` differs from the current migration source. PostgreSQL integration and desktop/mobile E2E used isolated synthetic databases; no production services or real credentials were used.
- Source commit `8207e32a4d1ab0212adfac66a00269cfdaeb2e3c` (`feat(m01): move and resize photobook elements`) was pushed to `origin/master`; direct GitHub SHA verification matched. Knowns task `OS-YRZA51` tracks this implementation slice; Advanced Editor P0, Stage 05, and the STAGE 00–15 Goal remain in progress.

### Stage 05.21 — M01 Advanced Editor rotation and element layers — 2026-12-06

- Added authenticated `PATCH /api/photobooks/:bookId/pages/:pageId/elements/:elementId/transform` and migration `0205_m01_photobook_element_transform.sql`. The database command locks and rechecks the current Book/Page authorization and Draft state, fences the Page version, preserves element identity/content/geometry/media references, persists rotation and stable layer order, and records one idempotency receipt, audit event, and outbox event. The editor exposes accessible numeric rotation and front/back/adjacent layer controls; existing canvas pointer controls continue to support move/resize.
- Focused real PostgreSQL integration passed, including exact retry, content/media preservation, one audit/outbox event, stale-version rejection, denied revoked private-Page editor access, and Published Book write rejection. Photobook desktop/mobile E2E passed 2/2 for save/reload rotation, layer reorder, media usage preservation, and published snapshot output. An initial run found an outdated pre-transform publication assertion; it was updated to assert the persisted rotation and layer order.
- Verification passed: lint, typecheck, Vitest 33 files / 160 tests, requirements 18/18, production build (107 generated pages), focused PostgreSQL integration, desktop/mobile Playwright 2/2, and `git diff --check`. The staged source diff heuristic found zero secret patterns; no `.env`, real credentials, or user data were included. Local PostgreSQL and Storage containers were stopped after testing, with local volumes preserved.
- Source commit `e9aa2cd7cead97778cb082b8d9abb3b5e5eeb13b` (`feat(m01): rotate and reorder photobook elements`) was pushed to `origin/master`; `git ls-remote` confirmed the remote SHA matches local HEAD.
- Knowns task `OS-5BSK50` tracks this completed rotation/layer slice. This does not complete the broader Advanced Editor P0, M01, Stage 05, or STAGE 00–15 Goal; continue with the remaining approved M01 P0 gaps. Stage 04 implementation remains complete with formal sign-off open for reviewer-owned `REV-0015` production scheduling, monitoring, and retry evidence; no production service or schedule was used.

### Stage 05.22 — M01 Advanced Editor lock and visibility states — 2026-12-06

- Added authenticated `PATCH /api/photobooks/:bookId/pages/:pageId/elements/:elementId/state` and PostgreSQL command `app_internal.set_photobook_page_element_state`. The command rechecks current Book/Page edit access and Draft status, fences Page version, persists exact idempotency receipts, increments resource versions, and writes one audit/outbox event. A database trigger prevents content, geometry, deletion, or ordering changes to locked elements while still allowing lock/visibility changes.
- Added an accessible responsive layer list with hide/show and lock/unlock controls. Hidden elements remain selectable in the layer list but are omitted from the editing canvas, Reader media/text output, PDF export, and the immutable Published snapshot. Locked elements cannot be dragged, resized, rotated, reordered, or edited until unlocked.
- PostgreSQL integration passed exact retry, altered-command conflict, single audit/outbox, locked layout/text mutation denial, stale-version denial, Published write denial, and hidden snapshot filtering while retaining editable Draft content. Authenticated desktop/mobile E2E passed 2/2 for hiding, selecting and locking a hidden layer, disabled geometry controls, persistence after reload, unlocking/showing, and media identity/usage preservation.
- Verification passed: lint, typecheck, Vitest 33 files / 162 tests, requirements 18/18, production build (107 generated pages), focused PostgreSQL integration (1/1), Playwright desktop/mobile (2/2), and `git diff --check`. All tests used synthetic accounts and an isolated local database; no production service or real credentials were used.
- Source commit `557cfb1118f5cda4686b84720ba58e900ed88cdc` (`feat(m01): lock and hide photobook layers`) was pushed to `origin/master`; `git ls-remote --heads origin master` confirmed the same SHA. Knowns task `OS-Y7PBYJ` tracks this slice. Advanced Editor P0, Stage 05, and the STAGE 00–15 Goal remain in progress.
### Refactor cấu trúc feature và API — 2026-12-07

- Tham khảo project QLVB và áp dụng nguyên tắc tách feature, phần dùng chung, layout và hạ tầng theo cách phù hợp với Next.js. Giữ nguyên URL và dynamic segments của App Router.
- Chuyển UI, component và CSS Module đang nằm cạnh page trong `src/app/account`, `src/app/media`, `src/app/photobooks` và diary timeline sang `src/modules/<business-domain>/features/`; các `page.tsx` và route entrypoint vẫn ở `src/app`.
- Nhóm HTTP/runtime adapters trong `src/server/<business-domain>/` và phần hạ tầng chung trong `src/server/shared/`. Chuyển action handlers ra khỏi `src/app/api/**/_handlers`; 62 route API hiện là wrapper mỏng và giữ nguyên URL.
- Cập nhật import trong source, integration tests, hướng dẫn code, goal runbook và `Docs/STORAGE_LOCAL.md`. Thêm quy tắc format CSS/SCSS vào `Docs/05_OURSPACE_CODE_RULES.md` và định hướng cây thư mục dựa trên QLVB.
- Kiểm tra: `npm run lint`, `npm run typecheck`, `git diff --check` đều đạt; 62 wrapper API được kiểm kê, không còn `_handlers`/`_shared` dưới `src/app/api`, không còn import source trỏ đến các đường dẫn server trước khi nhóm. Không chạy test suite theo phạm vi đã chốt.
- Bản nháp M01 Stage05.23 đã được checkpoint trong Git stash trước khi di chuyển; sau khi hoàn tất cấu trúc, cần khôi phục lại để tiếp tục độc lập.
### Tổ chức source theo feature trên toàn dự án — 2026-12-07

- Bổ sung vào Code Rules ngưỡng rà soát khoảng 10 file trực tiếp cho mọi `src/modules/<domain>` và `src/server/<domain>`. Đây là ngưỡng rà soát, không phải yêu cầu tách; chỉ chia khi có các nhóm trách nhiệm rõ, giữ nguyên nhóm nghiệp vụ thống nhất và không tạo thư mục rỗng.
- Chia Photobooks thành `library`, `editor`, `page-media` và `pdf-export`; tên file rút gọn theo feature. CSS Module dùng chung đổi tên thành `photobook-shared.module.css`; CSS riêng đi cùng component.
- Chia Media Library UI thành `gallery`, `albums`, `viewer`, `exports` và giữ `upload`, `storage`. Chia dịch vụ media thành `exports`, `images`, `uploads`, `delivery`, để `service.server.ts` cùng các kiểm thử của service tổng hợp ở thư mục gốc. Chia server adapters thành `exports`, `uploads`, `delivery`.
- Cập nhật import trong App Router, route API, module, scripts và integration tests. URL page/API và hành vi nghiệp vụ không đổi. Giữ nguyên `account-platform/auth` vì các file ở đó cùng trách nhiệm.
- Kiểm tra đạt: `npm run lint`, `npm run typecheck` và `git diff --check`. Rà source không còn import tới các đường dẫn cũ; các route/page entrypoint giữ nguyên vị trí và URL, chỉ đổi import. Không thêm hoặc chạy test suite.
- Checkpoint M01 Stage05.23 đã được khôi phục sau khi di chuyển và được ghi cùng refactor trong commit `3e34562`; kiểm thử nghiệm thu và bản sửa build được ghi ở mục Stage05.23 bên dưới.

### Stage 05.23 — M01 P0 sticker library and persisted Page elements — 2026-12-07

- Restored and verified the responsive built-in sticker library in the Advanced Editor. Stickers persist as stable Page elements through the authenticated versioned/idempotent command, retain current ACL and Draft checks, and render from the authorized immutable Published snapshot in Reader and PDF. PostgreSQL integration verified retry/conflict/version fencing, unauthorized denial, audit/outbox cardinality, layout/state commands, and snapshot behavior.
- Fixed the production build regression from the feature-folder move: Media Export Jobs now imports its renamed `jobs.module.css`. Added accessible per-layer groups and scoped image-layer actions in E2E so sticker and image controls are unambiguous.
- The legacy local `ourspace` database is at migration 0184 with a checksum mismatch at migration 0161; its migration history was not rewritten. E2E was run against the existing isolated `ourspace_codex0520` database at migration 0207. The Photobook UI suite passed 6 desktop/mobile cases; 2 conditional CI failure probes were skipped. The sticker PostgreSQL integration passed 1/1.
- Verification passed: lint, typecheck, Vitest 33 files / 164 tests, requirements 18/18, production build (107 generated pages), focused PostgreSQL integration (1/1), Photobook desktop/mobile E2E (6 passed / 2 skipped), `git diff --check`, and staged secret scan (0 findings; no local env files staged). All test actors/data were synthetic; no production service or real credentials were used.
- Source checkpoint `3e34562` (`refactor: organize features and persist M01 sticker work`) and follow-up fix `243a1c3bd01288a290b75750a2e6d12b07f5739e` (`fix: restore build and scope photobook layer tests`) are on `origin/master`; remote SHA was verified equal to local HEAD after the follow-up push. This closes only Stage05.23's scoped sticker slice. Stage05 and the full STAGE 00–15 Goal remain in progress.
- Follow-up formatter-only commit `6dc8451677026740be0dbf14fc1179344c4475f0` is also on `origin/master`. On that exact source state, lint, typecheck, Vitest 33 files / 164 tests, production build (107 generated pages), and `git diff --check` passed; staged secret scan found zero matches.

### Stage 05.24 — M01 safe per-session collaborative Undo/Redo — 2026-12-07

- Added per-browser-session Yjs UndoManager for the collaborative Page title/text editor. Only local editable operations are tracked. Accessible Undo/Redo controls report unavailable unsafe inverses, while undo/redo updates continue through the normal durable acknowledgement path. Independent collaborator insertions remain intact; revoked-session writes remain denied.
- Added focused CRDT unit coverage for preserving another session's independent text and declining an inverse after the target was replaced. Extended the authenticated two-session browser scenario to verify converged and durably persisted undo/redo, reload persistence, and revoke denial.
- Verification passed: lint, typecheck, Vitest 34 files / 166 tests, requirements 18/18, production build (107 generated pages), and authenticated Photobook E2E (desktop 1/1, mobile 1/1) against isolated local `ourspace_codex0520` at migration 0207. `git diff --check` passed and staged source secret-pattern scan found 0 matches. Tests used synthetic sessions and data.
- Source commit `c0c203b521cc2b415e44bf7c9250af5d7899070c` (`feat(m01): add safe per-session undo and redo`) was pushed to `origin/master` from `66130b6`; push completed successfully. Knowns task `OS-8EC58F` tracks this implementation. This completes only the scoped title/text undo/redo slice; object/page-wide Undo, remaining M01 P0, Stage 05, and the STAGE 00–15 Goal remain in progress. Stage 04 still awaits reviewer-owned production scheduling/monitoring evidence for `REV-0015`.

### Stage 05.25 — M01 safe per-session Advanced Canvas Undo/Redo — 2026-12-07

- Added accessible Canvas Undo/Redo for successful persisted layout, rotation/layer-order, and hidden/locked changes. History is recorded only after the authorized version-fenced command succeeds. Undo/redo reads the current authorized Page before applying an inverse, compares the relevant properties on the target element, and declines if another session changed those properties. Commands operate on one element so unrelated collaborator edits remain intact. Add/remove and Page-wide history remain outside this task's inverse API scope.
- Added atomic absolute layer restoration via `set:<ordinal>` in forward migration `0208_m01_collaborative_canvas_undo.sql`; the migration verifies its expected function transformation and rejects out-of-range positions. Fixed M01 canvas conflict mapping so database version conflicts return HTTP 409, and canvas saves read the current Page version before issuing a new command.
- Extended authenticated two-session Photobook E2E with independent-element preservation, same-element conflict refusal, durable canvas undo/redo, and ACL revocation. Both desktop and mobile passed (2/2). The focused PostgreSQL sticker/layer command test passed (1/1), including absolute layer restoration and audit cardinality.
- Verification passed: `npm run lint`, `npm run typecheck`, Vitest 35 files / 170 tests, requirements 18/18, production build (107 generated pages), focused PostgreSQL integration 1/1, desktop/mobile E2E 2/2, and `git diff --cached --check`. Staged secret scan covered 10 source/test files and returned 0 findings. All browser actors and test records were synthetic; tests used isolated local `ourspace_codex0520` at migration 0208. No production services or real user data were used.
- Source commit `8769c38` (`feat(m01): add safe canvas undo redo`) was pushed successfully to `origin/master`, advancing it from `385237a` to `8769c38`. Knowns task `OS-5C7P07` tracks this work. This closes only the scoped M01 Advanced Canvas history slice; Stage 05 and the full STAGE 00–15 Goal remain in progress. Stage 04 still awaits reviewer-owned production scheduling and monitor/retry evidence for `REV-0015`.

### Stage 06.2 — M05 responsive private Month View — 2026-12-07

- Added `/calendar` with a responsive Monday-first Month View, accessible previous/next/today and date navigation, selected-day agenda, all-day/timed display, and empty/error states. Calendar data is loaded with `no-store` from the existing authenticated M05 range API; counts and event labels derive only from its ACL-filtered response. Loading a new range clears stale event presentation, and sign-out/API errors do not reuse previously loaded events.
- Fixed M05 range serialization: PostgreSQL `date` values were being parsed into JavaScript `Date` and JSON serialization shifted the calendar day by the server timezone. The range query now returns `start_date`, `end_date`, and local wall-time fields as text, preserving date-only anniversaries and local event dates. Unit coverage protects the text contract.
- Authenticated Playwright E2E passed on desktop and mobile (2/2) using synthetic independent accounts and isolated `ourspace_codex0520` at migration 0208. It verifies an authorized all-day leap-day event and a timed Europe/Paris event render on the intended date/time, an unrelated Private Event is excluded from both API and UI, navigation/Today/date selection work, empty days render honestly, 503 and signed-out reads reveal no stale events, and mobile has no horizontal overflow.
- Verification passed: `npm run lint`, `npm run typecheck`, Vitest 36 files / 173 tests, requirements 18/18, production build (108 generated pages/routes), authenticated desktop/mobile Playwright 2/2, `git diff --cached --check`, and staged secret-pattern scan (0 findings across 10 source/test files). Synthetic records from interrupted test runs were soft-deleted in the isolated test database; no production service, real account, or user data was used.
- Source commit `dc2da47` (`feat(m05): add private responsive month calendar`) was pushed to `origin/master`. Knowns task `OS-C5ME17` tracks this slice. This completes only Month View; Week/Day/Agenda, event creation/detail/RSVP, and the remaining M05 P0 families are open, so Stage 06 and the full STAGE 00–15 Goal remain in progress. Stage 04 still awaits reviewer-owned production scheduling and monitor/retry evidence for `REV-0015`.

### Stage 06.3 — M05 private Event creation — 2026-12-07

- Added a responsive create form from the selected calendar date, defaulting to Personal and Private. All-day events submit date-only values; timed events retain IANA timezone, local wall time and explicit UTC offset. DST gaps and invalid end ranges are rejected before POST; repeated local times require the user to select an offset. Unchanged retries reuse the same command ID, errors preserve the form, and confirmed saves refresh the ACL-filtered range.
- Authenticated desktop/mobile PostgreSQL E2E passed (2/2): blank-title validation; a stored event whose first response is lost and a retry returning the same Event ID with one DB row; partner API exclusion; timed Europe/Paris persistence; New York repeated-hour offset selection/persistence; and rejection of a nonexistent DST time without an Event row. Synthetic test data was cleaned in the isolated local database.
- Verification passed: `npm run lint`, `npm run typecheck`, targeted Vitest (3 files / 12 tests), requirements (18/18), production build (108 generated pages/routes), desktop/mobile Playwright (2/2), `git diff --check`, and staged secret-pattern scan (0 findings).
- Source commit `d935848a9977cd17cbb09b7312c178dff2731c12` and DST-overlap E2E commit `9ecb8db` were pushed to `origin/master`; the GitHub commit API confirmed the source SHA. Stage 06.3 closes only the scoped create flow (`P0-M05-02`); Week/Day/Agenda, details/RSVP and remaining M05 P0 families remain open. Stage 06 and the full STAGE 00–15 Goal remain in progress.
- Stage 04 remains `IN_PROGRESS`: M02 implementation is recorded complete, while reviewer-owned `REV-0015` production recurring-schedule and monitor/retry evidence is still absent. No production service or schedule was configured.

### Stage 05 — Photobook canvas locator regression — 2026-12-07

- Scoped Photobook element selectors to `[data-element-type][data-element-id]` so E2E canvas actions do not also match the Advanced Editor layer row. Lint, typecheck, `git diff --check`, and staged secret-pattern scan passed (0 findings). Commit `8be66e2` was pushed to `origin/master`.
- The targeted desktop/mobile Photobook test now proceeds past the duplicate canvas/layer locator and confirms the sticker canvas element. It still fails later in both projects when selecting the newly created blank Page: the Page 2 Simple Editor is disabled and reports “Quyền chỉnh sửa đã thay đổi hoặc phiên đăng nhập đã hết hạn.” The full Photobook UI suite therefore remains unverified; investigate Page 2 editor/collaboration authorization separately. No Stage 05 completion is claimed.

### Stage 05 — Fix selected Page collaboration editor identity — 2026-12-07

- Root cause: the selected Page's `PhotobookCollaborationEditor` and `PhotobookAdvancedLayoutEditor` were siblings with the same React key. Switching Pages could retain the prior Simple Editor alongside the new one, leaving the selected Page editor disabled after its collaboration ticket was rejected.
- Gave each sibling a distinct Page-scoped key. Tightened the browser regression to require exactly one Simple Editor after opening Page 2, verify its Page identity and saved state, persist the Page 2 text, then switch back to Page 1.
- Verification passed: `npm run build` (108 generated pages/routes), `npm run lint`, `npm run typecheck`, and the targeted authenticated Photobook Playwright scenario on desktop and mobile (2/2) against isolated synthetic PostgreSQL database `ourspace_codex0520`. The same scenario continues through private Page ACL, publication, reader navigation, and PDF checks. `git diff --check` passed; staged source/test diff contained no secret material or unrelated files.
- Source commit `5d4097b63724eecc49793a22924536bce0383098` (`fix(m01): isolate selected page editor keys`) was pushed to `origin/master`; `git ls-remote --heads origin master` confirmed the exact SHA.
- Knowns task `OS-D5CQVZ` tracks this correction. This closes only the selected Page editor identity regression; Stage 05 and the full STAGE 00–15 Goal remain in progress. Stage 04 remains `IN_PROGRESS` pending production recurring-schedule, monitoring, and retry evidence for reviewer-owned `REV-0015`; no production service or schedule was configured.

### Stage 05.26 — M01 freeform Advanced Editor text layers — 2026-12-07

- Added an accessible responsive Advanced Editor control that persists a freeform text element as canonical Page JSON. The authenticated endpoint delegates to a version-fenced PostgreSQL command that rechecks current Book/Page editor access and Draft status, preserves existing elements and media usage, supports exact command retries, and writes one receipt, audit event, and outbox event.
- Fixed collaboration to update its stable body element ID instead of the first text layer, and tagged body/canvas text roles so a new canvas layer survives Yjs updates and renders in the Published Reader alongside the body text. The regression coverage checks persistence, snapshot projection, Reader output, and desktop/mobile behavior.
- Verification passed: `npm run lint`, `npm run typecheck`, Vitest 36 files / 176 tests, requirements 18/18, production build (108 pages/routes), focused PostgreSQL integration (2/2), authenticated Photobook desktop/mobile Playwright (2/2), `git diff --cached --check`, and staged secret-pattern scan (0 findings). All integration/E2E actors and data were synthetic and ran against isolated local PostgreSQL; the legacy `ourspace` database was not modified and no production service or real credential was used.
- Source commit `c8422aa1cf125395c94e7703e8b6aa096b4bfd2a` (`feat(m01): add freeform photobook text layers`) was pushed to `origin/master`; `git ls-remote --heads origin master` confirmed the exact SHA. Knowns task `OS-S5Q64K` tracks this slice. The freeform text-layer task is complete, while the broader Advanced Editor P0, Stage 05, and STAGE 00–15 Goal remain in progress. Stage 04 remains `IN_PROGRESS` pending reviewer-owned `REV-0015` production scheduling, monitoring, and retry evidence; no production service or schedule was configured.

### Stage 05.27 — M01 edit freeform canvas text — 2026-12-07

- Added `PATCH /api/photobooks/:bookId/pages/:pageId/elements/:elementId/text` and PostgreSQL command `app_internal.edit_photobook_canvas_text`. It edits only an unlocked `role=canvas` text element in a Draft Book, rechecks current Book/Page ACL including private Page editor grants, fences the Page version, and preserves element identity, role, layout, rotation, lock/visibility state, other elements and M02 media references. Exact command retries return the prior result; changed retries, stale versions, unauthorized actors, and locked elements do not mutate data. The successful command increments versions and emits one receipt, audit event and outbox event.
- Added an accessible responsive text inspector for the selected canvas layer. It retains edits on failure, shows conflict/error status and retries the exact command after an ambiguous response. Authenticated desktop/mobile E2E verifies creation, edit, stable identity/layout, full-page reload persistence, immutable publication snapshot and Reader display.
- Verification passed: `npm run lint`, `npm run typecheck`, `npm test` (36 files / 178 tests), requirements (18/18), production build (108 routes), focused PostgreSQL integration (2/2), and Photobook Playwright (6 passed / 2 conditional failure probes skipped across desktop/mobile). The database tests cover exact/altered retry, stale/unauthorized/locked denial, active private-Page Editor grant, denial after grant revocation without changing text/version, unchanged image reference, and Published snapshot. `git diff --cached --check` passed and staged secret-pattern scans returned 0 matches. All test actors/data were synthetic on isolated local PostgreSQL/Storage; the legacy `ourspace` database and production services were not used.
- Source implementation commit `ff561f0c4aa20ee8f1ceb647caecbc56bbbf8787` (`feat(m01): edit freeform photobook text layers`) and ACL regression commit `d4ad50433bcfb70d6041514bedc6573fe89623f0` (`test(m01): verify private canvas text ACL`) were pushed to `origin/master`; `git ls-remote --heads origin master` confirmed the latter exact SHA. The Build Report update is being committed separately after the source pushes. Knowns task `OS-VBVY63` tracks this slice. Advanced Editor P0, Stage 05, and the STAGE 00–15 Goal remain in progress. The latest review still records `REV-0015` as open; Stage 04 remains `IN_PROGRESS` until its production recurring schedule, monitoring and retry evidence exists. No production schedule was configured.

### Stage 05.28 — M01 Advanced Editor typography — 2026-12-07

- Added authenticated `PATCH /api/photobooks/:bookId/pages/:pageId/elements/:elementId/typography` and PostgreSQL command `app_internal.edit_photobook_canvas_typography`. The command accepts only the approved font families, 8–96 px size, hex color and alignment values; rechecks the current session, active Book/Page Editor authorization (including private-Page grants), Draft state, lock state and expected Page version; preserves text/layout/other elements; returns an exact idempotent retry; and writes one command receipt, audit event and outbox event.
- Added accessible responsive Advanced Editor controls with saved/conflict/error feedback and exact retry. Typography is rendered in the editable canvas, Published Reader and PDF preview. Desktop/mobile E2E verifies changes survive reload and appear in Reader/PDF while text and geometry remain stable.
- Verification passed locally: lint, typecheck, Vitest (36 files / 180 tests), requirements (18/18), production build (108 routes/pages), and authenticated Photobook Playwright (6 passed / 2 conditional failure probes skipped). `git diff --check` passed. Full history scan covered 3,502 blobs with no heuristic secret or sensitive-filename findings; the listed source archive/media were previously approved by the Product Owner. A preceding local focused PostgreSQL attempt was blocked before setup because Docker Engine pipe access returned “Access is denied”. After obtaining access to the local test daemon, the final `MigrationIntegrationTests.test_m01_photobook_sticker_library_command_and_snapshot` rerun passed 1/1 against a fresh isolated synthetic database. GitHub Quality gates run `47780463461` is still running its broader checks; the local task acceptance criteria have passed.
- Source commit `4a24932b6ee3caa047e649ebfed2d41c5642bceb` (`feat(m01): persist photobook text typography`) was pushed to `origin/master`; `git ls-remote` confirmed the exact SHA. No production service, database or credential was used.
- Knowns task `OS-JY90XH` tracks this slice and is complete; all four task acceptance criteria passed. This does not complete all of M01 P0, Stage 05, or the STAGE 00–15 Goal. Stage 04 remains `IN_PROGRESS` because reviewer-owned `REV-0015` still needs an authorized production recurring schedule and monitoring/retry evidence; no production schedule was configured.

### Stage 05.29 — M01 Advanced Editor rectangle and ellipse shapes — 2026-12-07

- Added stable-ID rectangle and ellipse Page elements with accessible responsive controls for fill, border color/width, opacity, position, size, rotation and layer order. Shape creation and styling use authenticated, version-fenced, idempotent PostgreSQL commands that recheck current Book/Page ACL, private-Page Editor grants, Draft state and lock state, and write one receipt, audit event and outbox event.
- Added forward migration `0214_m01_photobook_canvas_shapes.sql` for add/style commands and `0215_m01_photobook_shape_layout_and_state.sql` to extend the existing versioned geometry, transform and element-state commands. Shapes render from the authorized canonical content in the Published Reader and permission-filtered PDF. Collaboration materialization retains shape elements and other page content.
- Verification passed: lint, typecheck, Vitest 36 files / 184 tests, requirements 18/18, production build (108 routes/pages), fresh PostgreSQL integration (1/1), and authenticated Photobook E2E on desktop and mobile (2/2). E2E verified rectangle/ellipse creation, styling, geometry, rotation, layer order, reload persistence, Published Reader and PDF. `git diff --cached --check` passed; staged secret-pattern scan found no matches. Tests used synthetic actors and an isolated local database.
- Source commit `6d403595bf5b5f84a2d0d1b4496ee5805125e7ad` (`feat(m01): add persistent photobook shapes`) was pushed to `origin/master`; `git ls-remote` confirmed the remote SHA. The push-triggered workflow had not appeared in GitHub's run list at report time. Knowns task `OS-R815QS` is done for this slice.
- This completes only the basic rectangle/ellipse slice. Remaining M01 P0, Stage 05 and the STAGE 00–15 Goal remain open. Stage 04 is not signed off: reviewer-owned `REV-0015` still lacks production recurring-schedule and monitoring/retry evidence; no production schedule or service was configured.

### Stage 05.30 — M01 Advanced Editor solid Page backgrounds — 2026-12-07

- Added the versioned `content.background` Page state for a solid hex color, with authenticated `PATCH /api/photobooks/:bookId/pages/:pageId/background` and PostgreSQL command `app_internal.set_photobook_page_background`. The command validates the exact color/reset contract, requires a live session, active Book/Page Editor authorization (including private-Page grants), Draft state and expected Page version, supports exact idempotent retries, and writes one receipt, audit event and outbox event. Reset removes only the background field and preserves every foreground element.
- Added accessible desktop/mobile color and reset controls with conflict/error feedback and exact retry. The background is a separate Page-level object beneath foreground layers, preserved by the collaboration content materializer, reloads from the authorized Page projection, and renders in the Published Reader and PDF.
- Verification passed: `npm run lint`, `npm run typecheck`, `npm test` (36 files / 186 tests), `npm run test:requirements` (18/18), production `npm run build` (108 routes/pages), focused PostgreSQL integration (1/1), and authenticated Photobook desktop/mobile E2E (2/2). Coverage includes set/reset, exact/altered retries, stale/outsider denial, content preservation, reload, Reader and PDF colors. A first E2E attempt caught a test-fixture rewrite that discarded the new background field; the fixture was corrected to preserve page content, and the final desktop/mobile run passed. Staged diff secret-pattern scan found no matches.
- Source commit `ada90ffdb1f878311cb8bb13f03c7ec78d695463` (`feat(m01): persist photobook page backgrounds`) was pushed to `origin/master`; `git ls-remote` confirmed the exact SHA. Knowns task `OS-RQN8S3` is done for this slice. Tests used synthetic data in isolated local database `ourspace_stage0530e2e` and loopback Storage. The shared pre-existing local `ourspace` database still rejects migration because it reports a stored checksum mismatch for `0161_m02_media_export_requests.sql`; its migration history/data were left untouched.
- This slice implements solid-color backgrounds only; it does not complete the full Advanced Editor P0, Stage 05, or the STAGE 00–15 Goal. Stage 04 remains `IN_PROGRESS`: reviewer-owned `REV-0015` still needs production recurring-schedule, monitoring and retry evidence; no production scheduler or service was configured. Next: reread the complete current review findings, then implement the next remaining approved Advanced Editor P0 action in a small tested slice.

### Stage 05.31 — M01 delete and restore canvas text, stickers and shapes — 2026-12-07

- Added authenticated `DELETE /api/photobooks/:bookId/pages/:pageId/elements/:elementId` and same-session `POST .../elements/restore`. PostgreSQL migration `0217_m01_photobook_canvas_element_recovery.sql` validates current session, Book/Page Editor ACL including private-Page grants, Draft state, element type/role, lock state, expected Page version and exact command receipts. It stores the exact element payload privately for 30 minutes, restores at its original array position, and writes one audit/outbox event per successful command. Body text and M02 images remain protected and continue through their owning flows.
- Added accessible per-layer delete controls for eligible text/sticker/shape layers and exact-payload, version-fenced Canvas Undo/Redo. Restore conflicts preserve both stacks and never replace intervening Page content. Fixed the locked-layer trigger to preserve relative ordering while allowing deletion/restoration of another layer before a locked item.
- Verification passed: `npm run lint`, `npm run typecheck`, `npm test` (36 files / 188 tests), `npm run test:requirements` (18/18), production `npm run build` (108 routes/pages), `npm audit --omit=dev --audit-level=high` (0 vulnerabilities), focused fresh PostgreSQL integration (1/1), and authenticated Photobook E2E (desktop/mobile: 6 passed, 2 conditional CI probes skipped). E2E exercised text, sticker and shape delete → Undo → Redo → Undo on a mobile viewport and subsequently verified Reader/PDF output. PostgreSQL coverage includes exact/altered retries, outsider denial, locked/body denial, image/body preservation, exact order restoration and restricted recovery-table access. Synthetic data was used. The prior `ourspace` checksum mismatch remains untouched.
- Source commit `839f8f071aae0448e56e67f6609ccd7e95b48ad8` (`feat(m01): delete and restore canvas layers`) was pushed to `origin/master`; `git ls-remote` confirmed the exact SHA. Knowns task `OS-1XT9FH` is done for this slice. A repeated full-history secret scan exceeded two minutes and was stopped; the prior full-history scan is recorded under Stage 05.28, and the staged source diff was reviewed with no credential patterns or environment files.
- This completes only this M01 canvas delete/restore slice. Remaining Advanced Editor P0, Stage 05 and the STAGE 00–15 Goal remain in progress. Stage 04 remains `IN_PROGRESS`: reviewer-owned `REV-0015` still needs production recurring-schedule, monitoring and retry evidence; no production scheduler or service was configured. Next: reread the complete current review findings before selecting the next approved P0 action.

### Stage 05.32 — M01 Advanced Editor image crop — 2026-12-08

- Added authenticated `PATCH /api/photobooks/:bookId/pages/:pageId/elements/:elementId/crop` and the PostgreSQL command `app_internal.set_photobook_page_image_crop`. It validates finite bounded normalized crop values, current session and Book/Page Editor ACL (including private-Page grants), Draft state, unlocked image type, and expected Page version. Exact idempotent retries return the same result; altered replays conflict. The operation changes only the Photobook image element and preserves the media/variant reference, original bytes, and M02 usage links; it writes one receipt, audit event, and outbox event.
- Added accessible crop and reset controls for desktop/mobile with edit preview, version-fenced save/retry, and Undo/Redo history. The same crop framing renders in the Published Reader and permission-filtered PDF. The E2E checks persistence after reload and verifies source hash/size and M02 usage-link counts remain unchanged.
- Verification passed: `npm run lint`, `npm run typecheck`, `npm test` (38 files / 193 tests), `npm run test:requirements` (18/18), `npm run build` (108 routes/pages), authenticated Photobook desktop/mobile E2E (2/2), Python compile, and fresh PostgreSQL integration `MigrationIntegrationTests.test_m01_photobook_private_create_list_and_opening_page` (1/1). DB coverage includes Owner and active private-Page Editor success; Viewer, revoked grant, locked image, stale version, invalid bounds, and Published denial; exact/altered retries; and publication snapshot preservation. `git diff --check` found no product-source whitespace issue; it reports one trailing blank line in the Knowns-generated task note. Staged secret-pattern scan found no credential or sensitive-filename matches. All test data was synthetic in isolated local services.
- Source commit `b980a74acc64fd32d150af342a2a753c8c21e8ae` (`feat(m01): crop photobook image layers`) was pushed to `origin/master`; `git ls-remote` confirmed the exact SHA. Knowns task `OS-4KF1T1` is done with all four acceptance criteria checked. The existing shared `ourspace` DB was not used.
- This completes only the crop-image slice. Remaining Advanced Editor P0, Stage 05, and the STAGE 00–15 Goal remain in progress. Stage 04 remains `IN_PROGRESS`: reviewer-owned `REV-0015` still lacks production recurring-schedule, monitoring, and retry evidence; no production scheduler or service was configured. Next: reread the complete current review findings and select the next approved P0 action.


## Deployment readiness — M02 export cleanup — 2026-12-08

- Added `.github/workflows/media-export-cleanup.yml` with an hourly serialized schedule, manual dispatch, a ten-minute job bound, and the existing leased cleanup runner. The schedule skips until `M02_EXPORT_CLEANUP_ENABLED=true`; production DB/Storage values are read only from GitHub Actions secrets. `Docs/M02_EXPORT_CLEANUP_DEPLOYMENT.md` records the required secret/variable setup, runtime grants, verification, and disable procedure.
- The workflow has not been enabled or run against production. REV-0015 is `FIXED_PENDING_REVIEW` until production credentials, an observed recurring cleanup, and monitoring/retry evidence are in place. No production service or secret was configured from this workspace.

## Stage 04.141 — M02 secure video playback and Viewer fallback — 2026-12-08

- Added authenticated same-origin `GET /api/media/video/{mediaId}` for browser-playable MP4/WebM. The server uses a dedicated `app_internal.read_media_video_source` function with the current M10 View ACL, reads bounded private Storage bytes with exact size/SHA-256 verification, and resolves authorization plus immutable object binding again before returning bytes. The response is no-store, same-origin, exposes no Storage address, and does not depend on original-download rights. Migration `0224_m02_private_video_source.sql` grants the function only to the application owner/runtime roles.
- Updated Gallery Viewer to fetch video through a short-lived Blob URL and native controls, pause it when the tab is hidden, preserve metadata/favorite/album/context navigation, and omit image zoom/editor actions. Unsupported MIME or failed decoding receives a clear message; Original Download appears only when `canDownloadOriginal` allows it.
- Verification passed: `npm run lint`, `npm run typecheck`, `npm test` (41 files / 206 tests), `npm run test:requirements` (18/18), production `npm run build` (108 routes), focused delivery Vitest (6/6), and authenticated generated-video Playwright on desktop/mobile (2/2). Browser coverage exercised actual synthetic WebM playback through private local Storage, metadata and favorite, next/previous navigation, no-session/foreign denial, decode-failure download allowed for the Owner and absent for a shared Viewer, and mobile width. Tests ran against isolated local database `ourspace_e2e_20261208` with synthetic accounts and media.
- The current upload service still accepts only JPEG/PNG/WebP, so real users cannot upload videos from the existing UI. The browser test registers generated synthetic media directly in the isolated database and therefore verifies Gallery delivery, not M02 video upload. Create a separate M02 upload slice before counting the full Gallery/Upload P0 as complete. Delivery currently buffers the source up to the existing `MEDIA_MAX_UPLOAD_BYTES` limit and the route does not support byte ranges; production sizing and playback performance remain to be evaluated against approved technical configuration.
- Staged changed-file heuristic scan found 0 secret-pattern matches, no sensitive filenames, and no binary review items. `git diff --cached --check` reported the standard trailing blank line in the Knowns-generated task Markdown; no product-source whitespace errors were found. No production services, credentials, or real user data were used.
- Source and Knowns task commit `e237ef69d2a8f0a9042763999074f9b4e27e7293` (`feat(m02): add secure video viewer playback`) was pushed to `origin/master`; `git ls-remote` confirmed that exact SHA. Knowns task `OS-MB0A7K` is done for this video-viewer slice.
- **Stage 04 is not complete.** In addition to the video-upload gap and remaining M02 P0, reviewer-owned `REV-0015` still requires production recurring-cleanup, monitoring, and retry evidence. No production service was configured. Continue with the next M02 upload P0 slice, then reassess all Stage 04 acceptance and review findings.

## Stage 04.142 — M02 validate and upload video originals — 2026-12-08

- Extended the existing authenticated M02 upload queue to select MP4 and MOV alongside JPEG, PNG, and WebP. Server upload-intent validation ties supported MIME types to the original filename extension; the server then validates ISO-BMFF atom boundaries, MP4/QuickTime brand, a `vide` handler, and non-empty media data before checking the exact configured byte limit, SHA-256, and storing the immutable private original. No product duration quota or codec limit was invented.
- Added real upload HTTP coverage for synthetic MP4 and QuickTime containers through the authenticated API and private local Storage. Tests cover MIME/extension mismatch, malformed input, cross-account denial, exact stored bytes and metadata, idempotent retry, and duplicate resolution. Authenticated Upload Queue Playwright passed on desktop and mobile; Gallery delivery and Viewer fallback are covered by Stage04.141. This validator checks container structure and media-track identification; it does not decode codecs, so browser playback remains subject to the existing Viewer fallback.
- Verification passed: `npm run lint`, `npm run typecheck`, `npm test` (43 files / 213 tests), `npm run test:requirements` (18/18), `npm run build` (108 routes), actual M02 video upload HTTP Playwright (1/1), and authenticated upload-queue Playwright (2/2 desktop/mobile). Browser tests used isolated local PostgreSQL/Storage and synthetic MP4/MOV bytes, not production services or user files.
- Changed-source heuristic secret scan found no secret-shaped values; `git diff --check` passed for product and E2E files. No binary or unrelated files were added. The earlier repository history audit remains the baseline; history was not rewritten.
- Knowns task `OS-SYRTKK` is done for this slice. Stage 04 and the overall STAGE 00–15 Goal remain in progress. The latest review summary lists REV-0004, REV-0007, REV-0008, and REV-0015 as fixed pending deployment evidence/independent review: production bucket provisioning, worker supervision, managed-runtime memory/concurrency policy, and scheduled-cleanup monitoring/retry evidence remain unverified. No production service or secret was configured. Reassess remaining M02 P0 and the review findings before declaring Stage 04 complete.
- Source/ task commit `2225c58abcb9b7b472790cf97e2fb7af846ce83a` (`feat(m02): support secure video uploads`) was pushed to `origin/master`; `git ls-remote` verified the same SHA.

## Stage 04.143 — M02 HEIC support investigation — in progress — 2026-12-08

- Re-read approved M02 D01, AC-M02-14, and section 7.5: HEIC is an explicitly approved P0 image format. The current upload queue excludes HEIC and the server intent validator rejects it, so this remains an M02 P0 gap.
- Local Sharp 0.35.5 is linked to libheif 1.23.5 and advertises HEIF input, but this checkout and its installed packages contain no HEIC fixture. Generating a deterministic HEIC fixture through the installed encoder failed with `heifsave: Unsupported compression` for HEVC. This does not establish that HEIC decoding is unavailable; it means real upload/decode/preview acceptance is not yet evidenced. No unvalidated HEIC acceptance or placeholder was added.
- Knowns task `OS-B780BE` remains `in-progress`. Continue by obtaining a legitimate synthetic HEIC fixture or another approved way to generate one, then verify real decode, original-byte preservation, Gallery preview/fallback, authorization, and desktop/mobile upload before completing this P0.
- Stage 04 and the overall Goal remain in progress. The latest review summary also lists REV-0004, REV-0007, REV-0008, and REV-0015 as fixed pending deployment evidence/independent review; no production services or credentials were configured.

## Stage 04.143 — M02 HEIC implementation checkpoint — 2026-12-08

- Added server-side HEIC brand validation and full pixel decode with `libheif-js` 1.23.5. The original is stored byte-for-byte; the decoder output is used only for private previews and WebP edit variants. HEIC upload now works through the M02 queue, Gallery previews, and editor, with owner-scoped SQL preview access. HEIC originals remain eligible for original download through the existing M02 path.
- Added a real CC0 synthetic HEIC fixture (1600×1200, 187,263 bytes; SHA-256 `4d9de558632740b6ba93b5d8624f0c4cf08a541276b310bbb4c28c67d9a49443`) and documented the source and LGPL-3.0 decoder notice. Tests reject MIME/extension mismatch, truncated files, over-limit bytes/pixels, and cross-account preview/variant access.
- Verification passed: `npm run lint`, `npm run typecheck`, `npm test -- --run` (43 files / 215 tests), `npm run test:requirements` (18/18), `npm run build` (108 pages/routes), HEIC HTTP Playwright (1/1), and authenticated HEIC upload/preview Playwright (desktop/mobile 2/2). Local test database required applying migration 0225 because its existing migration ledger has the previously reported 0161 checksum mismatch; no production database was touched.
- Changed-file secret-pattern scan: 0 findings across 19 text files; `.env` is not tracked; `git diff --check` passed. The repository-wide history scan was not repeated in this checkpoint; see earlier history audit. `npm audit --omit=dev --audit-level=high` could not reach the npm audit endpoint from this environment. The committed lockfile already pins `ws` 8.23.1, above the advisory's fixed 8.23.0 release. GitHub Actions Quality gates run 613 is in progress for the pushed commit; record its final result on the next checkpoint.
- Commit `3c336a7451d236db62ef5ef47cbe287e44434911` (`feat(m02): support HEIC media uploads and previews`) was pushed to `origin/master`; GitHub returned the same commit SHA. Knowns task `OS-B780BE` remains in progress pending confirmation of existing M02 export behavior for HEIC. Stage 04 and the full Goal remain in progress. The latest review summary still has REV-0004, REV-0007, REV-0008, and REV-0015 pending production evidence/independent review; no production services or secrets were used.

## Stage 04.143 — M02 HEIC export completion — 2026-12-08

- Confirmed the existing export worker streams original media bytes into private ZIP artifacts and records the MIME type in the manifest. Added `image/heic` and `image/heif` archive extensions so exported originals retain recognizable filenames, plus a worker regression test that checks the exact HEIC source bytes and manifest metadata.
- Revalidation passed: `npm test -- --run src/modules/media-library/media/exports/export-worker.test.ts` (11/11), `npm run lint`, and `npm run typecheck`. The earlier Stage 04.143 checkpoint records full HEIC decode/upload/preview/editor and desktop/mobile checks.
- Commit `7135dfd90adf8f0783936615c70a093637b7b48f` (`fix(m02): preserve HEIC export filenames`) was pushed to `origin/master`; GitHub fetched the same SHA. The source commit's Quality gates run #613 passed all steps. Run #614 was canceled when the Build Report commit superseded it. Quality gates run #615 passed on report commit `c9ead9ceadc919966dc7767d88b440c5f86a8251`, including lint, typecheck, Vitest, requirements, repository audit, npm audit, production build, Playwright, database/migration/runtime, Photobook/Diary, and auth HTTP gates. CI result: PASS.
- Knowns task `OS-B780BE` is done with all five acceptance criteria checked. Stage 04 and the overall Goal remain in progress; reviewer findings REV-0004, REV-0007, REV-0008, and REV-0015 still need the deployment evidence/independent review noted above. No production services or secrets were used.

## Stage 04.144 — M02 isolated Gallery/Viewer E2E and mobile bulk actions — 2026-12-10

- Updated the six Gallery/Viewer specs that opened PostgreSQL directly so they use `OURSPACE_E2E_DATABASE`, matching the application test server and global setup. The full Gallery/Viewer browser matrix now runs against the fresh synthetic database `ourspace_e2e_gallery` rather than depending on the drifted default local database.
- Tightened the multi-select toolbar's mobile sizing so its grid, flex children, labels, inputs and selects can shrink and wrap within the available width. The mobile bulk-tag regression now verifies keyboard focus order and applies the tag with Enter; on a mobile browser the software keyboard shrinks the visual viewport while the layout viewport remains larger, so Playwright's pointer center for the adjacent button can be outside the visible viewport when the input remains focused. The assertion and partial-failure/retry database checks remain intact; no force click or skipped assertion was used.
- Verification passed: isolated Gallery/Viewer Playwright desktop and mobile matrix (14/14), `npm run lint`, `npm run typecheck`, and `npm run build` (109 static pages/routes generated). The default `ourspace` database was not reset or modified. All test accounts/media were synthetic; no production service or credential was used.
- `git diff --cached --check` reported only the expected Knowns-generated task Markdown blank line at EOF; product-source/E2E whitespace checks passed. The changed-file diff was reviewed and includes no `.env`, secret, user data, or test artifacts. A repeat of the full history audit was interrupted after extended execution; the prior repository history audit remains the baseline recorded above and history was not rewritten.
- Commit `55a9afb2618787a1136a9a4e4a0918afb0eff9dd` (`fix(m02): stabilize mobile bulk selection`) was pushed to `origin/master`; `git ls-remote` returned the same SHA. The run passed lint, typecheck, optimized production build, and all 14 targeted desktop/mobile Gallery/Viewer E2E cases on an isolated synthetic DB.
- Stage 04 remains open: REV-0004, REV-0007, REV-0008, and REV-0015 still require the production evidence/independent review described above. No production deployment was performed.
