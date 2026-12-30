# OURSPACE — MULTI-AGENT CONTINUOUS DEVELOPMENT

## Mục tiêu

Dự án OurSpace được phát triển luân phiên bởi hai AI coding agents:

- Codex: AI chính, chạy Goal dài hạn.
- OpenCode: AI dự phòng, tiếp tục khi Codex hết hạn mức.
- Khi cả hai hết hạn mức: dừng an toàn, chờ hạn mức được làm mới.
- Khi một AI khả dụng trở lại: tiếp tục từ checkpoint mới nhất.

Mục tiêu cuối cùng vẫn là hoàn thành STAGE 00–15, toàn bộ P0 của M01–M10 và các Acceptance Criteria đã phê duyệt.

## Nguồn dữ liệu dùng chung

Cả hai AI phải sử dụng cùng một workspace và tham chiếu:

1. Git và code hiện tại — nguồn xác minh trạng thái triển khai.
2. BRD, Approved Policies và Goal — nguồn yêu cầu chính thức.
3. `Docs/03_OURSPACE_BUILD_REPORT.md` — chỉ mục trạng thái chung; báo cáo stage có nội dung nằm tại `Docs/BuildReports/Stage-XX-<ten-nghiep-vu>.md` và được liên kết trong bảng stage.
4. `Docs/04_OURSPACE_REVIEW_FINDINGS.md` — chỉ mục findings; hồ sơ theo stage ở `Docs/ReviewFindings/Stage-XX-*.md`, log theo ngày ở `Docs/ReviewFindings/History/`.
5. Knowns MCP — quản lý task, trạng thái, quyết định kỹ thuật và ngữ cảnh.
6. Khi bàn giao database, đối chiếu [quy tắc SQL](06_OURSPACE_SQL_RULES.md) và [hướng dẫn khởi tạo](../db/README.md). Ghi rõ mốc `0000_ourspace_baseline`, migration bổ sung, kết quả chạy lại và kiểm thử quyền runtime. Với lịch sử trước mốc này, dùng database local mới và giữ bản cũ riêng.

Trước khi sửa lỗi hoặc bắt đầu lát cắt mới, agent phải đọc chỉ mục Build Report, báo cáo stage đang triển khai/gần nhất chưa đạt, chỉ mục Review Findings, nhật ký review mới nhất và toàn bộ hồ sơ chứa finding `OPEN` hoặc `FIXED_PENDING_REVIEW`. Đối chiếu finding liên quan với code/test và nguồn approved. Nếu stage chưa có báo cáo, tạo file chi tiết theo mã và tên nghiệp vụ rồi liên kết từ chỉ mục.

Không được coi lịch sử chat riêng của một AI là nguồn tiến độ duy nhất.

## Quy tắc luân phiên

- Chỉ một AI được phép chỉnh sửa workspace tại một thời điểm.
- Trước khi tiếp quản, phải xác minh Git status, commit gần nhất, chỉ mục Build Report, báo cáo stage gần nhất có hoạt động và Knowns.
- Không viết lại những chức năng đã hoàn thành và được kiểm chứng.
- Không xóa hoặc ghi đè công việc chưa commit của AI trước.
- Không tự tạo nhánh mới; tuân thủ quy trình phát triển trên master đã được duyệt.
- Không force push hoặc tự sửa lịch sử Git.
- Không tự triển khai production hoặc phát sinh chi phí.
- Không thay đổi nghiệp vụ đã được phê duyệt.

## Checkpoint bắt buộc

Trong khi làm, cập nhật riêng trạng thái từng task trong Knowns và ghi kết quả kiểm tra. Git commit theo mốc tính năng đầu-cuối, thường gom 2–5 task liên quan; không tạo commit riêng cho mỗi task con hoặc mỗi bản ghi báo cáo.

1. Chọn capability, task liên quan, phạm vi file và tiêu chí nghiệm thu.
2. Hoàn thiện cùng luồng từ persistence/service/API tới UI và regression tests khi các phần phụ thuộc nhau.
3. Khi cả mốc đạt quality gate, stage đúng file, commit và push một lần; vẫn tách tính năng độc lập, ranh giới bảo mật khác hoặc diff khó review.
4. Xác minh SHA remote và ghi kết quả trong báo cáo stage của working tree; gom phần báo cáo vào commit tính năng kế tiếp.
5. Nếu stage kết thúc hoặc công việc tạm dừng trước mốc kế tiếp, tạo một commit checkpoint tổng hợp. Cập nhật chỉ mục khi trạng thái chung hoặc bước tiếp theo đổi.
6. Ghi công việc đang dở, file chưa commit, blocker và bước tiếp theo để agent nhận bàn giao khôi phục được.

Không tạo commit chỉ để ghi từng checkpoint hoặc trạng thái một task con. Không viết lại lịch sử commit đã push.

Nếu hết token đột ngột, AI kế tiếp phải kiểm tra code và Git thực tế để khôi phục phần công việc chưa được ghi lại.

## Quy trình nhận bàn giao

Khi Codex hết hạn mức, OpenCode tiếp nhận công việc từ trạng thái đã lưu.

Khi OpenCode hết hạn mức và Codex khả dụng trở lại, Codex phải kiểm tra mọi thay đổi của OpenCode trước khi tiếp tục Goal.

Không được giả định AI trước đã hoàn thành task nếu không có bằng chứng.

Nếu cả hai hết hạn mức, không tiếp tục chạy tác vụ lập trình bằng AI cho đến khi có hạn mức.

## Tiết kiệm token

- Chỉ đọc những tài liệu liên quan đến task hiện tại.
- Không nạp lại toàn bộ BRD khi không cần thiết.
- Giữ task có Acceptance Criteria rõ ràng; gom Git commit theo capability đầu-cuối thay vì theo từng task con.
- Không tạo trùng task hoặc tài liệu trong Knowns.
- Không dành toàn bộ phiên chỉ để lập báo cáo.
- Ưu tiên thực hiện code và kiểm thử.

## Tiếp tục Goal

Không khởi tạo lại STAGE 00.

Không tạo Goal mới chỉ vì chuyển AI.

Tiếp tục theo đúng checkpoint thực tế, tự chuyển sang task hoặc Stage tiếp theo khi đủ điều kiện nghiệm thu.

Duy trì quy trình luân phiên cho đến khi hoàn thành mục tiêu phát triển OurSpace V1.0.
