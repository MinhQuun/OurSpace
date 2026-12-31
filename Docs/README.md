[OurSpace](../README.md) / Tài liệu

# Tài liệu OurSpace

Hướng dẫn chạy dự án, quy chuẩn phát triển, yêu cầu đã duyệt và báo cáo theo
từng giai đoạn.

**[Chạy demo](LOCAL_DEMO.md)** · **[Tra mã nguồn](../src/README.md)** ·
**[Thiết kế giao diện](Design/README.md)** ·
**[Vận hành](BuildReports/Stage-15-Operations-Runbook.md)**

## Mục lục

### 1. Quy chuẩn kỹ thuật & Kiến trúc

| Tài liệu | Vai trò | Trạng thái | Đối tượng |
| --- | --- | --- | --- |
| [Quy tắc mã nguồn](05_OURSPACE_CODE_RULES.md) | Thư mục module (`M01`–`M10`), `@/` import, CSS Module, format-on-save và CI | Active | Dev / Agent |
| [Quy tắc SQL](06_OURSPACE_SQL_RULES.md) | Tổ chức, đặt tên và định dạng PostgreSQL | Active | Dev / Agent |
| [Hướng dẫn PostgreSQL](../db/README.md) | Khởi tạo DB baseline, migration và nhóm hàm nghiệp vụ | Active | Dev / Agent |

### 2. Thiết kế UI/UX, Design System và chuyển động

| Tài liệu | Vai trò | Trạng thái | Đối tượng |
| --- | --- | --- | --- |
| [Mục lục thiết kế](Design/README.md) | Định hướng sáng tạo và tài liệu UI/UX, token, chuyển động | Active | Design / Dev / Agent |
| [Rà soát UI/UX theo route](Design/01_UI_UX_AUDIT_AND_DIRECTION.md) | Kết quả rà soát 40 file CSS và 10 module, kèm hướng cải thiện theo route | 31/12/2026 | Design / Dev / PO |
| [Design system và token](Design/02_DESIGN_SYSTEM_AND_TOKENS.md) | Ba tầng token, font tiếng Việt, spacing, radius, shadow và khả năng tiếp cận | Active | Design / Dev |
| [Đặc tả chuyển động](Design/03_MOTION_AND_ANIMATION_SPEC.md) | Animation GPU-composited, easing, duration, keyframes, React primitives và `reduced-motion` (M10 D24) | Active | Design / Dev |
| [Đề xuất đồng bộ theme](Design/04_DYNAMIC_THEME_SERVER_SYNC_PROPOSAL.md) | Lộ trình từ `localStorage` đến đồng bộ PostgreSQL | Proposal | PO / Design / Dev |

### 3. Hướng dẫn chạy Local, Storage & Vận hành

| Tài liệu | Vai trò | Trạng thái | Đối tượng |
| --- | --- | --- | --- |
| [Demo trên Windows](LOCAL_DEMO.md) | Chạy OurSpace, tạo tài khoản demo và ghép đôi thử | Active | Dev / PO |
| [Storage local](STORAGE_LOCAL.md) | Thiết lập Storage riêng để thử tải ảnh hoặc tệp | Active | Dev |
| [Hướng dẫn chạy script](../scripts/README.md) | Dựng dịch vụ local, kiểm tra theo nhóm, chạy worker và chọn bài diễn tập | Active | Dev / Ops |
| [Runbook vận hành Stage 15](BuildReports/Stage-15-Operations-Runbook.md) | Cấu hình dịch vụ, cài mới, migration, triển khai, rollback và khôi phục | Runbook | Dev / Ops |
| [Checklist cleanup export M02](M02_EXPORT_CLEANUP_DEPLOYMENT.md) | Dọn dẹp export hết hạn (`.github/workflows/media-export-cleanup.yml`) | Active (Stage 15 gate) | Ops / PO |
| [Bản quyền thư viện](THIRD_PARTY_NOTICES.md) | Ghi chú về `libheif-js` LGPL-3.0 | Read-only | Legal / Ops |
| [Ghi chú Quality gates](note.txt) | Tạm dừng chạy CI tự động khi push lên `master` | Operational note | Dev / Ops |

### 4. Bàn giao & Điều phối Agent

| Tài liệu | Vai trò | Trạng thái | Đối tượng |
| --- | --- | --- | --- |
| [Mục tiêu P0](00_OURSPACE_CODEX_GOAL_RUN_ALL.md) | Runbook mục tiêu tổng thể xây dựng P0 (M01–M10) | Reference | Agent |
| [Bàn giao giữa các agent](04_OURSPACE_MULTI_AGENT_HANDOFF.md) | Quy trình phối hợp luân phiên giữa các AI coding agents | Active | Agent |
| [Báo cáo kiểm chứng triển khai Stage 15](BuildReports/Stage-15-Deployment-Handoff.md) | Kết quả thử cài đặt, nâng cấp, smoke bản production local, worker và phục hồi | Bằng chứng local | Dev / Ops |
| [Bàn giao cuối Stage 15](BuildReports/Stage-15-Final-Handoff.md) | Phạm vi đã kiểm chứng, điều kiện còn chờ và phương án triển khai | Bàn giao | PO / Dev / Ops |

