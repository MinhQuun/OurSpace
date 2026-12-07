---
id: OS-SCD80Y
title: Fix Photobook layout editor E2E locator
status: done
priority: high
labels:
  - stage05
  - m01
  - e2e
  - playwright
createdAt: '2026-12-07T06:35:47.295Z'
updatedAt: '2026-12-07T07:07:27.043Z'
completedAt: '2026-12-07T07:07:27.043Z'
timeSpent: 213
---
# Fix Photobook layout editor E2E locator

## Description

<!-- SECTION:DESCRIPTION:BEGIN -->
Photobook UI E2E clicks a duplicate data-element-id shared by the canvas element and the Advanced Layout layer row, causing Playwright strict-mode failures on desktop and mobile.
<!-- SECTION:DESCRIPTION:END -->

## Acceptance Criteria
<!-- AC:BEGIN -->
<!-- AC:END -->

## Implementation Plan

<!-- SECTION:PLAN:BEGIN -->
Inspect the Advanced Layout editor DOM and the failing Photobook test. Narrow the E2E locator to the actual canvas element using its data-element-type attribute, then run the targeted desktop/mobile Playwright test and relevant static checks.
<!-- SECTION:PLAN:END -->

## Implementation Notes

<!-- SECTION:NOTES:BEGIN -->
Updated all three Photobook UI assertions/clicks that targeted data-element-id to also require data-element-type, which uniquely selects canvas elements and avoids the duplicate layer-row node. Verification: targeted ESLint and git diff --check passed. The full desktop/mobile Playwright run now fails earlier due local environment/service errors (503 where setup expected 201/403, plus collaboration saved indicator absent), so it does not reach the repaired locator; the pasted CI log directly showed the original strict-mode duplicate and both projects exercised that path.

Scoped four E2E selectors to the actual canvas by adding [data-element-type]; commit 8be66e2 pushed. Lint, typecheck, diff check and staged secret scan passed (0 findings). The targeted desktop/mobile test advances past the duplicate-ID locator and confirms sticker canvas visibility, then both projects fail at the next Page Manager step: Page 2 Simple Editor is disabled with sync message 'Quyền chỉnh sửa đã thay đổi hoặc phiên đăng nhập đã hết hạn.' Full Photobook suite remains unverified; investigate Page 2 editor/collaboration authorization separately. Build Report records this partial result in commit 152395f.

New CI report shows the previous canvas locator is no longer failing; the same desktop/mobile test now hits a separate strict-mode ambiguity at the Page 2 title assertion (`getByLabel("Tên trang")` matches editor input and Page Manager preview input). Investigating/narrowing the assertion to the active Simple Editor region.

Addressed the newer CI strict-mode failure in the same desktop/mobile scenario by scoping Page 2 and Page 1 title checks, the collaborator list, and Page 2 text input to the single `Simple Editor` region. ESLint and `git diff --check` pass. Retried the media Playwright command, but local verification is blocked because existing processes already occupy ports 1240 and 3103 (EADDRINUSE); stopped only the newly launched test command and left those services untouched.



Final verification on 2026-12-07: after the Page-scoped React key fix, the exact Photobook desktop/mobile scenario passed 2/2. Its element selectors advance past the original duplicate layer/canvas ID, Page 2 assertions now target exactly one active Simple Editor, and Page 2 persistence, Page 1 switch-back, private ACL, Published Reader and PDF checks all pass. The earlier EADDRINUSE/authorization failures are superseded by this successful isolated run; broader M01 P0 and Stage05 remain open.
<!-- SECTION:NOTES:END -->

