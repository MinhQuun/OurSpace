# Review Findings — Stage 05 — Photobooks and Diary

Chỉ mục trạng thái: [04_OURSPACE_REVIEW_FINDINGS.md](../04_OURSPACE_REVIEW_FINDINGS.md).

### REV-0016 — Photobook create UI silently limits text fields

- Stage: Stage 05
- Module: M01 Photobook — Create
- Related Task: OS-RSDNDV (child of OS-MM79TK)
- Related BRD: M01 Photobook & Diary BRD, section 4.2; approved Master Spec, section 4.2 and PB-02
- Related Decision / AC: M01 AC-01 and AC-68
- Severity: MEDIUM
- Status: VERIFIED_FIXED
- Affected files: `src/app/photobooks/photobook-library.tsx`, `src/modules/m01/photobook/service.server.ts`, `db/migrations/0175_m01_photobook_private_create.sql`, `Docs/01_OURSPACE_MASTER_SPEC_APPROVED.md`
- Evidence: The approved field policy requires a non-empty safe title and optional safe description, but says concrete text limits belong in shared UX/operations policy and must not silently reject valid content (`Docs/01_OURSPACE_MASTER_SPEC_APPROVED.md:263-275`). Current Create UI no longer sets `maxLength` on either field. Service validation and migration 0175 have no corresponding character caps. The E2E asserts both DOM `maxLength` values are `-1`, submits a title over 120 characters and a description over 2,000 characters, then asserts the full values persisted in PostgreSQL. GitHub run `47290330129` for `b813690bcc5d9ac452b1d42a75051918a0c3c8ee` completed successfully; its `Run Photobook privacy and responsive E2E` step passed. Current local lint, typecheck, unit, requirements, and production build checks also pass. Verification criteria are met.
- Actual behavior: The browser accepts the long title and description tested; the HTTP service and database do not impose the former UI-only limits.
- Expected behavior: Use a documented, approved limit consistently across UI, service, and database with clear pre-submit guidance; until such a limit is approved, do not silently constrain these fields in the browser.
- Reproduction steps: Run `e2e/photobook-ui.spec.ts` in the desktop/mobile Photobook Playwright projects. It verifies both inputs have no DOM length cap and that values longer than 120/2,000 characters persist intact through PostgreSQL.
- Impact: The former UI-only cap rejected content not limited by the approved spec; the regression now covers the aligned UI, service, and database behavior.
- Recommended fix: None required by current evidence; retain the no-cap UI and long-text persistence regression unless an approved shared limit is adopted.
- Verification criteria: **Met.** The successful Photobook E2E verifies uncapped inputs and persisted long values; current service validation and migration 0175 impose no conflicting character cap.
- First detected commit: `36b5db4410f5e8c6f38ef4e34716d9caff668b4e`
- Last reviewed commit: `6beebc8ab6fab1b29b0287acebdbfbc1db6c2e4e`

### REV-0018 — Published Photobooks are unreadable to Viewers

- Stage: Stage 05
- Module: M01 Photobook — Reader and access projection
- Related Task: OS-RSDNDV; follow-on Published Reader implementation
- Related BRD: M01 Photobook & Diary BRD, sections 3.2, 5.3, and 5.4
- Related Decision / AC: D06, D07; M01 AC-03 (authorized Book/Page reads)
- Severity: HIGH
- Status: VERIFIED_FIXED
- Affected files: `db/migrations/0177_m01_published_reader.sql`, `src/modules/photobooks/service.server.ts`, `src/server/photobook-http.server.ts`, `scripts/integration_db.py`, `e2e/photobook-ui.spec.ts`
- Evidence: Viewer/Commenter roles read the stored Published snapshot while Owner/Editor roles read the current Draft. The database regression and successful Photobook privacy E2E verify published-only visibility and grant revocation. The latest focused PostgreSQL regression also confirms the same Viewer snapshot remains unchanged through draft Page deletion and restore.
- Actual behavior: Authorized Viewers/Commenters can list and read the Published snapshot; subsequent Draft edits are hidden from them, and revoked grants no longer return the Book.
- Expected behavior: Owners/Editors can access authorized Draft content; Viewers/Commenters can list and read only the stable Published snapshot, and must not see Draft content or pages private to them.
- Reproduction steps: Run the M01 Published Reader database and privacy E2E regressions, including the focused snapshot/revocation case described in the latest verification addendum.
- Impact: The previously missing Published Reader is implemented and the authorized snapshot path is covered.
- Recommended fix: None required by current evidence; preserve the publication-aware read projection and privacy tests.
- Verification criteria: **Met.** Viewers/Commenters read the immutable Published snapshot, Draft content stays hidden, and revoked grants deny access without private metadata.
- First detected commit: `d17dd73d933f0cd5d4578ef77462c2096aca5aee`
- Last reviewed commit: `6beebc8ab6fab1b29b0287acebdbfbc1db6c2e4e`

### REV-0019 — Whitespace-only Photobook title has no validation feedback

