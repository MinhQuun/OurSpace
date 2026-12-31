[OurSpace](../README.md) / Script

# Script phát triển và vận hành OurSpace

[Dựng dịch vụ](#dựng-dịch-vụ-local) · [Kiểm tra theo nhóm](#kiểm-tra-theo-nhóm) ·
[Worker và khôi phục](#tiến-trình-nền-và-diễn-tập-khôi-phục)

> [!NOTE]
> Chạy lệnh từ thư mục chứa [`package.json`](../package.json). Dựng môi trường
> bằng Python 3.11 và Docker Compose. Dùng dữ liệu thử local cho kiểm thử tích
> hợp, worker và bài diễn tập khôi phục.

## Dựng dịch vụ local

| Việc cần làm | Lệnh hoặc script |
| --- | --- |
| Dựng bản demo, tạo cấu hình và tài khoản thử | `python scripts/setup_demo.py` · [Hướng dẫn demo](../Docs/LOCAL_DEMO.md) |
| Bật hoặc dừng PostgreSQL | `npm run db:start`, `npm run db:stop` · [Compose chính](../compose.yaml) |
| Áp dụng schema, thêm tài khoản mẫu và cấp quyền runtime | `npm run db:migrate`, `npm run db:seed`, `npm run db:runtime` · [Hướng dẫn PostgreSQL](../db/README.md) |
| Bật hoặc dừng Supabase Auth và Mailpit | `npm run auth:start`, `npm run auth:stop` · [Compose Auth](../config/docker/compose.auth.yaml) |
| Bật hoặc dừng Storage riêng tư | `python scripts/local_storage.py start`, `python scripts/local_storage.py stop` · [Compose Storage](../config/docker/compose.storage.yaml) |

Các script [DB](local_db.py), [Auth](local_auth.py) và [Storage](local_storage.py)
có lệnh `status` để xem trạng thái. Xem cấu hình mẫu trong
[`.env.example`](../.env.example) và cấu hình theo tiến trình trong
[runbook Stage 15](../Docs/BuildReports/Stage-15-Operations-Runbook.md).

## Kiểm tra theo nhóm

| Kiểm tra | Lệnh |
| --- | --- |
| Nguồn yêu cầu, registry, SQL baseline và tác vụ kiểm tra repo | `npm run test:requirements` |
| SQL theo nghiệp vụ | `npm run test:db`. Có thể truyền mẫu tên test, ví dụ `npm run test:db -- -k media_exports`. |
| Các nhóm PostgreSQL của Quality | `python scripts/quality_postgres.py 1`. Chọn một nhóm từ `1` đến `4`. |
| Môi trường Auth và Storage | `npm run test:auth-env`, `python scripts/integration_storage.py` |
| Đối chiếu yêu cầu và báo cáo Stage 14 | `python scripts/stage14_matrix.py` |
| Đối chiếu danh sách bước và ca test của Quality | `node scripts/check_quality.mjs` |

[`integration_cases/`](integration_cases/) chứa các nhóm test SQL được gom vào
[trình chạy Python](integration_db.py). [`requirements/registry.json`](../requirements/registry.json)
được tạo bởi [`build_registry.py`](build_registry.py) từ nguồn yêu cầu đã duyệt.
Xem thêm [test tích hợp TypeScript](../integration/README.md) và
[Playwright](../e2e/README.md).

## Tiến trình nền và diễn tập khôi phục

- **Cộng tác Photobook.** `npm run collaboration:start` chạy máy chủ cộng tác. Xem
  [hướng dẫn M01](../src/modules/photobooks/README.md) để nối ứng dụng và mở hai
  phiên thử.
- **Export và cleanup M02.** `npm run worker:media-export` xử lý hàng đợi tạo export.
  `npm run cleanup:media-export` dọn artifact và phần tải lên đã hết hạn theo
  chính sách riêng. Xem [hướng dẫn M02](../src/modules/media-library/README.md)
  và [checklist vận hành cleanup](../Docs/M02_EXPORT_CLEANUP_DEPLOYMENT.md).
- **Giao nội dung M08.** `npm run worker:m08 -- --once --database ourspace` chạy một lượt
  trên database Docker thử. Xem [runbook](../Docs/BuildReports/Stage-15-Operations-Runbook.md)
  để kiểm tra cấu hình của worker.
- **Diễn tập khôi phục.** Các lệnh `test:m01:recovery`, `test:m05:recovery`, `test:m08:recovery`,
  `test:m09:recovery` và `test:m10:recovery` trong `package.json` chạy các bài
  diễn tập local theo module. Đọc mục
  [backup và khôi phục](../Docs/BuildReports/Stage-15-Operations-Runbook.md#5-backup-và-khôi-phục)
  trước khi chọn bài diễn tập hoặc thao tác trên bản sao.
