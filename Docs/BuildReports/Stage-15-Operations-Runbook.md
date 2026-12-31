# Stage 15 — Hướng dẫn vận hành

**Phạm vi ngày 31/12/2026** · Mới duyệt local. Các bước trên đích là kế hoạch chờ phê duyệt. [Bằng chứng đã chạy](Stage-15-Deployment-Handoff.md) · [Quyết định PO](../PO_V1_POLICY_DECISIONS_APPROVED.md) · [Bàn giao và dự toán](Stage-15-Final-Handoff.md)

## 1. Kiến trúc và trách nhiệm

Chưa chỉ định người trực. Các vai trò bên dưới là trách nhiệm đề xuất. Tách riêng tài khoản A/B, project, DB, origin, callback, bucket, outbox, token, lịch, log và khóa mã hóa ở mỗi cột. Preview thiếu cấu hình phải dừng. Cấm fallback sang production. Cấm dùng giá trị thật trong build thử.

| Thành phần, người phụ trách | Local đã kiểm hoặc lệnh gốc | Staging đề xuất | Production đề xuất và phép kiểm |
| --- | --- | --- | --- |
| Release, ứng dụng | Node 20.20.2, Next 16.4.6, npm lock. dev 127.0.0.1:3100, start 127.0.0.1 với port tường minh | Host thử riêng, TLS, giới hạn người truy cập. APP_ORIGIN khớp origin tuyệt đối không slash cuối | Artifact bất biến, proxy HTTPS cùng host tới loopback. GET /api/health phải 200, no-store, status ok. Kiểm tiếp DB, object, session, WS vì health chỉ kiểm process |
| DBA | PostgreSQL 17 cổng 55432. Owner chỉ cho migration, app dùng ourspace_runtime | Project trống, thử quyền và restore riêng | DB riêng, TLS kiểm chứng CA, cấm quyền bảng trực tiếp cho app. Quan sát pool và thời gian chờ |
| Identity | GoTrue 55433, SMTP tới Mailpit 55434, địa chỉ giả | Tenant riêng, allowlist chỉ origin thử và /account/recovery-link, hộp thư test | Tenant đã duyệt, issuer đúng, callback HTTPS đúng host, thử login/MFA/thu hồi. Bật SMTP thật cần duyệt |
| Storage | API 55435, DB vendor riêng. media, media-exports, trip-documents private | Bucket cùng tên trong project riêng, phục hồi chỉ vào namespace mới | Kiểm metadata private, URL trực tiếp bị từ chối, A/B qua app, xóa đúng probe và đối chiếu hash. Không cấp browser khóa server |
| M01 | Yjs/Hocuspocus, `npm run collaboration:start`, ws loopback 1240 | Proxy Upgrade đến tiến trình thường trú, wss riêng | WSS qua TLS. Chặn origin khác trước Upgrade. Thử 2 phiên, rớt mạng, revoke, đồng bộ revision rồi mới báo Saved |
| M02 | Poller Python 3.11 → POST /api/internal/media-export/worker, Next xử lý ZIP. Queue PostgreSQL | Một replica có supervisor, chỉ endpoint nội bộ, job synthetic | Một replica, tối đa một request xử lý đồng thời. Chặn tạo export trước mở traffic. Đo RSS cả Next, poller, cgroup và OOM |
| M05, M08 | Reminders theo session. `npm run worker:m08 -- --once --database ourspace` chỉ trên Docker thử, gọi qua owner | Tách outbox, kênh gửi tắt, đối soát lịch | Chưa có runner M08 từ xa được duyệt. Cần role chuyên biệt chỉ EXECUTE RPC giao và notices, clock DB, dedup. Không dùng owner local ở đích |
| Vận hành | Cleanup một lượt chỉ trong DB tạm đã kiểm. Backup diễn tập offline | Không dùng biến repo production. Lịch riêng tắt | GitHub Actions cleanup chờ duyệt. Backup do operator khác giữ khóa. Theo dõi lần thành công và tuổi bản sao |