- Stage: Stage 05
- Module: M01 Photobook — Create UI
- Related Task: OS-RSDNDV
- Related BRD: M01 Photobook & Diary BRD, section 13.2 (Photobook Management)
- Related Decision / AC: M01 AC-02
- Severity: MEDIUM
- Status: VERIFIED_FIXED
- Affected files: `src/app/photobooks/photobook-library.tsx`
- Evidence: Approved AC-02 requires a whitespace-only title to be rejected with clear validation (`OUR_SPACE_M01_PHOTOBOOK_DIARY_BRD_V1.0.md:1242`). Current `photobook-library.tsx` sets `titleError` when trimmed title is empty, associates it with the input through `aria-describedby` and `aria-invalid`, renders it as `role="alert"`, clears the message on valid input, and prevents a POST in `createBook`. The Photobook E2E asserts whitespace causes zero create requests, displays the accessible error, clears the message for a valid title, and creates the Book. GitHub run `47290330129` for `b813690bcc5d9ac452b1d42a75051918a0c3c8ee` completed successfully; its `Run Photobook privacy and responsive E2E` step passed. Verification criteria are met.
- Actual behavior: Whitespace-only input is rejected with an accessible message; valid input clears the error and can be submitted.
- Expected behavior: A whitespace-only title must not create a Book, and the form must clearly tell the user to enter a non-blank title.
- Reproduction steps: Run the Photobook creation E2E. It enters whitespace, verifies the accessible alert and zero POSTs, then enters a valid title, confirms the alert clears, and verifies creation succeeds.
- Impact: The former form gave no explanation for whitespace-only input; the accessible validation now meets the approved AC-02 behavior.
- Recommended fix: None required by current evidence; retain the accessible validation and regression coverage.
- Verification criteria: **Met.** The successful Photobook E2E covers the whitespace rejection, accessible feedback, error clearing, and successful valid submission.
- First detected commit: `d17dd73d933f0cd5d4578ef77462c2096aca5aee`
- Last reviewed commit: `6beebc8ab6fab1b29b0287acebdbfbc1db6c2e4e`

### REV-0020 — Photobook privacy E2E is not run in CI

- Stage: Stage 05
- Module: M01 Photobook — Library/create/open integration
- Related Task: OS-RSDNDV
- Related BRD: M01 Photobook & Diary BRD, sections 5.3–5.4 and 13.5
- Related Decision / AC: M01 AC-41, AC-45; OS-RSDNDV acceptance criterion 5
- Severity: MEDIUM
- Status: VERIFIED_FIXED
- Affected files: `.github/workflows/quality.yml`, `playwright.config.ts`, `playwright.media.config.ts`, `e2e/photobook-ui.spec.ts`
- Evidence: `.github/workflows/quality.yml` runs a dedicated probe with `OURSPACE_CI_FAILURE_PROBE=1`, requires Playwright to emit `CI_FAILURE_PROBE_ASSERTION_REACHED`, and fails the step if the runner exits successfully or never reaches the assertion. Quality gates run `47453909872` on commit `5bccf7a17cc3cab028bc43b54b4c3c7cc4ce4a9b` passed both this deliberate-failure guard and the required Photobook privacy/responsive E2E step across desktop and mobile.
- Actual behavior: The deliberately failing assertion reached the probe, the guard passed by observing the expected non-zero Playwright exit, and the normal desktop/mobile Photobook E2E passed in the same CI run.
- Expected behavior: The M01 two-account browser regression should run in CI against a disposable authenticated database environment, including both desktop and mobile projects.
- Reproduction steps: Run the Photobook failure probe with `OURSPACE_CI_FAILURE_PROBE=1` and the media Playwright config. Confirm that its named assertion is reached and Playwright exits non-zero. Then inspect the regular workflow E2E step, which runs the same spec without `continue-on-error`.
- Impact: Later changes can regress the M01 privacy boundary, persistence, or responsive flow without failing the required quality gates.
- Recommended fix: None required by current evidence; retain the guarded failure probe and required desktop/mobile E2E steps.
- Verification criteria: **Met.** Quality gates run 47453909872 successfully executed the deliberate-failure probe and Photobook desktop/mobile E2E on the pushed commit.
- First detected commit: `d17dd73d933f0cd5d4578ef77462c2096aca5aee`
- Last reviewed commit: `6beebc8ab6fab1b29b0287acebdbfbc1db6c2e4e`

### REV-0021 — Soft-deleting a Page changes an existing Published snapshot

- Stage: Stage 05
- Module: M01 Photobook — Published Reader and Page lifecycle
- Related Task: OS-P6KX1A; Page recovery implementation
- Related BRD: M01 Photobook & Diary BRD, sections 5.3, 5.4, and 5.7
- Related Decision / AC: BR-PB-013; AC-12; Master Spec §§5.3 and 5.7
- Severity: MEDIUM
- Status: VERIFIED_FIXED
- Affected files: `db/migrations/0184_m01_photobook_page_recovery.sql`, `db/migrations/0185_m01_photobook_page_reorder.sql`
- Evidence: The approved M01 BRD defines Published as an immutable Publication (`:273`), says edits after Publish create a Revision Draft without modifying Published (`:1120`), and requires a Published reader to show the selected Publication rather than a newer Draft (`:1252`). Migration 0184 implements recoverable Page deletion by setting the live Page resource's `deleted_at` (`:115`) and changing the Book to `draft` (`:121`). The final `read_photobook` projection in migration 0185 serializes the saved `publication.pages` but joins each snapshot Page back to live `m01.pages` and calls `can_read_photobook_page` (`:30-34`). Migration 0184 redefines that predicate to require `page_resource.deleted_at IS NULL` (`:22`).
- Original behavior before fix: After publishing a Book and granting Viewer access, soft-deleting a Page for the Revision Draft made that Page disappear from the existing Published Reader; restore made it visible again.
- Expected behavior: A recoverable Page deletion made after publication changes the editable Revision Draft but leaves the prior Published snapshot stable. Current access/privacy checks may still suppress content when a Page's permission is revoked, but draft soft-delete/restore must not silently rewrite the earlier publication.
- Reproduction steps: In an isolated database, create a multi-Page Book, publish it, grant another active account Viewer access, and read the Book as that Viewer. Soft-delete one Page through `delete_photobook_page` as the owner using the current Book/Page versions, then call `read_photobook` again. The publication metadata and ID remain, but the deleted Page is omitted. Restore that Page and read again; the Page reappears from the same publication snapshot.
- Impact: Viewers see the contents and page count of an already published edition change when an editor changes only the new Draft, undermining publication integrity and potentially removing a page without an explicit republish.
- Recommended fix: Separate published-snapshot rendering from draft Page lifecycle. Preserve the immutable publication's Page projection through soft deletion while continuing to enforce current access/visibility policy; add a regression that publishes, deletes/restores in Draft, and asserts the same Published Page snapshot remains stable.
- Verification criteria: **Met.** A focused PostgreSQL regression compares the same Viewer snapshot before and after draft Page delete/restore, then confirms private Page and Book-level revocation still suppress protected content.
- First detected commit: `04bde6971c3c4f54ba5c31fbd93091e0a77842f1` (`feat(m01): add recoverable photobook page deletion`)
- Last reviewed commit: `6beebc8ab6fab1b29b0287acebdbfbc1db6c2e4e`

