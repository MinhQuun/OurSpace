---
id: OS-HFZW97
title: Stage07.04 — M03 Date Plan and canonical Calendar schedule
status: done
priority: high
labels:
  - stage07
  - M03
  - p0
createdAt: '2026-12-24T09:25:41.184Z'
updatedAt: '2026-12-25T01:34:19.405Z'
completedAt: '2026-12-25T01:34:19.405Z'
timeSpent: 0
assignee: codex
---
# Stage07.04 — M03 Date Plan and canonical Calendar schedule

## Description

<!-- SECTION:DESCRIPTION:BEGIN -->
P0-M03-04 · AC-M03-25–29,34. Docs/01 approved source 03 §§11–19. Synthetic data only.
<!-- SECTION:DESCRIPTION:END -->

## Acceptance Criteria
<!-- AC:BEGIN -->
- [x] #1 Private idea, primary Place and explicit consent. Atomically use M05, no second time source or orphan on retries and competing commands.
- [x] #2 Prove live rescheduling both ways, authorization, failure and retry through PostgreSQL and both devices.
<!-- AC:END -->

## Implementation Plan

<!-- SECTION:PLAN:BEGIN -->
AC25-29,34. Plan intent and primary Place owned by M03 with Private default and explicit consent. M05 owns canonical Event time through one active source link; schedule, reschedule and conflict resolution use M05 source APIs inside one M03 transaction. PostgreSQL proves failure rollback, retry, competing commands and authorization; authenticated desktop/mobile Playwright proves Idea, schedule, reschedule, direct M05 sync and consent.
<!-- SECTION:PLAN:END -->

## Implementation Notes

<!-- SECTION:NOTES:BEGIN -->
Migration 0329 adds date_plans, participants and M03 resource ACL plus shared timing conversion in src/domain/calendar-time.ts. M03 plan.schedule converts local date/time/timezone to the canonical M05 schedule tuple; M05 add/sync/review APIs own Event time and pending/conflict state. Four PostgreSQL tests cover AC25-29,34. Playwright plans.spec.ts passes on desktop and Pixel 7: Idea without Event, schedule through M05, reschedule, transient error retry, direct M05 edit pending-sync confirmation, shared consent and private Place hiding.
<!-- SECTION:NOTES:END -->

