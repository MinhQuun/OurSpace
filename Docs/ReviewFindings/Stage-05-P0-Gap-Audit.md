# Stage 05 — remaining approved P0 scope audit

## Current checkpoint — 2026-12-18 follow-up

Source/test checkpoint `36bcf1b4e65fc916534a52997d66f4160ccd8953` is committed and pushed to `origin/master`. It implements `OS-C2Y8JS` library discovery/whole-Book duplication and corrects presence state so transient connection setup does not masquerade as unsaved edits. Quality [#713](https://github.com/MinhQuun/OurSpace/actions/runs/50225250062) completed **SUCCESS** via `workflow_dispatch` on this exact SHA; the verify job confirms all workflow steps passed. Three later commits only update Docs/Knows. A separate uncommitted Photobook theme-creation source slice is not covered by #713. The custom search/sort CSS diff remains unstaged and is not in the CI source. Current-scope independent review remains pending; Stage 05 remains **IN_PROGRESS**.

Newer PB-02 theme source/test commit `f35c1e61260ad3945a86ee37346850048d50b5af` is committed locally with synchronized Docs/Knows evidence. It passed unit 54/54, synthetic PostgreSQL 1/1, lint, typecheck, build (111 routes), and authenticated create E2E desktop/mobile 2/2. At this checkpoint, `origin/master` is still `ee98512567fba587d8e4d0e024662a9fc3cc29fd`; push, exact-source Quality CI, and independent review for this newer commit are pending. This is only the theme slice of `OS-5W9T7Y`; its other AC remain open.

Quality [#712](https://github.com/MinhQuun/OurSpace/actions/runs/50206365414) completed **FAILURE** on `6a273dcb1388c345446bccb1b3b2fdb4156d2993`: all steps through the database/migration gates passed, but desktop Photobook privacy E2E failed because a disconnected session was shown as “has unsaved changes” and blocked private Publish. This is the older source tree, before the current presence fix. The remaining workflow gates were skipped after this failure.

On synthetic PostgreSQL, the current local library slice passed focused Photobook service/HTTP tests **92/92** and `MigrationIntegrationTests.test_authorized_discovery_and_duplicate` **1/1**. Authenticated duplicate and private Publish/Reader/PDF flows passed desktop/mobile **4/4** on synthetic DB `ourspace_stage05_library6`. An earlier mobile run had a single non-reproducible Canvas-delete 409; isolated and combined reruns passed. These local results do not replace independent review or exact-source Quality CI.

The current-source two-session collaboration/retry/revoke E2E also passed **2/2** desktop/mobile on `36bcf1b4`; AC-40 was 40/40 under two seconds. Quality #713 and the required current-scope independent review remain pending, so this does not close any P0 group or REV finding.

For `OS-WPBWQF`, current local synthetic PostgreSQL coverage passed `test_m01_photobook_image_pattern_backgrounds_and_sticker_replacement_are_authorized` **1/1**; the authenticated desktop/mobile private-Book flow covering sticker replacement and editor/PDF background rendering passed **4/4**. Knowns AC1–3 are now locally checked; exact-source CI #713 and current-scope review are still required for AC4/task closure.

The current Known inventory is 114 tasks tagged `stage05` (97 done, 13 in progress, 4 todo) plus 5 untagged Stage05 tasks in review: 119 combined, with 22 open. Stage 06/M05 is a separate workstream and its activity does not close Stage 05/M01.

Current local progress on `OS-5W9T7Y`: a Book theme selection (`classic` default, `warm`, `minimal`) now persists atomically with private Book/opening-Page creation. Unit 54/54, synthetic PostgreSQL 1/1, lint, typecheck, build (111 routes), and authenticated create E2E desktop/mobile 2/2 pass on the local worktree. This covers only theme persistence; cover selection, initial template, explicit sharing, and full Overview metadata/activity remain missing. No AC is checked; independent review and exact-source CI for this later source are pending.

### Earlier 2026-12-18 checkpoint

Source/test `dea02042` plus the `1aed3a14` negative-access probe and the historical #711/#712 dispatch are described below. Quality #711 passed on the earlier source tree; #712's final result is now recorded above.

## Earlier evidence

Quality run [#706](https://github.com/MinhQuun/OurSpace/actions/runs/49993038790) **failed on predecessor `f852ace`**. Setup through `db:runtime` passed. Photobook E2E had 20 passes, 4 failures, and 2 skips: desktop/mobile Publish stayed disabled after a Page became private; the offline assertion failed on both projects. The offline failure was traced to test instrumentation closing the last arbitrary WebSocket, which could be the presence socket; commit `93ad442` now identifies the page-collaboration socket by Yjs document name. Focused desktop/mobile interruption tests pass locally. Publish failure remains unexplained, though the focused desktop test passes locally. Later Diary, recovery, sharing, database, and auth gates were skipped. No exact-source Quality workflow run exists for `93ad442` yet; independent review remains open. Run [#705](https://github.com/MinhQuun/OurSpace/actions/runs/49968035666) failed on ancestor `113535c` at Publish-enabled assertion. The prior scoped review through `074bce0` does not approve current milestone. Stage 05 remains **IN_PROGRESS**; the capability table below records original audit gaps and is not current-source acceptance evidence.

Audit source: approved M01 in [Master Spec](../01_OURSPACE_MASTER_SPEC_APPROVED.md), independently inspected by the user-authorized `stage05_complete_review` agent. Source checkpoint: `99224cd588afa5985f491ac6f929409de18624f4`; [CI #693](https://github.com/MinhQuun/OurSpace/actions/runs/48986129464) passed. Updated 2026-12-13.

**Stage05 remains IN_PROGRESS.** The 72-row acceptance map is a traceability aid, not an exhaustive implementation proof. The full screen responsibilities, core tools, exceptions and DoD contain requirements that the previous tests did not cover. These are existing approved requirements; their implementation is not optional merely because a corresponding input is optional for users.

The original 29 review tasks have now been individually accepted. REV-0034/0035/0036 and the typography correction have independent final-source confirmation. On 2026-12-14, image appearance OS-QHVKE9 was also individually accepted after independent source/actualPDF/recovery review and exact-source CI695 SUCCESS on ac9d5c7. Copy OS-MDQ9DK is in progress; the other16 groups remain todo. The table records the gaps at the original audit checkpoint; only the explicitly accepted image group has closed so far.

| Required capability | Approved source | Canonical task | Missing behavior at audit checkpoint |
| --- | --- | --- | --- |
| Library discovery and Book duplication | PB-01 §5.3 | OS-C2Y8JS | Search, sorting, Duplicate Book, owner and authorized-page count on cards; current category filters/Page duplicate are insufficient. |
| Creation and Book presentation choices | PB-02/03 §§4.2,5.4–5.5 | OS-5W9T7Y | Cover, theme, initial template, deliberate sharing choice, and Book metadata/activity presentation. |
| Later orientation changes | §6.2, EX-25 | OS-W9V7EB | Portrait/Landscape preview, confirmation and recoverable change; creation-time orientation is already supported. |
| Functional Simple template slots | PB-06 §§6.3/6.6, UC-02/08, AC-20 | OS-GSC7NB | Per-slot text editing/formatting and identity-preserving Replace Photo. Existing media append/remove is not replacement. |
| Element copy/paste/duplicate | PB-07 §6.5 | OS-MDQ9DK | Ordinary element clipboard and duplication, independent identities and authorized linked assets. |
| Image appearance | §6.4 | OS-QHVKE9 | Editable opacity and basic border/frame, consistently rendered in editor/Reader/PDF; shape styling alone is insufficient. |
| Backgrounds and sticker replacement | §6.4, PB-07 | OS-WPBWQF | Image/pattern backgrounds and in-place sticker choice replacement. |
| Arbitrary text-box co-editing | §8.2, UC-05, AC-26 | OS-M35RJ0 | Local implementation now uses per-element Y.Text with DB durability, text Undo/Redo and generation/ACL fencing; desktop/mobile E2E and DB/WebSocket probes pass locally. Exact-source CI and independent review remain pending. |
| Within-page collaborator location | PB-10 §§6.5/8.1/14.2, AC-24 | OS-02C158 | Selected-element/text-position transport and display; page roster alone is not within-page presence. |
| Complete personal Undo | PB-07 §§6.5/8.8, AC-21 | OS-ATPTAV | Creation, text/typography/style/background changes are outside current layout/transform/state/crop/delete history. |
| Remote-editor Publish coordination | §8.10, UC-10, EX-13 | OS-0S5FV9 | A's Publish must account for B's unconfirmed work; current gate is local only. |
| Accessible Draft revision history | PB-11 §§8.9/12.4 | OS-AE2ZY7 | Read/preview/restore saved Draft revisions, including before_restore/restore records; current UI lists publications only. |
| Explicit Published/Draft read/export source | PB-03/04/13, UC-13 | OS-1KPFX2 | Authorized source choice for Reader/PDF without restoring/mutating the Book. |
| Picker album and multiple selection | PB-09 §5.11 | OS-H2WRJX | Album browsing/filtering and confirmed multiple-item placement. Existing M02 upload may remain delegated. |
| Diary authoring and metadata | DI-02 §§4.3/7.1/7.3 | OS-VQCVJK | Basic rich text, versioned autosave, mood/tags and browser-exit protection. |
| Diary discovery, reading, sharing, lifecycle | DI-01/03 §§4.6/5.16–5.18/9.2 | OS-XWRYBP | Search/filter/sort, reading/detail mode, authorized sharing, Archive/Trash/Restore and edit history. |
| Snapshot destination workflow | DI-04 §5.19 §§7.4–7.5 | OS-DP97R3 | Insertion preview, named destination audience and create-new-Page destination. |
| Permission-change history | PB-12 §5.14 | OS-VJZ305 | Authorized history presentation through the platform-owned permission/audit boundary. |

Source anchors inspected by the reviewer include PhotobookLibrary/createBook/visibleBooks, PhotobookService.create, PhotobookDetail, PageStructureManager, template catalogue types, PhotobookPageMedia.place/remove, PhotobookCollaborationEditor, pageTextElement, submitTextEdit, BackgroundCommand/submitBackground/submitSticker, CanvasHistoryKind/recordHistory, PublicationHistory/PublicationPreview, PhotobookPdfExport/read_photobook, DiaryTimeline/changeDraft/persistDraft/loadSnapshotBook/createDiarySnapshot, DiaryService and PermissionPanel/SharingPanel. The collaboration server is `scripts/photobook_collaboration_poc.mjs`; saved Draft restore records originate in migration0248.

Implementation proceeds through canonical tasks, with per-group plans, real allow/deny and desktop/mobile evidence, independent review and final-source gates. Image appearance is first because later copying and template replacement must retain the complete supported property set. Remaining group dependencies will be resolved without reducing scope.

The audit does **not** add Photobook video/music, sophisticated animation, commercial prepress, full offline editing, Diary realtime co-typing, exact marketing template names or unspecified RPO/RTO as P0. Place/Trip/Event links and M09 comments are conditional on their source contracts; safely represent unavailable integrations without implementing other stages under this goal. Panels may satisfy screen responsibilities; separate routes are not required.

Latest gate checkpoint (2026-12-17): exact-source Quality #710 passed Photobook privacy/responsive E2E; Diary privacy/conflict-safe responsive E2E is running. This does not close any listed P0 group; the gap audit remains open, particularly arbitrary Advanced canvas text co-editing (`OS-M35RJ0`).

CI #710 has since passed Diary privacy/responsive E2E, isolated M01 recovery, Photobook sharing, database tests, and Auth startup/environment/unit gates; Auth HTTP is running. No P0 group is closed by these gates.

Final Quality #710 result: exact source/test SHA `8d6bb3984927303d20e8f9c5aff238dc7f92c23b` completed SUCCESS, including Auth HTTP and cleanup. The result does not satisfy or close the P0 implementation groups listed above; Stage 05 remains open.