### REV-0022 — A restored Page cannot be deleted a second time

- Stage: Stage 05
- Module: M01 Photobook — Page recovery lifecycle
- Related Task: OS-P6KX1A; Page recovery implementation
- Related BRD: M01 Photobook & Diary BRD, section 5.7 (Page Manager)
- Related Decision / AC: BR-PB-013; page delete/restore lifecycle
- Severity: MEDIUM
- Status: VERIFIED_FIXED
- Affected files: `db/migrations/0184_m01_photobook_page_recovery.sql`, `scripts/integration_db.py`
- Evidence: A focused PostgreSQL regression now completes two delete/restore cycles on the same Page, checks separate recovery and audit records for both, and confirms restore is denied while the Page is active.
- Original behavior before fix: A second delete after restoring the Page failed because recovery history was keyed only by Page ID.
- Expected behavior: A Page can be deleted and restored repeatedly, with a distinct recovery event/history for each deletion or a safely reusable active recovery record.
- Reproduction steps: In an isolated database, create a Book with at least two active Pages. Delete one Page using current Book/Page versions, restore it using the resulting versions, then call `delete_photobook_page` again with a new command ID and current versions. The second call fails because `page_recoveries` already contains that `page_id`.
- Impact: A one-time restore permanently disables future deletion of that Page, breaking the Page Manager's reversible lifecycle and leaving the user without a supported way to remove it again.
- Recommended fix: Represent each deletion as a separate recovery event (for example, a generated recovery ID with an active-row uniqueness constraint) or safely reinitialize the existing row when starting a new deletion. Add a repeated delete/restore regression.
- Verification criteria: **Met.** The repeated-cycle regression verifies each recovery state and audit trail and denies restoring an active Page.
- First detected commit: `04bde6971c3c4f54ba5c31fbd93091e0a77842f1` (`feat(m01): add recoverable photobook page deletion`)
- Last reviewed commit: `6beebc8ab6fab1b29b0287acebdbfbc1db6c2e4e`

### REV-0023 — A disconnected Editor can still publish a Photobook

- Stage: Stage 05
- Module: M01 Photobook — Publish authorization
- Related Task: OS-P6KX1A
- Related BRD: M01 Photobook & Diary BRD, sections 4.3 and 9.2
- Related Decision / AC: D07; Master Spec D34 (Disconnect ends new shared collaboration)
- Severity: HIGH
- Status: VERIFIED_FIXED
- Affected files: `db/migrations/0178_m01_photobook_publish_grants.sql`, `db/migrations/0028_couple_space_membership.sql`, `db/migrations/0037_disconnect_command.sql`
- Evidence: A focused PostgreSQL regression verifies an active separately-authorized Editor can publish, then freezes the Couple Space and verifies the Editor cannot publish and the owner cannot alter the publish grant; the owner can still publish an unrelated private Book.
- Original behavior before fix: Retained Editor grants could publish and be changed after the Couple Space froze.
- Expected behavior: Disconnect ends new shared collaboration. A frozen-space Editor must not create a new Published revision through a grant retained from the prior active relationship.
- Reproduction steps: In an isolated database, create a Book owned by A, grant B Editor plus `can_publish=true`, disconnect the Couple Space so its state becomes `frozen`, then as B call `publish_photobook` with a fresh command ID and the current Book version. The current function's grant/membership/account predicate still matches; verify that it creates a Publication instead of denying the write. Also verify the owner can still toggle B's publish grant through `set_photobook_publish_grant` while frozen.
- Impact: A former Partner can make a new public-facing edition of shared content after collaboration has been frozen, contrary to the Disconnect boundary.
- Recommended fix: Require an active Couple Space for Editor publishing and ensure the Book's shared write policy denies new publication after Disconnect; add a regression covering grant retention across disconnect/freeze.
- Verification criteria: **Met.** The database regression covers active and frozen Space states, grant changes, and the owner's unrelated private Book.
- First detected commit: `324c5afb50c744ab66a917b0b8562b8e710ab9eb` (`feat(m01): enforce separate editor publish grants`)
- Last reviewed commit: `6beebc8ab6fab1b29b0287acebdbfbc1db6c2e4e`

### REV-0024 — Page reorder silently stops at 1,000 Pages

