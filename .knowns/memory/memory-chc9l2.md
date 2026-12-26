---
id: chc9l2
title: M06 dùng chung kiểm tra thời hạn thùng rác tại PostgreSQL
key: m06-dung-chung-kiem-tra-thoi-han-thung-rac-tai-postgresql
layer: project
category: pattern
status: active
tags: []
createdAt: '2026-12-26T15:16:34.364Z'
updatedAt: '2026-12-26T15:16:34.364Z'
---

`app_internal.apply_bucket_trash_transition` là điểm chung của `bucket_list.change_item`, `app_internal.purge_trashed_item` và `app_internal.purge_expired_trashed_items`. Chỉ phiếu đang ở trạng thái trashed và hết hạn sau tối thiểu 30 ngày mới được purge. `test_m06_recovery_search_insights_export_and_restore` kiểm tra cả phiếu cũ sau khi khôi phục và xóa lại. @task-OS-KB62S7
