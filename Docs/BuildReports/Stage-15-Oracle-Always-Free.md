# OurSpace trên Oracle Always Free · Kế hoạch thử riêng từ xa

**31/12/2026 · Chưa tạo máy, chưa triển khai.** Chủ dự án chọn chuẩn bị phương án Oracle. Phạm vi là một máy thử với dữ liệu giả, trình duyệt ở máy cá nhân truy cập qua SSH. Không cần mua tên miền hoặc mở web công khai. Tắt máy tính cá nhân sẽ ngắt kết nối của bạn. Người khác không thể mở URL loopback từ máy riêng nếu chưa có đường kết nối riêng được duyệt.

## Ba việc chủ tài khoản cần quyết định

1. Vào [Oracle Cloud Free Tier](https://www.oracle.com/cloud/free/) để kiểm tra tài khoản, quốc gia và home region. Oracle có thể yêu cầu thẻ để xác minh. Chủ tài khoản tự thực hiện trực tiếp, không gửi thẻ, mật khẩu, mã MFA hay private key. Không nâng cấp Pay As You Go. Tránh nhầm tín dụng dùng thử 30 ngày với Always Free.
2. Chọn home region có A1 và đường mạng phù hợp. Nếu hết chỗ, thử availability domain khác trong vùng hoặc đợi. Không tạo máy tính phí thay thế. Kiểm tra các tài nguyên khác đang chia sẻ quota.
3. Sau khi xem dự toán trên console, phê duyệt riêng việc tạo VM, network giới hạn SSH, khóa, cài phần mềm, khởi tạo DB trống và chạy staging synthetic. Nếu chưa rõ giá, chưa có quyền hoặc không có nhãn miễn phí thì dừng. Các bước dưới đây dành cho người vận hành sau phê duyệt. Không cần chia sẻ quyền quản trị tenancy.

## Cấu hình mục tiêu và trần chi phí

Đối chiếu [hạn mức Oracle](https://docs.oracle.com/en-us/iaas/Content/FreeTier/freetier_topic-Always_Free_Resources.htm). Dự toán **0 USD phí khởi tạo và 0 USD/tháng có điều kiện** cho hạ tầng thử, không hứa đủ quota, SLA, hay chi phí production.

| Hạng mục | Đề xuất | Cách giữ trong hạn mức |
| --- | --- | --- |
| Compute | Một VM.Standard.A1.Flex ARM64, 2 OCPU và 12 GB, Ubuntu LTS image đủ điều kiện | 31 ngày × 24 giờ = 744 giờ. 1.488 OCPU-giờ và 8.928 GB-giờ so với 1.500 và 9.000 mỗi tháng. Không chạy thêm A1 |
| Đĩa | Một boot volume 100 GB, media thử tối đa 5 GB | Tổng boot và block ≤200 GB, tối đa 5 volume backup được bao gồm. Không tạo volume dư hoặc để sót sau khi bỏ máy |
| Backup | Chưa bật. Bản mã hóa nhỏ nếu được duyệt riêng | Object Storage chung 20 GB. Đo tổng trước khi tải lên. Giả định 5 GB × 2 snapshot + 2 GB journal = 12 GB, không đủ cho chính sách production |
| Mạng | Một VCN, một subnet, SSH giới hạn IP quản trị, dự kiến ≤20 GB outbound/tháng | Kiểm lại IP, egress theo vùng, quyền và giá từng mục trên console. Không thêm NAT trả phí, LB, DNS, domain hoặc log drain |
| Dịch vụ | Self-host trên VM. PostgreSQL 17, GoTrue, Mailpit, Storage file, Next và Hocuspocus | Không cần Supabase Cloud hay Vercel cho thử nghiệm này. Mailpit chỉ nhận thư giả. Không dùng cơ sở dữ liệu hay hộp thư thật |
| Vận hành | Log tối thiểu tại máy, không cảnh báo ngoài, không bật scheduler | Không bao gồm thời gian quản trị. Kiểm counter và chi phí sau dựng. Chưa có phương án HA. Oracle có thể thu hồi máy nhàn rỗi, không tạo tải giả để giữ máy |

## Gói chuẩn bị và ranh giới truy cập

Gói offline OurSpace-OCI-trial.zip gồm source chọn lọc từ 0e853b25, mẫu biến không có bí mật, hướng dẫn và công cụ kiểm tra. Xác minh SHA-256 toàn ZIP theo biên bản bàn giao trước khi giải nén vào thư mục trống. Chạy `python3 preflight.py` tại thư mục giải nén để kiểm hash, hệ điều hành, công cụ và cổng. Lệnh không tạo tài nguyên. Dừng khi có BLOCK. Phải kiểm thủ công quota và quyền kể cả khi script đạt. Các liên kết hồ sơ bổ sung tra trong repo gốc.

Chỉ cho operator dùng hai tài khoản giả. Giữ kín đường vào ứng dụng. Chặn riêng POST /api/media/export ở proxy trước khi cấp quyền cho bất kỳ ai khác và kiểm tra không tạo job. Tắt poller không chặn endpoint này. Không chuyển tiếp cổng quản trị cho người dùng khác. Xác minh fingerprint qua kênh quản trị độc lập và đăng ký host key đã kiểm trong known_hosts trước khi dùng StrictHostKeyChecking=yes.

**Trong ZIP**, chỉ riêng config/docker/compose.auth.yaml và scripts/local_auth.py đã đổi cổng Auth, Mailpit, issuer, redirect và allowlist về phương án 13102/17433/17434. Không dùng lại cấu hình mặc định trong repo cho hai tệp này. Chưa cấp secret, chưa tạo .env. Khi được duyệt riêng, dùng các biến trong [bảng vận hành](Stage-15-Operations-Runbook.md) với APP_ORIGIN và OURSPACE_APP_ORIGIN trỏ http://127.0.0.1:13102, SUPABASE_AUTH_URL trỏ http://127.0.0.1:17433, PHOTOBOOK_COLLAB_POC_PORT=11240 và PHOTOBOOK_COLLABORATION_WS_URL trỏ ws://127.0.0.1:11240. Lệnh khởi động web trong gói là `npm run start -- --port 13102`. Preflight chỉ đọc, không tự cài hay khởi động dịch vụ. Trong gói giải nén, tra Operations.md cho runbook, variables.example cho tên biến. Gói không bao gồm toàn bộ bộ kiểm thử, không dùng thay checkout để chạy Quality.

## Kiểm tra tương thích đã thực hiện

Ngày 31/12 dùng `docker buildx imagetools inspect` với đúng digest của [Compose](../../compose.yaml), [Auth](../../config/docker/compose.auth.yaml) và [Storage](../../config/docker/compose.storage.yaml). Bảng ghi 12 ký tự đầu của digest con. Đây là kiểm manifest, chưa chạy Linux ARM64.

| Image | Linux ARM64 |
| --- | --- |
| postgres:17-alpine | Có, a717692f9448 |
| supabase/gotrue:v2.197.0 | Có, 3439d5affb9e |
| supabase/storage-api:v1.81.0 | Có, a1249fe15965 |
| axllent/mailpit | Có, 846fbb9d54be |
| python:3.11.18-slim ghim trong profile media-export-worker | **Chỉ amd64** cho digest 807598ca5fc2. Giữ profile tắt. Tag cùng phiên bản có digest ARM64 9c504e2d8eba, chưa thẩm định, không tự thay |
| Next và sharp | Lockfile có @next/swc-linux-arm64-gnu, @img/sharp-linux-arm64 và libvips. Phải npm ci và build lại trên ARM, không chép node_modules hoặc .next của Windows |

## Kết nối và kiểm thử khi đủ quyền

- Tạo một compartment thử, giới hạn người vận hành vào đúng VM, network và volume. Không dùng toàn quyền tenancy. Xác minh public key của người quản trị, tắt đăng nhập SSH bằng mật khẩu. Kiểm **tất cả** security list, NSG và firewall host, cả IPv6. Chỉ cho TCP 22 từ đúng IP quản trị /32, bỏ luật mặc định cho cả Internet. Không public cổng ứng dụng, Docker, DB, WebSocket, Auth, Mailpit hay Storage. Nếu đổi IP phải cập nhật rule có duyệt.
- Trên máy thử mới được duyệt, dùng thư mục giải nén riêng và `umask 077`. Không tải .env, .local, .git hoặc dữ liệu máy phát triển. Sau khi preflight đạt, kiểm Docker context trỏ đúng VM và xác nhận không có project hoặc volume trùng tên. Dùng Python 3.11+ có lệnh python trong môi trường ảo. Làm theo [setup](Stage-15-Operations-Runbook.md#sql) trong Docker local của VM. Bỏ hai lệnh seed nếu đăng ký trực tiếp qua Mailpit. Dừng trước start để cấu hình biến và bí mật mới theo bảng vận hành. Không dùng runner local để trỏ tới DB managed.
- **Dùng đúng cổng trong ZIP** cho cả hai đầu tunnel. Trên VM, đặt APP_ORIGIN và OURSPACE_APP_ORIGIN theo web 13102 trước khi tạo Auth. Kiểm API_EXTERNAL_URL và GOTRUE_JWT_ISSUER ở Auth 17433, redirect về web 13102. Mailpit 17434, WS 11240. Cấu hình đã đổi trong gói. Nếu cổng bận thì dừng. Xác minh listener loopback bằng `ss -lnt`. Dùng `npm run start -- --port 13102` thay lệnh start chung trong runbook. Chạy `npm run collaboration:start` trong phiên khác với biến dành cho WS. Chỉ chuyển tiếp 4 cổng dưới đây, không chuyển tiếp DB và Storage.
- Phương án tránh trùng cho máy hiện tại dùng web 13102, WS 11240, Auth 17433 và Mailpit 17434 ở phía người dùng và VM. Đổi đồng bộ các cổng loopback Auth/Mailpit trong Compose riêng, API_EXTERNAL_URL, GOTRUE_JWT_ISSUER, issuer trong script local_auth, callback, APP_ORIGIN, OURSPACE_APP_ORIGIN, SUPABASE_AUTH_URL, PHOTOBOOK_COLLAB_POC_PORT, PHOTOBOOK_COLLABORATION_WS_URL và port start. Chỉ chuyển tiếp 4 cổng này, không chuyển tiếp DB và Storage. Không dùng cổng 3100 mặc định làm redirect. So sánh cấu hình cuối, xác nhận host và binding bằng ss trước khi thử.
- [SSH cho Ubuntu](https://docs.oracle.com/en-us/iaas/Content/Compute/Tasks/connect-to-linux-instance.htm) dùng user ubuntu. Kiểm fingerprint qua kênh quản trị, tạo alias SSH riêng `ourspace-trial` có HostName, User và IdentityFile trỏ private key chỉ nằm trên máy cá nhân. Lệnh [chuyển tiếp](https://man.openbsd.org/ssh.1) sau chỉ dùng khi cấu hình cổng thay thế đã khớp. Chạy trên Windows, giữ phiên mở.

```powershell
ssh -N -o ExitOnForwardFailure=yes -o StrictHostKeyChecking=yes -L 127.0.0.1:13102:127.0.0.1:13102 -L 127.0.0.1:11240:127.0.0.1:11240 -L 127.0.0.1:17433:127.0.0.1:17433 -L 127.0.0.1:17434:127.0.0.1:17434 ourspace-trial
```

- Trình duyệt hồ sơ riêng, chỉ dữ liệu giả. Kiểm /api/health, /account, đăng ký A/B ở hai profile, xác minh email tại Mailpit chỉ dành cho operator. Không chia sẻ tunnel Mailpit hoặc khóa quản trị. Kiểm login, MFA, pairing, ảnh riêng, revoke và WS. Token `local_storage.token` hết hạn sau 900 giây. Demo ngắn cần cấp mới qua quy trình server sau khi drain. Chưa phù hợp chạy lâu dài. Không tự bật export, scheduler hay email thật.
- Ghi SHA, ID artifact ARM, giờ, RSS, billing và kết quả sau khi chạy. Nếu lỗi, đóng tunnel, dừng process thử, chặn ingress, giữ volume để điều tra. Khi được duyệt bỏ môi trường, kiểm đúng compartment, VM, boot volume, backup, IP và tài nguyên dư, thu hồi quyền, xác nhận không còn khoản tính phí. Không tự xóa hoặc hạ cấp hệ thống khác.

**Chưa có URL đang hoạt động.** Đây là phương án riêng cho một người vận hành thử hai tài khoản. Truy cập trực tiếp bằng điện thoại hoặc cho hai người thật cần thiết kế mạng, bảo vệ truy cập và phê duyệt riêng.