- Stage: Stage 05
- Module: M01 Photobook — Page Manager
- Related Task: OS-E6ZKM1; M01 Page reorder implementation
- Related BRD: M01 Photobook & Diary BRD, sections 4.2 and 5.7
- Related Decision / AC: BR-PB-007; AC-06
- Severity: MEDIUM
- Status: VERIFIED_FIXED
- Affected files: `src/modules/photobooks/service.server.ts`, `db/migrations/0185_m01_photobook_page_reorder.sql`, `src/app/photobooks/photobook-detail.tsx`
- Evidence: A focused PostgreSQL regression bulk-creates a 1,001-Page Book, invokes the restricted reorder function, and verifies all Pages reorder successfully with dense positions. The service-side silent 1,000-Page cap was removed; the original migration checksum was preserved through a forward migration.
- Original behavior before fix: The client/service and SQL function rejected complete Page lists above 1,000.
- Expected behavior: Reorder remains available for valid Book sizes unless a shared, documented Page-count policy defines a limit and communicates it before users create content that cannot be reordered.
- Reproduction steps: In an isolated database, add 1,001 Pages using the supported Page creation command, then submit the complete current Page ID/version list to `reorder_photobook_pages`. The database and service reject the request because the array exceeds 1,000 entries.
- Impact: Users can create and retain a Book whose Pages can no longer be reordered, contrary to the Page Manager requirement and the approved no-silent-page-limit policy.
- Recommended fix: Remove the unapproved 1,000-Page cap or establish and document a shared limit with clear UI handling before the limit is reached; keep the client and SQL checks consistent.
- Verification criteria: **Met.** The 1,001-Page PostgreSQL regression verifies a full reorder succeeds and positions remain dense.
- First detected commit: `d8da504a4ef87cabf39aacc821c2eae7847b621d` (`feat(m01): reorder photobook pages`)
- Last reviewed commit: `6beebc8ab6fab1b29b0287acebdbfbc1db6c2e4e`

### REV-0025 — Revoked collaborator continues receiving live Page updates

- Stage: Stage 05
- Module: M01 Photobook — Realtime Collaboration
- Related Task: OS-DYJP9S; realtime collaboration authorization
- Related BRD: M01 Photobook & Diary BRD, sections 8.1 and 13.5
- Related Decision / AC: BRD AC-44; realtime permission revocation requirement
- Severity: HIGH
- Status: VERIFIED_FIXED
- Affected files: `scripts/photobook_collaboration_poc.mjs`, `db/migrations/0186_m01_collaboration_yjs_poc.sql`
- Evidence: `scripts/photobook_collaboration_poc.mjs` reauthorizes outgoing update recipients and closes connections whose grants/session are no longer valid. The named realtime integration regression passed and verifies an already-open revoked collaborator receives no subsequent protected Page update.
- Original behavior before fix: Inbound writes were denied after revocation, but a still-open socket could receive broadcasts.
- Expected behavior: Once Editor access or the underlying session is revoked, the existing collaboration connection must stop receiving protected Page updates as well as stop writing them.
- Reproduction steps: Open the same Draft Page in Owner and Editor browser sessions, confirm both are synchronized, revoke the Editor's resource grant while keeping both sockets open, then edit the Page as Owner. Observe whether the Editor's client receives the new value. The existing reauthorized-write check is not sufficient to cover this read-delivery path.
- Impact: A former collaborator can continue viewing live changes to Draft Page content after access has been revoked.
- Recommended fix: Reauthorize connected recipients before protected updates are delivered or actively close their document connections when their grant, Couple Space state, or session changes. Add a regression that revokes access while both sockets remain connected and asserts the revoked client receives no later Page content.
- Verification criteria: **Met.** The live WebSocket regression confirms an existing revoked recipient stops receiving protected updates; inbound authorization remains enforced.
- First detected commit: `68f07e07e20ca70b638b3a51e825733c5e3fc791` (`feat(m01): add durable realtime collaboration POC`)
- Last reviewed commit: `6beebc8ab6fab1b29b0287acebdbfbc1db6c2e4e`

### REV-0026 — Editor can show Saved while a newer update is still pending

- Stage: Stage 05
- Module: M01 Photobook — Realtime Collaboration UI
- Related Task: OS-DYJP9S; realtime save-state verification
- Related BRD: M01 Photobook & Diary BRD, section 13.4
- Related Decision / AC: AC-37
- Severity: MEDIUM
- Status: VERIFIED_FIXED
- Affected files: `src/app/photobooks/photobook-collaboration-editor.tsx`, `scripts/photobook_collaboration_poc.mjs`, `e2e/photobook-ui.spec.ts`
- Evidence: The editor hashes each local Yjs update and reconciles it with the matching `durable-update` acknowledgement; acknowledgements arriving before local hash calculation are buffered. Quality gates run `47453909872` on commit `5bccf7a17cc3cab028bc43b54b4c3c7cc4ce4a9b` passed the required Photobook privacy/responsive E2E step, which includes the two-session delayed-ACK regression: it holds the first ACK, persists a later title edit, releases only the earlier ACK, and asserts the editor remains `saving` until the later ACK is released.
- Actual behavior: The editor no longer treats an unrelated or earlier durable acknowledgement as confirmation for the latest local edit. Matching update hashes keep it in `saving` while any newer update remains unacknowledged.
- Expected behavior: Saved is shown only after the latest local update has received durable confirmation; pending or offline edits continue to show a non-Saved state.
- Reproduction steps: In a live collaboration session, produce two local updates in quick succession while delaying the first update's database acknowledgement. Confirm whether the first acknowledgement changes the status to Saved before the second update is durably stored.
- Impact: Users can navigate away after seeing Saved even though their latest text change has not yet been confirmed as durable.
- Recommended fix: None required by current evidence; retain hash-matched durable acknowledgements and the delayed-ACK browser regression.
- Verification criteria: **Met.** The delayed-ACK E2E passed in Quality gates run 47453909872; the editor remained `saving` after the earlier ACK and only showed saved after the later durable ACK.
- First detected commit: `e0195f6` (`feat(m01): connect realtime photobook editor`)
- Last reviewed commit: `6beebc8ab6fab1b29b0287acebdbfbc1db6c2e4e`

