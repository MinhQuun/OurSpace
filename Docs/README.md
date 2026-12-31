# Our Space — Bản đồ tài liệu (`Docs/`)

Tài liệu này là điểm vào trung tâm giúp con người và AI agent định hướng trong thư mục `Docs/` mà **không di chuyển** các file baseline, báo cáo lịch sử hay file đang được script CI/CD tham chiếu trực tiếp.

> [!IMPORTANT]
> **Không tự ý sửa hoặc di chuyển** các tài liệu thuộc **Nhóm 5 (Baseline đã duyệt)** và **Nhóm 6 (Bằng chứng lịch sử)**. Các script `scripts/verify_sources.py` và `scripts/stage14_matrix.py` đối chiếu trực tiếp đường dẫn và mã băm SHA-256 của những file này.

## Cấu trúc 6 trụ cột logic

### 1. Quy chuẩn kỹ thuật & Kiến trúc
| Tài liệu | Vai trò | Trạng thái | Đối tượng |
| --- | --- | --- | --- |
| [05_OURSPACE_CODE_RULES.md](05_OURSPACE_CODE_RULES.md) | Quy tắc thư mục module (`M01`–`M10`), `@/` import, CSS Module, format-on-save và CI | Active | Dev / Agent |
| [06_OURSPACE_SQL_RULES.md](06_OURSPACE_SQL_RULES.md) | Quy tắc tổ chức, đặt tên và định dạng PostgreSQL | Active | Dev / Agent |
| [../db/README.md](../db/README.md) | Hướng dẫn khởi tạo DB baseline, migration và nhóm hàm nghiệp vụ | Active | Dev / Agent |

### 2. Thiết kế UI/UX, Design System & Animation *(Mới)*
| Tài liệu | Vai trò | Trạng thái | Đối tượng |
| --- | --- | --- | --- |
| [Design/README.md](Design/README.md) | Tổng quan định hướng sáng tạo và tổng hợp skill UI/UX + Motion | Active | Design / Dev / Agent |
| [Design/01_UI_UX_AUDIT_AND_DIRECTION.md](Design/01_UI_UX_AUDIT_AND_DIRECTION.md) | Báo cáo quét toàn bộ 40 file CSS & 10 module, danh sách lỗi UI/dark mode và lộ trình cải thiện từng route | Active | Design / Dev / PO |
| [Design/02_DESIGN_SYSTEM_AND_TOKENS.md](Design/02_DESIGN_SYSTEM_AND_TOKENS.md) | Kiến trúc 3 tầng design token (Primitive → Semantic → Component), font tiếng Việt, spacing, radius, shadow & a11y | Active | Design / Dev |
| [Design/03_MOTION_AND_ANIMATION_SPEC.md](Design/03_MOTION_AND_ANIMATION_SPEC.md) | Hệ thống animation GPU-composited, easing, duration, keyframes, React motion primitives & chuẩn `reduced-motion` (M10 D24) | Active | Design / Dev |
| [Design/04_DYNAMIC_THEME_SERVER_SYNC_PROPOSAL.md](Design/04_DYNAMIC_THEME_SERVER_SYNC_PROPOSAL.md) | Đề xuất cải thiện UI/UX & lộ trình kỹ thuật nâng cấp Dynamic Theme từ `localStorage` (Cách 1) lên đồng bộ PostgreSQL (Cách 2) | Proposal | PO / Design / Dev |

### 3. Hướng dẫn chạy Local, Storage & Vận hành
| Tài liệu | Vai trò | Trạng thái | Đối tượng |
| --- | --- | --- | --- |
| [LOCAL_DEMO.md](LOCAL_DEMO.md) | Chạy OurSpace trên máy local (Windows), tài khoản demo và ghép đôi thử nghiệm | Active | Dev / PO |
| [STORAGE_LOCAL.md](STORAGE_LOCAL.md) | Thiết lập private Storage local để thử tải ảnh/tệp | Active | Dev |
| [M02_EXPORT_CLEANUP_DEPLOYMENT.md](M02_EXPORT_CLEANUP_DEPLOYMENT.md) | Checklist triển khai dọn dẹp export M02 hết hạn (`.github/workflows/media-export-cleanup.yml`) | Active (Stage 15 gate) | Ops / PO |
| [THIRD_PARTY_NOTICES.md](THIRD_PARTY_NOTICES.md) | Ghi chú bản quyền thư viện bên thứ ba (`libheif-js` LGPL-3.0) | Read-only | Legal / Ops |
| [note.txt](note.txt) | Ghi chú tạm dừng CI tự động Quality gates trên push `master` | Operational note | Dev / Ops |

### 4. Bàn giao & Điều phối Agent
| Tài liệu | Vai trò | Trạng thái | Đối tượng |
| --- | --- | --- | --- |
| [00_OURSPACE_CODEX_GOAL_RUN_ALL.md](00_OURSPACE_CODEX_GOAL_RUN_ALL.md) | Runbook mục tiêu tổng thể xây dựng P0 (M01–M10) | Reference | Agent |
| [04_OURSPACE_MULTI_AGENT_HANDOFF.md](04_OURSPACE_MULTI_AGENT_HANDOFF.md) | Quy trình phối hợp luân phiên giữa các AI coding agents | Active | Agent |
| [HANDOFF_ANTIGRAVITY.md](HANDOFF_ANTIGRAVITY.md) | Ghi chú bàn giao phiên Stage 15 (chưa commit, triển khai Oracle Always Free) | Working note | User / Agent |

