---
id: lz48lw
title: Kiểm tra tràn ngang khi tăng cỡ chữ Our Space
key: kiem-tra-tran-ngang-khi-tang-co-chu-our-space
layer: project
category: pattern
status: active
tags: []
createdAt: '2026-12-31T07:12:20.695Z'
updatedAt: '2026-12-31T07:12:20.695Z'
---

PreferenceRuntime áp dụng font_scale qua --font-scale, tối đa 2.00. Ở màn hình 320 px, grid và fieldset có thể tràn theo min-content của select dù vừa ở cỡ chữ chuẩn. Kiểm thử `forms and toolbars reflow at double text size` trong e2e/smoke/scaffold.spec.ts bao phủ 5 màn hình đã sửa bằng min-width: 0, minmax(0, 1fr) và cho phép xuống dòng. Xem @task-OS-1Q4H94.