### REV-0029 — Diary snapshot can link M02 images the destination audience cannot read

- Stage: Stage 05
- Module: M01 Photobook & Diary — Diary snapshot / M02 media usage
- Related BRD: M01 §§5.19, 7.4; AC-48
- Severity: MEDIUM
- Status: VERIFIED_FIXED
- Affected files: `db/migrations/0220_m01_diary_snapshot_media_audience_acl.sql`, `scripts/integration_db.py`, `src/modules/photobooks/features/diary/diary-timeline.tsx`
- Evidence: Migration 0220 checks every active destination Page/Book reader against each selected source media before the snapshot commits. `npm run test:db` passed 91/91; `test_m01_diary_snapshot_rejects_media_unreadable_to_page_audience` proves an unshared image is rejected with no Page mutation and then succeeds after the image is shared.
- Actual behavior: A snapshot cannot add an image unreadable by any active destination reader. The transaction leaves Page version/content and usage links unchanged on rejection; explicitly sharing the source makes it available to the destination audience.
- Expected behavior: Before committing the snapshot, ensure every selected image is readable by the destination audience or require an explicit M02 share/copy choice; reject the snapshot with a recoverable message when that condition is not met.
- Reproduction steps: Give User A a private Diary image, grant User B Viewer access to a Photobook Page but no M02 grant to the image, then select the image and confirm a Diary snapshot into that Page. Read the resulting Page as User B and request the referenced M02 variant.
- Impact: A confirmed snapshot can contain selected media that is silently unavailable to other intended readers, despite the UI promising a reader-access check.
- Recommended fix: Add a transactional audience-access check for every selected source image, or route the choice through M02's explicit share/copy contract before creating the Page usage links.
- Verification criteria: **Met.** Fresh-database regression verifies rejection without side effects and success after explicit sharing; all 91 DB integration tests pass.
- First detected commit: `0c75b64` (`feat(m01): snapshot Diary entries into photobooks`)
- Last reviewed commit: `cef949bdeea3bc51bf7ba9c24c5ad0a638d807a5`

### REV-0030 — Diary timeline silently hides entries after the first 200

- Stage: Stage 05
- Module: M01 Photobook & Diary — Diary Timeline
- Related BRD: M01 §5.16 (Diary Timeline)
- Severity: MEDIUM
- Status: VERIFIED_FIXED
- Affected files: `db/migrations/0221_m01_diary_entry_cursor_pagination.sql`, `e2e/diary-ui.spec.ts`, `scripts/integration_db.py`, `src/modules/photobooks/diary.service.server.ts`, `src/modules/photobooks/features/diary/diary-timeline.tsx`
- Evidence: Migration 0221 adds stable `(event_date,id)` keyset pagination and bounded page sizes; the Diary UI appends older entries through a continuation button. `npm run test:db` passed 91/91, including 205 tied-date entries paged across multiple requests with no gaps or duplicates. Authenticated desktop/mobile Diary E2E passed 2/2 and loaded all 205 entries across the UI boundary using a fresh isolated database.
- Actual behavior: Entries after the initial page can be loaded in stable order until the timeline is exhausted.
- Expected behavior: The Timeline should expose the owner's full authorized history through pagination/continuation or clearly supported date/search filters that can reach older entries.
- Reproduction steps: Create more than 200 entries with distinct Event Dates, open the Timeline, and try to reach an entry ordered after the first 200.
- Impact: Older Diary records become effectively undiscoverable through the primary history view as the account grows.
- Recommended fix: Add a stable cursor based on `(event_date,id)` and a continuation control, or implement the specified date/search filters with a way to query entries outside the initial window.
- Verification criteria: **Met.** Fresh-database regression pages 205 entries with tied dates and verifies full ordered coverage without gaps/duplicates; authenticated desktop/mobile E2E loads beyond the initial page and reaches the oldest entry.
- First detected commit: `77ba897` (`feat(m01): add private diary entry API`)
- Last reviewed commit: `cef949bdeea3bc51bf7ba9c24c5ad0a638d807a5`

### REV-0031 — PB-08 does not preview applying a template to the current Page

