# Stage 15 — Bàn giao vận hành và chi phí

**Quyết định 31/12/2026 · Chỉ kiểm chứng local.** [Báo cáo chạy](Stage-15-Deployment-Handoff.md) · [Quy trình vận hành](Stage-15-Operations-Runbook.md) · [Đánh giá độc lập](../ReviewFindings/Stage-15-Deployment-Audit.md)

| Hạng mục | Trạng thái | Căn cứ |
| --- | --- | --- |
| Stage 15 | IN_PROGRESS / EXTERNAL_BLOCKED | Còn 5 nghĩa vụ đích, chưa có xác nhận vận hành |
| RELEASE_READY | NO | Thiếu bằng chứng host, RSS, lịch và cảnh báo, bất kể Quality xanh |
| Staging | Chưa deploy | Chưa duyệt project, URL, quyền và ngân sách. Không có build đang phục vụ đã xác minh |
| Production | Chưa triển khai trong goal, chưa mở traffic | Chưa có đích hoặc build đã xác minh, không cấp quyền thao tác |
| Export production | Giữ tắt theo quyết định | Không kích hoạt. Chưa chứng minh chặn ở ingress đích. Không được dựa vào việc thiếu token để chặn request |
| Git | Giữ local | Vercel App có quyền truy cập repo, chưa xác minh liên kết auto-deploy trên master. Chủ dự án yêu cầu giữ push |

## Phương án chủ dự án chọn chuẩn bị

[Oracle Always Free qua SSH](Stage-15-Oracle-Always-Free.md) là phương án thử từ xa với mục tiêu 0 USD trong quota, chưa triển khai. Có gói offline gồm source đã chọn lọc, hướng dẫn, SHA-256 và preflight chỉ đọc. Bảng dưới là phương án trả phí để so sánh khi có nhu cầu vận hành.

## Dự toán hai người dùng

Đối chiếu tài liệu chính thức ngày 31/12/2026 theo đồng hồ máy chạy, USD/tháng trước thuế, không phải báo giá. Chưa tạo dịch vụ hay phát sinh chi tiêu. Máy thường trú dưới đây chỉ là **mốc so sánh**, chưa thay nhà cung cấp. Tính bảo thủ theo hai tài khoản thanh toán Supabase Pro độc lập, mỗi môi trường có một Micro và máy riêng chạy app, proxy, editor, WS, worker. Build ngoài máy. Không cộng Vercel vào chi phí máy khi hai lựa chọn thay thế nhau.

Giả định staging có 2 tài khoản thử, DB 1 GB, media và ZIP tạm 5 GB, egress 20 GB, backup mã hóa sau chia sẻ block 20 GB. Production có 2 MAU, DB 2 GB, media và variant 45 GB, ZIP tạm trung bình 5 GB. Ước 150 GB egress không cache gồm 60 GB xem/tải, 30 GB vòng đọc export, 60 GB đồng bộ backup và kiểm tra. Backup trung bình 150 GB sau delta. Dùng tối đa 2 GB log lọc và 1.000 series mỗi môi trường. Đo lại dung lượng thực, đặc biệt bytes ẩn vẫn giữ theo OP-01, lượng đọc xác minh, egress khi restore và lần copy đầu. Nếu lưu 18 bản full riêng của 50 GB thì riêng media đã là 900 GB và tăng cả egress.