### 5. Baseline Nghiệp vụ & Chính sách Đã duyệt *(Read-only)*
| Tài liệu | Vai trò | Trạng thái | Kiểm tra tự động |
| --- | --- | --- | --- |
| [01_OURSPACE_MASTER_SPEC_APPROVED.md](01_OURSPACE_MASTER_SPEC_APPROVED.md) | Hợp nhất nguyên văn 10 BRD + Policy Supplement kèm checksum SHA-256 | Read-only | `scripts/verify_sources.py` |
| [02_OURSPACE_SOURCE_ARCHIVE/](02_OURSPACE_SOURCE_ARCHIVE/) | Kho nguồn gốc 10 BRD M01–M10, Policy Supplement, review & ma trận CSV (`02_OURSPACE_SOURCE_ARCHIVE.zip`) | Read-only | `scripts/verify_sources.py`, `scripts/stage14_matrix.py` |
| [PO_V1_POLICY_DECISIONS_APPROVED.md](PO_V1_POLICY_DECISIONS_APPROVED.md) | Quyết định chính sách V1.0 do Product Owner phê duyệt ngày 30/12/2026 (`OP-01/02/03/07`, `DEC-05/06`) | Read-only | Tham chiếu bởi Stage 14 |

### 6. Báo cáo Build, Kiểm duyệt & Bằng chứng Lịch sử *(Append/Archive)*
| Tài liệu | Vai trò | Trạng thái |
| --- | --- | --- |
| [03_OURSPACE_BUILD_REPORT.md](03_OURSPACE_BUILD_REPORT.md) | Chỉ mục tổng hợp trạng thái các Stage 00–15 | Index |
| [04_OURSPACE_REVIEW_FINDINGS.md](04_OURSPACE_REVIEW_FINDINGS.md) | Chỉ mục tổng hợp các finding kiểm duyệt độc lập | Index |
| [STAGE02_SECURITY_REVIEW.md](STAGE02_SECURITY_REVIEW.md) | Báo cáo kiểm duyệt cổng bảo mật POC Stage 02 | Historical |
| [BuildReports/](BuildReports/) | Báo cáo chi tiết Stage 00–15, kết quả timing & 4 bảng CSV truy vết (`AC`, `Dxx`, `P0`, `E2E`) | Historical / CI-checked |
| [ReviewFindings/](ReviewFindings/) | Chi tiết review từng Stage và thư mục `History/` theo ngày | Historical |

## Lý do tổ chức qua Index thay vì di chuyển file hàng loạt

Hiện tại có các ràng buộc cứng trong repository khiến việc đổi vị trí các file cũ ở root `Docs/` sẽ phá vỡ CI hoặc lịch sử:
- `scripts/verify_sources.py` đọc trực tiếp `Docs/01_OURSPACE_MASTER_SPEC_APPROVED.md` và `Docs/02_OURSPACE_SOURCE_ARCHIVE/**`.
- `scripts/stage14_matrix.py` đọc trực tiếp `Docs/BuildReports/Stage-14-*-Traceability.csv` và `Docs/02_OURSPACE_SOURCE_ARCHIVE/Reviews/Acceptance/`.
- `AGENTS.md`, `CLAUDE.md`, `OPENCODE.md` và `db/README.md` trỏ thẳng tới `Docs/05_OURSPACE_CODE_RULES.md` và `Docs/06_OURSPACE_SQL_RULES.md`.
- Hàng chục báo cáo `BuildReports/` và `ReviewFindings/` liên kết tương đối với nhau.

Vì vậy, phương án an toàn và logic nhất là **giữ nguyên đường dẫn các tài liệu cũ** và dùng `Docs/README.md` làm bản đồ 6 trụ cột.

## Quy tắc thêm tài liệu mới về sau

- Tài liệu thiết kế UI/UX, token, component spec, motion: đặt trong `Docs/Design/`.
- Tài liệu hướng dẫn vận hành mới: cân nhắc đặt trong `Docs/Guides/` (không di chuyển các file cũ đã có link).
- Không tạo thêm file ghi chú rời rạc (như `note.txt`) ở thư mục gốc `Docs/` nếu chưa cập nhật vào bảng trong `Docs/README.md`.
- Tài liệu sinh ra từ Build/Audit giữ nguyên quy ước `BuildReports/Stage-XX-*.md` và `ReviewFindings/Stage-XX-*.md`.
- Khi cần tra cứu nghiệp vụ gốc, luôn đọc từ `Docs/01_OURSPACE_MASTER_SPEC_APPROVED.md` hoặc `Docs/PO_V1_POLICY_DECISIONS_APPROVED.md` thay vì báo cáo trung gian.
