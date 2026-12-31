[OurSpace](../../../README.md) / [Mã nguồn](../../README.md) / M02

# M02 · Thư viện ảnh và video

M02 quản lý tệp riêng tư, album, ảnh xem trước và export.

**Mã nguồn** · [`/media`](../../app/media/) · [API media](../../app/api/media/) ·
[Máy chủ](../../server/media-library/) · [PostgreSQL](../../../db/modules/media_library/)

[Upload và HEIC](#kiểm-tra-upload-và-heic) ·
[Export và cleanup](#chọn-ca-export-hoặc-cleanup)

## Kiểm tra upload và HEIC

1. **Dựng dịch vụ local.** Dựng [PostgreSQL và quyền runtime](../../../db/README.md)
   rồi khởi động
   [Storage local](../../../Docs/STORAGE_LOCAL.md). Với luồng giao diện, chạy
   [bản demo](../../../Docs/LOCAL_DEMO.md) và cấu hình Storage phía máy chủ theo
   [runbook Stage 15](../../../Docs/BuildReports/Stage-15-Operations-Runbook.md).
2. **Chọn ảnh thử.** Dùng [ảnh HEIC mẫu CC0](../../../e2e/media-library/fixtures/README.md).
   Ca HTTP kiểm tra lưu bản gốc và trả rendition đã giải mã. Ca trình duyệt đi
   qua hàng đợi upload và kiểm tra ảnh xem trước trong thư viện.

### Chạy ca kiểm thử

Chạy lệnh dự án từ thư mục gốc. Chuẩn bị
[môi trường Playwright](../../../e2e/README.md) cho hai ca E2E.

```sh
npm test -- src/modules/media-library/media/images
npx playwright test --config config/playwright/media.config.ts e2e/media-library/api/media.spec.ts --project=http --grep HEIC
npx playwright test --config config/playwright/media.config.ts e2e/media-library/albums/library.spec.ts --project=desktop --grep HEIC
```

## Chọn ca export hoặc cleanup

| Luồng | Điểm bắt đầu |
| --- | --- |
| Tạo job, xem trạng thái hoặc hủy trên giao diện | [Spec export jobs](../../../e2e/media-library/exports/export-jobs.spec.ts) |
| Tạo hoặc tải artifact với PostgreSQL và Storage | `npm run test:m02:artifact-live` |
| Hủy export trong lúc ghi artifact | `npm run test:m02:storage-race` |
| Đo mức dùng RAM | [Hướng dẫn chọn giữa test RSS thật và giả lập](../../../integration/README.md) |
| Chạy tiến trình xử lý hàng đợi và dọn artifact | [Worker và lịch cleanup trong runbook](../../../Docs/BuildReports/Stage-15-Operations-Runbook.md#4-m02-lịch-và-theo-dõi) |

> [!NOTE]
> Worker export tạo artifact. Cleanup xử lý artifact và phần tải lên đã hết hạn.
> Theo dõi điều kiện bật từng tiến trình trên đích trong
> [checklist M02](../../../Docs/M02_EXPORT_CLEANUP_DEPLOYMENT.md) và
> [bàn giao Stage 15](../../../Docs/BuildReports/Stage-15-Final-Handoff.md).
