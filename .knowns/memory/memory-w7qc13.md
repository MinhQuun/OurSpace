---
id: w7qc13
title: Use business domain PostgreSQL schemas in OurSpace
key: use-business-domain-postgresql-schemas-in-ourspace
layer: project
category: convention
status: active
confidence: high
lastVerified: '2026-12-11T07:12:15.246Z'
sources:
  - '@doc/Docs/06_OURSPACE_SQL_RULES.md'
  - db/migrations/0256_platform_rename_domain_schemas.sql
tags:
  - database
  - sql
  - naming
  - migrations
createdAt: '2026-12-11T07:12:15.246Z'
updatedAt: '2026-12-11T07:12:15.246Z'
---

OurSpace SQL written after migration 0256 uses English snake_case business schemas (`photobooks`, `media_library`, `couple_calendar`, `account_platform`, etc.). Keep M01–M10 as BRD/task and persisted event/export identifiers where they are contracts; do not rewrite historical migration files. Name new migrations `NNNN_<business>_<change>.sql` and check the full mapping in SQL Rules.
