# Stage 15 — Staging/deploy & final handoff

**31/12/2026 · IN_PROGRESS · EXTERNAL_BLOCKED · RELEASE_READY: NO**

[Hướng dẫn vận hành](Stage-15-Operations-Runbook.md) · [Bàn giao](Stage-15-Final-Handoff.md) · [Audit](../ReviewFindings/Stage-15-Deployment-Audit.md) · [Stage 14](Stage-14-Release-Report.md)

## 15.01 · OS-Z5TDDQ · Cài đặt, migration và quay lui

Mốc nghiệm thu local bao gồm cài sạch, nâng cấp có dữ liệu mẫu, chạy lại không đổi lịch sử, kiểm quyền cho phép/từ chối và phục hồi tách biệt. Phạm vi M02 gồm M02-D14, P0-M02-08, AC-M02-54/56. Các mục vận hành khác chưa có ánh xạ BRD trực tiếp (`unmapped`). Mọi giờ dưới đây dùng ICT (UTC+7), người chạy Codex. Không sử dụng tài khoản hay dữ liệu thật.

- 08:13 · Windows, PowerShell, Node 20.20.2, Python 3.11, Next 16.4.6, Playwright 1.64.1. Nhánh `master` sạch. HEAD, upstream, origin/master và `git ls-remote --heads origin master` cùng `0e853b25a4e2d6324a304860d79b5711613b74cd`. Chỉ Docs và Knowns khác source `dc6df75f99b5691fa64f918c13b48db5eecf5cc7`.
- 08:14 · Đã xem [Quality #814](https://github.com/MinhQuun/OurSpace/actions/runs/52719892337) qua ego-browser, đối chiếu GitHub Actions API, attempt 1, workflow_dispatch, đúng source trên master, 11m52s. Thành công 9/9 gồm static-checks (426/426), postgres-1..4, e2e-content, e2e-business, e2e-security, verify. `quality_postgres.partition(discover())` cho 77 + 57 + 73 + 75 = 282, khớp [hồ sơ](Stage-14-Release-Report.md). Không chạy lại full test:db hoặc dispatch trùng. CI không bao gồm hai thư mục media-library, cross-module và diễn tập restore toàn hệ thống. Đây là CI của source, không gán cho commit tài liệu.
- Đọc lại bốn CSV bằng `python scripts/stage14_matrix.py` trên cả hai nền tảng. 86/86 P0, 763/763 AC, 40/40 E2E, Dxx 244 PASS + 3 NOT_APPLICABLE_WITH_REASON. Đây là sổ nghiệm thu Stage 14, không phải kết quả chạy lại toàn bộ trong Stage 15.
- 08:15–08:17 · Tách cây build từ git archive của HEAD, không sao chép .env hoặc .local. Dùng dependency cục bộ cùng lockfile. Sandbox chặn junction Turbopack sau 20,1 s. Chạy lại có quyền tạo junction, `CIRCLE_NODE_TOTAL=3 npm run build` PASS **182/182** trong 39,54 s, BUILD_ID `6HLNEj2eGzZ62VgXx0EUz`. Next cảnh báo nhiều lockfile do thư mục thử nằm trong repo. Không có thay đổi src hoặc db.
- 08:17–08:19 · Hai project Compose tạm mới, PostgreSQL 17, GoTrue 2.197.0, Mailpit, Storage API 1.81.0 với DB riêng. Chỉ thay tên project và cổng trong **bản sao** cấu hình/harness local (55432–55435 → 16432–16435). Cổng 56435 bận, đã bỏ trước khởi tạo. Các container có sẵn giữ nguyên. Chạy lần lượt local_db.py start → migrate_db.py → seed_local.py → migrate_db.py → seed_local.py → provision_runtime.py → local_storage.py start → local_auth.py start, **24,93 s PASS**. Không có mật khẩu demo trong seed.
- DB tạm thứ hai từ template0 dùng `migrate_db.migrate(directory,db)` với bản sao nguyên văn 0001..0003, seed, tạo bản sao trước nâng cấp. Chạy runner đầy đủ hai lượt, cả tên, checksum, applied_at bất biến ở lượt sau. Còn hai tài khoản. Bản trước nâng cấp giữ bốn entry và hai profile. Đã bỏ đúng hai DB thử và kiểm catalog không còn, 7,20 s. Đây là kiểm tra điểm quay lui dữ liệu, không cho phép đưa bản cũ thiếu 0004 phục vụ người dùng.
- Role ourspace_runtime không superuser, createdb, createrole, bypassrls hay inherit. Catalog M02 có 17 bảng, 15 RLS, 12 FORCE, **0/17** cho runtime SELECT/INSERT/UPDATE/DELETE trực tiếp. Hai bảng không RLS là album_media_order_sequences và media_export_orphan_cleanup. Sáu RPC claim/release/finish, queue orphan và reserve upload có EXECUTE. Ba hàm purge bị từ chối. Xem [ánh xạ SQL](Stage-15-Operations-Runbook.md#sql).
- 08:19 · `local_storage.provision_private_bucket` và probe riêng dùng `integration_storage.request`. Mỗi bucket nhận khóa UUID mới và 4.096 byte ngẫu nhiên tổng hợp. GET server khớp từng byte, length và SHA-256. Cả hai đường object và public trả 400, không xuất bytes cho không token, anon, A, B (16/16 deny). DELETE chính khóa vừa tạo, GET server sau đó 400 không có payload. Thời gian chung upgrade, catalog và probe 7,85 s.

| Bucket private local | SHA-256 dữ liệu giả |
| --- | --- |
| media | `1774f01aa1e91d124df2f51d59e56d90f28f9b7149dfce0461a31070d9c9028f` |
| media-exports | `fe4d4ca4f1a2f926524b76565d0acd50d47928c12db5b53e336236bcea21ab52` |

Dữ liệu 4.096 byte mỗi probe là một UUID 16 byte lặp 256 lần. A/B ở phép thử đọc trực tiếp là hai subject JWT authenticated ngẫu nhiên. Các kiểm tra session A/B thực qua app và RPC ghi riêng bên dưới.

## 15.02 · OS-ZN61EV · Smoke trên bản production local

31/12/2026, 08:18–08:32 ICT. Chromium 156.0.8078.4, Desktop Chrome 1280×720 và Pixel 7 mô phỏng, không phải điện thoại thật. Playwright một worker mỗi lượt, không trace. A là chủ, B là partner hoặc người chưa được cấp quyền, C là outsider. Fixture riêng theo kịch bản. Không dùng kết quả này để xác nhận staging hoặc production.

| Lệnh / nhóm thử | Kỳ vọng và kết quả quan sát | Số ca đạt sau đối chiếu |
| --- | --- | ---: |
| Playwright auth.config.ts, identity auth-ui, mfa-ui, pairing-ui, security-activity, notifications, privacy-center | A/B đăng ký, xác minh thư ở Mailpit, login, MFA, logout, pairing và Disconnect bằng ba phương thức, Privacy Inspector, Quiet Hours, từ chối nguồn mất quyền | 16/16 |
| auth.config.ts HTTP, grep MFA HTTP, verified login, permission Inspector HTTP | Thay session, cookie cũ sau logout bị chặn, Inspector kiểm quyền lại | 3/3 · 12,9 s |
| media.config.ts, photobook, plans, source-links, attendance, calendar, goals, expenses-splits, settlements-refunds | Private mặc định, A/B đồng chỉnh sửa ảnh và chữ, reconnect không replay, revoke ngắt truy cập. Plan/Trip liên kết M05 không trùng ID, DST/RSVP, Trash và restore. Goal mất quyền, chống giả mạo approval, settlement chỉ receiver xác nhận | 26/26 |
| python scripts/m08_browser_tests.py | Seal, pause khi Disconnect, reconnect có xác nhận, giữ bí mật trước Reveal, hủy chung cần đủ chữ ký | 12/12 · 58,9 s |
| python scripts/m09_browser_tests.py | Comment hai cấp, Mention, ACL, retry, thu hồi, khôi phục | 8/8 · 18,7 s |
| node scripts/run_stage14_e2e.mjs all · cross-module | E2E-31 A/B/C, E2E-34, session revoke, không purge vật lý, parity và hardening | 8/8 · 14,8 s |
| Cùng lệnh · media-library | 11 HTTP và 52 ca desktop/mobile. Upload, xem, tải, chia sẻ/revoke, Trash, Gallery queue ZIP, export metadata, chỉnh sửa và video | 63/63 · 4,6 phút |

**136 ca riêng biệt đạt sau khi chạy lại đúng phần thiếu.** M01 AC40 đo 40/40 mẫu mỗi viewport <2 giây, p95 desktop 221,8 ms, mobile 222,89 ms. Đối chiếu thêm [ma trận Stage 14](Stage-14-AC-Traceability.csv) cho trạng thái save và ACL. Không suy tốc độ Internet từ loopback.

- Lượt Auth 111,70 s đạt 14, timeout khi chờ Link mời và ERR_NO_BUFFER_SPACE trên mobile. Lượt business 173,76 s đạt 18, 6 lỗi (worker crash, tab crash hoặc không thấy Concurrent image), 2 chưa chạy. Windows báo OutOfMemory, Docker errno 1455. Chuyển sang chạy tuần tự, GOMAXPROCS=2 cho CLI Docker, không đổi assertion hoặc timeout Playwright. Chạy lại mobile pairing recovery và Privacy Center 2/2 (12,2 s), desktop 2 Goals, 2 finance, 3 calendar và concurrent image/text 8/8 (40,5 s). Không có ca bị bỏ khi tổng hợp.
- PostgreSQL lượt đầu lỗi tài nguyên 14,19 s. Lượt riêng `python scripts/integration_db.py` với 5 bộ lọc -k cho worker_lease, failed_library_part, stale_upload, expired_export_artifact, request_acl đạt **5/5** trong 52,21 s. 08:32 · `npm run test:m02:artifact-live` 4/4 (16,83 s), `test:m02:storage-race` 2/2 (1,70 s), `test:storage` 7/7 (3,38 s). Các bài live dùng PostgreSQL và Storage tách biệt.

## 15.03 · OS-C4EG1V · Worker và phục hồi

- 08:22 · Probe Python tạm trên DB riêng hoàn tất job đầu, sau restart health hết thời gian chờ 1 giây. Dừng đúng tiến trình thử còn lại. Chỉ sửa harness để tiếp tục chờ readiness có giới hạn với TimeoutError như lỗi mạng. 08:31 · Lượt mới **PASS 21,04 s** (21,74 s gồm teardown). Next start production, poller scripts/media_export_worker.py, PG runtime và Storage thật trên loopback. Health 200 no-store. Thiếu bearer và dùng token cũ sau xoay đều 401.
- A đăng ký source 65.536 byte ngẫu nhiên, tạo hai selection riêng. Poller tự xử lý job đầu, dừng và khởi động lại thủ công, thử endpoint chưa sẵn sàng rồi tự kết nối lại. Claim trước cho job 2, reserve upload qua role runtime, từ chối claim khi lease còn hiệu lực. Mô phỏng quá hạn chỉ với timestamp fixture, reclaim attempt 2. Mỗi job completed, exported/skipped = 1/0. RPC read của A có artifact và B 0 hàng. GET qua Storage server, kiểm manifest hiện diện, CRC, bytes nguồn và SHA hai ZIP 66.379 byte. SHA-256 lần lượt `df3d33c91904d86ea204e3ead39b15552c5954ccd0ad265891101f92c1406aaf` và `d248bfe4983f42f8d50cbe45250a0c01c14f8a907e1ecaff7fe27e4ee735da78`. Không tính đây là phép đo 500 MiB hoặc test supervisor.
- `node scripts/media_export_cleanup_worker.mjs --limit 1` ở DB thử. Lượt trong lease và trong grace đều 0/0. Mô phỏng orphan 11 phút và ZIP quá hạn. Lỗi Storage trên loopback cô lập trả exit 2, retryableFailures=1, object còn. Hai lượt tay mới dọn lần lượt 1 expired rồi 1 orphan. Kiểm mất đúng hai key, giữ source, ZIP còn hạn đúng hash, hai job còn. Đã dọn fixture. Không có lịch hoặc cảnh báo thật.
- 08:24 · `node scripts/stage14_system_recovery_drill.mjs`, run `67b4dff47843`, PASS 17,732 s (20,51 s gồm teardown). Backup 806 ms, restore 2.221 ms, reconcile 90 ms. 203 bảng kể cả ledger, 5 entry, 6 object 521 byte, dump 3.754.583 byte, envelope 5.036.921 byte. Cách ly ghi và kênh gửi, dùng bản sao mới. Nhật ký xác minh sau snapshot không mất bản ghi đã đối soát trong fixture.
- 7 lỗi thử gồm sai khóa/envelope, thiếu asset, sai hash, schema lệch, journal sai, restore bị ngắt (EOF dự kiến và rollback sạch), mất Storage. 10 kiểm tra gồm ACL không hồi sinh và C bị chặn, Published/Seal bất biến, Letter/notification không lặp, FX settlement và retry, recurring không tự Paid, export lọc sau revoke, copy độc lập, Trash 720 giờ và ẩn, TTL/orphan/progress, restore request approved chưa completed. Không chứng minh CDC, toàn bộ file thật, RPO/RTO đích hoặc rollback traffic.
- 08:29–08:32 · [Kế hoạch Oracle Always Free](Stage-15-Oracle-Always-Free.md) theo lựa chọn chủ dự án. Kiểm manifest chỉ đọc, không có phiên OCI được dùng. Gói thử offline có preflight, không có .env. Không triển khai hay mở mạng.

<a id="rss"></a>

## Bộ nhớ và chất lượng · OS-VA3EQ0

08:32:31 · Hai preflight đầu thiếu RAM (1.382.547.456 và 1.382.604.800 byte). Chờ kết thúc kiểm tra, chỉ dừng Auth và Mailpit của project tạm. Không dừng chương trình người dùng, không bỏ guard. Giới hạn sau đây là điều kiện của test, không phải limit production.

| Thời gian ICT | Lệnh hoặc phép đo | Baseline → peak, delta theo byte | Kết quả |
| --- | --- | --- | --- |
| 08:34:20 | npm run test:m02:rss:synthetic | 53.264.384 → 59.310.080, +6.045.696 | PASS 1/1, 10,24 s. RAM trống 1.559.568.384. Hai worker giả, nguồn 522.190.848 byte mỗi worker |
| 08:35:00 | npm run test:m02:rss -- -t "measures a maximum export" | 60.862.464 → 133.230.592, +72.368.128 | PASS 1, SKIP 1 do lọc, 34,95 s. Trống 1.549.230.080. Một worker, Storage thật, ACL giả. Nguồn 524.287.132 byte, ZIP 524.288.000 |
| 08:36:29 | Next production local, 1 poller, 1 job, PostgreSQL và Storage thật | Next 120.143.872 → 164.732.928, +44.589.056. Python 20.533.248 → 20.537.344, +4.096 | PASS local. Job completed attempt 1, progress 1/0 sau 20,919 s. Tải xong sau 30,312 s từ enqueue. 985 mẫu WorkingSetSize, chờ 25 ms giữa mẫu, không đo cgroup |

Lượt tích hợp ban đầu dừng khi còn 1.095.270.400 byte sau khởi động Next. Lượt mới đủ 1.581.617.152 byte ngay trước tạo nguồn. Harness local tạm max15.py dùng quy trình [mục 4](Stage-15-Operations-Runbook.md). Đăng ký trực tiếp binary synthetic lặp chunk 65.536 byte, kích thước 524.287.153, qua Storage và register_media. Không phải upload ảnh từ UI. Cộng overhead ZIP 847 byte. Session A/B synthetic độc lập, RPC runtime enqueue, B đọc 0 dòng và GET 404, A GET 200 qua /api/media/export/{jobId}, nhận đúng 524.288.000 byte, SHA-256 `2c6a11a652b759a7572092c9e53bbf7a359bda4cd57e38c0bfdba741639b01d1` khớp metadata. Xóa đúng key rồi xác minh GET 400/404. Reviewer review_stage15 chấp nhận riêng số đo một job local. Không đủ cơ sở đặt RAM cho host.

08:32–08:34 · Kiểm kê `node scripts/check_quality.mjs` 14,29 s PASS (8 worker, 20 gate, 242 cặp project/test và 1 probe lỗi). `npm run lint` 49,23 s, `npm run typecheck` 6,07 s, `npm test -- --maxWorkers=2` 73 file 426/426 trong 17,28 s, `npm run test:requirements` 27/27 trong 3,62 s và `npm run test:recovery:artifact` 5/5 trong 0,75 s, tất cả PASS.

08:40:02 · RAM trống 2.199.191.552 byte, vượt guard 1.800.000.000. `npm run test:m02:rss -- -t "measures two concurrent maximum exports"` PASS 1, SKIP 1 do lọc, 65,05 s gồm khởi động (Vitest 63,74 s). Storage Docker thật, SQL giả, mỗi nguồn 524.287.132 byte, mỗi ZIP 524.288.000 byte. RSS 60.981.248 → 130.621.440 byte, tăng 69.640.192 byte (66,4 MiB). Hai lần lọc bổ sung nhau, đủ 2/2 ca khác nhau. Đã giải quyết thiếu RAM cho benchmark local. Đo limit, OOM và headroom một job ở đích vẫn EXTERNAL_BLOCKED.

## Gói thử và quay lui build

- 08:39 · Gói local (SHA cuối sau khi đồng bộ hướng dẫn cổng và liên kết, so byte toàn bộ 810 tệp ngoài hai tài liệu với bản đã build) `.local/Oracle-OurSpace-0e853b25/OurSpace-OCI-trial.zip` 1.714.999 byte, SHA-256 `f380df907ad247a7d54c6b52d3201ed668e5508fdd6a7381c5f228daa404d164`. Danh mục 812 tệp có checksum, quét secret đạt. Source chọn lọc từ git archive 0e853b25, chỉ thay cổng ở hai tệp Auth trong bản sao theo [hướng dẫn](Stage-15-Oracle-Always-Free.md). Preflight dừng đúng trên Windows do cần Linux ARM64 và cổng 55432/55435 đang dùng. Build lại bản giải nén trên Windows đạt 182/182 trong 36,44 s. Chưa kiểm thử trên OCI.
- 08:41:07 · `switch.py` tạm chạy Next trên loopback, DB cô lập có đủ năm entry đến 0004. Đổi BUILD_ID `6HLNEj2eGzZ62VgXx0EUz` → `37bRTWkGrWVj5bh88AyOo` từ gói → bản đầu. PASS tại 7,00 / 9,53 / 11,59 s cộng dồn. Kiểm health, SSR /account và phiên giả. Phiên hoạt động qua lần đổi đầu, bị thu hồi ở bản thứ hai và không hồi sinh khi quay lại. Cùng source, cùng schema, chưa chứng minh quay lui release cũ hoặc đổi traffic đích.
- Đã dọn hai project os15db0817 và os15st0817. Kiểm lại Docker không còn container, volume hoặc network của hai project. Các project có sẵn được giữ nguyên.
- Mốc tổng kết local tra bằng `git log -1 --format=%H --fixed-strings --grep="Stage: 15.03"`. Biên bản SHA sau commit lưu cạnh ZIP trong Checkpoint.md. Không push, không dispatch Quality mới cho tài liệu.

## Phạm vi được duyệt

GitHub chưa có deployments, environment, webhook, secrets hoặc variables ở cấp repo tại lúc kiểm. GitHub Apps có Vercel, dashboard cần đăng nhập. Chưa xác minh liên kết nhánh. Chủ dự án xác nhận ngày 31/12 **chỉ local, giữ push**, chưa duyệt chi phí, cloud, production, lịch hay cảnh báo. Không có URL staging/production được xác minh. Không gắn nhãn V1.0. Không sửa biến GitHub hay kích hoạt bất kỳ lịch nào.
