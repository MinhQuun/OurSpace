[OurSpace](../../../README.md) / [Mã nguồn](../../README.md) / M01

# M01 · Sách ảnh và nhật ký

Trình sửa sách ảnh dùng tiến trình Yjs/Hocuspocus riêng để đồng bộ nội dung
giữa các phiên đang mở cùng sách.

**Route** · [`/photobooks`](../../app/photobooks/) · [`/diary`](../../app/diary/)

[Thử cộng tác](#thử-cộng-tác-trên-máy-local) · [Chọn ca kiểm thử](#chọn-ca-kiểm-thử)

## Thử cộng tác trên máy local

1. **Chuẩn bị tài khoản và dữ liệu.** Dựng
   [database và quyền runtime](../../../db/README.md), rồi chạy
   [bản demo](../../../Docs/LOCAL_DEMO.md) để có hai tài khoản thử. Bật
   [Storage](../../../Docs/STORAGE_LOCAL.md) nếu ca thử dùng ảnh.
2. **Cấu hình WebSocket.** Cấp `DATABASE_URL` của runtime local cho tiến trình
   WebSocket. Lệnh npm đọc biến môi trường của shell hoặc `.env` nếu có. Trong
   cấu hình ứng dụng, đặt
   `PHOTOBOOK_COLLABORATION_WS_URL=ws://127.0.0.1:1240`. Xem
   [mẫu cấu hình](../../../.env.example) và
   [runbook](../../../Docs/BuildReports/Stage-15-Operations-Runbook.md).
3. **Khởi động máy chủ cộng tác.** Chạy lệnh sau từ thư mục gốc trong cửa sổ riêng.

   ```sh
   npm run collaboration:start
   ```

   [Tiến trình cộng tác](../../../scripts/photobook_collaboration_poc.mjs)
   mặc định lắng nghe trên `127.0.0.1:1240`.
4. **Mở hai phiên sửa cùng một sách.** Kiểm tra thay đổi xuất hiện ở cả hai
   phiên và trạng thái lưu phản ánh dữ liệu sau khi kết nối lại.

## Chọn ca kiểm thử

- **Chia sẻ và đồng bộ.** Mở [spec sách ảnh](../../../e2e/photobooks/books/) để
  kiểm tra chia sẻ, sửa trang, đồng bộ hoặc hồi phục sau khi mất kết nối.
  [Spec nhật ký](../../../e2e/photobooks/diary/)
  nằm cùng nhóm M01. [Config media](../../../config/playwright/media.config.ts)
  tự khởi động WebSocket khi chạy các suite tương ứng.
- **Khôi phục.** `npm run test:m01:recovery` chạy
  [bài diễn tập khôi phục](../../../scripts/photobook_recovery_drill.mjs) trên
  cơ sở dữ liệu đích và fixture cô lập. Dựng môi trường theo
  [hướng dẫn E2E](../../../e2e/README.md) trước khi chạy.

## Tra mã nguồn

[Trình sửa](features/books/editor/) · [API photobook](../../app/api/photobooks/) ·
[Máy chủ](../../server/photobooks/) · [PostgreSQL](../../../db/modules/photobooks/)