- Stage: Stage 05
- Module: M01 Photobook — Template Library
- Related BRD: M01 §5.10 PB-08; §5.8 Simple Editor
- Severity: HIGH
- Status: VERIFIED_FIXED
- Affected files: `db/migrations/0222_m01_template_current_page_replacement.sql`, `e2e/photobook-ui.spec.ts`, `src/modules/photobooks/features/books/editor/detail.tsx`, `src/modules/photobooks/features/books/templates/template-library.tsx`, `src/modules/photobooks/service.server.ts`, `src/server/photobooks/photobook-http.server.ts`
- Evidence: The library renders the selected template as the resulting current-Page layout, shows existing content/media and overflow consequences, and requires a confirmation checkbox. Migration 0222 version-fences replacement, revokes the old Page usage links, stores page content and links for 30-day recovery, and supports a version-fenced restore command. `npm run build`, `npm run typecheck`, the focused template migration regression, and all 91 database integration tests pass. The focused authenticated desktop/mobile E2E passed 2/2 using an isolated fresh database; the default local database still has a prior checksum mismatch for `0161_m02_media_export_requests.sql`.
- Actual behavior: Users can inspect the selected layout and what happens to existing content, cancel without mutation, confirm replacement, and restore the prior Page content while its recovery window and source permissions remain valid.
- Expected behavior: Show a faithful, read-only preview of applying the selected template to the current Page, including the content/slot and overflow consequences, before exposing any confirmed replacement action. Cancel must leave the Page unchanged.
- Reproduction steps: Open the Template Library for a populated Page, choose a template, select “Xem trước thay đổi trên trang hiện tại,” inspect the resulting layout and saved-content warning, then cancel or confirm. The desktop/mobile E2E verifies cancellation, replacement, and recovery.
- Impact: The workflow now lets users evaluate the replacement and recover prior content; source media access must still be valid during the recovery window.
- Recommended fix: None required by this finding; retain the version checks, recovery path, explicit confirmation, and desktop/mobile regressions.
- Verification criteria: **Met.** Fresh-database command/recovery coverage and authenticated desktop/mobile E2E prove preview, cancel without mutation, confirmed replacement, and recovery. E2E uses a fresh isolated database because the default local DB's recorded checksum for migration 0161 does not match the checked-in source.
- First detected commit: `b8e05de` (`feat(m01): preview templates on current page`)
- Last reviewed commit: `cef949bdeea3bc51bf7ba9c24c5ad0a638d807a5`

### REV-0033 — Page navigation can discard an unsaved canvas draft

- Stage: Stage 05
- Module: M01 Photobook — Advanced Editor / Page Manager
- Related Task: OS-VPECKN (pending text draft protection); OS-70CH41 and OS-FCEFVP (canvas conflict protection)
- Related BRD: M01 §§5.8, 5.10, 14.3
- Severity: MEDIUM
- Status: VERIFIED_FIXED
- Affected files: `src/modules/photobooks/features/books/editor/detail.tsx`, `src/modules/photobooks/features/books/editor/advanced-layout-editor.tsx`
- Evidence: In `detail.tsx`, `onAdvancedEditorDirtyChange` records `advancedEditorDirty.current` (around line 571), and `advanced-layout-editor.tsx` derives dirty state from local, unsubmitted canvas drafts (around lines 311–352). However, Page Manager's `onSelectPage` checks only `collaborationPending.current` (around lines 967–973) before calling `setSelectedPageId`. The Advanced Editor is keyed by the selected Page ID, so switching Pages unmounts its component and discards its local draft state.
- Actual behavior: With an unsaved canvas edit, selecting another Page succeeds because the text-collaboration pending guard is false; the editor unmounts and the local canvas draft is lost. The browser `beforeunload` handler does not run for this in-app navigation.
- Expected behavior: Preserve the canvas draft or block Page switching with an explicit save/discard decision, as the current text-collaboration guard does for pending Yjs changes.
- Reproduction steps: Open a draft Photobook with two Pages, change a canvas element's X/Y value without saving, then select “Mở trang 2 trong trình sửa.” Return to Page 1; the editor draft is gone while the stored Page still has the old value.
- Impact: A normal Page Manager action can silently discard the user's unsaved canvas work.
- Recommended fix: Apply the Advanced Editor dirty state to Page Manager navigation and other state-replacing refresh paths; preserve or explicitly resolve drafts before changing the selected Page.
- Verification criteria: A two-Page regression creates an unsaved canvas layout/text/transform draft, attempts navigation, and confirms the draft is retained or the user explicitly chooses to discard it; a saved draft still permits navigation.
- First detected commit: `1768f4e18ebd7d1946acdf1a61e9840d2e6bf3af` (current implementation review)
- Last reviewed commit: `51eab89a2a8826ae7b865646fe15070d9e686bdb`
- Resolution: The Page Manager selection callback checks `advancedEditorDirty.current` before changing the selected Page and keeps the editor mounted with a clear save-or-revert message. Manual Page selection and template-create auto-selection use that callback. `loadBook` also guards both before fetching and after the response, preventing a remote refresh from replacing a dirty editor.
- Verification: The PB-08 desktop/mobile regression now creates an unsaved X=22 layout draft at 390px, attempts Page 2 navigation, confirms Page 1 and the draft remain, then saves and navigates successfully. The focused Playwright run passed 2/2 on desktop and mobile; lint, typecheck, and the 108-route production build passed on commit `51eab89`.
- Review state: `VERIFIED_FIXED`: current Page navigation rejects a dirty canvas draft and retains it, while the save-then-navigate path works. A harness using the committed React component and mocked API confirmed this at desktop and mobile widths; task OS-7HRAJG's own authenticated desktop/mobile Playwright and CI results are also recorded above.
- Local follow-up (2026-12-11, Stage 05.74): a repeated full run retained the draft/Page correctly but exposed late refresh feedback overwriting the navigation-specific save/revert warning. Dirty refresh/invalidation callbacks now preserve that warning. The strict full M01 browser suite passed 22/22, followed by 3/3 mobile library repeats; lint/typecheck, unit 247/247, requirements 18/18, build 111 routes and PostgreSQL 101/101 passed. This is local follow-up evidence; independent review of the new commit is still required by the Stage goal.

