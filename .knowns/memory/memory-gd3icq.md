---
id: gd3icq
title: M02 tạo ZIP trong Next và kiểm quyền tải lại sau khi xuất
key: m02-tao-zip-trong-next-va-kiem-quyen-tai-lai-sau-khi-xuat
layer: project
category: pattern
status: active
tags: []
createdAt: '2026-12-31T01:40:21.830Z'
updatedAt: '2026-12-31T01:40:21.830Z'
---

Ở @task-OS-VA3EQ0, MediaExportWorker.processNext chạy trong Next thông qua mediaExportWorkerRuntime, còn scripts/media_export_worker.py chỉ poll HTTP. Đo WorkingSet/RSS của app, poller và cgroup riêng. integration/export-worker-rss.test.ts dùng Storage thật nhưng mock SQL. Cần thêm probe session A/B qua app_internal.create_media_export_request và GET artifact để chứng minh ACL. Xem Docs/BuildReports/Stage-15-Deployment-Handoff.md#rss.
