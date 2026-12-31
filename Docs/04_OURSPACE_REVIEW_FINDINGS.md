# OUR SPACE — INDEPENDENT REVIEW FINDINGS

**31/12/2026 · Stage 15 · EXTERNAL_BLOCKED** · [Các phép thử local và SHA](BuildReports/Stage-15-Deployment-Handoff.md) · [Từng task, review và bằng chứng còn thiếu](ReviewFindings/Stage-15-Deployment-Audit.md) · [Quyền SQL và quy trình](BuildReports/Stage-15-Operations-Runbook.md#sql). Chưa có quyền chạy trên đích. Lịch gần nhất đã kiểm [#71](https://github.com/MinhQuun/OurSpace/actions/runs/52880541803) bị bỏ qua. Cả năm task M02 còn todo, REV-0004/0007/0008/0015 giữ FIXED_PENDING_REVIEW. Giữ tắt export production.

**Stage 14 · `DONE` · 14.08 (`116 mục`: 112 `VERIFIED_FIXED`, 4 `FIXED_PENDING_REVIEW`, 0 `OPEN`)** · [PO V1.0](PO_V1_POLICY_DECISIONS_APPROVED.md) · [Kiểm thử](BuildReports/Stage-14-Backup-Restore-Hardening.md) · [Release](BuildReports/Stage-14-Release-Report.md) · [Audit](ReviewFindings/Stage-14-P0-Gap-Audit.md). [Quality #814](https://github.com/MinhQuun/OurSpace/actions/runs/52719892337) PASS 9/9 (`dc6df75f`, 11m 52s, **282/282 PG**). `RELEASE_READY: NO (EXTERNAL_BLOCKED — 5 nghĩa vụ M02 Stage 15 & host RSS OS-VA3EQ0)`.

**Stage 04 · DONE · 04.148** · Source 04.147 đã push và đối chiếu với origin/master tại `6d67fe34ed31efb4d74e4f8399be08deb45d7413`. [Quality #810](https://github.com/MinhQuun/OurSpace/actions/runs/52659498702) lần 1 đạt 9/9 trong 12 phút 04 giây. Ba reviewer chấp nhận implementation M02. Export production vẫn bị chặn.

04.146 · PUSHED `8f6c558bfcc90d8005e16dae2e459a2737ad4154` · HEAD và origin/master trùng. [Quality #809](https://github.com/MinhQuun/OurSpace/actions/runs/52646411414) PASS 9/9 (14m11s). Independent review kết luận `CHANGES_REQUIRED` (`M02-REV-01..06`).

04.145 · PUSHED `b0d39b83ad2cd36882c2d36943820f3d1ee4cb95` · HEAD và GitHub master trùng khi đối chiếu. Kiểm tra Gallery, Viewer và recovery tiếp nối tại 04.146–04.147.

## 30/12/2026 · Stage 04

[Review độc lập](ReviewFindings/History/2026-12-30.md) chấp nhận sáu điểm M02-REV-01…06 sau sửa. Trong [18 finding gốc](ReviewFindings/Stage-04-Media-Library.md), giữ 14 VERIFIED_FIXED và 4 FIXED_PENDING_REVIEW cho vận hành production EXTERNAL_BLOCKED. [Ma trận nghiệm thu](ReviewFindings/Stage-04-P0-Gap-Audit.md) · [Năm nghĩa vụ bắt buộc](M02_EXPORT_CLEANUP_DEPLOYMENT.md).

## 29/12/2026 · Review đến `1da0ae99`

Đã đối chiếu [105/105 commit từ sau `4217c7a1`](ReviewFindings/History/2026-12-29.md#đối-chiếu-105-commit). Đã sửa cả hai lỗi M03 và [kiểm thử trên dữ liệu mẫu](ReviewFindings/History/2026-12-29.md#os-jngnwx). Đã xác minh độc lập ngày 30/12, xem lịch sử.

- **[REV-0112](ReviewFindings/Stage-07-P0-Gap-Audit.md#rev-0112) · MEDIUM** · Danh sách sắp tới lấy năm cuộc hẹn theo thời điểm thực và hiển thị múi giờ của từng cuộc hẹn có giờ.
- **[REV-0113](ReviewFindings/Stage-07-P0-Gap-Audit.md#rev-0113) · LOW** · Discover giữ kết quả lọc mới khi yêu cầu chọn ngẫu nhiên trước đó trả lỗi muộn.

Đã xác minh [9 bản sửa của Stage 06](ReviewFindings/Stage-06-P0-Gap-Audit.md) và bổ sung kết luận REV-0073–0111 vào [bảng trạng thái](#hồ-sơ-finding-hiện-hành). Vitest đạt 417/417, kiểm thử yêu cầu đạt 21/21. [Nhật ký](ReviewFindings/History/2026-12-29.md#đối-chiếu-105-commit) ghi phạm vi kiểm tra và nguồn bằng chứng từng Stage.

## Stage 13 · DONE

`REV-0100` **`VERIFIED_FIXED`** (13.01). `REV-0102..0104` **`VERIFIED_FIXED`** (13.02). `REV-0107` **`VERIFIED_FIXED`** (13.03). `REV-0108` **`VERIFIED_FIXED`** (13.04). `REV-0109` **`VERIFIED_FIXED`** (13.05). `REV-0105..0106` **`VERIFIED_FIXED`** (13.06, ngoại lệ M05 `calendar_defer`/`skip`). `REV-0101` **`VERIFIED_FIXED`** (13.07). `REV-0110` **`VERIFIED_FIXED`** (13.08, `Stage13 Account Lifecycle Reviewer` Pass 2 **`ACCEPT`**, kết hợp phần Space 13.02). [REV-0111](ReviewFindings/Stage-13-P0-Gap-Audit.md) **VERIFIED_FIXED**. [Hồ sơ review](ReviewFindings/History/2026-12-29.md) ghi nhận `Stage13 Final Gate Reviewer` ACCEPT đến `754be56e`, `review_lifecycle` ACCEPT cho delta CI trên `da1f0ae6`. [Quality #807](https://github.com/MinhQuun/OurSpace/actions/runs/52528118466) PASS 9/9 trong 13m55s. Không còn finding Stage 13 chờ xác minh.

## Stage 12 · **DONE** (29/12/2026)

[Hồ sơ 29/12](ReviewFindings/History/2026-12-29.md) · [Ma trận M09](ReviewFindings/Stage-12-P0-Gap-Audit.md). `M09 Independent Reviewer` đã rà độc lập toàn bộ `0406..0413`, `provision_runtime.py`, `src/modules/couple-interaction/**`, `src/server/couple-interaction/**`, `src/app/interactions/**`, `src/app/api/couple-interaction/**`, 20 embedding M01–M08, `notifications-panel.tsx`, `m09_recovery_drill.mjs`, `m09_interaction_integration.py`, `e2e/couple-interaction/**` và `.github/workflows/quality.yml`, kết luận **`ACCEPT`** (0 `CRITICAL`, 0 `HIGH`, 0 `MEDIUM`). **`REV-0091..0099` đều `VERIFIED_FIXED`** (kèm 2 điểm LOW đã vá trước `983749fe`). **[Quality #801](https://github.com/MinhQuun/OurSpace/actions/runs/52455323207) PASS cả 3 job** trên `8c8b56daf575257800d85824c5bdafadb414ada2` (`application` 26m 57s / 45 bước, `postgres` 23m 03s / 16 bước, `verify` 3s, tổng 27m 05s). **Stage 12 = `DONE` (8/8 task `done`, 8/8 P0, 25/25 QA).** `OP-07`, `OP-01`/`OI-M09-08`/`OI-M09-13` giữ rõ `POLICY_BLOCKED` chờ PO. Dừng tại Stage 12.

## Stage 11 · **DONE** (29/12/2026)

[Hồ sơ 29/12](ReviewFindings/History/2026-12-29.md) · [Ma trận M08](ReviewFindings/Stage-11-P0-Gap-Audit.md). `M08 Independent Reviewer` đã rà độc lập toàn bộ `0321`, `0322`, `0327`, `0368..0405`, `src/modules/special-moments/**`, `src/server/special-moments/**`, `src/app/special-moments/**`, `src/app/api/special-moments/**`, worker, recovery drill và test `11.19` (`33fbf17cf6dcf53887a021344e45337817500c94`), kết luận **`ACCEPT`** (0 `CRITICAL`, 0 `HIGH`, 0 `MEDIUM` chặn P0; 7 lưu ý `LOW` không chặn `M08-LOW-01..07`). **`REV-0084..0090` đều `VERIFIED_FIXED`.** **[Quality #798](https://github.com/MinhQuun/OurSpace/actions/runs/52432153019) PASS cả 3 job** trên `33fbf17cf6dcf53887a021344e45337817500c94` (`postgres` 29m 43s / 15 bước, `application` 20m 32s / 43 bước, `verify` 2s, tổng 29m 51s). **Stage 11 = `DONE` (9/9 task `done`, 8/8 P0, 20/20 QA).** Ghi rõ ranh giới: `OP-01`/`OP-02` giữ `POLICY_BLOCKED` chờ PO; M09 comment/reaction runtime thuộc Stage 12 (`BLOCKED_BY_DEPENDENCY`).

## 27/12/2026 · Stage 10.11 · **DONE**

[REV-0083](ReviewFindings/History/2026-12-27.md) · **`VERIFIED_FIXED`** (cùng `M07-NEW-03` và `M07-NEW-04`, `AC-M07-42` đạt). `M07 Independent Reviewer` kết luận **`ACCEPT`** (0 `CRITICAL`/`HIGH`/`MEDIUM`). **[Quality #793](https://github.com/MinhQuun/OurSpace/actions/runs/52064710207) PASS cả 3 job** trên `6beba65c0dd5401a13eb6dc3b380fff042684016` (`postgres` 28m 18s, `application` 25m 51s, `verify` 3s, tổng 28m 28s). **Stage 10 = `DONE` (11/11 task `done`).**

## 27/12/2026 · Stage 10 Review độc lập & bản sửa 10.10

[Ma trận M07](ReviewFindings/Stage-10-P0-Gap-Audit.md) · [Hồ sơ 27/12](ReviewFindings/History/2026-12-27.md). `M07 Independent Reviewer` đã rà `f3bedf2c..5f1ecc48` và xác minh lại `43ef16ac` (`0366`): **`REV-0080..0082`, `M07-NEW-01/02/05/06` đều `VERIFIED_FIXED`**; **`OS-6B1VD9` (Stage 09 / M06 Savings) = `ACCEPT` (Stage 09 `DONE`)**; **Stage 10 / M07 = `ACCEPT`** (0 `CRITICAL`, 0 `HIGH`, 0 `MEDIUM` chặn P0; còn `M07-NEW-03/04` mức `LOW`). **[Quality #792](https://github.com/MinhQuun/OurSpace/actions/runs/52050660507) PASS cả 3 job** trên `43ef16ac` (`postgres` 22m 11s, `application` 20m 16s, `verify` 2s, tổng 22m 19s). **Stage 10 / M07 = `DONE` (27/12/2026)** · `OP-03`/`OP-04` đã chốt theo ủy quyền PO (áp dụng *fail-closed* sau 30 ngày, minor units chính xác, chọn tường minh phần dư và FX thủ công đồng thuận hai bên). **[Quality #792](https://github.com/MinhQuun/OurSpace/actions/runs/52050660507) PASS cả 3 job** trên `43ef16ac` (`postgres` 22m 11s, `application` 20m 16s, `verify` 2s, tổng 22m 19s).

## 26/12/2026 · Stage 09.08 · Kiểm thử bổ sung

[Hồ sơ chi tiết](ReviewFindings/History/2026-12-26.md) · **VERIFIED_FIXED** sau kiểm tra local trên 0357. REV-0077 (HIGH) chặn xóa trước 30 ngày và dùng lại phiếu đã khôi phục. REV-0078 (MEDIUM) gỡ chi tiết sau thu hồi. REV-0079 (MEDIUM) phân trang qua mục 100. Đã xác minh L1 và L2 bằng kiểm thử quyền liên kết, nguồn gợi ý và xuất JSON. PostgreSQL 13/13, desktop/mobile 46/46. [Quality #790](https://github.com/MinhQuun/OurSpace/actions/runs/51967212895) đạt trên `e9aae0e4433c3dfc93111376e8ca6f1fdb3a5278` (attempt 1), gồm PostgreSQL 185/185 và E2E M06 44/44. Phụ thuộc M07 còn mở trong [ma trận](ReviewFindings/Stage-09-P0-Gap-Audit.md).

## 26/12/2026 · Stage 09 Review độc lập ACCEPT · Quality #789 PASS

[Kiểm kê M06](ReviewFindings/Stage-09-P0-Gap-Audit.md) · Reviewer độc lập chỉ đọc (`M06 Independent Reviewer`) đã rà `519250c1..f3e19d7a` và xác minh lại bản sửa `0356` (`a896a451`), kết luận **`ACCEPT`** cho phạm vi M06 độc lập (`0 CRITICAL`, `0 HIGH`, `0 MEDIUM` mở; 2 lưu ý `LOW` L1/L2 không chặn P0). `REV-0075` (HIGH) và `REV-0076` (MEDIUM) đều **`VERIFIED_FIXED`**. [Hồ sơ](ReviewFindings/History/2026-12-26.md#review-độc-lập-toàn-bộ-stage-09-519250c1f3e19d7a2e95c9b8f72ebcfd87883aebc6d0a256--xác-minh-lại-bản-sửa-0356). [Quality #789](https://github.com/MinhQuun/OurSpace/actions/runs/51958408711) **PASS** cả 3 job trên `6e4a6b5ce8442d19a0720460b140d9b1e5c7f524` (`postgres` 23m 27s, `application` 16m 58s gồm Bucket List desktop+mobile 1m 6s, `verify` 4s). `OS-6B1VD9` xác nhận trung thực `BLOCKED_BY_DEPENDENCY` (chưa có hợp đồng Savings Goal M07). Stage 09 chưa đánh dấu `DONE` do phụ thuộc này.

## 26/12/2026 · Stage 08 REVIEW ACCEPTED · Quality PASS

[Quality #786](https://github.com/MinhQuun/OurSpace/actions/runs/51899962509) trên `937c402c` đạt cả 3 job. Travel qua 24/24, PostgreSQL qua 174/174. Không còn finding Stage 08 cần xác minh.

08.07 đã xử lý lưu ý 5 và hai lỗi mobile của #785. [Kết quả hồi quy](ReviewFindings/History/2026-12-26.md#kiểm-tra-lại-sau-quality-785). Kết luận độc lập dưới đây áp dụng cho mốc 08.06.

Reviewer độc lập chỉ đọc (`M04 Independent Reviewer`, `research` subagent) đã rà toàn bộ Stage 08 (`eb15b8f2..6157f63694415b4c0cc0189e484c99ca1da737e9`), kết luận **`ACCEPT`** (0 `CRITICAL`, 0 `HIGH`, 0 lỗi P0 chặn nghiệm thu). Cả hai mục trước đó đều được xác minh đóng:

REV-0074 · HIGH · **VERIFIED_FIXED** · Số Event riêng và trạng thái booking riêng không còn lộ qua preview, history (mọi view), recap hay export. [Hồ sơ](ReviewFindings/History/2026-12-26.md#rev-0074).

REV-0073 · HIGH · **VERIFIED_FIXED** · Tên/ID/địa chỉ/tọa độ Place Private không còn lộ qua tiêu đề Activity, `add_place_stop`, `ActivityEditor`, `duplicate_trip`, `recap`, `export_trip` hay tìm kiếm thư viện. [Hồ sơ](ReviewFindings/History/2026-12-25.md#rev-0073) · [Kiểm kê M04](ReviewFindings/Stage-08-P0-Gap-Audit.md).

Sau khi xử lý lưu ý 5, còn 2 đề xuất bảo trì mức `MEDIUM` và 4 mức `LOW` không chặn gate. Chi tiết tại [Hồ sơ ngày 26/12](ReviewFindings/History/2026-12-26.md).

## 25/12/2026 · Stage 07 DONE

**Đã rà 64/64 commit trên `master` sau `bde3aa8e` đến hết `4217c7a1`.** Đã sửa local REV-0061–0070, đã review lại REV-0069. Mốc M03 bổ sung REV-0071 và REV-0072, cả hai đã được reviewer chấp nhận sau kiểm tra lại. **Tại mốc 25/12 có 72 mục · 59 VERIFIED_FIXED · 13 FIXED_PENDING_REVIEW · 0 OPEN.** [Bảng trạng thái](#hồ-sơ-finding-hiện-hành) · [Đối chiếu 64 commit](#đối-chiếu-64-commit).

Stage 07 có REV-0056–0060 VERIFIED_FIXED sau khi `directory_review` kiểm tra lại. [REV-0069](#rev-0069) đã được coordinate_review xác nhận với trường hợp hai chuỗi tọa độ có cùng giá trị. Reviewer `final_functional_review` chấp nhận REV-0071 (visible M07 spending) và REV-0072 (Home Favorite shortcut) sau khi kiểm tra source và test. Quality #783 attempt 2 PASS all 3 jobs on exact `master` SHA `9eab128b1cd001df3629e6d45acee97c90c09b27`. Tại mốc 25/12, cả tám mục của Stage 07 đều đã được xác minh và Knowns ghi nhận 13/13 task hoàn tất. Hai mục mới được ghi nhận ngày 29/12. [Hồ sơ](ReviewFindings/History/2026-12-25.md) · [Kiểm kê M03](ReviewFindings/Stage-07-P0-Gap-Audit.md).

**Mốc nghiệm thu 06.42 · Stage 06 DONE** · [Quality #776](https://github.com/MinhQuun/OurSpace/actions/runs/51544865055) đã qua 40 bước trên `bb6bb4c4189a7d5b310a0ec3b0f4db0601709183`. Tại mốc này Knowns ghi nhận 22/22 task và 89/89 tiêu chí hoàn tất. Cả 19 mục REV-0037–0055 đạt VERIFIED_FIXED. Lượt rà lại sau đó ghi nhận thêm 9 mục thuộc Stage 06, gồm REV-0061–0068 và REV-0070.

## 2026-12-24 — M05 review through 06.41

Reviewer `capsule_review` đã kiểm tra các bản sửa Capsule, nhắc ngày kỷ niệm, quyền ghi khi sửa ngày kỷ niệm (REV-0054) và giao dịch tạo Event kèm nguồn (REV-0055). Xem [lịch sử](ReviewFindings/History/2026-12-24.md), [kiểm kê M05](ReviewFindings/Stage-06-P0-Gap-Audit.md) và [kết quả kiểm thử tại mốc đó](BuildReports/Stage-06-Couple-Calendar.md).

## 2026-12-24 — Review từ checkpoint Stage 05 đến worktree hiện tại

Mốc đầu `bde3aa8e` đã nằm trong [lượt trước](#2026-12-21--commit-coverage-audit-from-a35a17a-to-bde3aa8). Lệnh `git rev-list --reverse bde3aa8e..4217c7a1` trả về 64 commit, không có merge. Commit thứ 63 là `9abb61e6`. Commit thứ 64 đưa phần Place và migration 0326 vào lịch sử. Tại lúc đối chiếu, các nhánh và tag có trong bản sao Git đều nằm trong lịch sử của `master`. Bản stash ngày 07/12 nằm ngoài lịch sử nhánh và có trước mốc đầu.

- **Cách rà.** Đối chiếu danh sách tệp và số dòng thêm, xóa theo từng SHA với Git. Trong 34 commit có thay đổi `src/` hoặc `db/` và 5 commit về kiểm thử, CI, có 365 lượt thay đổi tệp ngoài Docs và Knowns. Đã kiểm tra các thay đổi trung gian, sau đó đối chiếu theo luồng UI, HTTP, service, SQL và kiểm thử trên mã tích hợp. 25 commit còn lại chỉ đổi Docs hoặc Knowns, được rà theo mốc mã nguồn, trạng thái và bằng chứng ghi trong kho. Không kiểm toán từng dòng nhật ký tự sinh hoặc chạy lại CI cho từng SHA.
- **Phạm vi tích hợp.** Git ghi nhận 240 tệp thay đổi, gồm 158 tệp ngoài Docs và Knowns, trong đó có đủ 40 migration từ 0287 đến 0326. Các thay đổi chưa commit được tách khỏi số đếm và kết luận tại SHA cuối.
- **Kiểm thử tại `4217c7a1`.** Vitest đạt 108/108 trong 15 tệp với `node node_modules/vitest/vitest.mjs run --no-cache src/modules/couple-calendar src/server/couple-calendar src/modules/food-places src/domain/ownership.test.ts`. Các thử nghiệm bổ sung gọi hàm trực tiếp hoặc mô phỏng router, React hooks, mạng và lớp DB như ghi tại từng mục.
- **Giới hạn.** Playwright `--list` xác nhận 42 ca Calendar và 2 ca Secret Surprise riêng trên desktop/mobile. Chưa chạy trình duyệt E2E, PostgreSQL hay Quality trong lượt này. Các kết quả DB và CI được dẫn từ hồ sơ cũ chỉ áp dụng cho mốc ghi trong hồ sơ.

**REV-0060 · MEDIUM · VERIFIED_FIXED** · Trước khi sửa, khóa theo tên cho phép cùng người tạo lưu đồng thời hai Place khác tên, trùng URL, địa chỉ hoặc tọa độ mà không cần xác nhận. Tại `4217c7a1`, `food_places.save_place` trong migration 0326 khóa theo người tạo trước khi so trùng. [Kiểm thử hai giao dịch và review lại](ReviewFindings/History/2026-12-24.md#rev-0060--verified_fixed) ghi nhận chỉ một lệnh thành công trước xác nhận.

### Đối chiếu 64 commit

Các SHA theo thứ tự từ cũ đến mới. Mã REV chỉ ra phát hiện liên quan trong cả luồng, có thể trải qua nhiều commit.

| Commit | Phần đã rà | Nội dung đối chiếu |
|---|---|---|
| `a4b17523` · `b3c88180` | Người tham dự M05 và bộ lọc M01 | Đối chiếu tên hiển thị theo quyền, thay đổi quyền RSVP và cách hiển thị bộ lọc thư viện dùng chung. |
| `5174a37d` · `5938a8b1` | Chốt Stage 05 | Đối chiếu SHA được kiểm thử với bản cập nhật kết quả Quality #732. |
| `b582b4d4` · `b6ff7a09` · `600a627c` | Ngày kỷ niệm · 0287–0288 | Ngày gốc, múi giờ, quyền riêng tư, phiên bản khi sửa, gửi lại biểu mẫu và hồ sơ CC-09. REV-0064. |
| `f3fc73a0` · `8d9fd937` | Lịch lặp · 0289–0290 | Sinh lần lặp, xem trước, phạm vi sửa và ngoại lệ của chuỗi. |
| `97f209a4` · `4d77958b` | Nhắc việc và lịch bận · 0291–0292 | Khóa duy nhất, giờ yên lặng, chia sẻ khoảng bận và hai khoảng thời gian tiếp giáp. REV-0062. |
| `33053c2f` · `5d394b26` · `66c3b528` | Vòng đời Event · 0293–0300 | Hủy, lịch sử, phiên bản sửa, dời nhắc việc, thời hạn khôi phục và xóa hẳn. REV-0062. |
| `dc5f9e85` · `3eebb051` · `b4e1c0da` | Hồ sơ khôi phục | Đối chiếu lần chạy Quality #740–742 với các mốc mã nguồn và trạng thái đã ghi. |
| `4a615d01` · `1bdcb14e` | Diễn tập khôi phục | Kiểm tra cách tách nguồn và đích, dấu nhận dạng dữ liệu, quyền truy cập và chống ghi lặp sau khôi phục. |
| `6555a3a9` · `e827848d` · `ff5c2541` · `fc03b5af` | Liên kết nguồn · 0301 | Quyền đọc, khóa theo nguồn và mục đích, khôi phục liên kết, ẩn nguồn riêng tư M03/M04 và báo cáo kiểm thử. REV-0066. |
| `0251dd8b` · `27988511` | Tìm kiếm và xuất lịch · 0302 | Bộ lọc nhắc việc, lần lặp đã dời, kiểm tra xung đột và đổi giờ mùa hè. REV-0063. |
| `7d200f2c` | Tùy chọn và giao diện · 0303–0304 | Điều hướng, múi giờ, địa điểm, phiên bản khi lưu, giới hạn số mốc nhắc và thay đổi ngày. REV-0062, REV-0067, REV-0068, REV-0070. |
| `cb75e318` · `66eab9a2` | Tham chiếu Media và Diary · 0305–0306 | Đối chiếu quyền theo tài nguyên, cách hiển thị tham chiếu và việc thu hồi quyền. |
| `9892f189` · `6a2e8e49` | Thông báo liên kết · 0307 | Khóa outbox riêng cho từng liên kết khi gắn hoặc gỡ nhiều nguồn của một Event, đối chiếu hồ sơ #754. |
| `8de44b2a` · `529910a7` | Kiểm thử vòng đời | Tài khoản thứ hai trong E2E, giới hạn số yêu cầu và hồ sơ #755. |
| `a3e59958` · `a0cef65a` · `3de21b9d` | Sửa và hủy chuỗi · 0308–0310 | Gộp sửa độc lập, dời nhắc, phạm vi hủy, biên nhận khi gửi lại, giới hạn lặp và giờ địa phương trùng hoặc thiếu. REV-0062. |
| `e6baff16` · `e3f7eb8b` · `c06c83b7` · `554c95e0` | Quyền và lịch sử · 0311–0316 | Giải phóng liên kết, quyền ghi chung, lọc lịch sử, ngăn sửa lần đã hủy qua cả đường gọi cũ. |
| `cd9009a3` · `67ee3d42` · `b649d781` | Hồ sơ 06.27 | Đối chiếu mốc mã nguồn, mốc đẩy lên nhánh và lần chạy Quality tương ứng. |
| `e1006244` · `4513205e` · `c1510db1` | Đối soát Stage 06 | Đọc kết quả ghi nhận cho #765–766 và các tiêu chí còn mở tại thời điểm đó. |
| `0837ef15` | Kiểm thử song song | Quyền theo vai trò, hai lần sửa đồng thời, gỡ liên kết, phản hồi 200/409 và gửi lại. |
| `607bcec0` · `4f4d66cb` · `794bae49` | Sửa lần lặp · 0317–0319 | Từ chối bản xem trước cũ, dời giờ nhắc, các đoạn quy tắc, ngày bị ẩn và lịch sử hủy. |
| `e599bf5f` | Đồng bộ lịch nguồn · 0320 | Đề xuất, áp dụng, giữ lịch, xác nhận và kiểm tra ngày gốc của lần lặp. REV-0066. |
| `8dd7fb22` · `d1523916` · `82f3406b` | Phụ thuộc M08 | Đối chiếu trạng thái chức năng mở nội dung và bằng chứng Quality #771–772. |
| `c91e2ca0` | Secret Surprise · 0321 | Phiên, trạng thái Space, nội dung xem trước, thời điểm mở, hủy và phạm vi kiểm thử. REV-0061, REV-0065. |
| `014242ac` · `5381cf31` | Hồ sơ 06.36 | Phân biệt SHA mã nguồn được kiểm thử với SHA cập nhật báo cáo. |
| `a37ad25a` · `57112421` · `1848d9f9` | Kiểm thử liên module | Đối chiếu danh sách schema được phép và thay đổi trạng thái Quality #773. |
| `ad027f76` | Capsule và lời nhắc · 0322–0323 | Niêm phong, hủy, thu hồi, mở, giờ yên lặng, ngày 29/02 và trạng thái nhắc riêng của người xem. REV-0063. |
| `a0558aeb` · `bb6bb4c4` | Ghi ngày kỷ niệm và Event · 0324–0325 | Kiểm tra quyền sau khi chờ khóa, biên nhận và giao dịch tạo kèm liên kết nguồn. REV-0064. |
| `9abb61e6` | Chốt Stage 06 | Đối chiếu mốc 06.42 và Quality #776 với 19 mục REV-0037–0055 đã nghiệm thu. |
| `4217c7a1` | Danh mục Place và Quality · 0326 | Quyền riêng tư, đóng băng, bộ lọc, chỉ đường, cảnh báo trùng, tách job PostgreSQL và chọn ca E2E. REV-0060, REV-0065, REV-0069. |

### Earlier review checkpoints

## 2026-12-24 — Stage 06.37 M05 integration test recheck

On a fresh synthetic database with migrations, seed data and least-privilege runtime-role provisioning, authenticated Calendar E2E passed 38/38 (19 desktop, 19 mobile). Unit tests passed 354/354, requirements 18/18, and selected M05 PostgreSQL integration 18/18 in 274.4s. Typecheck, targeted ESLint, Python compile and diff check passed. Contract DB/E2E assertions now require the actual `special_moments.secret_surprises` table while preserving denial of unrelated schemas and no M08 reminder leakage. Tests cover commit `a37ad25ad3c8290eb25cb71d5e6be6dad564c236`, fast-forward pushed to origin/master. Exact-SHA Quality #773 passed all workflow jobs, including full E2E, full `npm run test:db`, and authenticated Calendar desktop/mobile E2E: https://github.com/MinhQuun/OurSpace/actions/runs/51520241375. `OS-0PVXTE` remains BLOCKED/AC2 open: no real M08 Time Capsule lifecycle exists to test AC-M05-61. No finding status changed; no independent review is claimed.



## 2026-12-24 — Stage 06.36 M08 Secret Surprise prerequisite evidence

- A bounded Secret Surprise reveal contract is now testable against an M05 Anniversary: private/Secret defaults, trusted PostgreSQL reveal time, idempotent reveal/cancel, no auto Opened state, source-ACL-filtered Anniversary date, and current M08 grant checks. Synthetic PostgreSQL passed 2/2; authenticated desktop/mobile E2E passed 2/2 over direct URL, list, M05 Month/Week/Day/Agenda/Upcoming/Search, reveal and revoke. Typecheck, targeted lint and build passed.
- Knowns `OS-9FD6BT` is DONE for this limited prerequisite. This is implementation evidence, not an independent security review, and no existing REV finding status changed. `OS-0PVXTE` remains BLOCKED with AC2 open because approved AC-M05-61 requires a Time Capsule before Scheduled Reveal; this slice implements Secret Surprise only. Stage 06 remains IN_PROGRESS.
- The working tree is based on `82f3406b71997da834d0e43b63b7392b3227cd58`; this source/report checkpoint is not committed and the latest Quality #772 PASS is on an earlier SHA. No Quality PASS is claimed for the new source yet.

## 2026-12-24 — Stage 06.32 M05 reminders, source schedule sync và hợp đồng liên module

- M05 bổ sung migration 0320 và UI/route cho hợp đồng lịch nguồn M03/M04 (propose/apply/keep/confirm, pending/conflict, history); `OS-MJG8JT` AC3 đạt trên kiểm thử hợp đồng PostgreSQL và E2E desktop/mobile. Các module ứng dụng M03/M04 không có trong checkout; kiểm thử dùng resource tổng hợp và xác nhận không tạo Event trùng, giữ nguyên trạng thái/phiên bản nguồn và hiển thị rõ lỗi đồng bộ.
- `OS-4GVD4C` AC2 đạt: nhắc lịch idempotent theo người nhận/config/occurrence, kiểm tra lại ACL Event/nguồn khi dispatch, payload chung không chứa nội dung nguồn và không có bề mặt M08; thu hồi/đóng băng hủy cấu hình, ẩn thông báo và không replay.
- `OS-0PVXTE` AC3 đạt: kiểm kê M06/M08/M09/M10 xác nhận không có bảng/hàm M06/M08/M09, M10 bị từ chối, chính sách M05 chỉ viewer/editor, `commenter` bị từ chối, liên kết chéo bị từ chối 42501 không để lại dấu vết, grant/revoke/replay/phiên bản cũ, đóng băng và hết hạn ân hạn hoạt động đúng trên API/UI. AC2 vẫn OPEN: không có M08 app/schema/API reveal hoặc dữ liệu Special Moment để kiểm tra trước/sau reveal và sau thu hồi.
- Recheck 2026-12-24: exact source/document checkpoint `d1523916688c37936c5e049d66451522826db2ff` is on GitHub `master`. Quality #772 passed on this exact SHA after retrying its failed Photobook E2E job; Calendar authenticated desktop/mobile passed 38/38, full `test:db` passed, and all 40 required verify steps succeeded. Quality #771 passed on previous docs SHA `8dd7fb229588a6060a7aed7a36161e435d7e5240`. REV-0037 through REV-0053 remain VERIFIED_FIXED; no finding status changed in this recheck. `OS-0PVXTE` remains BLOCKED with AC2 open because the actual M08 reveal source contract and synthetic fixture are still absent. Stage 06 remains IN_PROGRESS.

## 2026-12-23 — Rà soát lịch lặp và vòng đời sự kiện

Reviewer `lifecycle_review` chấp nhận cách xử lý AC-M05-66 đến 68 trên Event đơn sau khi sửa trường hợp Restore. PostgreSQL đạt 11/11 và Playwright đạt 20/20. OS-W9FQ84 đạt AC1.

Đã xác minh HEAD và `origin/master` tại `4f4d66cb9917b65220066daa773e2d0ac3ebb344`. [Quality #770](https://github.com/MinhQuun/OurSpace/actions/runs/51348515930) đã được kích hoạt thủ công trên đúng SHA và đang chờ. [Quality #769](https://github.com/MinhQuun/OurSpace/actions/runs/51346396655) đang chạy trên đúng SHA sau khi kích hoạt thủ công.

06.31 · M05 D11 · P0-M05-04 · AC-M05-34–40. `recurrence_review` chấp nhận AC3 sau khi rà soát lại mã và bằng chứng. REV-0051 chuyển sang VERIFIED_FIXED. Thay quy tắc từ ngày gốc hoặc từ một mốc xác định giữ nguyên mã sự kiện, lịch sử trước mốc, các phản hồi, ngoại lệ và liên kết. Ngày bị loại khỏi lịch sẽ dừng nhắc. Ngoại lệ áp dụng lại khi ngày gốc trở lại, lời nhắc đã tắt không tự bật.

Stage 06 đang thực hiện. Knowns đã đóng 15/18 task. Còn `OS-4GVD4C` (quyền khi nhắc lịch), `OS-MJG8JT` (đồng bộ M03/M04) và `OS-0PVXTE` (quyền đọc nội dung liên kết). [Hồ sơ ngày 23/12](ReviewFindings/History/2026-12-23.md).

## 2026-12-23 — Stage 06.18 M02 media-reference checkpoint

- Local M05 implementation adds a current-ACL Event media projection and Event Detail link/unlink using M02's existing `event` usage contract. Focused PostgreSQL passed 1/1; the complete M05 PostgreSQL selection passed 10/10; authenticated source-links desktop/mobile E2E passed 4/4 on a fresh synthetic database. Lint, typecheck, unit (334/334), requirements (18/18) and build (122 routes) passed.
- Commit `cb75e318d239c7a144f80496d3f797006f73d9bc` is pushed; exact-source Quality #752 is running (https://github.com/MinhQuun/OurSpace/actions/runs/51228878720). This is implementation/test evidence, not independent acceptance. No finding status changes. `OS-0PVXTE` remains open for M01 Diary and M08 reveal semantics, which are not implemented or verified in this checkout. Stage 06 remains IN_PROGRESS.

## 2026-12-23 — Stage 06.19 M01 Diary-reference checkpoint

- Local migration 0306 and Event Detail projection use M01 `browse_diary` for current visibility. The UI shows only title/date, links by reference, and unlinks without deleting Diary/Event. Focused PostgreSQL passed 1/1, all M05 PostgreSQL tests passed 11/11, authenticated source-links desktop/mobile passed 6/6, unit 336/336, requirements 18/18, lint/typecheck and build 122 routes passed.
- The E2E caught and verified a date-only timezone serialization fix. `OS-0PVXTE` AC1 is checked; M08 reveal AC2 and cross-module audit AC3 remain open. Commit `66eab9a292168112101c0764435a80e5a41292f9` is pushed; exact-source Quality #753 is pending (https://github.com/MinhQuun/OurSpace/actions/runs/51231611198). This is local implementation/test evidence, not independent acceptance. No REV status changes.

## 2026-12-22 — Stage 06 review

The independent review of `fc03b5af` accepted OS-YK2W24. Later rechecks accepted Day, Agenda, conflict checks and Week. REV-0037 through REV-0043 are VERIFIED_FIXED. Remaining implementation is tracked in the [Stage 06 P0 audit](ReviewFindings/Stage-06-P0-Gap-Audit.md).

### Earlier lifecycle checkpoint

- The local, uncommitted 06.12 slice adds confirmed versioned Event cancellation and an ACL-gated append-only history projection. Focused PostgreSQL integration passed 1/1 and authenticated desktop/mobile E2E passed 2/2. History returned created/cancelled revisions to the owner and denied the unrelated account.
- Independent review identified REV-0037: SQL authorized an Event editor to cancel, while Event Detail hid the action from editors. Migration 0295 and the authenticated editor E2E now cover the mismatch; the finding is FIXED_PENDING_REVIEW until a reviewer rechecks the correction.
- Stage 06 findings and acceptance remain open; soft-delete/restore, versioned timing edits and M03/M04 unlink/sync are not complete. Quality #738 failed at auth:start because Mailpit port 55434 was occupied; auth suites were skipped.
- Source is still uncommitted on base `4d77958b991fc3619a60f45e802a96cbb3a3f602`; no exact-source Quality run is claimed.

## Review Overview

Stage 05 is **DONE**. Knowns confirms all 121 Stage 05 and related M01 tasks complete. Three independent read-only reviews accepted all 13 formerly open task scopes on source `7234373a227655bb63e678c741c4f323352237fa`. All 17 findings, including REV-0034/0035/0036, are VERIFIED_FIXED. Quality #728 passed all 38 steps on the source. CI-tested source checkpoint `5174a37d9b28b15edc6d68a84380199e0a0cedb1` was verified on local and remote master; Quality #732 passed all 39 steps on that exact SHA, including the new Calendar attendance E2E. Local results include 295/295 unit tests, 18/18 requirements, 118/118 PostgreSQL tests, 44 authenticated browser cases and 2/2 recovery checks.

## 2026-12-21 — Review of current working changes

- Reviewed the working tree at HEAD `bde3aa8e3bd4c02ae46132ecfc8cc694453a1a31`. The new source changes add ACL-filtered participant display names to Calendar Event Detail, update the corresponding service type and unit fixture, and add E2E cases for private, granted and revoked profile-name visibility. The code calls the existing M10 `read_partner_profile` projection, which returns only currently granted fields in an active or still-authorized disconnecting space. The E2E additions check the name is hidden, shown after a field grant, then hidden after revocation while retaining RSVP.
- Reviewed the new Photobook shared-library form styles against the current labels and controls. The fields have wrapped flex placement, bounded widths, and visible keyboard focus styling. The other local changes are checkpoint documentation edits. No additional confirmed defect emerged.
- Ran the non-database Calendar service unit suite, 6/6 passed. The new authenticated E2E scenarios had not yet run locally at this checkpoint.
- Pushed the Calendar attendee display and regression coverage (`a4b1752`), shared-library filter styles (`b3c8818`), and review/status checkpoint (`5174a37`). Quality #732 passed all 39 steps on `5174a37`, including the new Calendar attendance E2E. Local Docker permission prevented running that browser test locally; the exact pushed source passed it in CI.

## 2026-12-21 — Commit coverage audit from `a35a17a` to `bde3aa8`

- Counted the complete range `a35a17a5f480b4a9535dc10bf8ab9076eaac1dd5..bde3aa8e3bd4c02ae46132ecfc8cc694453a1a31`: 109 commits. The cumulative source and migration state is `7234373a227655bb63e678c741c4f323352237fa` (107 commits after the review base); the two later commits, `669886ec` and `bde3aa8e`, change only Docs and Knowns state.
- Cross-checked the cumulative source review record at `7234373a`: three independent read-only reviews accepted all 13 formerly open task scopes. The first reviewer rechecked `use-canvas-text.ts` and migrations 0272/0273 after initially missing them; another reviewer explicitly covered the text protocol, migrations and probe. The review record includes the layout retry, transform history and post-lock session-expiry regressions. Quality #728 passed all 38 steps on `7234373a`; Quality #730 passed all 38 steps on the final docs checkpoint `bde3aa8e`.
- I additionally reviewed the two post-source commits' file lists and their `Docs/04` ledger changes, then spot-checked high-risk cumulative paths for Canvas retry/collaboration, lease expiry, Diary snapshots/timeline and template-slot authorization. I found no additional confirmed defect; all 17 existing findings remain `VERIFIED_FIXED`.
- Coverage is cumulative at the integrated source SHA, not 109 isolated commit-by-commit verdicts. The review evidence covers the code changes represented by the full range; the two later commits contain no source, migration or test changes.

### PB-11 checkpoint — 2026-12-18

Quality [#718](https://github.com/MinhQuun/OurSpace/actions/runs/50267199371) passed on `49c74e89f82b09fe57e6247ea1ed3036cf873e03`. Five PB-11 task decisions are recorded in the [dated review](ReviewFindings/History/2026-12-18.md#pb-11-acceptance-by-criterion). **17 open** (13 in progress, 4 todo, 0 in review). The 114 tagged tasks plus five PB-11 tasks and two completed M01 tasks (`OS-RZCM4P`, `OS-PSYPXN`) give 121 total, 104 done. The earlier count of 119 omitted the last two. M02 integration tasks owned by Stage 04 are excluded. REV-0034/0035/0036 retain their recorded status. Stage 05 remains **IN_PROGRESS**.

### Earlier checkpoints

- Stage 05 progress (2026-12-18): Quality #716 failed at Photobook privacy/responsive E2E; the owner/partner cookie fix passed locally desktop/mobile 2/2. Quality #717 then failed only in the mobile canvas deletion assertion with HTTP 409 when the Page version changed; its desktop variant passed, with 27 tests passed, 2 skipped and 1 failed. Test commit `49c74e89f82b09fe57e6247ea1ed3036cf873e03` verifies the stale-version 409 leaves the element intact, waits for UI refresh, and retries once; focused desktop/mobile passed 2/2 on synthetic DB. Exact-source Quality [#718](https://github.com/MinhQuun/OurSpace/actions/runs/50267199371) completed **SUCCESS** on that commit, including M01, database, Auth and cleanup gates. Independent review and Stage 05 task/finding closure remain open.
- Current 2026-12-18 PB-02 template slice: canonical, orientation-compatible opening templates are selected in the create form and persisted atomically with private Book/Page creation; synthetic PostgreSQL 1/1, service unit 54/54, lint, typecheck, and build pass. With hardened migration 0276 on a fresh DB, authenticated create/Reader/PDF passed desktop 1/1 and isolated mobile 1/1; two combined fresh-DB mobile runs failed later on a separate canvas DELETE HTTP 409. `OS-5W9T7Y` AC2 is checked; cover, explicit sharing, Overview and independent review remain open. No REV finding status changed. Quality #715 (run 50250566569) completed SUCCESS on exact source `bf803459be9fb4abc8debcd548f0674a02cedbc8`.
- Local and remote `master` are docs checkpoint `45b8e5f3b9079462cf6ff227f98844248cf61673`; source/test `bf803459` is the exact commit verified by Quality #715 SUCCESS. Quality #713 and #714 also succeeded on earlier source trees. Current Known inventory is 114 tagged Stage05 tasks (97 done, 13 in progress, 4 todo) plus 5 untagged Stage05 tasks in review, for 22 open. Stage 05 remains IN_PROGRESS.
- Current-source regression follow-up: the two-session collaboration/retry/revoke E2E on `36bcf1b4` passed desktop/mobile 2/2, with AC-40 40/40 within 2s (p95 223.02ms desktop / 231.5ms mobile). Quality #713 completed SUCCESS on that exact source; current-scope independent review remains pending. No finding status changed.
- `OS-WPBWQF` current-source revalidation: synthetic PostgreSQL background/sticker allow/deny and publication test passed 1/1; authenticated desktop/mobile UI/PDF background scenario passed 4/4. AC1–3 are locally checked in Knowns; exact-source Quality #713 now passes, but AC4 remains open pending current-scope review evidence.
- `OS-5W9T7Y` local theme slice: the added supported theme selection and private create persistence passed service unit 54/54, synthetic PostgreSQL 1/1, lint, typecheck, build (111 routes), and authenticated desktop/mobile create E2E 2/2. The initial E2E attempt used an old production build and failed to find the selector; after rebuilding, both device runs passed. This is partial task evidence only; no AC/finding status changed, and exact-source CI/review for this change remain pending.
- The theme slice is committed locally as `f35c1e61260ad3945a86ee37346850048d50b5af` with this Docs/Knows checkpoint; `origin/master` remains at `ee98512567fba587d8e4d0e024662a9fc3cc29fd` until push. Exact-source CI and independent review for this source are still pending; no finding status changed.

- 2026-12-18 follow-up: Quality [#712](https://github.com/MinhQuun/OurSpace/actions/runs/50206365414) completed FAILURE on SHA `6a273dcb`; Photobook privacy E2E blocked Publish because one disconnected presence session was reported to have unsaved changes. Source/test commit `36bcf1b4` is pushed and remote verified; exact-source Quality [#713](https://github.com/MinhQuun/OurSpace/actions/runs/50225250062) completed SUCCESS on that SHA. Its verify job passed lint, typecheck, unit, requirements, repository/dependency audits, build, general E2E, full PostgreSQL integration, Photobook and Diary E2E, recovery, sharing, database/Auth tests, and cleanup. The run covers neither the later uncommitted theme source nor current-scope independent review. The 25-line CSS presentation diff remains outside the commit after automatic review flagged it as user-modified. No finding or Stage 05 task is newly closed. Current Known inventory is 119 tasks / 22 open. See the [2026-12-18 checkpoint history](ReviewFindings/History/2026-12-18.md).

- Follow-up test commit `1aed3a142db54980eed3fd7a77d2832d0c24c803` for `OS-M35RJ0` adds negative assertions for locked/deleted text and >10,000-character updates, plus fresh epoch after restore. Synthetic PostgreSQL/WebSocket passed 1/1 and lint passed. Exact-source Quality #712 is running on a docs-only checkpoint with this source/test tree; independent review remains pending. No AC/finding was closed.

- Knowns returned 114 tasks tagged `stage05` (97 done, 12 in progress, 5 todo). Searching `Stage05` also identified five untagged tasks in review (`OS-SBT0RV`, `OS-CES984`, `OS-HE7ZNY`, `OS-HXBW88`, `OS-8TFAJE`). The combined inventory has 119 tasks with 22 open. Stage 05 remains **IN_PROGRESS**.

`OS-M35RJ0` source/test commit `dea02042` over `84a6a24`: migrations 0272–0273 and the canvas-text editor integration passed PostgreSQL/WebSocket tests 2/2 and authenticated desktop/mobile E2E 2/2 on synthetic DB `ourspace_stage05_canvas_20261217_01`. The E2E covers concurrent character merge, durable save, per-session Undo/Redo and revocation denial. AC-40 was 40/40 within two seconds (p95 205.24ms desktop / 223.47ms mobile). Quality #711 subsequently passed on docs-only descendant `dd62bae`; follow-up negative-probe test `1aed3a14` is outside that run. Independent review remains pending, and `OS-M35RJ0` remains open.

- Source/test commit `8d6bb3984927303d20e8f9c5aff238dc7f92c23b` is pushed and remote verified. Exact-source Quality [#710](https://github.com/MinhQuun/OurSpace/actions/runs/50020422345) completed SUCCESS, with all setup, lint/typecheck/unit/requirements/audits/build, general E2E, PostgreSQL integration, Photobook/Diary privacy-responsive E2E, isolated recovery, sharing, database/Auth tests and cleanup steps passed. The fix waits for a secondary editor's Saved acknowledgment before closing the tab and confirms pending presence clears after close. The affected private-Book flow passed 4/4 authenticated local repeats (desktop 2/2, mobile 2/2) on isolated synthetic DB; Publish/PDF passed; local lint/typecheck/diff-check passed. Independent review and full M01 P0 remain open. Stage 05 stays IN_PROGRESS. See the [2026-12-17 checkpoint history](ReviewFindings/History/2026-12-17.md) and [P0 gap audit](ReviewFindings/Stage-05-P0-Gap-Audit.md).

- Current M01 checkpoint (2026-12-16): local HEAD and `origin/master` are `6fb2dbb9e93df3eafbce6fe66f34a14d317a9ac8` (documentation-only checkpoint); source commit `074bce0b574bc85654b5fe751e2836f8c17865dd` remains the exact code reviewed. The initial read-only reviewer found no concrete defect in the presence-selection/layout-refresh commit. A follow-up read-only review of M01 implementation from `99224cd588afa5985f491ac6f929409de18624f4` through `074bce0b574bc85654b5fe751e2836f8c17865dd` found no concrete defect in the scoped tasks `OS-0S5FV9`, `OS-1KPFX2`, `OS-AE2ZY7`, `OS-H2WRJX`, `OS-MDQ9DK`, `OS-VJZ305`, `OS-VQCVJK`, `OS-W9V7EB`, and `OS-02C158`; it relied on supplied local evidence and did not rerun tests. GitHub has no workflow run or status for `074bce0`. The Quality workflow is manually dispatched, so exact-source CI remains pending. Other Stage05 P0 capabilities remain open; this review does not close the Stage05 P0 audit.

- Current follow-up (2026-12-14): HEAD/remote `ac9d5c7c8c70590f2c3b407172fe4c0d3bbbb6dd` verified; [CI695](https://github.com/MinhQuun/OurSpace/actions/runs/49123816818) SUCCESS independently confirmed with all substantive gates. The reviewer explicitly accepted all four image-appearance ACs; OS-QHVKE9 is DONE. Copy/Paste and its personal history remain uncommitted/in progress, with scoped backend approval and focused DB/desktop/mobile evidence; final review/gates remain pending. Stage05 remains IN_PROGRESS.

- Latest committed Stage 05 source includes image appearance at9bf4c43 and transient PDF verification handling at ac9d5c7. Prior source/render/actualPDF/recovery review and exact-source CI695 now establish the image milestone. CI694's original failure cause remains unproven. The preceding 25 commits after a35a17a were independently reviewed through99224cd/CI693; cross-domain migration review is limited to M01 effects. REV-0034/0035/0036 are VERIFIED_FIXED. Of the18 capability groups identified by the full BRD audit, image appearance is accepted, Copy is in progress and16 remain todo. See [scope and commit ledger](ReviewFindings/History/2026-12-12.md) and [remaining scope](ReviewFindings/Stage-05-P0-Gap-Audit.md). The earlier whole-repository review below remains its own checkpoint.

- Last whole-repository reviewed commit: `a35a17a5f480b4a9535dc10bf8ab9076eaac1dd5` (`docs(m05): record event attendance verification`)
- Last review timestamp: 2026-12-10 (Asia/Saigon)
- Current stage: Stage 05 — M01 Photobook; M02 export reconciliation continues
- Overall assessment: REV-0034/0035/0036 are VERIFIED_FIXED after independent confirmation of exact-source CI #693 on99224cd. Four other-stage deployment findings remain pending (REV-0004/0007/0008/0015);32 findings are verified fixed. The full M01 BRD audit identified18 unfinished P0 capability groups beyond the previous acceptance map, recorded in the [P0 gap audit](ReviewFindings/Stage-05-P0-Gap-Audit.md) and canonical tasks. Stage05 remains IN_PROGRESS; passing CI and the original29 task closures do not prove those missing capabilities.
- Open Critical: 0
- Open High: 0
- Open Medium: 0
- Open Low: 0
- Fixed Pending Review: 4 (REV-0004, REV-0007, REV-0008, REV-0015)
- Verified Fixed: 32
- Unreviewed commit count at reviewed target: 0


## Review Coverage

`master` tại `1da0ae99` có 1.052 commit. [Nhật ký 08/12](ReviewFindings/History/2026-12-08.md) ghi mốc đã rà đến `1768f4e1` (683 commit tính cả mốc). Bốn khoảng tiếp theo lần lượt có 91, 109, 64 và 105 commit, khớp với Git. Khoảng 109 commit được đánh giá theo mã tích hợp.

| Review Session | Base SHA | Reviewed Through SHA | Commit Count | Tasks Reviewed | Status |
|---|---|---|---:|---|---|
| 2026-12-29 · Stage 07–13 | `4217c7a1d9a7bcbc8e45da59c5d440b0ed2410a7` | `1da0ae994a5b3b125ed34cb4a17d3507f2dcc6b9` | 105 | [Đối chiếu theo SHA](ReviewFindings/History/2026-12-29.md#đối-chiếu-105-commit) | Đã rà · 2 FIXED_PENDING_REVIEW |
| 2026-12-24 · Stage 05 → 07.02 | `bde3aa8e3bd4c02ae46132ecfc8cc694453a1a31` | `4217c7a1d9a7bcbc8e45da59c5d440b0ed2410a7` | 64 | [M01, M05, M08, M03 và các tích hợp](#đối-chiếu-64-commit) | Đã rà · 10 OPEN tại mốc 24/12, đã xác minh sau sửa |
| 2026-12-21 · Stage 05 | `a35a17a5f480b4a9535dc10bf8ab9076eaac1dd5` | `bde3aa8e3bd4c02ae46132ecfc8cc694453a1a31` | 109 | [Rà mã tích hợp và hai commit hồ sơ](#2026-12-21--commit-coverage-audit-from-a35a17a-to-bde3aa8) | Đã rà theo mốc tích hợp |
| 2026-12-10 incremental review | `1768f4e18ebd7d1946acdf1a61e9840d2e6bf3af` | `a35a17a5f480b4a9535dc10bf8ab9076eaac1dd5` | 91 | OS-PSYPXN, OS-7HRAJG, OS-55GKKR, OS-9Y9J84, OS-CTCTJ8, OS-JRKR4F, OS-68K8M2, OS-0R24VX, OS-TD7CCM, OS-GJ9H88, OS-KWJK9P, OS-R6FW5Z, OS-E4R0M2, OS-VZJ8T8, OS-3W0Y2C, OS-797QGY, OS-3TJ4X5, OS-PGDY0J, OS-NMH3YD, OS-S98Z2H, OS-4C2F6D, OS-SBT0RV, OS-CES984, OS-HE7ZNY, OS-HXBW88, OS-8TFAJE, OS-G99V7D, OS-M7BWAS, OS-T5F9HB, OS-GW3T44, OS-3FTK60, OS-YBH230, OS-KSCG70, OS-860E0F, OS-JJR7JW, OS-F73FKA, OS-R5XMH6, OS-CTFRJY, OS-96YG6Z, OS-59N85E | Complete |


## Review History

- 2026-12-10, branch `master`, base `1768f4e`, target `a35a17a`. Reviewed all 91 individual commits in four chronological batches and reconciled the 218-path cumulative diff (16,164 additions / 4,042 deletions) against current Photobook and Calendar code and related Build Report stages.
- Final finding status reconciliation: REV-0033 is `VERIFIED_FIXED`; REV-0034's retry guard is corrected and its regression is awaiting CI verification.
- Reran unit tests (48 files / 247 passed) and `npm run typecheck`. Isolated Chromium harness verified REV-0033 on 1280px and 390px viewports. The same harness found the REV-0034 retry regression after a simulated 503. No DB-backed or full application E2E was run in this review.
- `git diff --check 1768f4e a35a17a` reports generated Knowns task-note EOF whitespace and one Calendar helper EOF whitespace issue. No database or migration was changed by the reviewer.


## Hồ sơ finding hiện hành

Sau bản sửa `REV-0114/0115/0116`, **116 mục** gồm 112 `VERIFIED_FIXED`, 4 `FIXED_PENDING_REVIEW` và 0 `OPEN`. Bốn mục Stage 04 (`REV-0004`, `REV-0007`, `REV-0008`, `REV-0015`) giữ nguyên trạng thái bàn giao Stage 15. Hai mục Stage 07 (`REV-0112`, `REV-0113`) đã xác minh. Ba mục Stage 14 (`REV-0114`, `REV-0115`, `REV-0116`) đã xác minh `VERIFIED_FIXED`.

| ID | Finding | Stage | Mức độ | Trạng thái | Hồ sơ |
|---|---|---:|---|---|---|
| REV-0001 | Ambiguous finalization response can delete a completed export artifact | Stage 04 | MEDIUM | VERIFIED_FIXED | [Hồ sơ](ReviewFindings/Stage-04-Media-Library.md) |
| REV-0002 | A streamed overlength media response fails the entire export | Stage 04 | MEDIUM | VERIFIED_FIXED | [Hồ sơ](ReviewFindings/Stage-04-Media-Library.md) |
| REV-0003 | Aggregate export limit is checked after reading the next object | Stage 04 | MEDIUM | VERIFIED_FIXED | [Hồ sơ](ReviewFindings/Stage-04-Media-Library.md) |
| REV-0004 | Production export bucket provisioning is not verified | Stage 04 | MEDIUM | FIXED_PENDING_REVIEW | [Hồ sơ](ReviewFindings/Stage-04-Media-Library.md) |
| REV-0005 | Worker lease can expire during a valid export | Stage 04 | MEDIUM | VERIFIED_FIXED | [Hồ sơ](ReviewFindings/Stage-04-Media-Library.md) |
| REV-0006 | Artifact delivery lacks full execution-time ACL E2E verification | Stage 04 | MEDIUM | VERIFIED_FIXED | [Hồ sơ](ReviewFindings/Stage-04-Media-Library.md) |
| REV-0007 | Export worker runner is not wired into a managed runtime | Stage 04 | MEDIUM | FIXED_PENDING_REVIEW | [Hồ sơ](ReviewFindings/Stage-04-Media-Library.md) |
| REV-0008 | Export buffering can multiply peak memory use | Stage 04 | MEDIUM | FIXED_PENDING_REVIEW | [Hồ sơ](ReviewFindings/Stage-04-Media-Library.md) |
| REV-0009 | Export progress listing needs an additive migration | Stage 04 | HIGH | VERIFIED_FIXED | [Hồ sơ](ReviewFindings/Stage-04-Media-Library.md) |
| REV-0010 | Export cancellation path needs race verification | Stage 04 | HIGH | VERIFIED_FIXED | [Hồ sơ](ReviewFindings/Stage-04-Media-Library.md) |
| REV-0011 | Media export omits required album and media metadata | Stage 04 | HIGH | VERIFIED_FIXED | [Hồ sơ](ReviewFindings/Stage-04-Media-Library.md) |
| REV-0012 | Export cannot cover the full authorized media library | Stage 04 | HIGH | VERIFIED_FIXED | [Hồ sơ](ReviewFindings/Stage-04-Media-Library.md) |
| REV-0013 | Batch export jobs cannot include requested variants | Stage 04 | HIGH | VERIFIED_FIXED | [Hồ sơ](ReviewFindings/Stage-04-Media-Library.md) |
| REV-0014 | Expired export jobs remain marked ready | Stage 04 | HIGH | VERIFIED_FIXED | [Hồ sơ](ReviewFindings/Stage-04-Media-Library.md) |
| REV-0015 | Expired M02 export cleanup is not scheduled | Stage 04 | MEDIUM | FIXED_PENDING_REVIEW | [Hồ sơ](ReviewFindings/Stage-04-Media-Library.md) |
| REV-0016 | Photobook create UI silently limits text fields | Stage 05 | MEDIUM | VERIFIED_FIXED | [Hồ sơ](ReviewFindings/Stage-05-Photobooks-Diary.md) |
| REV-0017 | Failed library-part checkpoint can orphan an uploaded ZIP | Stage 04 | MEDIUM | VERIFIED_FIXED | [Hồ sơ](ReviewFindings/Stage-04-Media-Library.md) |
| REV-0018 | Published Photobooks are unreadable to Viewers | Stage 05 | HIGH | VERIFIED_FIXED | [Hồ sơ](ReviewFindings/Stage-05-Photobooks-Diary.md) |
| REV-0019 | Whitespace-only Photobook title has no validation feedback | Stage 05 | MEDIUM | VERIFIED_FIXED | [Hồ sơ](ReviewFindings/Stage-05-Photobooks-Diary.md) |
| REV-0020 | Photobook privacy E2E is not run in CI | Stage 05 | MEDIUM | VERIFIED_FIXED | [Hồ sơ](ReviewFindings/Stage-05-Photobooks-Diary.md) |
| REV-0021 | Soft-deleting a Page changes an existing Published snapshot | Stage 05 | MEDIUM | VERIFIED_FIXED | [Hồ sơ](ReviewFindings/Stage-05-Photobooks-Diary.md) |
| REV-0022 | A restored Page cannot be deleted a second time | Stage 05 | MEDIUM | VERIFIED_FIXED | [Hồ sơ](ReviewFindings/Stage-05-Photobooks-Diary.md) |
| REV-0023 | A disconnected Editor can still publish a Photobook | Stage 05 | HIGH | VERIFIED_FIXED | [Hồ sơ](ReviewFindings/Stage-05-Photobooks-Diary.md) |
| REV-0024 | Page reorder silently stops at 1,000 Pages | Stage 05 | MEDIUM | VERIFIED_FIXED | [Hồ sơ](ReviewFindings/Stage-05-Photobooks-Diary.md) |
| REV-0025 | Revoked collaborator continues receiving live Page updates | Stage 05 | HIGH | VERIFIED_FIXED | [Hồ sơ](ReviewFindings/Stage-05-Photobooks-Diary.md) |
| REV-0026 | Editor can show Saved while a newer update is still pending | Stage 05 | MEDIUM | VERIFIED_FIXED | [Hồ sơ](ReviewFindings/Stage-05-Photobooks-Diary.md) |
| REV-0027 | Expired media blocks the entire Trash Center purge | Stage 03 | MEDIUM | VERIFIED_FIXED | [Hồ sơ](ReviewFindings/Stage-03-Shared-Platform.md) |
| REV-0028 | Media registration SQL call has a parameter-count mismatch | Stage 04 | LOW | VERIFIED_FIXED | [Hồ sơ](ReviewFindings/Stage-04-Media-Library.md) |
| REV-0029 | Diary snapshot can link M02 images the destination audience cannot read | Stage 05 | MEDIUM | VERIFIED_FIXED | [Hồ sơ](ReviewFindings/Stage-05-Photobooks-Diary.md) |
| REV-0030 | Diary timeline silently hides entries after the first 200 | Stage 05 | MEDIUM | VERIFIED_FIXED | [Hồ sơ](ReviewFindings/Stage-05-Photobooks-Diary.md) |
| REV-0031 | PB-08 does not preview applying a template to the current Page | Stage 05 | HIGH | VERIFIED_FIXED | [Hồ sơ](ReviewFindings/Stage-05-Photobooks-Diary.md) |
| REV-0032 | HEIC decoding does not enforce the configured processing timeout | Stage 04 | MEDIUM | VERIFIED_FIXED | [Hồ sơ](ReviewFindings/Stage-04-Media-Library.md) |
| REV-0033 | Page navigation can discard an unsaved canvas draft | Stage 05 | MEDIUM | VERIFIED_FIXED | [Hồ sơ](ReviewFindings/Stage-05-Photobooks-Diary.md) |
| REV-0034 | Layout save retry is blocked by its own pending state | Stage 05 | MEDIUM | VERIFIED_FIXED | [Hồ sơ](ReviewFindings/Stage-05-Photobooks-Diary.md) |
| REV-0035 | A session can expire while waiting and still change an element lease | Stage 05 | MEDIUM | VERIFIED_FIXED | [Hồ sơ](ReviewFindings/Stage-05-Photobooks-Diary.md) |
| REV-0036 | Transform retry can corrupt local draft or rebased layer-order history | Stage 05 | MEDIUM | VERIFIED_FIXED | [Hồ sơ](ReviewFindings/Stage-05-Photobooks-Diary.md) |
| REV-0037 | Authorized Event editor cannot access the cancellation action | Stage 06 | MEDIUM | VERIFIED_FIXED | [Hồ sơ](BuildReports/Stage-06-Couple-Calendar.md) |
| REV-0038 | M10 manual and expired cleanup cannot purge a trashed M05 Event | Stage 06 | MEDIUM | VERIFIED_FIXED | [Hồ sơ](BuildReports/Stage-06-Couple-Calendar.md) |
| REV-0039 | Week grouping ignores the selected display timezone | Stage 06 | MEDIUM | VERIFIED_FIXED | [Hồ sơ](ReviewFindings/History/2026-12-22.md) |
| REV-0040 | Scoped edits disappear on continuation days and moved occurrences | Stage 06 | MEDIUM | VERIFIED_FIXED | [Hồ sơ](ReviewFindings/History/2026-12-22.md) |
| REV-0041 | Agenda cannot select seven days | Stage 06 | MEDIUM | VERIFIED_FIXED | [Hồ sơ](ReviewFindings/History/2026-12-22.md) |
| REV-0042 | Edited and recurring times skip conflict checks | Stage 06 | MEDIUM | VERIFIED_FIXED | [Hồ sơ](ReviewFindings/History/2026-12-22.md) |
| REV-0043 | Editing a timed Event can lose its end date | Stage 06 | HIGH | VERIFIED_FIXED | [Hồ sơ](ReviewFindings/History/2026-12-22.md) |
| REV-0044 | Hủy ở trang một lần lặp có thể hủy cả chuỗi mà chưa chọn phạm vi | Stage 06 | HIGH | VERIFIED_FIXED | [Hồ sơ](ReviewFindings/History/2026-12-23.md) |
| REV-0045 | Liên kết còn hoạt động sau khi xóa vĩnh viễn Event | Stage 06 | HIGH | VERIFIED_FIXED | [Hồ sơ](ReviewFindings/History/2026-12-23.md) |
| REV-0046 | Mở lại Event không tải lịch sử và thiếu tác nhân | Stage 06 | MEDIUM | VERIFIED_FIXED | [Hồ sơ](ReviewFindings/History/2026-12-23.md) |
| REV-0047 | Hủy một lần rồi hủy cả chuỗi có thể trùng khóa outbox và ghi sai tác nhân | Stage 06 | HIGH | VERIFIED_FIXED | [Hồ sơ](ReviewFindings/History/2026-12-23.md) |
| REV-0048 | Gửi lại lệnh hủy từ một mốc bị từ chối | Stage 06 | MEDIUM | VERIFIED_FIXED | [Hồ sơ](ReviewFindings/History/2026-12-23.md) |
| REV-0049 | Ngày kết thúc có thể đứng trước ngày đầu và truy vấn ngắn vẫn duyệt từ đầu chuỗi | Stage 06 | MEDIUM | VERIFIED_FIXED | [Hồ sơ](ReviewFindings/History/2026-12-23.md) |
| REV-0050 | Chuyển giờ mùa hè có thể làm mất hoặc lệch lần lặp | Stage 06 | HIGH | VERIFIED_FIXED | [Hồ sơ](ReviewFindings/History/2026-12-23.md) |
| REV-0051 | Chỉnh sửa theo phạm vi chưa áp dụng đủ ngày giờ và quy tắc | Stage 06 | MEDIUM | VERIFIED_FIXED | [Hồ sơ](ReviewFindings/History/2026-12-23.md) |
| REV-0052 | Còn quyền ghi vào sự kiện chung sau khi ngắt kết nối | Stage 06 | HIGH | VERIFIED_FIXED | [Hồ sơ](ReviewFindings/History/2026-12-23.md) |
| REV-0053 | Hàm SQL legacy có thể khôi phục occurrence đã hủy | Stage 06 | HIGH | VERIFIED_FIXED | [Hồ sơ](ReviewFindings/History/2026-12-23.md) |
| REV-0054 | Anniversary editor replay after revoke and write during disconnect | Stage 06 | HIGH | VERIFIED_FIXED | [Hồ sơ](ReviewFindings/History/2026-12-24.md) |
| REV-0055 | Separate create and link requests can leave an orphan Event | Stage 06 | HIGH | VERIFIED_FIXED | [Hồ sơ](ReviewFindings/History/2026-12-24.md) |
| REV-0056 | Retry sau xác nhận trùng có thể tạo dư chi nhánh | Stage 07 | HIGH | VERIFIED_FIXED | [Hồ sơ](ReviewFindings/History/2026-12-24.md) |
| REV-0057 | Cần ràng buộc đúng người nhận và Space khi chia sẻ Place | Stage 07 | HIGH | VERIFIED_FIXED | [Hồ sơ](ReviewFindings/History/2026-12-24.md) |
| REV-0058 | Chủ sở hữu còn thấy hoặc thực hiện lệnh sửa Place khi Space bị đóng băng | Stage 07 | HIGH | VERIFIED_FIXED | [Hồ sơ](ReviewFindings/History/2026-12-24.md) |
| REV-0059 | Back làm mất bộ lọc và địa chỉ trống gây xác nhận thừa | Stage 07 | MEDIUM | VERIFIED_FIXED | [Hồ sơ](ReviewFindings/History/2026-12-24.md) |
| REV-0060 | Tạo đồng thời hai Place cùng URL/địa chỉ có thể bỏ qua xác nhận trùng | Stage 07 | MEDIUM | VERIFIED_FIXED | [Chi tiết](#2026-12-24--review-từ-checkpoint-stage-05-đến-worktree-hiện-tại) |
| REV-0061 | Tạo Secret Surprise sau khi phiên bị thu hồi hoặc Space bị đóng băng | Stage 06 | MEDIUM | VERIFIED_FIXED | [Chi tiết](#rev-0061) |
| REV-0062 | Dời Event về ngày cũ có thể bị chặn vì lời nhắc đã tắt | Stage 06 | MEDIUM | VERIFIED_FIXED | [Chi tiết](#rev-0062) |
| REV-0063 | Tìm kiếm và xuất lịch xếp ngày kỷ niệm có nhắc vào nhóm “Không nhắc” | Stage 06 | MEDIUM | VERIFIED_FIXED | [Chi tiết](#rev-0063) |
| REV-0064 | Lưu lại sau khi mất phản hồi có thể tạo hai ngày kỷ niệm | Stage 06 | MEDIUM | VERIFIED_FIXED | [Chi tiết](#rev-0064) |
| REV-0065 | Quality bỏ sót hai bộ kiểm thử Secret Surprise | Stage 06 | LOW | VERIFIED_FIXED | [Chi tiết](#rev-0065) |
| REV-0066 | Liên kết nguồn có thể trỏ tới lần lặp không tồn tại | Stage 06 | MEDIUM | VERIFIED_FIXED | [Chi tiết](#rev-0066) |
| REV-0067 | Không mở được Tháng khi đặt Tuần, Ngày hoặc Agenda làm mặc định | Stage 06 | HIGH | VERIFIED_FIXED | [Chi tiết](#rev-0067) |
| REV-0068 | Cài đặt lịch trả lỗi 503 khi hai thiết bị cùng sửa | Stage 06 | MEDIUM | VERIFIED_FIXED | [Chi tiết](#rev-0068) |
| REV-0069 | Cùng tọa độ nhưng khác cách nhập có thể bỏ qua xác nhận Place trùng | Stage 07 | MEDIUM | VERIFIED_FIXED | [Chi tiết](#rev-0069) |
| REV-0070 | Biểu mẫu cho chọn cả năm mốc nhắc mặc định nhưng chỉ lưu được bốn | Stage 06 | LOW | VERIFIED_FIXED | [Chi tiết](#rev-0070) |
| REV-0071 | Insights M03 thiếu tổng chi tiêu M07 theo phạm vi được xem | Stage 07 | MEDIUM | VERIFIED_FIXED | [Chi tiết](#rev-0071) |
| REV-0072 | Home thiếu shortcut mở danh sách Place yêu thích | Stage 07 | MEDIUM | VERIFIED_FIXED | [Chi tiết](#rev-0072) |
| REV-0073 | Tên và định danh Place riêng xuất hiện trong Activity của Trip | Stage 08 | HIGH | VERIFIED_FIXED | [Hồ sơ](ReviewFindings/History/2026-12-25.md#rev-0073) |
| REV-0074 | Số Event và trạng thái booking riêng xuất hiện trong tổng hợp Trip | Stage 08 | HIGH | VERIFIED_FIXED | [Hồ sơ](ReviewFindings/History/2026-12-26.md#rev-0074) |
| REV-0075 | Xóa Goal chưa hoàn thành vẫn giữ hiệu lực xác nhận cũ khi khôi phục | Stage 09 | HIGH | VERIFIED_FIXED | [Hồ sơ](ReviewFindings/History/2026-12-26.md#rev-0075) |
| REV-0076 | Bản xuất Bucket List trực tiếp bỏ qua bước lọc dữ liệu | Stage 09 | MEDIUM | VERIFIED_FIXED | [Hồ sơ](ReviewFindings/History/2026-12-26.md#rev-0076) |
| REV-0077 | Có thể xóa vĩnh viễn trước hạn hoặc dùng lại phiếu đã khôi phục | Stage 09 | HIGH | VERIFIED_FIXED | [Hồ sơ](ReviewFindings/History/2026-12-26.md) |
| REV-0078 | Chi tiết Wish vẫn hiện sau khi bị thu hồi quyền | Stage 09 | MEDIUM | VERIFIED_FIXED | [Hồ sơ](ReviewFindings/History/2026-12-26.md) |
| REV-0079 | Không chuyển được sang kết quả Bucket List sau mục thứ 100 | Stage 09 | MEDIUM | VERIFIED_FIXED | [Hồ sơ](ReviewFindings/History/2026-12-26.md) |
| REV-0080 | Kiểm tra thành viên, phân bổ và phê duyệt khi sửa Expense | Stage 10 | HIGH | VERIFIED_FIXED | [Hồ sơ](ReviewFindings/History/2026-12-27.md#rev-0080) |
| REV-0081 | Hoàn tiền, điều chỉnh và đối soát cần kiểm tra lại khi xác nhận | Stage 10 | HIGH | VERIFIED_FIXED | [Hồ sơ](ReviewFindings/History/2026-12-27.md#rev-0081) |
| REV-0082 | Visit và Trip dùng số tiền gốc sau hoàn tiền hoặc điều chỉnh | Stage 10 | HIGH | VERIFIED_FIXED | [Hồ sơ](ReviewFindings/History/2026-12-27.md#rev-0082) |
| REV-0083 | Xuất dữ liệu chung và gửi lại lệnh khi trạng thái cặp đã thay đổi | Stage 10 | HIGH | VERIFIED_FIXED | [Hồ sơ](ReviewFindings/History/2026-12-27.md) |
| REV-0084 | Đồng thuận cấp Space có thể mở lại nội dung M08 chưa được duyệt từng mục | Stage 11 | CRITICAL | VERIFIED_FIXED | [Hồ sơ](ReviewFindings/History/2026-12-29.md) |
| REV-0085 | Giao thư đến hạn phụ thuộc phiên của tác giả | Stage 11 | HIGH | VERIFIED_FIXED | [Hồ sơ](ReviewFindings/History/2026-12-29.md) |
| REV-0086 | Điều kiện mở và hủy Capsule chung thiếu kiểm tra bản niêm phong | Stage 11 | CRITICAL | VERIFIED_FIXED | [Hồ sơ](ReviewFindings/History/2026-12-29.md) |
| REV-0087 | Bản xuất và bản sao M08 thiếu kiểm tra lại quyền và trạng thái giao nhận | Stage 11 | HIGH | VERIFIED_FIXED | [Hồ sơ](ReviewFindings/History/2026-12-29.md) |
| REV-0088 | Số Moment trong Collection chung tính cả mục riêng tư | Stage 11 | HIGH | VERIFIED_FIXED | [Hồ sơ](ReviewFindings/History/2026-12-29.md) |
| REV-0089 | Milestone dùng ngày riêng tư M05 sau khi quyền thay đổi | Stage 11 | HIGH | VERIFIED_FIXED | [Hồ sơ](ReviewFindings/History/2026-12-29.md) |
| REV-0090 | Trạng thái Trash của M08 và M10 không đồng bộ | Stage 11 | HIGH | VERIFIED_FIXED | [Hồ sơ](ReviewFindings/History/2026-12-29.md) |
| REV-0091 | Phân quyền tương tác trên quỹ, ngân sách và Trip liên kết | Stage 12 | HIGH | VERIFIED_FIXED | [Hồ sơ](ReviewFindings/History/2026-12-29.md) |
| REV-0092 | Liên kết từ tương tác dẫn sai trang hoặc sai mục đích | Stage 12 | HIGH | VERIFIED_FIXED | [Hồ sơ](ReviewFindings/History/2026-12-29.md) |
| REV-0093 | Bộ chọn và dữ liệu E2E của luồng tương tác lệch giao diện | Stage 12 | MEDIUM | VERIFIED_FIXED | [Hồ sơ](ReviewFindings/History/2026-12-29.md) |
| REV-0094 | Bản nháp bình luận và trả lời chưa tách theo tài khoản | Stage 12 | MEDIUM | VERIFIED_FIXED | [Hồ sơ](ReviewFindings/History/2026-12-29.md) |
| REV-0095 | Lọc quyền và con trỏ phân trang của feed, tìm kiếm và lịch sử | Stage 12 | MEDIUM | VERIFIED_FIXED | [Hồ sơ](ReviewFindings/History/2026-12-29.md) |
| REV-0096 | Gửi lại lệnh khôi phục M09 thiếu đối chiếu mã snapshot | Stage 12 | MEDIUM | VERIFIED_FIXED | [Hồ sơ](ReviewFindings/History/2026-12-29.md) |
| REV-0097 | Thiếu thông báo khi xóa lỗi và hiển thị nhầm phản hồi khi đổi tab | Stage 12 | LOW | VERIFIED_FIXED | [Hồ sơ](ReviewFindings/History/2026-12-29.md) |
| REV-0098 | Gửi lại lệnh xóa bình luận cần kiểm tra lại quyền và phiên bản | Stage 12 | LOW | VERIFIED_FIXED | [Hồ sơ](ReviewFindings/History/2026-12-29.md) |
| REV-0099 | Điều kiện hiển thị Capsule trong M09 thiếu kiểm tra thành viên | Stage 12 | LOW | VERIFIED_FIXED | [Hồ sơ](ReviewFindings/History/2026-12-29.md) |
| REV-0100 | Thời hạn Trash và tính hợp lệ của dữ liệu phục hồi Trip | Stage 13 | HIGH | VERIFIED_FIXED | [Hồ sơ](ReviewFindings/Stage-13-P0-Gap-Audit.md) |
| REV-0101 | Xuất dữ liệu theo quyền hiện tại và duyệt khôi phục hai bên | Stage 13 | HIGH | VERIFIED_FIXED | [Hồ sơ](ReviewFindings/Stage-13-P0-Gap-Audit.md) |
| REV-0102 | Ghi vào tài nguyên chung M01/M05 trong giai đoạn Frozen | Stage 13 | HIGH | VERIFIED_FIXED | [Hồ sơ](ReviewFindings/Stage-13-P0-Gap-Audit.md) |
| REV-0103 | Vòng đời quyền ghi M08/M09 theo trạng thái Space | Stage 13 | HIGH | VERIFIED_FIXED | [Hồ sơ](ReviewFindings/Stage-13-P0-Gap-Audit.md) |
| REV-0104 | Số dư và đối soát cần gắn với đúng Space | Stage 13 | HIGH | VERIFIED_FIXED | [Hồ sơ](ReviewFindings/Stage-13-P0-Gap-Audit.md) |
| REV-0105 | Quyền đọc, đánh dấu và mở đích thông báo | Stage 13 | HIGH | VERIFIED_FIXED | [Hồ sơ](ReviewFindings/Stage-13-P0-Gap-Audit.md) |
| REV-0106 | Giờ yên lặng và tùy chọn thông báo thiết yếu | Stage 13 | HIGH | VERIFIED_FIXED | [Hồ sơ](ReviewFindings/Stage-13-P0-Gap-Audit.md) |
| REV-0107 | Tên hiển thị khi ghép đôi, giới hạn yêu cầu và nhật ký tài khoản | Stage 13 | HIGH | VERIFIED_FIXED | [Hồ sơ](ReviewFindings/Stage-13-P0-Gap-Audit.md) |
| REV-0108 | Tính quyền hiệu lực và phân trang trong Privacy Center | Stage 13 | HIGH | VERIFIED_FIXED | [Hồ sơ](ReviewFindings/Stage-13-P0-Gap-Audit.md) |
| REV-0109 | Ảnh hồ sơ, ngày kỷ niệm và widget chưa theo sát quyền nguồn | Stage 13 | HIGH | VERIFIED_FIXED | [Hồ sơ](ReviewFindings/Stage-13-P0-Gap-Audit.md) |
| REV-0110 | Vòng đời tài khoản khi ngắt kết nối, vô hiệu hóa và yêu cầu xóa | Stage 13 | HIGH | VERIFIED_FIXED | [Hồ sơ](ReviewFindings/Stage-13-P0-Gap-Audit.md) |
| REV-0111 | Thiếu kiểm thử WebKit và kiểm chứng hợp đồng liên module | Stage 13 | HIGH | VERIFIED_FIXED | [Hồ sơ](ReviewFindings/Stage-13-P0-Gap-Audit.md) |
| REV-0112 | Kế hoạch sắp tới có thể bỏ mất cuộc hẹn gần nhất khi khác múi giờ | Stage 07 | MEDIUM | VERIFIED_FIXED | [Hồ sơ](ReviewFindings/Stage-07-P0-Gap-Audit.md#rev-0112) |
| REV-0113 | Lỗi từ lần chọn ngẫu nhiên cũ xóa kết quả của bộ lọc mới trên Discover | Stage 07 | LOW | VERIFIED_FIXED | [Hồ sơ](ReviewFindings/Stage-07-P0-Gap-Audit.md#rev-0113) |
| REV-0114 | Báo phục hồi thành công khi mới xác minh manifest | Stage 14 | HIGH | VERIFIED_FIXED | [Hồ sơ](ReviewFindings/Stage-14-P0-Gap-Audit.md#rev-0114) |
| REV-0115 | Ẩn khoản tất toán FX trước Disconnect khi `expense_id IS NULL` | Stage 14 | HIGH | VERIFIED_FIXED | [Hồ sơ](ReviewFindings/Stage-14-P0-Gap-Audit.md#rev-0115) |
| REV-0116 | Race condition phản hồi cũ ghi đè bản gốc trong `ImageEditor.loadVariant` | Stage 14 | MEDIUM | VERIFIED_FIXED | [Hồ sơ](ReviewFindings/Stage-14-P0-Gap-Audit.md#rev-0116) |

## Nhật ký review

Đọc nhật ký mới nhất trước khi tiếp tục; mỗi file giữ nguyên checkpoint theo ngày và bằng chứng/commit đã ghi nhận.

- [Review 2026-12-29 và đối chiếu 105 commit](ReviewFindings/History/2026-12-29.md#đối-chiếu-105-commit)
- [Review 2026-12-27](ReviewFindings/History/2026-12-27.md)
- [Review 2026-12-26](ReviewFindings/History/2026-12-26.md)
- [Review 2026-12-25](ReviewFindings/History/2026-12-25.md)

- [Review 2026-12-24](ReviewFindings/History/2026-12-24.md)
- [Review 2026-12-02](ReviewFindings/History/2026-12-02.md)
- [Review 2026-12-03](ReviewFindings/History/2026-12-03.md)
- [Review 2026-12-04](ReviewFindings/History/2026-12-04.md)
- [Review 2026-12-08](ReviewFindings/History/2026-12-08.md)
- [Review 2026-12-10](ReviewFindings/History/2026-12-10.md)
- [Stage 05 review 2026-12-12](ReviewFindings/History/2026-12-12.md)
- [Stage 05 review 2026-12-17](ReviewFindings/History/2026-12-17.md)
- [Stage 05 review 2026-12-18](ReviewFindings/History/2026-12-18.md)
- [Stage 05 review 2026-12-20](ReviewFindings/History/2026-12-20.md)
- [Stage 05 review 2026-12-19](ReviewFindings/History/2026-12-19.md)
- [Stage 06 M05 P0 coverage audit 2026-12-21](ReviewFindings/Stage-06-P0-Gap-Audit.md) — task/coverage inventory only; independent review remains pending.

## Cách sử dụng

- Khi tiếp tục Goal, đọc chỉ mục này và nhật ký review mới nhất. Đọc đầy đủ hồ sơ chứa finding đang `OPEN` hoặc `FIXED_PENDING_REVIEW`, rồi mở hồ sơ stage liên quan trước khi sửa.
- Khi cập nhật finding, sửa hồ sơ stage tương ứng và đồng bộ trạng thái/count/link tại chỉ mục. Ghi checkpoint mới vào file lịch sử theo ngày hiện tại; không xóa hoặc viết lại log đã ghi.
- Review Findings là bằng chứng kiểm tra, không thay thế BRD, Dxx/DEC hoặc yêu cầu nghiệp vụ đã duyệt.

## Follow-up implementation review — 2026-12-10

- Re-read the Photobook dirty-state reporting and refresh/navigation paths. Compared pending-command retry guards for layout, transform, layer state, image crop, text, typography, background, shape style and element creation. REV-0034 is specific to layout; adjacent retry handlers exempt pending state during retry.
- Cross-checked Calendar Week, Day and Agenda date ranges, overnight event selection and timezone display against the M05 BRD. Traced Event Detail invite/RSVP through authenticated HTTP handlers to attendance SQL. The visible date ranges fit the database query bound, and the RSVP write checks the actor's invitation and current event readability. No additional confirmed issue emerged from this pass.
- These extra paths received static review. The prior isolated Chromium reproduction and unit/typecheck results are listed in Review History. No full application E2E or database-backed suite was run here.


## 2026-12-23 — Stage 06.20 M05 outbox link identity regression

- Search/export E2E exposed `outbox_source_module_source_id_source_revision_event_type_key` collisions when two different linked resources belonged to one Event. Migration 0307 keys each M05 link/unlink outbox row by its reference ID; Event audit resource identity remains unchanged.
- PostgreSQL M05 passed 11/11 and authenticated desktop/mobile search/source-link E2E passed 8/8. The regression now asserts separate outbox records for two links and two unlinks on one Event. This is local verification; Stage 06 findings and task families remain open pending their actual M03/M04 source-sync contracts, M08 reveal support, independent review, and exact-source Quality.


- Push follow-up: `9892f18992755879b4ebb63e76e4f2a0500e3034` is verified on GitHub master. Exact-source Quality #754 is queued behind #753: https://github.com/MinhQuun/OurSpace/actions/runs/51234001376. Stage 06 remains open.


## 2026-12-23 — Full M05 browser regression and request-budget fixture

- The complete authenticated Calendar suite initially hit the existing 120 reads/minute per-account budget in one long combined lifecycle test. The test now assigns separate Trash/restore and editor cancel/history work to its existing second authenticated actor. Product rate limits remain unchanged. Full Calendar desktop/mobile E2E passed 18/18; full M05 PostgreSQL passed 11/11; unit 336/336, requirements 18/18, lint, typecheck and production build (122 routes) passed.
- Quality #754 is still queued on `9892f18992755879b4ebb63e76e4f2a0500e3034`; this small E2E-only adjustment will need a new exact-source run after push. Stage 06 remains open.

## 2026-12-23 — Stage 06 exact-source E2E fixture checkpoint

- Commit `8de44b2ab2a8b988f9ab1f1fbdc0cd89c59f16cb` is pushed and verified on GitHub master. Exact-source Quality #755 is pending on this SHA; GitHub has not started its jobs yet. Quality #753 remains in progress on the earlier `66eab9a…` SHA, and #754 is queued on `9892f189…`.
- Local authenticated full Calendar E2E passed 18/18 across desktop and Pixel 7 after the fixture split. The `calendar_event_read=120/60s` application policy is unchanged. This is implementation evidence only: no finding status changed, and M08 reveal, M03/M04 sync contracts, independent review, and broader M05 acceptance remain open.

Đã đẩy `a3e599581b2706586e2dd47abe6f2256d8c2a3ff` lên master và xác minh SHA đầy đủ bằng git ls-remote. [Quality #757](https://github.com/MinhQuun/OurSpace/actions/runs/51253202135) đang chờ chạy trên đúng commit.

Đã đẩy `a0cef65a09aabfccc1e6de07ebbc9ecb44368e65` lên master và xác minh SHA bằng git ls-remote. [Quality #758](https://github.com/MinhQuun/OurSpace/actions/runs/51254014575) đang chờ chạy trên commit này. GitHub đã hủy #757 khi có lượt chạy mới cùng nhánh.

Đã đẩy `3de21b9db1014cdb93fb8fbdcfec9b39655e7103` lên master và xác minh SHA bằng git ls-remote. [Quality #759](https://github.com/MinhQuun/OurSpace/actions/runs/51255084244) đang chờ chạy trên commit này. GitHub đã hủy #758 trong khi #756 vẫn chạy.


## 2026-12-24 — Phân tích REV-0060 đến REV-0070

Mô tả dưới đây ghi lại hành vi ở `4217c7a1`. Trạng thái đã được cập nhật sau khi [kiểm tra lại bản sửa 90c6df31](ReviewFindings/Stage-06-P0-Gap-Audit.md) và [xác minh tọa độ Place](ReviewFindings/Stage-07-P0-Gap-Audit.md).

Khi đối chiếu mã nguồn, migration, hàm SQL, kiểm thử và UI tại `4217c7a1`, có một mục đã xác nhận sửa và mười mục còn mở. Số dòng tham chiếu theo phiên bản này.

### REV-0060 (VERIFIED_FIXED) — Tạo đồng thời hai Place cùng URL/địa chỉ
- Tại dòng 155 của migration 0326, `save_place` dùng `pg_advisory_xact_lock(hashtextextended('place.create:'||actor::text,0))` để tuần tự hóa hai giao dịch của cùng người tạo trước bước so trùng.
- Điều kiện cảnh báo trùng ở 0326:156-161 so sánh `lower(title)`, `map`, `coordinates`, `address` thô — REV-0069 còn vấn đề so sánh chuỗi thô, nhưng REV-0060 về thứ tự ghi đồng thời đã được khóa AdvisoryLock theo người tạo.
- Kết luận: giữ VERIFIED_FIXED. REV-0069 là finding riêng về so sánh giá trị tọa độ.

<a id="rev-0061"></a>

### REV-0061 (VERIFIED_FIXED) — Tạo Secret Surprise sau khi phiên hoặc Space bị thu hồi đồng thời

**MEDIUM** · `c91e2ca0`

- **File:** `db/migrations/0321_m08_secret_surprise_reveal.sql`, hàm `app_internal.register_secret_surprise` dòng 38-94.
- **Nguyên nhân**
  - Dòng 45: đọc `actor:=app_internal.session_actor(p_session_hash)` một lần, không đọc lại trước khi ghi.
  - Dòng 71-79: kiểm tra `couple_spaces.state='active'` bằng `SELECT m.space_id ... JOIN couple_spaces s ON s.state='active'` — **không có `FOR UPDATE`**, không khóa space.
  - Khóa tại dòng 60 dựa trên tài khoản và mã lệnh. Giao dịch thu hồi phiên hoặc đóng băng Space có thể hoàn tất sau bước kiểm tra và trước khi tạo tài nguyên.
  - Không gọi `lock_active_space_write` (xem migration 0038:4-29 dùng ở `set_anniversary_reminders` 0323:48 và `register_time_capsule` 0322 theo findings). Hàm không khóa phiên/Space và không kiểm tra lại trước khi ghi.
- Sau khi quyền ghi hết hiệu lực, giao dịch đầu vẫn có thể ghi tài nguyên, Secret Surprise, biên nhận và audit. Đã đối chiếu SQL, chưa chạy thử hai giao dịch.
- **VERIFIED_FIXED** · 0327 khóa phiên và Space. test_write_fence xác nhận cả hai race không để lại dữ liệu hay biên nhận.

<a id="rev-0062"></a>

### REV-0062 (VERIFIED_FIXED) — Dời Event về ngày cũ bị chặn vì nhắc đã tắt

**MEDIUM** · `97f209a4`, `5d394b26`, `7d200f2c`, `a3e59958`

- **File 1:** `db/migrations/0291_m05_event_reminders.sql`, hàm `app_internal.configure_calendar_reminders` dòng 35-114.
  - Dòng 99–101 tắt các cấu hình của người nhận vào ngày `p_day`. Hàng đã xử lý vẫn giữ trạng thái `processed`.
  - Dòng 102-108: INSERT ON CONFLICT `(event_id,recipient_id,occurrence_date,offset_minutes)` (unique key tại dòng 14).
- **File 2:** `db/migrations/0308_m05_merge_independent_event_edits.sql`, hàm `app_internal.edit_calendar_event` dòng 149-176.
  - Dòng 149–151 chỉ lấy cấu hình đang bật và chưa xử lý. Dòng 164–176 cập nhật `occurrence_date` cho những hàng đã chọn.
- Với Event đơn trong tương lai, bật nhắc trước 10 phút ở ngày A rồi tắt. Dời sang B, bật lại cùng mốc để tạo hàng ở B rồi dời về A. Hàng tắt ở A vẫn chiếm khóa duy nhất. Cập nhật hàng đang bật từ B về A trùng khóa nên cả giao dịch bị hủy.
- Khi tắt rồi bật cùng ngày, `ON CONFLICT` ở 0291 cập nhật hàng hiện có. Lỗi phát sinh khi `editEvent` gọi phiên bản 18 tham số của `edit_calendar_event` để dời ngày trong 0308. Kết luận từ SQL.
- **VERIFIED_FIXED** · 0327 dùng lại hàng đích. test_m05_return_to_previous_reminder_date kiểm tra A → B → A cho cả hàng tắt và đã xử lý.

<a id="rev-0063"></a>

### REV-0063 (VERIFIED_FIXED) — Tìm kiếm và xuất lịch xếp anniversary có nhắc vào nhóm “Không nhắc”

**MEDIUM** · `0251dd8b`, `ad027f76`

- **File:** `src/modules/couple-calendar/features/search/calendar-search.ts`, hàm `searchCalendar` dòng 55-130.
  - Dòng 113-114: `!matches("reminder", "no")` — **cứng** `"no"` cho mọi anniversary, không phụ thuộc vào `reminder_days` thực tế.
  - Dòng 111–112 lấy thông tin hiển thị bằng `visible`. Đường xử lý Event ở dòng 81 có kiểm tra ngày nhắc.
- **File:** `src/modules/couple-calendar/service.server.ts`, hàm `anniversaries` dòng 280-291.
  - Dòng 284: `coalesce(m.days_before,'{}'::integer[]) AS reminder_days` — lấy `reminder_days` của người xem từ `my_anniversary_reminders` (migration 0323).
  - `searchCalendar` nhận các bản ghi kỷ niệm nhưng bỏ qua `reminder_days` khi lọc. Cả tìm và xuất đều qua `SEARCH` trong `src/server/couple-calendar/couple-calendar-http.server.ts` dòng 161–175.
- Gọi trực tiếp `searchCalendar` với kỷ niệm ngày 10/05, tìm tháng 05/2027. Với `[0]` và `[1,7]`, “Có nhắc” trả 0, “Không nhắc” trả 1, ngược CC-14. Mảng rỗng và trường hợp bỏ lọc cho kết quả đúng.
- **Test:** `calendar-search.test.ts` dòng 37-44 test anniversary occurrences nhưng **không test lọc reminder** cho anniversary.
- **VERIFIED_FIXED** · searchCalendar dùng reminder_days cá nhân. search.spec.ts kiểm tra search và export với [], [0], [1,7] và cả ba chế độ lọc.

<a id="rev-0064"></a>

### REV-0064 (VERIFIED_FIXED) — Lưu lại sau khi mất phản hồi có thể tạo hai ngày kỷ niệm

**MEDIUM** · `600a627c`, `a0558aeb`

- **File UI:** `src/modules/couple-calendar/features/anniversary/anniversary-panel.tsx`, hàm `submit` dòng 79-105.
  - Dòng 87: `commandId: crypto.randomUUID()` — sinh **mã mới mỗi lần gửi**.
  - Không lưu `commandId` vào form draft; nếu PostgreSQL đã ghi nhưng trình duyệt mất phản hồi, biểu mẫu vẫn giữ bản nháp. Bấm lưu lại gửi mã mới.
- **File SQL:** `db/migrations/0324_m05_anniversary_write_access.sql`, hàm `register_anniversary` dòng 2-74.
  - Dòng 42-56: tra biên nhận theo `actor_id` và `command_id`; nếu chưa có → cấp UUID mới (dòng 57) và INSERT anniversary mới (dòng 58-64).
  - Nếu đã có (replay) → RETURN `prior.result_ref` (dòng 55) — idempotent, nhưng chỉ hoạt động nếu `commandId` giống hệt lần đầu.
- **File SQL:** `db/migrations/0287_m05_anniversaries.sql` dòng 2-19 — bảng `anniversaries` không có unique constraint trên `(name, original_date)`, cho phép hai bản ghi cùng tên và ngày.
- **Kịch bản tái hiện:** POST đầu ghi PostgreSQL nhưng mất phản hồi → form giữ draft → bấm lưu lại → `commandId` mới → không tìm receipt → tạo anniversary thứ hai. Đã mô phỏng lỗi mạng bằng `fetch` và React hooks giả lập, hai POST cùng dữ liệu mang hai mã khác nhau.
- **VERIFIED_FIXED** · AnniversaryPanel giữ commandId theo bản nháp. calendar.spec.ts ngắt phản hồi sau 201 rồi gửi lại, chỉ có một bản ghi.

<a id="rev-0065"></a>

### REV-0065 (VERIFIED_FIXED) — Quality bỏ sót hai bộ kiểm thử Secret Surprise

**LOW** · `c91e2ca0`, `4217c7a1`

- **File:** `playwright.media.config.ts` dòng 48, 85 — có `special-moments/reveal.spec.ts` (2 ca E2E) trong project `desktop` và `mobile`.
- **File:** `.github/workflows/quality.yml` dòng 98 — chạy `npx playwright test --config playwright.media.config.ts e2e/couple-calendar/` — **không bao gồm** `special-moments/reveal.spec.ts`.
- **File:** `npm run test:db` gọi `scripts/integration_db.py`, **không nhập** `scripts/m08_reveal_integration.py` (2 ca DB).
- **Kết quả `--list`:** đúng hai project, bộ Calendar 42 ca trong 9 tệp, tệp reveal 2 ca riêng. `--list` chỉ xác nhận việc chọn ca, không chạy.
- **VERIFIED_FIXED** · Quality chạy m08_reveal_integration.py và reveal.spec.ts. Local đạt 3 ca PostgreSQL và 2 ca Playwright.

<a id="rev-0066"></a>

### REV-0066 (VERIFIED_FIXED) — Liên kết nguồn có thể trỏ tới lần lặp không tồn tại

**MEDIUM** · `6555a3a9`, `9892f189`, `e599bf5f`

- **File UI/Service:** `src/modules/couple-calendar/service.server.ts`, hàm `linkSource` dòng 1131-1147.
  - Dòng 1136: `(input.scope === "occurrence" ? !validDate(input.occurrenceKey) : input.occurrenceKey !== undefined)` — chỉ kiểm tra định dạng ngày, **không xác nhận ngày là lần lặp thực sự của sự kiện**.
- **File SQL:** `db/migrations/0320_m05_source_schedule.sql`, hàm `link_calendar_source` dòng 131-209.
  - Dòng 175-184: kiểm tra `p_occurrence<e.start_date` và `p_occurrence>(s.recurrence_rule->>'endDate')::date` — chỉ kiểm tra ngày trong khoảng serie, **không sinh/lặp lại theo quy tắc lặp hiện hành**, không kiểm tra `count`, không kiểm tra ngoại lệ hủy.
- **Kịch bản tái hiện:** chuỗi hàng tuần từ 04/01/2027, `count=2`, `expandRecurrence` chỉ sinh 04/01 và 11/01. Khi giả lập DB, HTTP và service vẫn chuyển cả 05/01 lẫn 18/01 tới SQL. Cả hai qua điều kiện ngày của SQL. Liên kết giữ khóa duy nhất theo nguồn và mục đích (migration 0301), chặn liên kết đúng cho tới khi gỡ.
- **VERIFIED_FIXED** · 0327 kiểm tra quy tắc gốc, đoạn hiệu lực và ngoại lệ dưới khóa Event. search.spec.ts từ chối sai thứ, ngày hủy và vượt count. test_m05_link_original_recurrence_keys kiểm tra cả tuần tùy chỉnh, thứ xuất hiện lần thứ năm trong tháng và năm nhuận.

<a id="rev-0067"></a>

### REV-0067 (VERIFIED_FIXED) — Không mở được Tháng khi đặt Tuần, Ngày hoặc Agenda làm mặc định

**HIGH** · `7d200f2c`

- **File:** `src/modules/couple-calendar/features/month-view/month-view.tsx` dòng 65-72.
  - Dòng 69-71: `useEffect` khi `calendarPreferencesLoaded && pathname === "/calendar" && calendarPreferences.default_view !== "month"` → `router.replace("/calendar/" + calendarPreferences.default_view)`.
- **File:** `week-view.tsx:263`, `day-view.tsx:173`, `agenda-view.tsx:235` — nút "Tháng" đều dẫn tới `/calendar`.
- **Kịch bản:** người dùng đặt Tuần/Ngày/Agenda làm mặc định, bấm nút "Tháng" (dẫn `/calendar`), tải xong `month-view.tsx:69-72` chuyển trang về chế độ mặc định. Mất đường mở giao diện tạo sự kiện và quản lý ngày kỷ niệm trên trang Tháng.
- Đã gọi `MonthView` với router và hooks giả lập ở `/calendar`. Chỉ `month` ở lại, cả ba giá trị khác đều gọi `replace`. E2E `preferences.spec.ts` dừng sau bước chuyển sang Agenda.
- Ở bản đang sửa sau `4217c7a1`, `src/app/calendar/month/page.tsx` dùng lại trang lịch tại `/calendar/month`. Đường dẫn này tránh điều kiện `pathname === "/calendar"`. Cần kiểm tra đủ ba nút “Tháng” trỏ tới đường dẫn mới.
- **VERIFIED_FIXED** · preferences.spec.ts kiểm tra ba mặc định, bấm Tháng tới /calendar/month rồi tải lại trên desktop và mobile.

<a id="rev-0068"></a>

### REV-0068 (VERIFIED_FIXED) — Cài đặt lịch trả lỗi 503 khi hai thiết bị cùng sửa

**MEDIUM** · `7d200f2c`

- **File:** `src/modules/couple-calendar/service.server.ts`, hàm `calendarPreferences` dòng 676-693.
  - Cả truy vấn đọc lẫn ghi, gồm `update_calendar_preferences` ở dòng 690–691, đều nằm ngoài `try/catch`. Lỗi từ DB đi thẳng tới HTTP và bỏ qua `mapCalendarError`.
- **File:** `src/server/shared/database.server.ts` dòng 81-82 — lỗi PostgreSQL 40001 thành `DatabaseUnavailableError("conflict")` (không phải `AuthProviderError`).
- **File:** `src/server/couple-calendar/couple-calendar-http.server.ts` hàm `failure` dòng 126-139 — nếu `error` không phải `AuthProviderError`, `reason="unavailable"` → trả **503**.
- **Luồng lỗi:** hai thiết bị cùng sửa, lần lưu thứ hai bị migration 0304 từ chối bằng 40001 → `database.server.ts` thành `DatabaseUnavailableError("conflict")` → `calendarPreferences` không map → `failure` trả 503 unavailable → biểu mẫu không hiện hướng dẫn tải lại dành cho 409.
- **Test:** đã gọi `CALENDAR_PREFERENCES` qua service thật, giả lập lần lượt `conflict`, `denied`, `invalid_input` tại lớp DB — cả ba đều trả 503.
- **VERIFIED_FIXED** · calendarPreferences dùng mapCalendarError. couple-calendar-http.test.ts kiểm tra 409, 403, 400, 503 và preferences.spec.ts kiểm tra 409 thật.

<a id="rev-0069"></a>

### REV-0069 (VERIFIED_FIXED) — Cùng tọa độ nhưng khác cách nhập có thể bỏ qua xác nhận Place trùng

**MEDIUM** · `4217c7a1`

- **File SQL:** `db/migrations/0326_food_places_directory.sql`, hàm `save_place` dòng 156-161.
  - So sánh chuỗi thô: `nullif(info->>'map','')=p.details->>'map'`, `nullif(info->>'coordinates','')=p.details->>'coordinates'`, `lower(nullif(info->>'address',''))=lower(p.details->>'address')`.
- **File UI:** `src/modules/food-places/directory.ts`, hàm `coordinates` dòng 48-52 — normalize `"10.500, 106.250"` thành `"10.5,106.25"` (Number() rồi concat). Hàm `directions` dòng 73-81 cũng dùng `coordinates`.
- AC-M03-09 · Đã mô phỏng `FormData` tại `src/modules/food-places/editor.tsx` dòng 36–56 với tên khác nhau và không có URL hay địa chỉ. Hai bản gửi giữ nguyên `10.5,106.25` và `10.500, 106.250` dù `directions` trả cùng đường dẫn. Điều kiện SQL so hai chuỗi gốc, nên có thể bỏ qua cảnh báo ngay cả khi lưu tuần tự.
- **REV-0060** đã giải quyết thứ tự ghi đồng thời (advisory lock theo người tạo), **không giải quyết** nhập khác chuỗi.
- **VERIFIED_FIXED** · 0327 so cặp số qua coordinate_pair. test_m03_concurrent_duplicate_signals kiểm tra 1,2 và 1.00, 2.0 cùng xác nhận chi nhánh riêng.

<a id="rev-0070"></a>

### REV-0070 (VERIFIED_FIXED) — Biểu mẫu cho chọn cả năm mốc nhắc mặc định nhưng chỉ lưu được bốn

**LOW** · `7d200f2c`

- **File UI:** `src/modules/couple-calendar/features/display/calendar-preferences-form.tsx` dòng 98-109.
  - Dòng 9-15: `labels` có 5 mốc: 0, 10, 30, 60, 1440. Biểu mẫu cho chọn cả 5, **không báo giới hạn**.
- **File SQL:** `db/migrations/0304_m05_calendar_preferences.sql` dòng 9-10 — CHECK `cardinality(default_reminder_offsets)<=4` AND subset của `[0,10,30,60,1440]`.
- **File Service:** `service.server.ts` dòng 688 — `input.defaultReminderOffsets.length>4` → `AuthProviderError("invalid_input")`.
- Gọi PATCH qua handler và service với DB giả lập. Bốn mốc được chuyển tới DB. Năm mốc trả HTTP 400 trước truy vấn. Biểu mẫu hiện “Không thể lưu cài đặt” và vẫn cho bỏ chọn, nhưng không giải thích giới hạn.
- **VERIFIED_FIXED** · Biểu mẫu báo giới hạn bốn mốc. preferences.spec.ts kiểm tra khóa mốc thứ năm, bỏ chọn và lưu lại.

### Tổng kết
Tại `4217c7a1`, REV-0060 giữ VERIFIED_FIXED và REV-0061 đến REV-0070 còn OPEN. Đến `1da0ae99`, cả mười mục đã được xác minh sau sửa. Xem [bảng trạng thái hiện hành](#hồ-sơ-finding-hiện-hành).

## Stage 07 · Kiểm tra mốc 07.10

Liên kết Media/Diary đã qua PostgreSQL và E2E desktop/mobile theo [báo cáo Stage 07](BuildReports/Stage-07-Food-Places.md). Mốc này không thay đổi trạng thái finding đã ghi nhận. Khôi phục Visit khi Media thiếu sẽ được kiểm tra ở 07.12.

Mốc 07.11 kiểm tra Trip Stop và Expense bằng PostgreSQL và E2E desktop/mobile. Chưa thay đổi trạng thái finding.

Mốc 07.12 kiểm tra khôi phục Place/Visit, quyền hiện tại và Media thiếu trên database biệt lập. Xem [bằng chứng Stage 07](BuildReports/Stage-07-Food-Places.md). Chưa thay đổi trạng thái finding.

<a id="rev-0071"></a>

### REV-0071 (VERIFIED_FIXED) — Insights thiếu tổng chi tiêu M07 theo phạm vi được xem

**MEDIUM** · Stage 07 · AC-M03-63, P0-M03-07

Reviewer `final_functional_review` đối chiếu FP-16 và BR-M03-40, phát hiện màn hình chỉ có tổng theo từng Visit. Migration 0339 cộng Expense M07 confirmed duy nhất theo tập Place đã lọc và Visit được xem, tách tiền tệ. UI hiển thị tổng và trạng thái trống.

Reviewer đã kiểm tra lại và chấp nhận. PostgreSQL kiểm tra một Expense liên kết hai Visit, quyền riêng tư, quyền được cấp, bộ lọc rỗng và nhiều tiền tệ. E2E desktop/mobile kiểm tổng và dữ liệu riêng bị loại. Xem [hồ sơ](ReviewFindings/History/2026-12-25.md).

<a id="rev-0072"></a>

### REV-0072 (VERIFIED_FIXED) — Home thiếu shortcut mở danh sách Place yêu thích

**MEDIUM** · Stage 07 · AC-M03-52–55, P0-M03-01, P0-M03-07

Reviewer `final_functional_review` phát hiện FP-01 Home chưa có đường mở trực tiếp Discover đã lọc Favorite của người dùng. Bổ sung `/places/discover?favorite=mine`, khởi tạo bộ lọc từ URL và bỏ query khi chọn Xóa bộ lọc. `overview.spec.ts` xác nhận shortcut, tập kết quả, xóa filter và trạng thái sau reload trên desktop và Pixel 7. Reviewer đã kiểm tra lại source và chấp nhận; regression tập trung đạt 2/2, full authenticated M03 E2E đạt 36/36 và full PostgreSQL đạt 161/161 trên source `56c3059519edf9dfc444572909e78345f7f3da25`. Report checkpoint `9eab128b1cd001df3629e6d45acee97c90c09b27` đã push fast-forward và xác minh khớp `origin/master`; Quality #783 attempt 2 PASS cả `application`, `postgres`, `verify` trên đúng SHA đó. Attempt đầu bị host port collision ở Auth và một probe Presence M01 flake; failed-jobs-only retry qua toàn bộ gate. Xem [hồ sơ](ReviewFindings/History/2026-12-25.md).

<a id="rev-0075"></a>

### REV-0075 (VERIFIED_FIXED) — `trash_item` trong `0355` chưa tăng `goals.definition` khi Goal chưa hoàn thành có xác nhận

**HIGH** · Stage 09.07 · BR-M06-72, P0-M06-05, P0-M06-08

Migration `0356` cập nhật `bucket_list.trash_item` tăng `goals.definition` khi `r.kind = 'goal'`, `state <> 'completed'` và có `goal_confirmations` ở phiên bản hiện tại (khớp `0351`). `test_m06_recovery_search_insights_export_and_restore` xác nhận chữ ký cũ của B trước Trash không thể hoàn thành Goal sau Restore + cấp lại quyền. `M06 Independent Reviewer` đã xác minh `VERIFIED_FIXED`.

<a id="rev-0076"></a>

### REV-0076 (VERIFIED_FIXED) — Nhánh tải trực tiếp `GET /api/bucket-list?view=export` bỏ qua `sanitize_export_item`

**MEDIUM** · Stage 09.07 · BR-M06-66, D24, P0-M06-08

Migration `0356` thêm `bucket_list.export_direct` (`view='export_direct'`) đi qua `sanitize_export_item`, loại mục `deleted`, giữ `bucketHeaders()` (`Cache-Control: private, no-store`) và thêm `notice`/`referenceOnly: true`. `http.server.ts` gọi `export_direct` cho nhánh không kèm `job`. `M06 Independent Reviewer` đã xác minh `VERIFIED_FIXED`.
