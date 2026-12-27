---
id: rtcwa6
title: M07 xác minh cả hai tài khoản khi dùng dữ liệu chung
key: m07-xac-minh-ca-hai-tai-khoan-khi-dung-du-lieu-chung
layer: project
category: pattern
status: active
confidence: high
lastVerified: '2026-12-27T09:35:11.924Z'
sources:
  - '@task-OS-38GJQH'
  - db/migrations/0367_budget_savings_live_pair_acl.sql
  - scripts/integration_cases/budget_savings.py
tags:
  - M07
  - OP-03
  - ACL
createdAt: '2026-12-27T09:35:11.924Z'
updatedAt: '2026-12-27T09:35:11.924Z'
---

Một cặp có thể vẫn active sau khi một tài khoản đã bị xóa. Trong M07, `budget_savings.members_active` và `budget_savings.reconciliation_open` kiểm tra cả hai thành viên. `app_internal.can_read_resource` áp dụng thêm điều kiện này cho bản ghi M07 còn grant, kể cả khi người đọc sở hữu tài nguyên. Khi tải lại bản xuất hoặc gửi lại lệnh, phải xét quyền hiện tại. `test_m07_op03_deleted_member_personal_only` và `test_m07_op03_stale_forms_fx_and_replay_after_delete` kiểm chứng trường hợp này.
