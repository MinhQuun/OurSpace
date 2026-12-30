---
id: OS-DXYG05
title: REV-0008 — stream M02 export assembly and delivery with bounded memory
status: done
priority: high
labels:
  - M02
  - Stage04
  - review-finding
createdAt: '2026-12-02T01:48:42.465Z'
updatedAt: '2026-12-30T02:17:12.588Z'
completedAt: '2026-12-29T23:59:17.923Z'
timeSpent: 0
parent: OS-XH806W
spec: Docs/04_OURSPACE_REVIEW_FINDINGS.md
fulfills:
  - OS-XH806W AC 1
---
# REV-0008 — stream M02 export assembly and delivery with bounded memory

## Description

<!-- SECTION:DESCRIPTION:BEGIN -->
Resolve the export worker/storage/artifact peak-memory amplification without adding a product quota. Build and deliver the existing 500 MiB technical maximum with bounded per-file/chunk memory, preserve integrity checks and authorization ordering, and verify process memory or deterministic chunk bounds.
<!-- SECTION:DESCRIPTION:END -->

## Acceptance Criteria
<!-- AC:BEGIN -->
<!-- AC:END -->

## Implementation Plan

<!-- SECTION:PLAN:BEGIN -->
1. Preserve approved M02 export semantics and the current configured byte maximum. 2. Stream ZIP assembly through bounded chunks into a private temporary artifact, hashing and counting bytes while writing. 3. Upload using a known Content-Length and stream; verify Storage by hashing/discarding rather than retaining a full readback. 4. Stream authenticated download only after a full integrity verification and fresh DB authorization recheck. 5. Add deterministic bounded-chunk/memory regression tests and run focused + full validation. 6. Update review/build report and push small commits.
<!-- SECTION:PLAN:END -->

## Implementation Notes

<!-- SECTION:NOTES:BEGIN -->
2026-12-02: committed/pushed streaming assembly, Storage upload/read-back verification, and artifact delivery as a229663820c35da749476c38067efa2264d646f1. Lint/typecheck/build, 25 Vitest files/89 tests, requirements 11/11, Storage integration 6/6, E2E 4/4 passed. Deterministic app chunks are <=64 KiB and ZIP bytes equal legacy output. Keep task in progress: worker retains source buffers up to the existing aggregate limit and maximum-size/concurrent worker RSS remains unmeasured; do not mark acceptance criteria complete. See Docs/04_OURSPACE_REVIEW_FINDINGS.md REV-0008.



Maximum-size process measurement added in commit 04686f05b23c51dd7809f8bd8c4dec7ce6d4b4c7 and pushed to origin/master. `npm run test:m02:rss` ran two concurrent worker instances, each with 522,190,848 synthetic source bytes (1,044,381,696 total); both completed and streamed/hash-consumed their ZIPs. Measured baseline RSS 54,710,272 bytes, peak 1,099,591,680 bytes (1,048.7 MiB), increase 996.5 MiB. The isolated benchmark uses an in-memory synthetic source and sink; it does not yet exercise real Storage upload/read-back/artifact delivery at maximum size. Keep this task in progress pending the remaining live Storage evidence and independent review.



Follow-up pushed as 98f85fa3c4b0017bcc8afe99534e0870d2fd6245. Local Storage upload limit now matches the 500 MiB approved cap. `npm run test:m02:rss` passed against live local loopback Storage through source upload, worker read, ZIP assembly, artifact upload/read-back, and artifact delivery: 522,190,848 source bytes; 522,191,716 delivered ZIP bytes; RSS baseline 62,009,344, peak 628,928,512 bytes (599.8 MiB), increase 540.7 MiB. `npm run test:m02:rss:synthetic` also passed with two concurrent workers; peak 1,048.7 MiB for 1,044,381,696 aggregate source bytes. The live Storage case uses a mocked DB/ACL projection, so it does not replace independent authorization or managed-runtime review. Keep status in progress pending reviewer validation.



