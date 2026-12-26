# Stage 09 · Đối chiếu P0 Bucket List & Goals

[BRD M06 §§2–20](../01_OURSPACE_MASTER_SPEC_APPROVED.md) · [Nhật ký và bằng chứng](../BuildReports/Stage-09-Bucket-List-Goals.md)

Mỗi mã bên dưới tra theo task để tìm phần triển khai và bài kiểm thử. Các bài PostgreSQL M06 nằm trong `scripts/integration_cases/bucket_list.py`. S01 kết hợp OS-3BBTDH và OS-3601EV. S04 và phần Savings của S08 đang chờ OS-6B1VD9.

| Nhóm | Task | Mốc và phạm vi | Triển khai trong src/modules/bucket-list | Test trong e2e/bucket-list | Bằng chứng |
|---|---|---|---|---|---|
| P0-M06-01 | OS-3BBTDH | 09.01 · Wish cá nhân và chia sẻ | wishes | wishes.spec.ts | 09.01 · test_m06_wish_roles_replay_and_frozen, E2E 4/4 |
| P0-M06-01 | OS-YGK8QN | 09.01 · Collections và quyền thành viên | collections | collections.spec.ts | 09.01 · test_m06_collection_visibility_order_and_concurrency, E2E 2/2 |
| P0-M06-02 | OS-AD6H59 | 09.02 · Chuyển Wish thành Goal độc lập | goals/goals.tsx, workspace.tsx | conversion.spec.ts | 09.02 · test_m06_conversion_atomic_access, E2E 4/4 |
| P0-M06-03 | OS-VKYNFP | 09.02 · Vòng đời và bốn phương pháp đo Goal | goals | goals.spec.ts | 09.02 · test_m06_goal_lifecycle_and_progress, E2E 6/6 |
| P0-M06-04 | OS-GRPSDV | 09.03 · Task, Milestone và cộng tác | goals/goals.tsx | tasks.spec.ts | 09.03 · test_m06_work_milestones_tasks_concurrency_acl, E2E 4/4 |
| P0-M06-05 | OS-RQG9W4 | 09.03 · Confirmation và Achievement theo phiên bản | goals/goals.tsx | confirmation.spec.ts | 09.03 · test_m06_confirmation_achievement_reopen, E2E 6/6 |
| P0-M06-06 | OS-MRA3T7 | 09.04 · Linked metrics M03 và Trip M04 | goals/linked.tsx | linked.spec.ts | 09.04 · test_m06_linked_place_visits_and_trip, E2E 4/4 |
| P0-M06-06 | OS-9JZWTC | 09.04 · Đồng bộ deadline và mốc với Calendar M05 | goals/calendar.tsx | calendar.spec.ts | 09.04 · test_m06_calendar_deadline_sync_and_unlink, E2E 2/2 |
| P0-M06-06 | OS-6B1VD9 | 09.04 · Hợp đồng đọc Savings M07 | `LinkedProgress` đọc trực tiếp từ M07 `0358` | `savings.spec.ts`, `budget_savings.py` | Đạt local 10.01 (S04, S08, revoke, multi-goal link); chờ review độc lập & Quality CI |
| P0-M06-07 | OS-3601EV | 09.05 · Inspiration Board và minh chứng M01 M02 M08 | inspiration | inspiration.spec.ts | 09.05 · test_m06_board_acl_evidence_and_reveal, E2E 6/6 |
| P0-M06-08 | OS-W8E6A7 | 09.06 · Search, Insights, Export và khôi phục | recovery | recovery.spec.ts | 09.06 · test_m06_recovery_search_insights_export_and_restore (pg_dump/pg_restore + S08 trừ Savings), E2E 4/4 |
| P0-M06-01–08 | OS-A6VQPF | 09.07 · Review, đối chiếu BRD và gate Quality | Toàn module | Toàn bộ + Quality | 09.07 · Review `ACCEPT` (`REV-0075`/`0076` `VERIFIED_FIXED`), E2E 44/44, [Quality #789](https://github.com/MinhQuun/OurSpace/actions/runs/51958408711) PASS (`6e4a6b5`); trừ `OS-6B1VD9` |
| P0-M06-08 | OS-KB62S7 | 09.08 · AC24,70–71 | workspace.tsx, migration 0357 | recovery.spec.ts | S08 hai thiết bị, test_m06_recovery_search_insights_export_and_restore, REV-0077 |
| P0-M06-04,06–08 | OS-BTPBN7 | 09.08 · AC28,39,68–69,72 | goals, workspace.tsx, migration 0357 | linked.spec.ts, inspiration.spec.ts, recovery.spec.ts | test_m06_assignment_notifications_acl_and_preferences, test_m06_confirmation_achievement_reopen, REV-0078, L1/L2 |
| P0-M06-04,08 | OS-SVWS2M | 09.08 · BG-02, EX45 | workspace.tsx, goals/goals.tsx | tasks.spec.ts | 101 kết quả, 21 mốc, 21 Task, so đủ ID trên hai thiết bị, REV-0079 |

Kiểm đếm 09.08 gồm 24 D, 8 nhóm P0, 18 BG, 74 BR, 20 UC, 45 EX, 75 AC và 8 kịch bản. Các dòng cùng task dùng bằng chứng theo nhóm, không đồng nghĩa từng dòng có một bài tự động riêng. S01–03, S05–07 đạt. S04 bị chặn, S08 đạt một phần. PostgreSQL chọn lọc 13/13, desktop/mobile 46/46. [Quality #790](https://github.com/MinhQuun/OurSpace/actions/runs/51967212895) đạt trên `e9aae0e4433c3dfc93111376e8ca6f1fdb3a5278`, 185/185 bài tích hợp PostgreSQL và 44/44 bài M06 desktop/mobile.

D23, thư viện mẫu, thống kê nâng cao, Habit Tracking và Goal lặp thuộc P1. AI và gamification nâng cao thuộc P2. M06 không sở hữu sổ giao dịch hay lịch nhắc.

## D · 24

| Mã | Yêu cầu | Task | Phạm vi |
|---|---|---|---|
| D01 | Wish và Goal | OS-AD6H59 | P0 |
| D02 | Tạo Wish | OS-3BBTDH | P0 |
| D03 | Quyền mặc định | OS-3BBTDH | P0 |
| D04 | Wish Collections | OS-YGK8QN | P0 |
| D05 | Phân loại | OS-3BBTDH | P0 |
| D06 | Wish → Goal | OS-AD6H59 | P0 |
| D07 | Loại Goal | OS-VKYNFP | P0 |
| D08 | Deadline | OS-VKYNFP | P0 |
| D09 | Goal Draft | OS-VKYNFP | P0 |
| D10 | Milestones & Tasks | OS-GRPSDV | P0 |
| D11 | Progress | OS-GRPSDV | P0 |
| D12 | Đạt 100% | OS-RQG9W4 | P0 |
| D13 | Goal chung | OS-RQG9W4 | P0 |
| D14 | Mở lại Goal | OS-RQG9W4 | P0 |
| D15 | Achievement | OS-RQG9W4 | P0 |
| D16 | Inspiration | OS-3601EV | P0 |
| D17 | Goal Calendar | OS-9JZWTC | P0 |
| D18 | Savings Goal | OS-6B1VD9 | P0 · BLOCKED_BY_DEPENDENCY |
| D19 | Linked Goal | OS-MRA3T7 | P0 |
| D20 | Search & Insights | OS-W8E6A7 | P0 |
| D21 | Collaboration | OS-GRPSDV | P0 |
| D22 | Archive & Trash | OS-W8E6A7 | P0 |
| D23 | Repeat/Habit | Ngoài mốc | P1 |
| D24 | Export & Device | OS-W8E6A7 | P0 |

## BG · 18

| Mã | Yêu cầu | Task | Phạm vi |
|---|---|---|---|
| BG-01 | Dreams & Goals Home | OS-VKYNFP | P0 |
| BG-02 | Bucket List | OS-3BBTDH, OS-SVWS2M | P0 |
| BG-03 | Add/Edit Wish | OS-3BBTDH | P0 |
| BG-04 | Wish Detail | OS-3BBTDH | P0 |
| BG-05 | Wish Collections | OS-YGK8QN | P0 |
| BG-06 | Goals Dashboard | OS-VKYNFP | P0 |
| BG-07 | Create/Edit Goal | OS-VKYNFP | P0 |
| BG-08 | Goal Detail | OS-VKYNFP | P0 |
| BG-09 | Milestones & Tasks | OS-GRPSDV | P0 |
| BG-10 | Progress Tracker | OS-VKYNFP, OS-GRPSDV | P0 |
| BG-11 | Personal & Shared | OS-GRPSDV | P0 |
| BG-12 | Goal Calendar | OS-9JZWTC | P0 |
| BG-13 | Goal Budget | OS-6B1VD9 | P0 · thông báo chưa liên kết, chờ M07 |
| BG-14 | Inspiration Board | OS-3601EV | P0 |
| BG-15 | Achievements & Memories | OS-RQG9W4 | P0 |
| BG-16 | Search & Filters | OS-W8E6A7 | P0 |
| BG-17 | Insights & Statistics | OS-W8E6A7 | P0 |
| BG-18 | Permissions, History & Trash | OS-W8E6A7 | P0 |

## BR · 74

| Mã | Yêu cầu | Task | Phạm vi |
|---|---|---|---|
| BR-M06-01 | Wish không bắt buộc có deadline, tiến độ hoặc Task. | OS-3BBTDH | P0 |
| BR-M06-02 | Wish và Goal là hai loại nghiệp vụ riêng. | OS-AD6H59 | P0 |
| BR-M06-03 | Chuyển Wish sang Goal phải giữ quan hệ nguồn gốc. | OS-AD6H59 | P0 |
| BR-M06-04 | Pause Goal không xóa tiến độ hoặc Task. | OS-VKYNFP | P0 |
| BR-M06-05 | Deadline đã qua không tự đặt Cancelled/Failed. | OS-VKYNFP | P0 |
| BR-M06-06 | 100% progress không mặc định tự set Completed. | OS-RQG9W4 | P0 |
| BR-M06-07 | Goal Completed có thể tiếp tục gắn ảnh/nhật ký. | OS-RQG9W4 | P0 |
| BR-M06-08 | Archived giữ dữ liệu và lịch sử, không phải xóa. | OS-W8E6A7 | P0 |
| BR-M06-09 | Một Wish có thể thuộc nhiều Collection. | OS-YGK8QN | P0 |
| BR-M06-10 | Xóa Collection không xóa Wish. | OS-YGK8QN | P0 |
| BR-M06-11 | Wish Private không tự chia sẻ vì nằm trong Shared Collection. | OS-YGK8QN | P0 |
| BR-M06-12 | Wish có thể liên kết nhiều đối tượng với mục đích rõ. | OS-3601EV | P0 |
| BR-M06-13 | Có thể đánh dấu Wish Fulfilled mà không cần Goal. | OS-3BBTDH | P0 |
| BR-M06-14 | Gỡ Wish khỏi Collection không xóa ảnh gốc/Diary. | OS-YGK8QN | P0 |
| BR-M06-15 | Goal được phép không có deadline. | OS-VKYNFP | P0 |
| BR-M06-16 | Active Goal bắt buộc có tiêu chí hoàn thành hợp lệ. | OS-VKYNFP | P0 |
| BR-M06-17 | Không tự Completed khi đã qua ngày dự kiến. | OS-VKYNFP | P0 |
| BR-M06-18 | Sửa chỉ tiêu phải giữ history và cảnh báo thay đổi phép đo. | OS-VKYNFP | P0 |
| BR-M06-19 | Goal có thể liên kết Wish nhưng không tự sửa Wish. | OS-AD6H59 | P0 |
| BR-M06-20 | Quyền Goal không cho sửa dữ liệu tài chính hay nguồn khác. | OS-MRA3T7 | P0 |
| BR-M06-21 | Task thuộc Goal hoặc Milestone dưới Goal, không trôi nổi. | OS-GRPSDV | P0 |
| BR-M06-22 | Xóa Milestone còn Task phải có lựa chọn xử lý. | OS-GRPSDV | P0 |
| BR-M06-23 | Gán Task cho B không tự coi B chấp nhận hoặc hoàn thành. | OS-GRPSDV | P0 |
| BR-M06-24 | Thêm Task đồng thời không được ghi đè. | OS-GRPSDV | P0 |
| BR-M06-25 | Đổi thứ tự Task không thay ID/state/history. | OS-GRPSDV | P0 |
| BR-M06-26 | Tất cả Task Done không auto Goal Completed. | OS-RQG9W4 | P0 |
| BR-M06-27 | Task Cancelled loại khỏi mẫu số; Skipped giữ cho tới khi loại scope có chủ đích. | OS-GRPSDV | P0 |
| BR-M06-28 | Không chia cho 0 khi tính tiến độ. | OS-VKYNFP | P0 |
| BR-M06-29 | Không coi tiến độ chưa biết bằng 0%. | OS-VKYNFP | P0 |
| BR-M06-30 | Giữ current thực khi vượt target, chỉ thanh tiến độ tối đa 100%. | OS-VKYNFP | P0 |
| BR-M06-31 | Không cộng trùng kết quả từ liên kết nguồn. | OS-MRA3T7 | P0 |
| BR-M06-32 | Progress từ nguồn phải có phạm vi, thời điểm và trạng thái. | OS-MRA3T7 | P0 |
| BR-M06-33 | Nguồn không truy cập được thì báo chưa cập nhật, không coi cache là mới. | OS-MRA3T7 | P0 |
| BR-M06-34 | Goal Completed cần criteria + quyền xác nhận. | OS-RQG9W4 | P0 |
| BR-M06-35 | Goal Shared không công khai Wish Private liên kết. | OS-AD6H59 | P0 |
| BR-M06-36 | Contributor chỉ sửa phần được cấp. | OS-GRPSDV | P0 |
| BR-M06-37 | Hai người thêm Task/note không làm mất nhau. | OS-GRPSDV | P0 |
| BR-M06-38 | Sửa cùng trường Goal phải chống ghi đè âm thầm. | OS-GRPSDV | P0 |
| BR-M06-39 | Thu hồi quyền chặn mutation mới. | OS-GRPSDV | P0 |
| BR-M06-40 | Không xác nhận hộ người khác khi không được ủy quyền. | OS-RQG9W4 | P0 |
| BR-M06-41 | Deadline và Calendar Event là đối tượng riêng, liên kết đồng bộ. | OS-9JZWTC | P0 |
| BR-M06-42 | Thay đổi deadline không tạo Event trùng. | OS-9JZWTC | P0 |
| BR-M06-43 | Xóa Event không xóa Goal. | OS-9JZWTC | P0 |
| BR-M06-44 | Event/Goal có quyền riêng, không tự grant lẫn nhau. | OS-9JZWTC | P0 |
| BR-M06-45 | Active quá hạn hiển thị Overdue, không auto Failed. | OS-VKYNFP | P0 |
| BR-M06-46 | M06 không ghi giao dịch tài chính chính thức. | OS-6B1VD9 | P0 · BLOCKED_BY_DEPENDENCY |
| BR-M06-47 | Savings Goal liên kết mà không tạo balance thứ hai. | OS-6B1VD9 | P0 · BLOCKED_BY_DEPENDENCY |
| BR-M06-48 | Không có dữ liệu M07 thì báo chưa liên kết/chưa có dữ liệu. | OS-6B1VD9 | P0 · BG-13 có thông báo chưa liên kết |
| BR-M06-49 | Một Savings Goal liên kết nhiều nơi không làm nhân đôi tiền. | OS-6B1VD9 | P0 · BLOCKED_BY_DEPENDENCY |
| BR-M06-50 | Board tham chiếu M02, không tạo original duplicate. | OS-3601EV | P0 |
| BR-M06-51 | Một ảnh có thể ở nhiều Wish/Goal theo quyền. | OS-3601EV | P0 |
| BR-M06-52 | Xóa Wish/Goal không xóa original Media. | OS-3601EV | P0 |
| BR-M06-53 | Nguồn ngoài không bảo đảm tồn tại; giữ mô tả do người dùng nhập. | OS-3601EV | P0 |
| BR-M06-54 | Share Goal không công khai media Private nếu thiếu quyền. | OS-3601EV | P0 |
| BR-M06-55 | Achievement gắn nguồn và thời điểm đạt rõ. | OS-RQG9W4 | P0 |
| BR-M06-56 | Không auto tạo Achievement chỉ vì progress ≥100%. | OS-RQG9W4 | P0 |
| BR-M06-57 | Xóa Achievement không xóa Goal/Wish/Media. | OS-RQG9W4 | P0 |
| BR-M06-58 | Reopen Goal phải giữ lịch sử đạt trước. | OS-RQG9W4 | P0 |
| BR-M06-59 | Evidence tuân thủ ACL của Diary/Trip/Media. | OS-3601EV | P0 |
| BR-M06-60 | Có thể liên kết Special Moment nhưng không auto public. | OS-3601EV | P0 |
| BR-M06-61 | Xóa Goal không xóa Trip/Event/Place/Savings/Media. | OS-W8E6A7, OS-6B1VD9 | P0 · thiếu phần Savings |
| BR-M06-62 | Xóa Wish không xóa Goal độc lập tạo từ Wish. | OS-W8E6A7 | P0 |
| BR-M06-63 | Restore không tự tạo lại link đã xóa vĩnh viễn. | OS-W8E6A7 | P0 |
| BR-M06-64 | Số tổng hợp chỉ chứa nội dung viewer có quyền. | OS-W8E6A7 | P0 |
| BR-M06-65 | Mutation kiểm tra quyền thời điểm thực hiện. | OS-GRPSDV | P0 |
| BR-M06-66 | History/Trash/Export không trở thành đường truy cập vượt quyền. | OS-W8E6A7 | P0 |
| BR-M06-67 | Một Wish có thể liên quan nhiều Goals theo chủ đích. | OS-AD6H59 | P0 |
| BR-M06-68 | Goal có nhiều Milestones/Tasks độc lập. | OS-GRPSDV | P0 |
| BR-M06-69 | Milestone không bắt buộc có Task. | OS-GRPSDV | P0 |
| BR-M06-70 | Progress Record phải ghi nguồn thay đổi. | OS-VKYNFP, OS-GRPSDV | P0 |
| BR-M06-71 | Goal không thay chủ sở hữu dữ liệu liên kết. | OS-MRA3T7 | P0 |
| BR-M06-72 | Confirmation gắn người được phép và version định nghĩa. | OS-RQG9W4 | P0 |
| BR-M06-73 | Achievement có nhiều evidence nhưng evidence vẫn có ACL riêng. | OS-3601EV | P0 |
| BR-M06-74 | Backup/restore phải bảo toàn status, progress, goal version và relationships hợp lệ. | OS-W8E6A7 | P0 |

## UC · 20

| Mã | Yêu cầu | Task | Phạm vi |
|---|---|---|---|
| UC-M06-01 | Create Private Wish | OS-3BBTDH | P0 |
| UC-M06-02 | Share Wish | OS-3BBTDH | P0 |
| UC-M06-03 | Create Wish Collection | OS-YGK8QN | P0 |
| UC-M06-04 | Convert Wish to Goal | OS-AD6H59 | P0 |
| UC-M06-05 | Create Numeric Goal | OS-VKYNFP | P0 |
| UC-M06-06 | Create Outcome Goal | OS-VKYNFP | P0 |
| UC-M06-07 | Create Shared Goal | OS-GRPSDV | P0 |
| UC-M06-08 | Add Milestones & Tasks | OS-GRPSDV | P0 |
| UC-M06-09 | Assign Task | OS-GRPSDV | P0 |
| UC-M06-10 | Update Progress | OS-VKYNFP, OS-GRPSDV | P0 |
| UC-M06-11 | Pause / Resume Goal | OS-VKYNFP | P0 |
| UC-M06-12 | Link M03 Places | OS-MRA3T7 | P0 |
| UC-M06-13 | Link M04 Trip | OS-MRA3T7 | P0 |
| UC-M06-14 | Link M07 Savings Goal | OS-6B1VD9 | P0 · BLOCKED_BY_DEPENDENCY |
| UC-M06-15 | Add Goal Deadline to M05 | OS-9JZWTC | P0 |
| UC-M06-16 | Confirm Goal Completion | OS-RQG9W4 | P0 |
| UC-M06-17 | Create Achievement | OS-RQG9W4 | P0 |
| UC-M06-18 | Reopen Completed Goal | OS-RQG9W4 | P0 |
| UC-M06-19 | Archive / Delete / Restore | OS-W8E6A7 | P0 |
| UC-M06-20 | Collaborative Goal Editing | OS-GRPSDV | P0 |

## EX · 45

| Mã | Yêu cầu | Task | Phạm vi |
|---|---|---|---|
| EX-M06-01 | Tạo Wish thiếu tên | OS-3BBTDH | P0 |
| EX-M06-02 | Wish chưa có ngày | OS-3BBTDH | P0 |
| EX-M06-03 | Wish chưa có ngân sách | OS-3BBTDH | P0 |
| EX-M06-04 | Hai tài khoản tạo Wish cùng tên | OS-3BBTDH | P0 |
| EX-M06-05 | Wish ở nhiều Collections | OS-YGK8QN | P0 |
| EX-M06-06 | Xóa Collection | OS-YGK8QN | P0 |
| EX-M06-07 | Private Wish trong Shared Collection | OS-YGK8QN | P0 |
| EX-M06-08 | Convert Wish → Goal | OS-AD6H59 | P0 |
| EX-M06-09 | Convert cùng Wish nhiều lần | OS-AD6H59 | P0 |
| EX-M06-10 | Goal Draft chưa hoàn chỉnh | OS-VKYNFP | P0 |
| EX-M06-11 | Numeric target bằng 0 | OS-VKYNFP | P0 |
| EX-M06-12 | Current > target | OS-VKYNFP | P0 |
| EX-M06-13 | Nhập sai đơn vị đo | OS-VKYNFP | P0 |
| EX-M06-14 | Goal không deadline | OS-VKYNFP | P0 |
| EX-M06-15 | Goal quá deadline | OS-VKYNFP | P0 |
| EX-M06-16 | Goal Paused | OS-VKYNFP | P0 |
| EX-M06-17 | Goal 100% chưa xác nhận | OS-RQG9W4 | P0 |
| EX-M06-18 | Both Confirmation thiếu B | OS-RQG9W4 | P0 |
| EX-M06-19 | Thay target sau history | OS-VKYNFP | P0 |
| EX-M06-20 | Đổi unit giữa chừng | OS-VKYNFP | P0 |
| EX-M06-21 | Hai người cùng thêm Task | OS-GRPSDV | P0 |
| EX-M06-22 | Hai người cùng sửa Task | OS-GRPSDV | P0 |
| EX-M06-23 | Task gán cho B chưa nhận | OS-GRPSDV | P0 |
| EX-M06-24 | Xóa Milestone có Tasks | OS-GRPSDV | P0 |
| EX-M06-25 | Tất cả Task Done, outcome chưa đạt | OS-VKYNFP | P0 |
| EX-M06-26 | Task Skipped/Cancelled | OS-GRPSDV | P0 |
| EX-M06-27 | Đếm Place khi Visit lặp | OS-MRA3T7 | P0 |
| EX-M06-28 | Một Visit bị xóa | OS-MRA3T7 | P0 |
| EX-M06-29 | Trip Cancelled | OS-MRA3T7 | P0 |
| EX-M06-30 | Trip Completed nhưng Goal có criteria khác | OS-MRA3T7 | P0 |
| EX-M06-31 | Không có quyền đọc Savings Goal | OS-6B1VD9 | P0 · BLOCKED_BY_DEPENDENCY |
| EX-M06-32 | Một giao dịch liên quan nhiều Goals | OS-6B1VD9 | P0 · BLOCKED_BY_DEPENDENCY |
| EX-M06-33 | Nguồn Linked Goal stale/unavailable | OS-MRA3T7 | P0 |
| EX-M06-34 | Event deadline bị xóa ở M05 | OS-9JZWTC | P0 |
| EX-M06-35 | Đổi deadline nhưng M05 sync lỗi | OS-9JZWTC | P0 |
| EX-M06-36 | Ảnh M02 bị xóa | OS-3601EV | P0 |
| EX-M06-37 | Không có quyền media gắn Shared Goal | OS-3601EV | P0 |
| EX-M06-38 | Shared Goal liên kết Private Wish | OS-AD6H59 | P0 |
| EX-M06-39 | Thu hồi quyền khi B đang chỉnh | OS-GRPSDV | P0 |
| EX-M06-40 | Xóa Goal có Achievement | OS-W8E6A7 | P0 |
| EX-M06-41 | Mở lại Completed Goal | OS-RQG9W4 | P0 |
| EX-M06-42 | Restore Goal với nguồn đã xóa vĩnh viễn | OS-W8E6A7 | P0 |
| EX-M06-43 | Export có link private | OS-W8E6A7 | P0 |
| EX-M06-44 | Mất mạng khi cập nhật progress | OS-VKYNFP | P0 |
| EX-M06-45 | Quá nhiều Task/Milestone | OS-GRPSDV, OS-SVWS2M | P0 |

## AC · 75

| Mã | Yêu cầu | Task | Phạm vi |
|---|---|---|---|
| AC-M06-01 | Tạo Wish chỉ có tên | OS-3BBTDH | P0 |
| AC-M06-02 | Tạo Wish không có tên | OS-3BBTDH | P0 |
| AC-M06-03 | Tạo Wish không có ngày | OS-3BBTDH | P0 |
| AC-M06-04 | Wish mới | OS-3BBTDH | P0 |
| AC-M06-05 | Share Wish | OS-3BBTDH | P0 |
| AC-M06-06 | Một Wish ở nhiều Collection | OS-YGK8QN | P0 |
| AC-M06-07 | Gỡ Wish khỏi Collection | OS-YGK8QN | P0 |
| AC-M06-08 | Xóa Collection | OS-YGK8QN | P0 |
| AC-M06-09 | Wish Private trong Collection Shared | OS-YGK8QN | P0 |
| AC-M06-10 | Convert Wish→Goal | OS-AD6H59 | P0 |
| AC-M06-11 | Wish Fulfilled trực tiếp | OS-3BBTDH | P0 |
| AC-M06-12 | Archive Wish | OS-3BBTDH | P0 |
| AC-M06-13 | Save Goal Draft chưa đủ thông tin | OS-VKYNFP | P0 |
| AC-M06-14 | Activate Goal thiếu dữ liệu bắt buộc | OS-VKYNFP | P0 |
| AC-M06-15 | Numeric Goal hợp lệ | OS-VKYNFP | P0 |
| AC-M06-16 | Numeric target = 0 | OS-VKYNFP | P0 |
| AC-M06-17 | Checklist Goal | OS-GRPSDV | P0 |
| AC-M06-18 | Outcome Goal | OS-VKYNFP | P0 |
| AC-M06-19 | Linked Goal | OS-MRA3T7 | P0 |
| AC-M06-20 | Goal không có deadline | OS-VKYNFP | P0 |
| AC-M06-21 | Active Goal quá hạn | OS-VKYNFP | P0 |
| AC-M06-22 | Pause Goal | OS-VKYNFP | P0 |
| AC-M06-23 | Đổi target | OS-VKYNFP | P0 |
| AC-M06-24 | Xóa Goal | OS-W8E6A7, OS-KB62S7 | P0 |
| AC-M06-25 | Thêm Milestone | OS-GRPSDV | P0 |
| AC-M06-26 | Thêm Task trực tiếp | OS-GRPSDV | P0 |
| AC-M06-27 | Thêm Task vào Milestone | OS-GRPSDV | P0 |
| AC-M06-28 | Gán Task cho B | OS-GRPSDV, OS-BTPBN7 | P0 |
| AC-M06-29 | B hoàn thành Task được phép | OS-GRPSDV | P0 |
| AC-M06-30 | A/B thêm Task cùng lúc | OS-GRPSDV | P0 |
| AC-M06-31 | Sắp xếp Task | OS-GRPSDV | P0 |
| AC-M06-32 | Xóa Milestone còn Task | OS-GRPSDV | P0 |
| AC-M06-33 | Cancelled Task | OS-GRPSDV | P0 |
| AC-M06-34 | Skipped Task | OS-GRPSDV | P0 |
| AC-M06-35 | Current > Target | OS-VKYNFP | P0 |
| AC-M06-36 | Cập nhật Progress | OS-VKYNFP, OS-GRPSDV | P0 |
| AC-M06-37 | Giảm Progress hợp lệ | OS-VKYNFP, OS-GRPSDV | P0 |
| AC-M06-38 | Outcome all Tasks Done | OS-VKYNFP | P0 |
| AC-M06-39 | Nguồn Linked Goal inaccessible | OS-MRA3T7, OS-BTPBN7 | P0 |
| AC-M06-40 | Link Place M03 | OS-MRA3T7 | P0 |
| AC-M06-41 | Đếm số Place duy nhất | OS-MRA3T7 | P0 |
| AC-M06-42 | Đếm số Visit | OS-MRA3T7 | P0 |
| AC-M06-43 | Link Trip M04 | OS-MRA3T7 | P0 |
| AC-M06-44 | Trip Completed | OS-MRA3T7 | P0 |
| AC-M06-45 | Link Savings Goal M07 | OS-6B1VD9 | P0 · BLOCKED_BY_DEPENDENCY |
| AC-M06-46 | M07 thay đổi số tiết kiệm | OS-6B1VD9 | P0 · BLOCKED_BY_DEPENDENCY |
| AC-M06-47 | M07 có giao dịch Private | OS-6B1VD9 | P0 · BLOCKED_BY_DEPENDENCY |
| AC-M06-48 | Link deadline M05 | OS-9JZWTC | P0 |
| AC-M06-49 | Đổi deadline đã link | OS-9JZWTC | P0 |
| AC-M06-50 | Xóa Calendar Event | OS-9JZWTC | P0 |
| AC-M06-51 | Attach media M02 | OS-3601EV | P0 |
| AC-M06-52 | Link Diary M01 | OS-3601EV | P0 |
| AC-M06-53 | Link Achievement M08 | OS-3601EV | P0 |
| AC-M06-54 | Linked source deleted | OS-MRA3T7 | P0 |
| AC-M06-55 | Goal đạt target | OS-RQG9W4 | P0 |
| AC-M06-56 | Owner Confirmation | OS-RQG9W4 | P0 |
| AC-M06-57 | Both Confirmation thiếu B | OS-RQG9W4 | P0 |
| AC-M06-58 | Both Confirmation đủ A/B | OS-RQG9W4 | P0 |
| AC-M06-59 | Tạo Achievement | OS-RQG9W4 | P0 |
| AC-M06-60 | Evidence photo | OS-3601EV | P0 |
| AC-M06-61 | Reopen Completed Goal | OS-RQG9W4 | P0 |
| AC-M06-62 | Sửa bản chất Goal | OS-VKYNFP | P0 |
| AC-M06-63 | Xóa Achievement | OS-RQG9W4 | P0 |
| AC-M06-64 | Shared Goal chứa Private Wish | OS-AD6H59 | P0 |
| AC-M06-65 | Contributor sửa ngoài quyền | OS-GRPSDV | P0 |
| AC-M06-66 | A/B sửa cùng target | OS-GRPSDV | P0 |
| AC-M06-67 | Thu hồi quyền khi đang chỉnh | OS-GRPSDV | P0 |
| AC-M06-68 | Search Private content | OS-W8E6A7 | P0 |
| AC-M06-69 | Insight Private content | OS-W8E6A7 | P0 |
| AC-M06-70 | Delete Goal | OS-W8E6A7, OS-KB62S7 | P0 |
| AC-M06-71 | Restore trong 30 ngày | OS-W8E6A7, OS-KB62S7 | P0 |
| AC-M06-72 | Export Goal/Wish | OS-W8E6A7, OS-BTPBN7 | P0 |
| AC-M06-73 | Tạo và sửa Wish trên mobile | OS-3BBTDH | P0 |
| AC-M06-74 | Quản lý Goal trên desktop | OS-VKYNFP | P0 |
| AC-M06-75 | Mất mạng lúc cập nhật | OS-VKYNFP | P0 |

## S · 8

| Mã | Yêu cầu | Task | Phạm vi |
|---|---|---|---|
| S01 | Private → Shared mà không leak | OS-3601EV | P0 · đạt desktop/mobile 09.05 |
| S02 | Goal checklist không auto-Complete | OS-RQG9W4 | P0 · đạt desktop/mobile 09.03 |
| S03 | Linked M03 chống trùng | OS-MRA3T7 | P0 · đạt desktop/mobile 09.04 |
| S04 | Savings không có balance thứ hai | OS-6B1VD9 | P0 · BLOCKED_BY_DEPENDENCY (chưa có nguồn M07 Savings Goal) |
| S05 | Reopen có lịch sử | OS-RQG9W4 | P0 · đạt desktop/mobile 09.03 |
| S06 | M05 calendar | OS-9JZWTC | P0 · đạt desktop/mobile 09.04 |
| S07 | Hai người cùng chỉnh | OS-GRPSDV | P0 · đạt desktop/mobile 09.03 |
| S08 | Trash/Restore có liên kết | OS-W8E6A7, OS-KB62S7, OS-6B1VD9 | P0 · một phần. Playwright kiểm tra Trip và Media, PostgreSQL kiểm tra thêm Place và Event. Chưa có Savings. |

## Phần chưa thể nghiệm thu · OS-6B1VD9

Đối chiếu `information_schema.tables` và `pg_proc` sau 0357 (358 migration) với M07 §9.6, UC-M07-17. Bốn bảng chi phí hiện hữu không cung cấp quỹ tiết kiệm hay số dư được phép xem. Không dùng Expense của M04 làm dữ liệu thay thế. Các ca bên dưới **chưa chạy được**.

| Điều kiện | Kiểm chứng còn thiếu trên cả desktop và mobile |
|---|---|
| D18, BG-13, UC-M06-14, AC45–46, S04 | Liên kết quỹ M07 2/5 triệu, xác nhận nạp 500.000 ở M07, kiểm tra 2,5/5 triệu hoặc đang đồng bộ kèm thời điểm nguồn. Rút tiền ở M07 và kiểm tra lại. Không lưu balance trong M06. |
| AC47, EX31 | B xem Goal nhưng thiếu quyền quỹ hoặc giao dịch. Kiểm tra lúc mở, khi thu hồi, khi ngoại tuyến, tìm kiếm, Insights, thông báo và xuất JSON. Không hiện số cũ hoặc suy ra giao dịch riêng. |
| BR46–49, EX32 | Liên kết cùng quỹ vào hai Goal và thử lại thao tác. Đối chiếu giao dịch tại M07 để loại trừ ghi trùng hoặc cộng số dư hai lần. |
| BR61, AC24, AC70–71, S08 | Trash và Restore Goal kèm Trip, Media, Event và Savings. Kiểm tra các nguồn còn nguyên, giữ ID, chỉ nối lại nguồn hợp lệ và hiển thị không khả dụng khi quỹ biến mất. |
