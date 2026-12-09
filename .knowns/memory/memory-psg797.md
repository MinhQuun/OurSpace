---
id: psg797
title: Active resource grants must allow permission field updates
key: active-resource-grants-must-allow-permission-field-updates
layer: project
category: failure
status: active
confidence: high
lastVerified: '2026-12-08T09:47:51.388Z'
sources:
  - db/migrations/0228_m10_allow_active_grant_permission_updates.sql
  - '@task-OS-YPHTRP'
tags:
  - database
  - migrations
  - permissions
  - resource-grants
createdAt: '2026-12-08T09:47:51.388Z'
updatedAt: '2026-12-08T09:47:51.388Z'
---

The resource grant guard must reject changes to grant identity and reject reopening a revoked grant, while allowing mutable permission fields to change on an active grant. Use `OLD.revoked_at IS DISTINCT FROM NEW.revoked_at AND NEW.revoked_at IS NULL` for the reopen check; testing only `NEW.revoked_at IS NULL` blocks legitimate `can_download` and `can_publish` updates. Existing migrations are checksum-verified, so fix deployed behavior in a new migration instead of editing an applied migration.