### Cấu hình theo tiến trình

Tham chiếu [mẫu](../../.env.example), [Compose](../../compose.yaml), [Auth](../../config/docker/compose.auth.yaml), [Storage](../../config/docker/compose.storage.yaml). Giá trị local trong .env bị ignore hoặc .local do script sinh. Trên đích, vault cấp riêng theo service, không in biến ra log, không chép .env vào image. Bí mật chỉ đưa vào runtime.

| Biến | Phạm vi và kiểm tra |
| --- | --- |
| APP_ORIGIN, SUPABASE_AUTH_URL, SUPABASE_PUBLISHABLE_KEY | Server. HTTPS ngoài loopback, URL Auth có base path API đúng nhà cung cấp. Publishable key theo gateway. Kiểm Origin, cookie Secure/HttpOnly, đăng nhập chéo bị từ chối |
| NEXT_PUBLIC_SUPABASE_URL, NEXT_PUBLIC_SUPABASE_PUBLISHABLE_KEY | Mẫu công khai nếu client cần. Next đóng gói lúc build. Kiểm bundle không mang địa chỉ project khác hoặc khóa đặc quyền |
| DATABASE_URL | Server và collaboration với thông tin runtime riêng từng môi trường. User chính xác ourspace_runtime có password, không query/hash. App dùng TLS ngoài loopback, max 10 **mỗi pool**, connect 5s, idle 30s, statement và idle transaction 10s. Cộng mọi pool của từng process/route, WS max 8, cleanup và dự phòng DBA, đo pg_stat_activity dưới tải |
| RECOVERY_COOKIE_KEY | Chỉ app, 32 byte ngẫu nhiên base64url, khác khóa ký Auth và khác môi trường |
| SUPABASE_STORAGE_URL, SUPABASE_STORAGE_SERVER_TOKEN | Chỉ backend. HTTPS gốc hoặc /storage/v1, không query. Thử gateway với Bearer thực tế của adapter. Không cấp token này cho poller |
| MEDIA_MAX_UPLOAD_BYTES, MEDIA_MAX_EXPORT_BYTES, MEDIA_MAX_IMAGE_PIXELS, MEDIA_DECODE_TIMEOUT_SECONDS, MEDIA_PREVIEW_MAX_EDGE, MEDIA_VIEWER_MAX_EDGE, TRIP_DOCUMENT_MAX_BYTES | Số nguyên dương có kiểm soát. E2E ảnh nhỏ dùng 300000, 2000000 pixel, 5s, cạnh 8/64. Đặt riêng export 524288000 byte để tránh fallback vào hạn mức upload. Trip mặc định 5242880. Phải đo và duyệt các mức đích trước khi dùng |
| PHOTOBOOK_COLLABORATION_WS_URL, PHOTOBOOK_COLLAB_POC_ADDRESS, PHOTOBOOK_COLLAB_POC_PORT | URL trình duyệt và địa chỉ listener nội bộ riêng. Kiểm DB LISTEN trên kết nối phiên bền, dùng đường TLS xác minh đầy đủ cho pool WS |
| MEDIA_EXPORT_WORKER_TOKEN, MEDIA_EXPORT_WORKER_APP_ORIGIN, MEDIA_EXPORT_POLL_SECONDS | Token ngẫu nhiên base64url ≥43 ký tự, chỉ app và poller. Compose ánh xạ origin sang APP_ORIGIN của poller, mặc định host.docker.internal:3100 qua HTTP chỉ local. Đích dùng HTTPS. Poll mặc định 5s, clamp 1–60s |
| MEDIA_EXPORT_CLEANUP_BATCH_SIZE | Chỉ cleanup, mặc định 100, tổng hai hàng đợi 1–1000. Xem ánh xạ GitHub ở mục 4 |

### Chọn host sau khi thử tương thích

