---
id: 4cxioo
title: Use module scopes and separate Stage and Related lines for OurSpace commits
key: use-module-scopes-and-separate-stage-and-related-lines-for-ourspace-commits
layer: project
category: convention
status: active
tags:
  - git
  - commits
  - workflow
createdAt: '2026-12-19T13:45:13.973Z'
updatedAt: '2026-12-19T13:45:13.973Z'
---

Docs/00_OURSPACE_CODEX_GOAL_RUN_ALL.md §D.1.2 and the M01 history (1ba42896, a684e6ab, 409cfdce) establish the scoped format. For @task-OS-PZPJW0 an example is `fix(m01): fit Reader pages before first paint` followed by a blank line, `Stage: 05.45` and `Related: M01 PB-04 / P0-M01-01 / AC-59 / OS-PZPJW0`. Keep explanatory prose separate from the references. Use only verified mappings, otherwise `unmapped`. Check `git log -1 --format=%B` and `git show -1 --name-only` after every commit and before pushing. Verify the remote SHA and retain the report checkpoint. The user flagged the inconsistent recent commit format on 2026-12-19.
