---
id: OS-RB5MSZ
title: Stage08.03 — M04 Protected Trip Documents and PDF private storage ACL
status: todo
priority: high
labels:
  - stage08,M04,p0
createdAt: '2026-12-25T14:49:44.111Z'
updatedAt: '2026-12-25T14:49:44.111Z'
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
- [ ] #1 Upload validated PDF/image/text documents into private trip-documents bucket separate from M02 media with per-document Private-by-default ACL.
- [ ] #2 Server re-authorizes preview, download, direct URL, metadata, search, recap and export; shared Trip never leaks restricted Booking documents or codes.
<!-- AC:END -->