- [Vercel Functions](https://vercel.com/docs/functions/limitations) giới hạn request mặc định 4,5 MB, 20 MiB beta trên một số runtime. Response 4,5 MB trừ streaming. Không đưa upload 500 MiB nguyên khối qua đường này. Export ZIP 500 MiB cần thử stream thật, không suy từ giới hạn upload. Fluid mặc định 300 s, Pro tối đa thông thường 800 s (1.800 s beta có điều kiện), RAM Hobby 2 GB, Pro 4 GB.
- [WebSockets](https://vercel.com/docs/functions/websockets) có trên Fluid, ngắt khi hết thời lượng. Hocuspocus hiện là process listen riêng. [Daemons](https://vercel.com/docs/daemons) beta hỗ trợ poller liên tục, tự restart nhưng không nhận inbound, không thay listener. Cần thử reconnect, revision và PG LISTEN nếu đổi cách chạy.
- [Supabase Storage](https://supabase.com/docs/guides/storage/uploads/file-limits) Free tối đa 50 MB, Pro chỉnh đến 500 GB. Kiểm cả mức global và bucket ≥524288000 byte. PrivateStorage.writeStream áp **chung 30 s** cho ghi và đọc xác minh. 500 MiB mỗi chiều cần tổng ít nhất 33,3 MiB/s (~280 Mbit/s) trước overhead, chưa kể đọc nguồn. Đặt máy cùng vùng và đo trên đường thật.
- [Kết nối Supabase](https://supabase.com/docs/guides/database/connecting-to-postgres) direct thường cần IPv6. Username có hậu tố của shared pooler không khớp bộ kiểm username hiện tại, transaction pooling không phục vụ LISTEN lâu dài. Ưu tiên thử direct TLS trên máy hỗ trợ IPv6, xác minh cả đường từ runner GitHub. Không bỏ kiểm tra chứng thư hoặc nới bộ lọc để kết nối.
- [Auth signing keys](https://supabase.com/docs/guides/auth/signing-keys) có khóa bất đối xứng. sessions.sql hiện đòi HS256 và app_internal.auth_verifier đúng issuer. Không tự đổi chế độ ký hoặc đưa signing secret dịch vụ vào DB. Nếu không tương thích, chặn deploy và yêu cầu thiết kế tích hợp có review. Kiểm pgcrypto đúng schema, RLS và quyền owner trước khi chọn DB managed.
- Phương án đo ban đầu là máy 2 vCPU, 4 GiB chạy artifact Next, WS và poller dạng dịch vụ riêng sau proxy, build trên CI. Giới hạn route, rate, số kết nối, bỏ buffering với stream. Không dựa vào RAM máy đề xuất để nghiệm thu. Chưa chọn hay tạo tài nguyên.

<a id="sql"></a>

## 2. Cài mới, nâng cấp và dữ liệu thử

Chạy ở checkout sạch, mạng loopback, volume mới, không có Compose project cùng tên. Kiểm trước `docker compose ls`, `docker volume ls`, port, context Docker và HEAD. Dừng nếu gặp dữ liệu không rõ nguồn. Với project đang bận, dùng bản sao riêng, thay name ở cả hai file Compose và đổi đồng bộ cổng trong harness, không sửa src, migration, assertion hoặc guard. Không cấu hình env trỏ ra ngoài.

```sh
npm ci --legacy-peer-deps
npm run db:start
npm run db:migrate
npm run db:seed
npm run db:migrate
npm run db:seed
npm run db:runtime
python scripts/local_storage.py start
npm run auth:start
npm run build
npm run start -- --port 3102
```

Trước start, cấp biến local như trên, APP_ORIGIN khớp port. Dùng shell khác chạy collaboration và kiểm health. Dừng bằng Ctrl+C, chờ drain, `npm run auth:stop`, `python scripts/local_storage.py stop`, `npm run db:stop` đúng project thử. Nếu có poller, dừng nó trước DB. Script db:* chỉ gọi Docker local, **không** dùng để provision đích cloud.

1. So sánh danh sách file với Git được duyệt. Từ [runner](../../scripts/migrate_db.py), xác minh toàn bộ đường dẫn và thứ tự [manifest](../../db/manifest.json), không thiếu số trong suffix kể cả file chưa áp. Chỉ nhận DB trống về schema ứng dụng hoặc history là prefix liên tục hợp lệ. Kiểm PG17, role creator, pgcrypto tại app_internal, quyền SECURITY DEFINER trên FORCE RLS, search_path cố định. Dừng nếu legacy, checksum khác, file thiếu, khác role hoặc extension. Không sửa lịch sử hay di chuyển extension đang dùng.
2. Chụp backup và thử restore trước thay đổi, chặn ghi, dừng job, drain transaction. Đích được duyệt dùng cùng SQL từ `migrate_db.migration_sql()` bằng kết nối migrator riêng, psql -X, ON_ERROR_STOP=1, TLS verify-full, truyền SQL qua stdin. Runner có transaction, advisory lock 60426901, lock timeout 15s. Không ghi URL hoặc SQL chứa bí mật. Đối chiếu cả grant và dữ liệu policy bổ sung trong provision_runtime.py trước khi mở app.
3. Đọc `SELECT name,checksum,applied_at FROM app_migrations.history ORDER BY name`. So với bảng dưới, chạy lại phải bất biến. Kiểm login runtime, từ chối đọc bảng, RPC đúng chữ ký, đăng nhập, ghi/đọc, revoke và deny A/B. Chỉ sau đó mới xét bật từng worker.
4. Seed local hai UUID cố định không credential, lặp bằng ON CONFLICT. Thử account thật qua signup bằng email giả và password ngẫu nhiên từng lần trong Mailpit. Staging chỉ dùng project thử đã duyệt, lập ledger UUID mới, run ID, bucket/key, job và hash. Tái dùng cùng run ID kiểm chủ sở hữu, dừng nếu trùng không rõ nguồn. Dọn đúng object mới rồi GET deny, thu hồi session, bỏ tenant/DB **chỉ** khi chứng minh toàn bộ là fixture và được phép. Không seed demo production.

| Entry | SHA-256 đã đối chiếu local |
| --- | --- |
| 0000_ourspace_baseline | 8bad6b17058d9d27df6107251324648889da6e4ff049d34ae7fd867eec78dcbf |
| 0001_restore_request_status.sql | d87121c3359d280d28b197f98979e8aec0b319c160038e63f62d31cb19c9dc2d |
| 0002_hide_expired_trash.sql | e0fa3bb2b507564c0c92e8548497bf56fb6469e27f86f3f2cb768ef8b955f1bc |
| 0003_preserve_pre_disconnect_settlements.sql | b72b3214a8e6dc17d649e12d5763b790bf950345e250d10a4962e73fc9bd9446 |
| 0004_platform_enforce_hidden_trash_access.sql | daa6854680548838613f7905889e78ae60e784c8701180dbd30a682af20fba37 |

### OS-0JGV3C · Đối chiếu chuỗi cũ

Đọc [lịch sử 98863d89](https://github.com/MinhQuun/OurSpace/tree/98863d89d18eee82b6ac9f0af77e80791976338e/db/migrations) chỉ để truy vết. Không áp lại. Kiểm [hàm](../../db/modules/media_library/functions/exports.sql), [quyền](../../db/modules/media_library/permissions.sql), [bảng](../../db/schema/tables.sql) trong baseline, sau đó 0001..0004.

| Cũ | Tương đương trong 0000 và cách xác minh |
| --- | --- |
| 0161 | media_library.media_export_jobs, create_media_export_request và list. Kiểm RLS, retry command cho một job, B không thấy export A. Dùng overload JSONB cấp cho runtime |
| 0190 | has_function_privilege cho claim_expired_media_export_artifacts, finish/release_expired_media_export_artifact_cleanup và claim/release/finish_media_export_orphan_cleanup. Kiểm cả sáu EXECUTE và deny bảng |
| 0193 | queue_media_export_orphan_cleanup, chỉ xóa part không còn artifact/checkpoint. Kiểm stale lease và retry |
| 0424 | upload_lease, reserve_media_export_upload(uuid,uuid,uuid), trigger commit_media_export_upload, claim/reclaim, fail library part. Thử lease cũ bị chặn, grace 10 phút, progress không nhân đôi |

## 3. Triển khai, kiểm tra và rollback

1. Ghi ticket duyệt, vùng, đích, người trực, cửa sổ, run ID, SHA Git đầy đủ, lockfile, kết quả Quality, digest artifact và .next/BUILD_ID. Đối chiếu từng job và các bộ ngoài CI. Đóng ingress công khai, đường bypass origin, cron, poller, M08 và kênh gửi. Chặn riêng **POST /api/media/export** kể cả origin. Token worker và biến cleanup không chặn tạo job. Kiểm phản hồi deny và số job không tăng. Chưa có bằng chứng áp rule này tại đích.
2. Sao lưu, thử restore riêng và kiểm schema như mục 2. Đặt candidate ở slot mới, secrets biệt lập. Kiểm TLS, hostname và proxy. Map digest đã ký với SHA, đọc BUILD_ID bên trong instance đang phục vụ rồi so đường asset trả về qua proxy. Health không chứa phiên bản. Không dùng URL preview trỏ DB thật.
3. Giữ quyền truy cập trong nhóm thử. Chạy ma trận [smoke](Stage-15-Deployment-Handoff.md) trên URL thật, cả hai viewport và phiên thiếu quyền, ghi UTC, build, actor giả, expected/actual, status và hash. Kiểm redirect/Auth, Storage, WebSocket reconnect, outbox, ACL sau revoke và log. Ghi số liệu trực trước, trong, sau đổi phiên bản. Dừng nếu dữ liệu lệch hoặc chưa đủ điều kiện. Mở traffic, lịch, export là ba quyết định riêng.
4. Khi rollback, dừng nhận ghi và tạo export, disable scheduler sau phê duyệt, đợi job đã nhận hoàn thành hoặc hết lease. Không khởi động replica mới để đuổi backlog. Drain Next bằng SIGTERM, đợi request dài, đóng WS có reconnect. Giữ nguyên snapshot, journal, queue và artifact.
5. Chỉ chuyển proxy về digest trước **đã kiểm** tương thích schema, verify cookie, callback, TLS, MFA, private deny, revoke, một ghi idempotent và pending jobs. Nếu migration đã commit không đảo được, không hạ version tại chỗ. Giữ maintenance, dựng DB mới từ cặp backup + build tương thích, reconcile mọi thay đổi sau mốc, kiểm lại 0004 và invariants hoặc dùng forward fix được duyệt. 0003 thiếu chặn mục ẩn, không được mở traffic ở đó. Không có bản production đã xác minh để chỉ định rollback tự động.

## 4. M02, lịch và theo dõi

### Worker và phép đo

- Dùng supervisor một replica, tự khởi động khi host reboot, quyền không root, read-only, không lộ token trong argv. Ở local profile Compose có restart unless-stopped. Poller phải tới đúng APP_ORIGIN, kiểm kết nối trước khi bật. Không bind Next ra LAN để thử. POST không token hoặc token cũ phải 401 khi endpoint đã cấu hình. Xoay bằng cách chặn endpoint, drain, đổi token đồng bộ qua vault, restart, thử cũ bị từ chối và mới nhận đúng job, thu hồi hẳn bản cũ. Nếu nghi lộ, chặn ngay, không quay về khóa cũ.
- Bắt đầu bằng DB và Storage chỉ chứa fixture. Ghi snapshot ACL, job và session A/B mới, kiểm bucket private, upload bytes ngẫu nhiên, GET khớp byte, length, SHA-256, deny B và direct public/anon/authenticated, xóa đúng key rồi xác minh mất. Tạo selection qua app hoặc create_media_export_request với session A và command UUID duy nhất. Theo dõi claim, progress, completion, ZIP hash, manifest, TTL, deny B và sau revoke. Khởi động lại poller lúc mất kết nối, kiểm token, không claim lease còn hạn, reclaim sau hết hạn, không double count. Terminal failed không tự quay về queued. Tách retry đường truyền, xử lý lease và retry cleanup.
- Worker claim 120 s, poller chờ HTTP 150 s. Mạng chậm có thể để request trước tiếp tục dù poller đã timeout. Giới hạn endpoint nội bộ còn một xử lý thực, kiểm overlap bằng đo in-flight và thử mạng chậm cô lập. Đừng suy concurrency từ số process. Không làm hỏng job thật.
- Chạy riêng từng `npm run test:m02:rss` (Storage thật, DB giả, >1.400.000.000 rồi >1.800.000.000 byte trống) và `npm run test:m02:rss:synthetic` (>1.400.000.000 byte, hai worker giả). Kiểm `node -p "require('node:os').freemem()"` trước từng lệnh, không ép chạy hoặc bỏ guard. Các bài concurrency chỉ là stress local riêng.
- **Phép bổ sung ACL thật** dùng quy trình selection trên qua đúng Next build và PG runtime. Dùng một object synthetic có kích thước đã hiệu chỉnh theo số byte manifest và ZIP header để artifact đúng 524288000 byte. Đo thử nhỏ trước, tính overhead bằng chênh lệch kích thước và điều chỉnh số chữ số trường byteSize. Kiểm cả kích thước thực từ artifact, hash và download được A, từ chối B. Mẫu RSS mỗi 25 ms cho Next, poller và cgroup từ trước claim tới hết download. Ghi baseline ổn định, peak, delta, bytes, duration, cgroup max, OOM, tải nền và in-flight. Nếu chưa có đủ tài nguyên, không chạy. Sau nhiều lượt hợp lệ, đề xuất RAM ≥1,5 × peak tổng đồng thời cộng tải nền chưa tính, làm tròn lên rồi kiểm lại không OOM. Không tự áp giới hạn khi chưa có số.
- Chỉ xóa đúng object tổng hợp của lượt thử. Đóng từng AC sau khi người độc lập đã xem log lọc và bằng chứng **đúng đích** ở [hồ sơ M02](../ReviewFindings/Stage-04-Media-Library.md).

### Lịch cleanup

[Workflow](../../.github/workflows/media-export-cleanup.yml) dùng UTC `17 * * * *`, timeout 10 phút, contents read, concurrency group m02-media-export-cleanup không cancel lượt cũ. Giờ thực có thể trễ. Không có bộ lọc theo probe. Trước khi bật cần thống kê **toàn DB**, kiểm mọi bản ghi đủ tuổi và bucket đều trong phạm vi được phép. Nếu không cô lập được, dừng. Không gọi RPC claim để xem trước vì hàm thay đổi lease.

- GitHub secrets M02_EXPORT_DATABASE_URL, M02_EXPORT_STORAGE_URL, M02_EXPORT_STORAGE_SERVER_TOKEN ánh xạ lần lượt sang DATABASE_URL, SUPABASE_STORAGE_URL, SUPABASE_STORAGE_SERVER_TOKEN. Biến M02_EXPORT_CLEANUP_BATCH_SIZE mặc định 100. M02_EXPORT_CLEANUP_ENABLED phải đúng chuỗi true. Chỉ operator được duyệt thay đổi. False hoặc bỏ biến chặn lượt sau, phải kiểm lượt đang chạy riêng.
- ZIP hết hạn sau 24 giờ. Claim expired có lease 5 phút. Orphan có lease 120 s. Với upload_lease cần qua grace 10 phút, không còn lease xử lý phù hợp, không có artifact hoặc checkpoint tham chiếu. Xử lý expired trước, orphan chỉ dùng phần batch còn lại. Không đụng file nguồn, lịch sử job, Trash hay backup.
- Tạo một ZIP hết hạn, một còn hạn, một orphan có thời điểm và lease biết trước. Kiểm trước/sau, batch 1 rồi giới hạn đã duyệt. Không lấy dispatch tay hoặc SKIPPED để đóng AC. Cần run ID event schedule success, SHA/attempt, thời gian, counts, object biến mất, active ZIP và source vẫn khớp, history còn. Chỉ mô phỏng mất Storage/DB trên probe riêng, thu biên nhận và ID lượt schedule tiếp theo tự phục hồi.

### Giám sát đề xuất

Chỉ ghi metric tổng hợp gồm giờ UTC, build, môi trường, tên route chuẩn hóa, mã lỗi, số lượng, thời gian và RSS. Không lưu body, query, IP, tên file, ID tài khoản, tên document/room, cookie, token, URL có chữ ký hay SQL thô. Hocuspocus có thể ghi ID phòng khi deny dù quiet. Bỏ log thư viện thô tại nguồn thu, chỉ cho phép các trường nêu trên, kiểm bằng marker synthetic. Không chuyển log ra ngoài. Poller idle không phát heartbeat, cần supervisor và metric lần poll thành công riêng.

| Tín hiệu và ngưỡng thử | Người xử lý đề xuất | Đóng sự cố khi |
| --- | --- | --- |
| Health lỗi 2 lần trong 1 phút, 5xx tăng hoặc callback sai | Release | Đúng digest, health liên tiếp và A/B allow/deny đạt |
| Poll mất >3 chu kỳ khi idle hoặc quá timeout khi bận, backlog tăng 5 phút, queued già nhất >5 phút, lease quá hạn hay lỗi terminal | Trực worker | Một worker, in-flight ≤1, job thử hoàn tất một lần và hàng đợi giảm |
| RSS >80% limit 5 phút, bất kỳ OOM hoặc restart loop | Trực host | Đã đo lại peak có dư địa và không còn OOM |
| Cleanup failed, retryableFailures >0 hoặc không success trong 2 giờ khi lịch đã bật | Trực Storage | Nhận cảnh báo và lượt schedule kế tiếp success có đối soát |
| Backup lỗi, hash sai, tuổi >24 giờ hoặc journal trễ >15 phút | DBA và giữ khóa | Bản tốt mới đã restore riêng và đối soát đủ |

Chưa có người trực hoặc kênh đã duyệt. Biên bản phải có người nhận, kênh, lúc phát, lúc xác nhận, mã sự cố, run trước/sau và kết quả. Không có biên nhận thì chưa nghiệm thu.

## 5. Backup và khôi phục

**Đề xuất, chưa bật và chưa cam kết SLA.** Snapshot DB + manifest object nhất quán lúc 02:00 UTC mỗi ngày, giữ 14 bản ngày và 4 bản tuần. Sao chép object mới và journal bất biến tối đa mỗi 15 phút, kiểm hash sau mỗi lượt, thử restore hàng tháng và trước migration lớn. Mục tiêu RPO 24 giờ cho snapshot, 15 phút chỉ khi journal và delta bytes đầy đủ đã chứng minh, RTO thử 4 giờ. Với revoke, tiền, Letter và Capsule bắt buộc đối soát đến điểm dừng ghi. Thiếu chứng cứ thì tiếp tục khóa. [Backup DB Supabase](https://supabase.com/docs/guides/platform/backups) không thay bản sao bytes. Tách kho, tài khoản và khóa. Người đọc snapshot không có quyền ghi hệ sống, quyền phục hồi chỉ trên đích mới, kiểm truy cập và xoay khóa có phiên giải mã thử.

1. Ghi mốc UTC, SHA, phiên bản PG và migration. Đóng ghi, worker, cron và gửi. Chụp DB nhất quán, role/grant không kèm mật khẩu, ACL, editor/Yjs, publish, lịch, outbox, dedup, command receipts, lease, job, ledger. Liệt kê toàn bộ source, copy, variant, trip-document, snapshot, Letter, sealed asset và artifact còn hiệu lực. Ràng buộc bucket/key phiên bản với length, SHA-256. Mã hóa xác thực, lưu khóa ngoài kho, kiểm nhận ở đích và journal sau mốc.
2. Dựng PG và Storage riêng không có egress gửi. Xác thực envelope, khóa, checksum schema và manifest trước khi nạp. Restore DB theo giao dịch, nạp bytes, kiểm lại từng binding và hash, đếm bảng và lịch sử, kiểm quyền bằng runtime. Kiểm tất cả trip-documents, không chỉ một mẫu. Nếu thiếu hoặc sai, giữ cách ly.
3. Đối soát journal theo thứ tự và ID. Không phục sinh grant, session hay cặp cũ sau Disconnect/Reconnect. Settlement không lặp, recurring expense không tự Paid. deletion_requested không xóa nợ, xác nhận hay đổi balance. Letter, notification và outbox không gửi lại. Quiet Hours và dedup in-app còn đúng. Giữ Seal, Paused, unlock_at, không Reveal sớm hoặc hủy chung đơn phương. Trash 720 giờ, hidden_at không cho đọc/restore, không purge vật lý. Không coi restore request approved là completed.
4. Trên bản sao, thử A/B và C bị từ chối, thử retry command và worker có kiểm soát, đối chiếu không job trùng. Ghi RPO/RTO thực, báo cáo sai biệt và người duyệt. Chỉ sau phê duyệt riêng mới nối lại lưu lượng và worker từng cái. Không ghi đè DB gốc. `npm run test:recovery:artifact` và `node scripts/stage14_system_recovery_drill.mjs` là kiểm chứng local bằng dữ liệu giả.

## 6. Xử lý sự cố

| Sự cố và dấu hiệu | Phụ trách, hành động đầu tiên | Bằng chứng trước phục hồi |
| --- | --- | --- |
| Deploy lỗi, build lẫn phiên bản, health đỏ | Release chặn traffic, giữ log lọc, rollback theo mục 3 | Digest, schema, callback, smoke âm/dương |
| DB timeout, pool cạn hoặc Storage mất object | DBA hoặc Storage chặn ghi và job phụ thuộc, kiểm TLS, pool, ACL và backup. Không retry mù mutation | Đọc ghi mẫu, hash và deny, receipt không trùng |
| Worker im lặng, queue già | Trực worker dừng nhận job mới, kiểm token và supervisor, chờ lease rồi restart một bản | Lịch sử claim, một ZIP hợp lệ, progress đúng |
| OOM, RSS sát trần | Trực host chặn export, giữ counter, giảm tải và đo lại ở bản sao | RSS/limit và mẫu lớn đạt, không chồng request |
| Cleanup lỗi, orphan tăng | Trực Storage dừng lịch khi scope sai, kiểm credential, batch, lease và kết nối. Không xóa tay hàng loạt | Kiểm active/source, run tự động kế tiếp và receipt |
| Nghi lộ secret hoặc log có dữ liệu riêng | An ninh cô lập ingress/egress, hạn chế truy cập log, lưu bằng chứng đã bảo vệ, thu hồi và xoay theo quyền, vô hiệu session bị ảnh hưởng | Khóa cũ bị từ chối, khóa mới đạt, rà soát access và log đã lọc |
| Backup hỏng, manifest lệch | DBA cách ly bản lỗi, giữ bản tốt, xác minh khóa và dựng thử đích mới | Restore hash và journal đủ, không mở lại khi còn khoảng trống |
