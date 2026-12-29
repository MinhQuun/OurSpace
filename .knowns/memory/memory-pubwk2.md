---
id: pubwk2
title: Quality chia PostgreSQL theo module định nghĩa phương thức và kiểm kê Playwright
key: quality-chia-postgresql-theo-module-dinh-nghia-phuong-thuc-va-kiem-ke-playwright
layer: project
category: pattern
status: active
tags:
  - ci
  - quality
  - stage13
createdAt: '2026-12-29T13:49:50.522Z'
updatedAt: '2026-12-29T13:49:50.522Z'
---

Trong @task-OS-QFT7ZP, `scripts/quality_postgres.py` dùng `partition` và `SHARDS` để chia toàn bộ `integration_db` cùng M08/M09 theo nơi định nghĩa phương thức, kể cả mixin của `MigrationIntegrationTests`. Khi thêm suite hãy đối chiếu `QualityPostgresTests.test_disjoint_full_suite`, `node scripts/check_quality.mjs` và `verify` trong `.github/workflows/quality.yml`. Bộ Playwright `e2e/media-library/` riêng của M02 nằm ngoài lựa chọn của #806 và #807. Thời lượng và phạm vi đo trong Docs/BuildReports/Stage-13-M10-Cross-Module.md.
