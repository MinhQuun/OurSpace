---
id: OS-RB5MSZ
title: Stage08.03 — M04 Protected Trip Documents and PDF private storage ACL
status: done
priority: high
labels:
  - stage08,M04,p0
createdAt: '2026-12-25T14:49:44.111Z'
updatedAt: '2026-12-26T04:09:42.281Z'
completedAt: '2026-12-26T04:09:42.281Z'
timeSpent: 0
assignee: antigravity
spec: Docs/01_OURSPACE_MASTER_SPEC_APPROVED.md
fulfills:
  - AC-M04-32,AC-M04-33,AC-M04-60,AC-M04-70
---
# Stage08.03 — M04 Protected Trip Documents and PDF private storage ACL

## Description

<!-- SECTION:DESCRIPTION:BEGIN -->
P0-M04-03, P0-M04-06. D13. AC-M04-32..33,60,70. TP-11.
<!-- SECTION:DESCRIPTION:END -->

## Acceptance Criteria
<!-- AC:BEGIN -->
- [x] #1 Upload validated PDF/image/text documents into private trip-documents bucket separate from M02 media with per-document Private-by-default ACL.
- [x] #2 Server re-authorizes preview, download, direct URL, metadata, search, recap and export; shared Trip never leaks restricted Booking documents or codes.
<!-- AC:END -->

## Implementation Plan

<!-- SECTION:PLAN:BEGIN -->
08.03 · D08,D11–13. AC 25–34,60,70. Lưu nhiều chặng, nơi ở, đặt chỗ và liên kết bằng ID. Tách mã vé và tệp có ACL, kiểm tra quyền ở cả metadata, xem trước và tải trực tiếp. PostgreSQL, unit, browser A/B trên desktop và mobile.
<!-- SECTION:PLAN:END -->

## Implementation Notes

<!-- SECTION:NOTES:BEGIN -->
08.03 · Xác minh Storage trip-documents, reservation và replay, kiểm tra loại file, URL preview/download, quyền riêng theo grant, metadata và search bằng DB 2/2 và Travel desktop/mobile 8/8. AC2 chờ kiểm tra thêm Recap và export tại 08.05.

Chờ review và Quality. Bằng chứng local 08.05b logistics.spec.ts và recovery.spec.ts qua 4/4 desktop/mobile, kiểm tra chặn PDF, mã đặt chỗ, chi tiêu cá nhân qua search, recap, export và URL khi bị thu hồi.

26/12: Independent review (6157f636) ACCEPT; REV-0073/0074 VERIFIED_FIXED; logistics+recovery E2E 4/4 desktop/mobile va 32/32 suite PASS.
<!-- SECTION:NOTES:END -->