### REV-0034 — Layout save retry is blocked by its own pending state

- Stage: Stage 05
- Module: M01 Photobook — Advanced Editor
- Related Task: OS-68K8M2
- Related BRD: M01 §§5.8, 5.10, 14.3
- Severity: MEDIUM
- Status: VERIFIED_FIXED
- Final verification (2026-12-13): authorized independent reviewer confirmed the recorded retry/target-binding defect on `99224cd588afa5985f491ac6f929409de18624f4` after verifying [CI #693](https://github.com/MinhQuun/OurSpace/actions/runs/48986129464) SUCCESS, including PostgreSQL and authenticated desktop/mobile regression. Fresh full M01 also passed24/24. This closes this finding's scope, not the broader P0 gaps.
- Exact-source follow-up (2026-12-15, `5da9bf631709738954c4ae89232e558706e37d97`): independent reviewer confirmed the retained command/target and fresh-lease retry path at this SHA. The authenticated two-session Playwright regression `two authorized Photobook sessions sync durable edits and stop after revoke` passed **2/2** on fresh synthetic DB `ourspace_stage05_rev0034_20261215`, desktop and mobile. It verifies the lost-response retry resends the same command/payload to the same URL, uses a different lease token and increments the Page version once; the selection-change regression also retains the original target. GitHub Actions returned no run for this push, so current-SHA CI remains pending for the Stage 05 closure gate.
- Affected files: `src/modules/photobooks/features/books/editor/advanced-layout-editor.tsx`
- Introduced in commit: `8207e32a` (layout command retry path; retained at `a35a17a`)
- Last reviewed commit: `a35a17a5f480b4a9535dc10bf8ab9076eaac1dd5`
- Evidence: `submitLayout(element, layout, retry, ...)` previously returned immediately when `pending` was true, before its `retry ? pendingRequest.current : ...` branch. Its error handler sets `pending=true` after an ambiguous non-success response, and the rendered “Thử lại lần lưu bố cục” button invokes `submitLayout(..., true)` while leaving that pending flag set.
- Actual behavior: If a layout PATCH receives a transient 503 or the connection drops after submission, the editor shows a Retry button. Clicking Retry exits at the pending guard, sends no second PATCH, and leaves the pending state indefinitely.
- Expected behavior: Retry must submit the same idempotency command and payload retained in `pendingRequest.current` so the editor can establish whether the original save committed.
- Reproduction: Select an element, change X, intercept the layout PATCH with HTTP 503, then click “Thử lại lần lưu bố cục.” The current call returns before reaching fetch.
- Impact: Users cannot resolve an ambiguous layout save through the provided recovery action, and Page navigation stays blocked by the persistent dirty/pending state.
- Recommended fix: Permit the pending guard on the retry branch when a pending request exists, preserving the original command and payload.
- Resolution: `submitLayout` now bypasses the `pending` guard only when `retry` is true. The retry continues to read the stored `pendingRequest.current`, then acquires a fresh edit lease and resends that command and payload.
- Regression: The authenticated two-session Playwright test simulates a committed layout PATCH whose response is lost, clicks Retry, and asserts that the second PATCH has the same command/payload, a different lease token, and only one database version increment.
- Additional local evidence (2026-12-11, Stage 05.73): the complete authenticated M01 directory passed 22/22, including this two-session retry on desktop and mobile, on fresh synthetic `ourspace_stage05_m01qa_20261211` with default request policies and local Storage. No independent reviewer or CI confirmation was available; status remains `FIXED_PENDING_REVIEW`.
- Verification: `npm run typecheck`, targeted ESLint, and Knowns diagnostics pass. The authenticated two-session app E2E now passes on desktop and mobile (2/2) against an isolated, freshly migrated synthetic database. The WebSocket proxy forwards server frames back to the editor; after the long conflict/canvas sequence, both sessions reload and verify the canonical saved content before the subsequent Page Manager scenario. The retry assertions pass on both projects. Keep `FIXED_PENDING_REVIEW` until CI and independent review confirm the regression.
- Independent review identified an additional selection-change case: the pending layout command for A could be retried with B's lease and URL. A desktop regression reproduced failure after switching layers. Commit `55ed92b518aa67bc8fb1af75da4c01ba54709b17` binds the lease, URL, saved baseline and draft cleanup to the retained command. The revised scenario passed desktop/mobile 2/2. An independent reviewer confirmed this specific fix, while also identifying REV-0036. CI #688 on 55ed92b is running; final-source CI and broader review remain pending.
- CI #688 subsequently completed successfully on `55ed92b`. A further local desktop/mobile regression also aborts the first request before the server receives it, switches selection, retries, and checks the original target is updated while the other layer's database layout stays unchanged. It passed 2/2 on the current follow-up source. These results precede final-source CI and the remaining independent review.


### REV-0035 — A session can expire while waiting and still acquire or change an element lease

- Stage: Stage 05
- Module: M01 Photobook — element edit leases
- Related Task: OS-55GKKR
- Related BRD: M01 §§8.2–8.4; session-bound object coordination
- Severity: MEDIUM
- Status: VERIFIED_FIXED
- Final verification (2026-12-13): authorized independent reviewer confirmed acquire/renew/release wall-clock expiry and contention regressions on `99224cd588afa5985f491ac6f929409de18624f4`, independently verifying [CI #693](https://github.com/MinhQuun/OurSpace/actions/runs/48986129464) SUCCESS with full PostgreSQL/migrations and M01 browser gates.
- Exact-source follow-up (2026-12-15, `5da9bf631709738954c4ae89232e558706e37d97`): independent reviewer rechecked the migration and contention test and confirmed the recorded scope at this SHA. `MigrationIntegrationTests.test_m01_element_lease_rechecks_session_expiry_after_lock_wait` passed **1/1** against isolated synthetic PostgreSQL; acquire, renew and release all reject after the session expires during lock wait, without changing the lease row. The exact-source push has no CI run; the earlier CI #693 remains historical evidence only.
- Affected functions: `app_internal.acquire_photobook_element_edit_lease`, `app_internal.renew_photobook_element_edit_lease`, `app_internal.release_photobook_element_edit_lease`
- Local detection commit: `891601dc9b9aaf3028f3e55041f4f8bd13357dd8`
- Evidence: In a disposable synthetic database built from that commit, hold the object's advisory lock, start acquire with a valid session, set the session to expire one second later, then release the lock. The result was `expired_session=t; acquire_after_lock_wait=t; live_leases=1`.
- Cause: Both pre-lock and post-lock session checks compare `expires_at` with `statement_timestamp()`. That timestamp remains the start of the waiting statement, so checking again after the lock does not detect natural expiry during the wait.
- Impact: An expired session can obtain or extend a short-lived coordination lease after contention. This may block another editor until lease expiry. This probe does not demonstrate an unauthorized content write; the next content command has its own authorization checks.
- Expected behavior: At the post-lock authority boundary, acquire, renew and release reject a session whose expiry has passed at the current wall clock, without creating/extending/deleting a lease.
- Resolution: Additive M01 migration `0255_m01_element_lease_wall_clock_expiry.sql` replaces the two checked session-expiry predicates in each of the three functions with `clock_timestamp()`. It preserves their current ACL/type/recovery logic, ownership and grants, and fails migration if the expected predicates are absent.
- Verification criteria: Fresh PostgreSQL contention regression expires the session after each waiting operation begins and before its lock is released; all three operations reject without changing lease rows. Existing authorization/exclusivity and desktop/mobile coordination tests remain green.
- Local regression: Before the migration, `test_m01_element_lease_rechecks_session_expiry_after_lock_wait` failed all three acquire/renew/release subcases (39.309 seconds). With the migration, that test and the existing comprehensive lease authorization/exclusivity test passed 2/2 in 70.154 seconds. The new test verifies the session expires after the waiting statement begins, all operations reject after lock release, and lease rows are unchanged. Full isolated final gates are still running.
- Review state: Fixed with local regression evidence; independent review and final gate confirmation pending. No CI or reviewer sign-off is claimed.
- Local follow-up at pushed source `2b39a3f`: the prior isolated full suite finished 102/102, then both lease regressions passed again 2/2 after the domain-schema rename. Current authenticated M01 E2E passed 22/22 (desktop 11/11, mobile 11/11). A Linux migration portability failure in CI #686 was corrected in the runner with a binary-LF fresh-install/replay regression, passing 1/1. Actual CI #687 and the final-source full PostgreSQL suite are active. Independent reviewer confirmation is still pending.
- Subsequent evidence: the full 2b39a3f PostgreSQL suite passed 104/104 and CI #687 completed successfully. An independent reviewer inspected the three session-expiry checks, contention regression and CI #688 and confirmed the fix for the recorded REV-0035 scope. CI #689 on the later source is pending. These results precede the retry fixes below.

### REV-0036 — Retrying a transform can clear another layer's local rotation draft

- Stage: Stage 05
- Module: M01 Photobook — Advanced Canvas
- Related Task: OS-GJ9H88
- Severity: MEDIUM
- Status: VERIFIED_FIXED
- Final verification (2026-12-13): authorized independent reviewer confirmed retained-target bookkeeping and rebased layer-order history on `99224cd588afa5985f491ac6f929409de18624f4` after independently verifying [CI #693](https://github.com/MinhQuun/OurSpace/actions/runs/48986129464) SUCCESS. Desktop/mobile regression retains the other layer's draft and verifies peer-added layer Retry/Undo/Redo positions. Broader personal-history coverage is separately tracked in the [P0 gap audit](Stage-05-P0-Gap-Audit.md).
- Independent reviewer observed that transform retry sends the retained command to its original element, while local saved-transform bookkeeping and draft deletion used the currently selected element. Selecting B after an ambiguous save of A could clear B's unsaved rotation draft and assign B the wrong local baseline.
- Resolution: `3c9efbcdaf59d53dbce30aac1ff0fe6a27ce62de` keys bookkeeping and draft cleanup by the retained command's element and uses the retained history result for a retry's layer order. Desktop/mobile authenticated regression creates a draft for B, loses the response to A's committed transform, selects B, retries A and checks B's draft is retained. The full scenario passed 2/2 after the fixture restored B's original value. Lint, typecheck and build passed. Reviewer and CI for this commit are pending; no pre-fix failure of this precise assertion is claimed.
- Further independent review found the retained history order could be computed from the old layer list before the first request rebases against the current Page. A follow-up change updates the pending history after the rebase, but a controlled concurrent-layer regression and review are still required. The finding remains open.
- Follow-up `597dd1a21b10190cf7f7f4803b07bd9276678c6c` updates retained history using the rebased result. Authenticated desktop/mobile regression adds a third layer while the editor list is stale and verifies the target position after Retry, Undo and Redo as 2/0/2; both passed. A separate reviewer inspected the fix and test and found no further defect in that path. A subsequent independent write is not explicitly covered. CI #689 for this source is pending, as are the broader Stage 05 review and remaining P0 tasks.
