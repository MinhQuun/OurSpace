---
id: OS-K5FBQX
title: Stage13.06 — M10 Bảo mật, phiên, MFA và hoạt động cá nhân
status: done
priority: high
labels:
  - stage13
  - m10
  - p0
createdAt: '2026-12-29T06:30:18.080Z'
updatedAt: '2026-12-29T07:32:45.953Z'
completedAt: '2026-12-29T07:32:45.953Z'
timeSpent: 0
---
# Stage13.06 — M10 Bảo mật, phiên, MFA và hoạt động cá nhân

## Description

<!-- SECTION:DESCRIPTION:BEGIN -->
P0-M10-02 / D09–12,39 / AC16–27 / QA06–09. Source nền 8c8b56da. Đối chiếu Docs/ReviewFindings/Stage-13-P0-Gap-Audit.md.
<!-- SECTION:DESCRIPTION:END -->

## Acceptance Criteria
<!-- AC:BEGIN -->
- [x] #1 Đăng nhập, reset, step-up, thu hồi, recovery và rate limit có allow/deny
- [x] #2 Audit ST-24 theo actor, kiểm redaction và chống replay
<!-- AC:END -->

## Implementation Plan

<!-- SECTION:PLAN:BEGIN -->
Đối chiếu BRD và test hiện có. Đăng nhập, reset, step-up, thu hồi, recovery và rate limit có allow/deny. Audit ST-24 theo actor, kiểm redaction và chống replay. Kiểm chứng âm/dương trên dữ liệu synthetic, review và ghi bằng chứng trước khi đóng.
<!-- SECTION:PLAN:END -->

## Implementation Notes

<!-- SECTION:NOTES:BEGIN -->
Stage 13.03 DONE: 0416 HMAC-SHA-256 hashed-subject auth rate limits (auth_ip=500/900s, login_fail/mfa_fail/signup/password_recovery/password_prepare/mfa_reauth/mfa_resume_removal/security_activity_list), fail-safe sourceIpKey (TRUSTED_PROXY), atomic consumeRateLimit, just_blocked dedupe, transactional security_events inside credential/session/all 6 MFA SQL funcs, ST-24 /account/security-activity & /api/auth/security-activity. lint/typecheck/build PASS (167 routes), E2E 32/32 PASS (2.3m). Stage13 Security Reviewer final ACCEPT (REV-0107).
<!-- SECTION:NOTES:END -->

