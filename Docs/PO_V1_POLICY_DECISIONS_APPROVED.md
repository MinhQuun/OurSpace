# OurSpace — Quyết định chính sách V1.0 do Product Owner phê duyệt

**Ngày phê duyệt:** 30/12/2026 · **Người phê duyệt:** Product Owner (trực tiếp trong phiên nghiệm thu Stage 14 trên nhánh `master`, base `04f9e42d846f16c709e2403fd86b9a235b6d4fbb`).

> Tài liệu này ghi nhận bổ sung các quyết định chính sách V1.0 cho `OP-01`, `OP-02`, `OP-07`, `OP-03` (và xác nhận giữ nguyên `OP-04`, `DEC-05`, `DEC-06`). **Không** chỉnh sửa `Docs/01_OURSPACE_MASTER_SPEC_APPROVED.md` hay bất kỳ tệp nào trong `Docs/02_OURSPACE_SOURCE_ARCHIVE/**`. Không tự miễn bất biến bảo mật, quyền riêng tư hay năm nghĩa vụ vận hành M02 đã bàn giao sang Stage 15.

---

## 1. OP-01 — Chính sách xóa dữ liệu & Thùng rác (V1.0)

- Xóa thông thường đưa dữ liệu vào Thùng rác (`account_platform.trashed_items`).
- Thời gian lưu trong Thùng rác tối thiểu **30 ngày (720 giờ)**.
- "Xóa vĩnh viễn" trong V1.0 **chỉ thực hiện ẩn khỏi Thùng rác** (`hidden_at`) sau khi người dùng xác nhận.
- Dữ liệu vẫn được giữ trong database và Storage, bao gồm file gốc, variant, snapshot và các bản sao liên quan.
- Người dùng **không thể truy cập hoặc tự phục hồi** mục đã ẩn thông qua các chức năng thông thường (bao gồm Thùng rác, M03 collections, M06 items/search, export `trashSummary`, và Privacy Inspector `can_restore`).
- Giữ nguyên kiểm tra quyền, audit (`trash.item.hide`), lịch sử và tính toàn vẹn dữ liệu; không cấp quyền thực thi các hàm xóa vật lý cũ (`purge_trashed_item`, `purge_expired_trashed_items`, `m08_purge_trash`) cho `ourspace_runtime`.
- Xóa tài khoản (`request_account_deletion`) phải yêu cầu xác thực tăng cường (step-up), vô hiệu hóa quyền truy cập/phiên, đóng băng Space liên quan và bảo toàn dữ liệu hợp lệ của Partner.
- Không cascade xóa dữ liệu của người khác.
- **Ngoài phạm vi nghiệm thu V1.0 theo quyết định PO này:** full physical purge, SLA xóa vật lý, thời hạn xoay vòng backup và RPO/RTO production. **Không** triển khai worker xóa vật lý trong Stage 14.

**Áp dụng cho:** `AC-M02-53`, `AC-M10-87`, `M10-D36`, `P0-M02-07`, `P0-M10-09`, `E2E-34`.

---

## 2. OP-02 — Capsule đồng sở hữu (V1.0)

- **Không** cho phép hủy đơn phương Capsule đồng sở hữu đang `sealed`.
- Việc hủy yêu cầu **sự đồng thuận rõ ràng của cả hai bên**.
- Nếu một bên không phản hồi, offline hoặc hai bên Disconnect thì giữ nguyên `Seal` và trạng thái `Paused` (`PausedDueToDisconnect`) theo lifecycle.
- Không tự động coi im lặng là đồng ý.
- Không thay đổi `unlock_at` / `original_unlock_at`, không Reveal sớm, không cho phép replay action/request hủy cũ từ Space trước.
- Không cho phép tự ý gỡ hold khi có tranh chấp.
- V1.0 **chưa hỗ trợ** cơ chế quản trị hủy đơn phương hoặc phân xử tranh chấp.

**Áp dụng cho:** `AC-M08-64`, `P0-M08-08`, `E2E-34`.

---

## 3. OP-07 — Thông báo (Notification, V1.0)

- V1.0 sử dụng **thông báo trong ứng dụng** theo `DEC-07`.
- Luôn kiểm tra lại quyền nguồn khi mở thông báo (`open_notification_target`).
- Không hiển thị nội dung đã bị thu hồi quyền hoặc dữ liệu Private trái phép.
- Giữ nguyên cơ chế chống gửi trùng (`dedup_key`), Quiet Hours và xử lý thông báo không còn hợp lệ.
- **Ngoài phạm vi P0 V1.0:** gộp reaction/mention theo thời gian, expiry tùy chỉnh, lock-screen preview, push notification và email. Không tự mở rộng sang các kênh ngoài ứng dụng.

**Áp dụng cho:** `AC-M09-33`, `AC-M09-36`, `AC-M09-38`, `AC-M09-39`, `AC-M10-60`, `AC-M10-62`, `AC-M10-65`.

---

## 4. OP-03 và các chính sách còn lại

- Giữ nguyên phạm vi `OP-03` và `OP-04` đã duyệt tại Stage 10.
- Khoản nợ chưa tất toán sau khi một bên xóa tài khoản phải được **bảo toàn lịch sử** và xử lý **fail-closed** (`deletion_requested` + Space `frozen`).
- Không tự động xác nhận thanh toán, xóa nợ, chuyển nghĩa vụ hoặc thay đổi số dư.
- Giữ nguyên `DEC-05`, `DEC-06` và các quyết định đã được duyệt trước đó.

---

## 5. Ranh giới Stage 15 (không thay đổi bởi quyết định này)

Năm nghĩa vụ vận hành production M02 đã được PO duyệt tách riêng ngày 30/12/2026 tại [M02_EXPORT_CLEANUP_DEPLOYMENT.md](M02_EXPORT_CLEANUP_DEPLOYMENT.md) vẫn giữ nguyên trạng thái `todo` (`EXTERNAL_BLOCKED`), cùng bốn finding `REV-0004`, `REV-0007`, `REV-0008`, `REV-0015` giữ `FIXED_PENDING_REVIEW`:

| Task Knowns | Finding | Nghĩa vụ Stage 15 |
|---|---|---|
| `OS-4G1B04` | `REV-0004` | Provision hai bucket private (`media`, `media-exports`) và probe tại đích |
| `OS-X1B120` | `REV-0007` | Managed export worker, restart, health và xoay token |
| `OS-VA3EQ0` | `REV-0008` | Đo RSS trên host đích (`test:m02:rss*`), giới hạn RAM và concurrency một replica |
| `OS-0JGV3C` | `REV-0015` | Bằng chứng lịch cleanup thật (`media-export-cleanup.yml`), quyền và dọn đúng đối tượng |
| `OS-WHNT83` | `REV-0007`, `REV-0015` | Quan sát, cảnh báo lỗi và chứng minh retry vận hành |

**Hệ quả nghiệm thu:** Stage 14 có thể đạt **`DONE`** sau khi hoàn tất kiểm chứng kỹ thuật, migration `0004`, regression tests, Quality CI 9/9 và review độc lập cuối. **`RELEASE_READY`** vẫn phải đánh giá trung thực riêng biệt (**`NO`** cho đến khi đóng 5 nghĩa vụ vận hành Stage 15 và xác minh RSS host đích).