| Khoản | Staging | Production | Điều kiện và đơn giá vượt mức |
| --- | ---: | ---: | --- |
| [Supabase Pro](https://supabase.com/pricing) | 25,00 | 25,00 | Gói 25 + Micro 10 − credit 10 mỗi tổ chức. 8 GB disk/project, vượt 0,125/GB. Auth 100k MAU, thêm 0,00325/MAU |
| [Storage và egress](https://supabase.com/pricing) | 0 tăng thêm | 0 tăng thêm | 100 GB file, sau đó 0,0213/GB. 250 GB egress, sau đó 0,09/GB. Cached 250 GB rồi 0,03/GB. Nếu 300 GB uncached, cộng 4,50 |
| [Máy Basic 2 vCPU 4 GiB](https://www.digitalocean.com/pricing/droplets) | 24,00 | 24,00 | Mốc 4.000 GiB transfer, 80 GiB disk. [Vượt outbound](https://docs.digitalocean.com/platform/billing/bandwidth/) 0,01/GiB. Nếu cần 8 GiB, máy 48 thay 24 |
| Worker, WS và realtime | Gộp máy | Gộp máy | Hocuspocus không dùng quota Supabase Realtime. Nếu tích hợp sau, Pro có 5 triệu message và 500 peak connections, sau đó 2,50/triệu và 10/1.000 |
| [Backup DB](https://supabase.com/docs/guides/platform/backups) và [kho object tham khảo](https://www.backblaze.com/cloud-storage/pricing) | 0,14 | 1,04 | Pro có DB daily 7 ngày, không có bytes. B2 6,95/TB/30 ngày nhân 0,020 và 0,150 TB, chưa trừ ưu đãi. Download vượt 3× dung lượng trung bình thêm 0,01/GB |
| [Log và monitoring](https://grafana.com/pricing/) | 0 tăng thêm | 0 tăng thêm | Giả định đủ điều kiện Free ≤10k series, ≤50 GB logs, 14 ngày. Supabase Pro logs 7 ngày, chưa dùng drain 60/project/tháng. Chưa duyệt gửi telemetry hay kênh ngoài |
| [CI và schedule](https://docs.github.com/en/billing/concepts/product-billing/github-actions) | 0 tăng thêm | 0 tăng thêm | Repo public, standard runner. Không bao gồm larger runner, artifact storage vượt mức hay SLA chạy đúng phút |
| **Tổng cơ sở** | **49,14** | **50,04** | **99,18** nếu giữ cả hai đủ tháng, chưa gồm các khoản dưới |

- [Domain](https://www.cloudflare.com/products/registrar/) chưa chọn tên hay TLD. Nếu dùng subdomain tên có sẵn thì phần tăng thêm giả định 0. Dự trù nội bộ 15 USD/năm cho một tên mới dùng chung, ~1,25/tháng, cần xác minh giá đăng ký và gia hạn. Không thay DNS. Tổng kèm khoản dự trù là 100,43/tháng nếu phân bổ đều.
- Phí một lần nhà cung cấp chưa xác định ngoài đăng ký tên năm đầu. Kịch bản tự cài đặt giả định 0 phí dịch vụ triển khai riêng, chưa gồm nhân công, thuế, SMTP, KMS, PITR, IP riêng, máy dự phòng, SMS/trực, egress đột biến hay restore drill có tính giờ. Không coi các khoản chưa xác minh là miễn phí. Ví dụ thêm 4 giờ máy 4 GiB ở 0,03571/giờ khoảng 0,14 mỗi lần, chưa tính DB và dữ liệu.
- [Vercel Pro](https://vercel.com/pricing) tham chiếu một seat 20/tháng với 20 credit usage. Cộng Supabase và backup ra 45,14 hoặc 46,04 trước WS, poller và phí vượt usage nếu tách hai team. [Daemons](https://vercel.com/docs/daemons) beta có giá CPU từ 0,128/giờ và RAM từ 0,0212/GB-giờ. Ví dụ 1 GB × 730 giờ khoảng 15,48 trước credit và CPU. Functions từ 0,128/giờ CPU và 0,0106/GB-giờ RAM. Vùng, cách tính thời gian chờ, truyền tải và lưu log cần báo giá theo project. Xem [giới hạn](Stage-15-Operations-Runbook.md) trước khi cân nhắc. Không xác nhận tương thích chỉ bằng bảng giá.

## Mở chặn theo thứ tự

1. Kiểm tra lại Knowns, Git và lịch thực tế. Xác nhận trong Vercel mọi project nối repo và production branch, kể cả preview. Giữ push đến khi có bằng chứng không tự triển khai ngoài phạm vi. Sau đó đọc lại Docs/00 D.1.2, so diff và SHA, chỉ push fast-forward đã duyệt. Nếu thay source hoặc workflow, cần Quality đúng SHA và smoke lại.
2. Chủ dự án chọn nhà cung cấp, vùng, trần chi phí, người trực và kênh. Phê duyệt riêng tạo tài nguyên, DNS, vault, migration, backup, deploy staging. Operator nhập secrets trực tiếp trong hệ quản lý. Chạy lại kiểm tra cấu hình trên build và URL thật.
3. Chỉ sau quyền kiểm chứng production giới hạn mới thử namespace, tenant, job và bucket synthetic tách biệt. Cần quyền riêng cho workflow, lỗi giả, cảnh báo, restore và thử sau restart. Không bật lịch nếu có thể tác động dữ liệu ngoài probe.
4. Gắn bằng chứng theo từng AC trong Knowns, hồ sơ Stage 04 và Stage 15, lấy review độc lập cho mọi nghĩa vụ liên quan. Nếu chưa đạt, giữ nguyên trạng thái. Chỉ đánh giá lại RELEASE_READY sau khi 5 task đạt và toàn bộ P0 cùng kiểm thử critical còn hiệu lực.
5. Deploy production, cấp traffic và mở export cần quyết định riêng kể cả khi đủ bằng chứng kỹ thuật. Không gắn nhãn V1.0 từ checkpoint này.