2026-12-02 source-retention remediation pushed in c799563be763999fbdbfa83d4c6f4ff9995b704b: worker now measures CRC/length from a verified Storage stream, then streams a second verified read directly through ZIP assembly for selection, album, and library parts; it no longer stores source media buffers in the entries array. Live local Storage 498 MiB export plus upload/read-back/artifact delivery passed with RSS baseline 62,676,992, peak 128,151,552 bytes, +62.4 MiB. Two concurrent 498 MiB worker paths passed a synthetic streaming benchmark at 59,990,016 peak RSS (+3.6 MiB), explicitly not concurrent live Storage/runtime evidence. Focused worker/ZIP 12/12, full Vitest 25 files/94, Storage race 2/2, RSS live 1/1, RSS concurrent synthetic 1/1, lint/typecheck/build PASS. Build Report checkpoint is pushed as 1d1ffbe93b0ac35f6a1f8a2b1ddc90e1c41fa52b. Keep independent review pending; do not close Stage04 or parent export task.

2026-12-02 continuation after reviewing the full Docs/04_OURSPACE_REVIEW_FINDINGS.md again: current prior evidence has one live Storage worker and two concurrent synthetic workers. Building a new two-worker concurrent live Storage RSS regression to close the remaining runtime-memory evidence gap; local host had 2.6 GB free before the run. No product cap or managed runtime setting will be changed.

2026-12-02 follow-up: Added and pushed commit 443096510eec1e31db8394e485675056aac36d40 with an actual two-worker concurrent live local Storage RSS regression. Each worker processed 522,190,848 source bytes through upload, two-pass source reads, streamed ZIP upload/read-back, integrity verification and artifact delivery; both delivered 522,191,716 bytes. Peak process RSS 126,488,576 bytes (120.6 MiB), increase 60.7 MiB. The job/ACL DB projection is synthetic; local Storage is real. Measurement JSON is written under ignored .local and parsed by the test. Lint/typecheck/build, 25/95 Vitest, 17/17 requirements, focused concurrent RSS test PASS, diff check pass. Remains in review pending independent reviewer assessment; no managed runtime memory/concurrency setting changed.

04.145 · Review độc lập 8f47d8af. Kế hoạch kiểm lại ACL sau khi mở luồng cuối và trước lần đọc nguồn thứ hai, đo ZIP đủ 524288000 B với một/hai worker trên Storage cô lập, kiểm lease/restart/cleanup. Giữ in-review đến khi reviewer xác nhận bằng chứng. Không thay giới hạn sản phẩm.

stream_review xác nhận ACCEPT implementation b0d39b83ad2cd36882c2d36943820f3d1ee4cb95. 108 unit, 9 PostgreSQL, 7 Storage, 4 artifact-live, 2 race, 2 RSS live và 1 synthetic. 524288000 B/ZIP, RSS đỉnh 135200768/139698176 B. Giữ REV-0008 FIXED_PENDING_REVIEW và Docs/M02_EXPORT_CLEANUP_DEPLOYMENT.md cho đo tại đích, giới hạn memory và một replica. Chưa xác minh production hoặc chuyển Stage 15.

04.148 · Nghiệm thu implementation M02 trên 6d67fe34ed31efb4d74e4f8399be08deb45d7413. stream_review ACCEPT, không còn thiếu sót implementation. Giữ nguyên phép đo JSON live 500 MiB tại b0d39b83, kiểm lại grant Active so với Frozen bằng migration 0430. Quality #810 attempt 1 đạt 9/9, 275/275 PostgreSQL, 426 unit, 21 requirements. https://github.com/MinhQuun/OurSpace/actions/runs/52659498702 . Theo PO ngày 30/12/2026, phần production EXTERNAL_BLOCKED thuộc OS-4G1B04, OS-X1B120, OS-VA3EQ0, OS-0JGV3C và OS-WHNT83. Chặn bật export đến khi xác minh đủ cả năm. Xem Docs/BuildReports/Stage-04-Media-Library.md.
<!-- SECTION:NOTES:END -->

