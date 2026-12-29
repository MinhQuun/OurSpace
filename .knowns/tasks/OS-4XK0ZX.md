---
id: OS-4XK0ZX
title: Stage12.08 — M09 Concurrency, Offline Retry, QA-01..25 và Gate cuối Stage 12
status: done
priority: high
labels:
  - stage12,m09,p0
createdAt: '2026-12-29T03:04:51.063Z'
updatedAt: '2026-12-29T05:48:33.867Z'
completedAt: '2026-12-29T05:48:33.867Z'
timeSpent: 0
spec: Docs/01_OURSPACE_MASTER_SPEC_APPROVED.md
fulfills:
  - P0-M09-08
  - D23
  - D24
---
# Stage12.08 — M09 Concurrency, Offline Retry, QA-01..25 và Gate cuối Stage 12

## Description

<!-- SECTION:DESCRIPTION:BEGIN -->
P0-M09-08 · D23,D24 · QA-01..QA-25 · Kiểm thử đồng thời hai tài khoản và hai phiên cùng tài khoản, mất mạng sau khi server đã ghi, E2E desktop/mobile trên DB synthetic mới, Quality CI và review độc lập.
<!-- SECTION:DESCRIPTION:END -->

## Acceptance Criteria
<!-- AC:BEGIN -->
- [ ] #1 Kiểm thử 2 phiên cùng tài khoản đổi reaction đồng thời, sửa/xóa đồng thời và 2 tài khoản bình luận độc lập không mất/trùng/hồi sinh
- [ ] #2 Kiểm thử mất mạng sau server persist và retry không tạo trùng comment/count/thông báo, không báo Saved sai
- [ ] #3 QA-01..QA-25 PASS trên desktop và mobile trong CI Quality, M09 Independent Reviewer ACCEPT (0 CRITICAL/HIGH/MEDIUM) và regression M01–M08 PASS
<!-- AC:END -->

