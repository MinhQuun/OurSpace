---
id: l3mf40
title: M04 cần chờ version mới và kiểm tra thứ tự theo ID khi ghi đồng thời
key: m04-can-cho-version-moi-va-kiem-tra-thu-tu-theo-id-khi-ghi-dong-thoi
layer: project
category: failure
status: active
confidence: high
lastVerified: '2026-12-26T05:04:47.186Z'
sources:
  - src/modules/travel-planner/trip/trip-workspace.tsx
  - e2e/travel-planner/itinerary-collaboration.spec.ts
  - e2e/travel-planner/trips-lifecycle.spec.ts
  - '@task-OS-PNGPKG'
tags:
  - M04
  - playwright
  - concurrency
createdAt: '2026-12-26T05:04:47.186Z'
updatedAt: '2026-12-26T05:04:47.186Z'
---

`TripWorkspace.runAction` chỉ nhận ID sau POST. Cho ghi lại trước khi GET detail trả version mới gây 409 giữa hai lần thêm điểm đến. Giữ bản nhập nếu POST lỗi. Trong `itinerary-collaboration.spec.ts`, Promise.all trả theo đầu vào nhưng A hoặc B đều có thể ghi trước. Ghép ID với tiêu đề theo phản hồi của từng phiên và kiểm tra đảo thứ tự từ danh sách đã lưu. Đã tái hiện cả hai thứ tự trong PostgreSQL tại @task-OS-PNGPKG, mốc 08.07.
