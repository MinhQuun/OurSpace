# Stage 05 — remaining approved P0 scope audit

## Current checkpoint — 2026-12-19 — Canvas, permissions and Diary

Stage 05 is **IN_PROGRESS** with 108 of 121 tasks done and 13 open (11 in progress, 2 todo). [Quality #721](https://github.com/MinhQuun/OurSpace/actions/runs/50456515918) passed on verified `7ebc8853` after the #719 and #720 Publish failures. DI-04 AC1–3 passed locally with full M01 38 passed and two CI-only skips. [Quality #722](https://github.com/MinhQuun/OurSpace/actions/runs/50494964038) passed on verified `2dc55afa` (Reader 4/4 locally). [Quality #723](https://github.com/MinhQuun/OurSpace/actions/runs/50495255882) is running on verified `a11ec892` (Diary, local PostgreSQL 116/116 through migration 0280). [Quality #724](https://github.com/MinhQuun/OurSpace/actions/runs/50497342959) pending on verified `a66f6cc7`. PB-03 role checks 6/6 and M01 38 passed locally, two CI-only probes skipped. Canvas history AC1 passed on the rebuilt source (288 unit, 18 requirements and fresh M01 40 passed with two CI-only skips, including two-account revocation). Separate 0281 image recovery integration 1/1 locally. Independent review pending.

[Individual decisions](History/2026-12-19.md#individual-decisions-on-quality-718) now cover Diary authoring, orientation, multi-select picker and canvas copy. The [registration history regression](History/2026-12-19.md#creation-time-permission-history) reproduced on both signatures.

The [implementation checks](History/2026-12-19.md) include actual image delivery and denial after revocation. Viewer activity was checked in PostgreSQL. Independent acceptance of the full role matrix remains open.

### Open work by Knowns task

The 114 tagged tasks plus five PB-11 tasks and two additional M01 tasks make 121 unique tasks. The [dated review](History/2026-12-19.md) records the evidence behind each decision. The historical audit below describes earlier gaps and does not define today's open count.

| Work | Knowns | Remaining evidence or implementation |
| --- | --- | --- |
| Selection presence | OS-02C158 | Final visibility, reconnect and revoke evidence with independent review |
| Publish readiness | OS-0S5FV9 | Verify saved and disconnected peer states after the Canvas fix |
| Reader and PDF sources | OS-1KPFX2 | Verify Draft and Published selection and private Page filtering on final code |
| Cover and Overview | OS-5W9T7Y | AC1–4 locally verified. Independent review and current-source Quality for the four roles remain open |
| Draft revisions | OS-AE2ZY7 | Confirm preview, restore and recovery against the current source |
| Library | OS-C2Y8JS | Independent review and current-source confirmation of search and Duplicate Book |
| Diary snapshot | OS-DP97R3 | Independent review and Quality on the confirmed destination workflow |
| Canvas text | OS-M35RJ0 | Verify co-editing, reconnect and per-user text history on the current source |
| Permission history | OS-VJZ305 | Verify creation-time grants, owner-only access, retry and pagination |
| Backgrounds and stickers | OS-WPBWQF | Review and CI for the integrated implementation including Reader and PDF |
| Personal Undo | OS-ATPTAV | AC1 passed locally. Two-account stale creation and revoked Undo passed on desktop and mobile. Image placement, remaining conflict evidence, review and exact-source CI remain open. |
| Simple templates | OS-GSC7NB | Todo. Edit individual slots and replace a photo without losing layer identity |
| Diary Timeline | OS-XWRYBP | Todo. Search, detail, sharing, lifecycle and retained edit history |

All open rows require the applicable final tests and independent review before acceptance.

### PB-11 checkpoint — 2026-12-18

Quality [#718](https://github.com/MinhQuun/OurSpace/actions/runs/50267199371) passed on `49c74e89f82b09fe57e6247ea1ed3036cf873e03`. Verified docs base `9013c226` on local and remote `master`. Stage 05 remains **IN_PROGRESS**. **17 open** (13 in progress, 4 todo, 0 in review). The 114 tagged tasks plus five PB-11 tasks and two completed M01 tasks (`OS-RZCM4P`, `OS-PSYPXN`) give 121 total, 104 done. The earlier count of 119 omitted the last two. M02 integration tasks owned by Stage 04 are excluded.

PB-02 now includes explicit sharing with Private selected by default. Next work covers M02 image authorization for covers and PB-03 Overview. Current-scope independent review remains open.

The [PB-11 decisions](History/2026-12-18.md#pb-11-acceptance-by-criterion) cover snapshot read, preview, comparison, write fencing and room isolation. They do not close the separate Draft revision history audit.

### Earlier template checkpoint

Local `HEAD` and verified `origin/master` are docs checkpoint `45b8e5f3b9079462cf6ff227f98844248cf61673`; source/test commit `bf803459be9fb4abc8debcd548f0674a02cedbc8` is the exact source covered by Quality #715, which completed SUCCESS. Quality #713 and #714 also passed on their respective earlier SHAs. Current-scope independent review remains pending; Stage 05 remains **IN_PROGRESS**.

The pushed PB-02 creation source persists the supported theme and an orientation-compatible canonical template in the same private Book/Page/idempotency transaction. `OS-5W9T7Y` AC2 is checked. Cover choice, explicit creation-time sharing, full Overview metadata/activity, and independent review remain open. Local unit 54/54, synthetic PostgreSQL 1/1, lint, typecheck, and build (111 routes) passed. On a fresh DB with hardened migration 0276, authenticated create/Reader/PDF passed desktop 1/1 and isolated mobile 1/1; two combined fresh-DB mobile attempts hit a later, separate canvas DELETE HTTP 409, while an earlier DB revision passed 2/2. Quality #715 completed SUCCESS on exact source/test `bf803459be9fb4abc8debcd548f0674a02cedbc8` across all gates.

Quality [#712](https://github.com/MinhQuun/OurSpace/actions/runs/50206365414) completed **FAILURE** on `6a273dcb1388c345446bccb1b3b2fdb4156d2993`: all steps through the database/migration gates passed, but desktop Photobook privacy E2E failed because a disconnected session was shown as “has unsaved changes” and blocked private Publish. This is the older source tree, before the current presence fix. The remaining workflow gates were skipped after this failure.

On synthetic PostgreSQL, the current local library slice passed focused Photobook service/HTTP tests **92/92** and `MigrationIntegrationTests.test_authorized_discovery_and_duplicate` **1/1**. Authenticated duplicate and private Publish/Reader/PDF flows passed desktop/mobile **4/4** on synthetic DB `ourspace_stage05_library6`. An earlier mobile run had a single non-reproducible Canvas-delete 409; isolated and combined reruns passed. These local results do not replace independent review or exact-source Quality CI.

The current-source two-session collaboration/retry/revoke E2E also passed **2/2** desktop/mobile on `36bcf1b4`; AC-40 was 40/40 under two seconds. Quality #713 and the required current-scope independent review remain pending, so this does not close any P0 group or REV finding.

For `OS-WPBWQF`, current local synthetic PostgreSQL coverage passed `test_m01_photobook_image_pattern_backgrounds_and_sticker_replacement_are_authorized` **1/1**; the authenticated desktop/mobile private-Book flow covering sticker replacement and editor/PDF background rendering passed **4/4**. Knowns AC1–3 are now locally checked; exact-source CI #713 and current-scope review are still required for AC4/task closure.

The current Known inventory is 114 tasks tagged `stage05` (97 done, 13 in progress, 4 todo) plus 5 untagged Stage05 tasks in review: 119 combined, with 22 open. Stage 06/M05 is a separate workstream and its activity does not close Stage 05/M01.

Current local progress on `OS-5W9T7Y`: theme and canonical initial-template choices persist atomically with private Book/opening-Page creation. Unit 54/54, synthetic PostgreSQL 1/1, lint, typecheck, build (111 routes), and authenticated create/Reader/PDF E2E desktop/mobile 2/2 pass on the local worktree. AC2 is checked. Cover selection, explicit sharing, and full Overview metadata/activity remain missing; independent review and exact-source CI for this later source are pending.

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

Latest exact-source gate checkpoint (2026-12-18): Quality [#715](https://github.com/MinhQuun/OurSpace/actions/runs/50250566569) completed **SUCCESS** on template source/test SHA `bf803459be9fb4abc8debcd548f0674a02cedbc8`, including all workflow gates and cleanup. It verifies the initial-template creation slice only. It does not close any listed P0 implementation group; Stage 05 remains open, particularly arbitrary Advanced canvas text co-editing (`OS-M35RJ0`) and the creation-time cover/share/Overview requirements tracked by `OS-5W9T7Y`.

Source/test commit `d94d45fc975d7a5a46b2b39cdce2e50d87f0933b` now contains the `OS-5W9T7Y` explicit create-time `viewer`/`commenter`/`editor` sharing slice with a Private default, resolving and locking the active partner server-side. Synthetic PostgreSQL integration passed **1/1** and focused authenticated E2E passed desktop/mobile **2/2** on `ourspace_stage05_create_share_20261218`. GitHub confirms the commit is present; exact-source Quality workflow_dispatch and independent review remain pending. No P0 task or review finding is closed.

Quality [#716](https://github.com/MinhQuun/OurSpace/actions/runs/50257655193) completed **FAILURE** after the Photobook privacy/responsive E2E failed; its downstream gates were skipped. The owner/partner cookie correction was committed as `4c7d8ba47dde50e9aed76419575a945201289e9b`. Exact-source Quality [#717](https://github.com/MinhQuun/OurSpace/actions/runs/50263883098) then failed only at mobile canvas deletion: the stale-version API returned HTTP 409; desktop passed and 27 tests passed, 2 skipped, 1 failed. Earlier gates through DB runtime, Storage startup and failure propagation passed; later Diary, recovery/sharing, database/Auth and cleanup gates were skipped. Commit `49c74e89f82b09fe57e6247ea1ed3036cf873e03` updates the test to verify the element survives the conflict refresh and retry once; focused desktop/mobile passed **2/2**. Exact-source Quality [#718](https://github.com/MinhQuun/OurSpace/actions/runs/50267199371) completed **SUCCESS** on the exact commit; all gates and cleanup passed. No task or finding status changes; independent review and remaining P0 work stay open.