### 5. Baseline Nghiệp vụ & Chính sách Đã duyệt *(Read-only)*

> [!IMPORTANT]
> Baseline đã duyệt và bằng chứng lịch sử ở nhóm 5 và 6 được quản lý theo đường
> dẫn cố định. `scripts/verify_sources.py` và `scripts/stage14_matrix.py` kiểm
> tra các nguồn này, gồm cả mã băm SHA-256 ở những mục được xác minh.

| Tài liệu | Vai trò | Trạng thái | Kiểm tra tự động |
| --- | --- | --- | --- |
| [Đặc tả tổng hợp đã duyệt](01_OURSPACE_MASTER_SPEC_APPROVED.md) | Hợp nhất nguyên văn 10 BRD + Policy Supplement kèm checksum SHA-256 | Read-only | `scripts/verify_sources.py` |
| [Kho tài liệu nguồn](02_OURSPACE_SOURCE_ARCHIVE/) | 10 BRD M01–M10, Policy Supplement, review và ma trận CSV | Read-only | `scripts/verify_sources.py`, `scripts/stage14_matrix.py` |
| [Quyết định chính sách V1.0](PO_V1_POLICY_DECISIONS_APPROVED.md) | Các quyết định Product Owner phê duyệt ngày 30/12/2026 (`OP-01/02/03/07`, `DEC-05/06`) | Read-only | Tham chiếu bởi Stage 14 |

### 6. Báo cáo Build, Kiểm duyệt & Bằng chứng Lịch sử *(Append/Archive)*

| Tài liệu | Vai trò | Trạng thái |
| --- | --- | --- |
| [Tổng hợp báo cáo build](03_OURSPACE_BUILD_REPORT.md) | Trạng thái các Stage 00–15 | Index |
| [Tổng hợp kết quả kiểm duyệt](04_OURSPACE_REVIEW_FINDINGS.md) | Các finding kiểm duyệt độc lập | Index |
| [Kiểm duyệt bảo mật Stage 02](STAGE02_SECURITY_REVIEW.md) | Báo cáo kiểm duyệt cổng bảo mật POC | Historical |
| [BuildReports/](BuildReports/) | Báo cáo chi tiết Stage 00–15, kết quả timing & 4 bảng CSV truy vết (`AC`, `Dxx`, `P0`, `E2E`) | Historical / CI-checked |
| [ReviewFindings/](ReviewFindings/) | Chi tiết review từng Stage và thư mục `History/` theo ngày | Historical |

## Đường dẫn được script và tài liệu tham chiếu

Các script kiểm tra và báo cáo dùng đường dẫn tương đối cố định trong repo.

- `scripts/verify_sources.py` đọc trực tiếp `Docs/01_OURSPACE_MASTER_SPEC_APPROVED.md` và `Docs/02_OURSPACE_SOURCE_ARCHIVE/**`.
- `scripts/stage14_matrix.py` đọc trực tiếp `Docs/BuildReports/Stage-14-*-Traceability.csv` và `Docs/02_OURSPACE_SOURCE_ARCHIVE/Reviews/Acceptance/`.
- `AGENTS.md`, `CLAUDE.md`, `OPENCODE.md` và `db/README.md` trỏ thẳng tới `Docs/05_OURSPACE_CODE_RULES.md` và `Docs/06_OURSPACE_SQL_RULES.md`.
- Hàng chục báo cáo `BuildReports/` và `ReviewFindings/` liên kết tương đối với nhau.

## Quy tắc thêm tài liệu mới về sau

- Tài liệu thiết kế UI/UX, token, component spec, motion: đặt trong `Docs/Design/`.
- Tài liệu hướng dẫn vận hành mới: cân nhắc đặt trong `Docs/Guides/` (không di chuyển các file cũ đã có link).
- Không tạo thêm file ghi chú rời rạc (như `note.txt`) ở thư mục gốc `Docs/` nếu chưa cập nhật vào bảng trong `Docs/README.md`.
- Tài liệu sinh ra từ Build/Audit giữ nguyên quy ước `BuildReports/Stage-XX-*.md` và `ReviewFindings/Stage-XX-*.md`.
- Khi cần tra cứu nghiệp vụ gốc, luôn đọc từ `Docs/01_OURSPACE_MASTER_SPEC_APPROVED.md` hoặc `Docs/PO_V1_POLICY_DECISIONS_APPROVED.md` thay vì báo cáo trung gian.
