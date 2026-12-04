# Our Space — Quy tắc code

## Mục đích

Tài liệu này quy định cách trình bày code, đặt tên thư mục theo nghiệp vụ, viết import ngắn và giữ ranh giới giữa các phân hệ. Áp dụng cho code mới và những file được sửa khi bảo trì. Các quy tắc này không thay đổi nghiệp vụ đã duyệt, BRD, quyền truy cập dữ liệu hay hợp đồng database hiện có.

## 1. Định dạng code khi lưu

- VS Code được cấu hình format-on-save cho các file có formatter hỗ trợ. Dùng extension Prettier đã cài để format TypeScript, TSX, JavaScript, JSON, CSS và Markdown.
- Cấu hình định dạng nằm trong `.prettierrc.json` và `.editorconfig`: thụt lề 2 dấu cách cho TypeScript/JavaScript, độ rộng dòng ưu tiên 100 ký tự, dấu chấm phẩy, dấu nháy kép và xuống dòng cuối file. Prettier giữ kiểu xuống dòng hiện có (`endOfLine: auto`).
- Tách câu lệnh và thuộc tính object thành nhiều dòng khi cách đó giúp dễ đọc. Không dồn cả hàm, điều kiện hoặc nhiều câu lệnh không liên quan lên một dòng chỉ để giảm số dòng. Có thể để biểu thức ngắn hoặc object đơn giản trên một dòng nếu vẫn dễ quét mắt.
- Chỉ format các file thuộc phần việc đang sửa; không format lại cả thư mục không liên quan trong một thay đổi nhỏ.
- Nếu formatter không có hoặc tạo ra xung đột với code hiện tại, giữ code dễ đọc và ghi rõ giới hạn; không tự áp dụng một phép format hàng loạt chưa được kiểm chứng.

## 2. Đặt tên thư mục theo nghiệp vụ

Các mã `M01`–`M10` là mã truy vết phân hệ trong BRD, yêu cầu, task và database. Mã này hữu ích khi đối chiếu tài liệu nhưng không mô tả trách nhiệm của thư mục source. Tên thư mục phải nói rõ nghiệp vụ để người đọc hiểu được đường dẫn mà không cần tra bảng mã.

| Mã | Phân hệ theo Master Spec | Trách nhiệm chính | Thư mục source quy ước |
| --- | --- | --- | --- |
| M01 | Photobook & Diary | Sách ảnh, nhật ký, trang và nội dung photobook | `src/modules/photobooks/` |
| M02 | Memories & Media Library | Ảnh/media, album, biến thể, upload và export media | `src/modules/media-library/` |
| M03 | Food & Places | Địa điểm, quán ăn và ghi chú địa điểm | `src/modules/food-places/` |
| M04 | Travel & Trip Planner | Chuyến đi, lịch trình và kế hoạch du lịch | `src/modules/travel-planner/` |
| M05 | Couple Calendar | Sự kiện lịch chung của hai người | `src/modules/couple-calendar/` |
| M06 | Bucket List & Goals | Mục tiêu chung và danh sách việc muốn thực hiện | `src/modules/bucket-list/` |
| M07 | Budget & Savings | Chi tiêu, ngân sách và khoản tiết kiệm | `src/modules/budget-savings/` |
| M08 | Special Moments | Khoảnh khắc đặc biệt và nội dung có thời điểm mở | `src/modules/special-moments/` |
| M09 | Couple Interaction | Bình luận, cảm xúc và tương tác trên nội dung được phép | `src/modules/couple-interaction/` |
| M10 | Personalization, Accounts & Settings | Tài khoản, hồ sơ, cài đặt và dịch vụ nền tảng dùng chung | `src/modules/account-platform/` |

Hiện code đã có các thư mục `photobooks`, `media-library` và `account-platform`. Các thư mục còn lại là quy ước cho lúc triển khai; không tạo thư mục rỗng chỉ để đủ danh sách. Khi bắt đầu một phân hệ, tạo thư mục theo bảng trên và đặt các thư mục con theo domain thật sự cần thiết.

Giữ mã `Mxx` trong tài liệu yêu cầu, nhãn task, schema database và tên migration nếu chúng cần truy vết hoặc đã là một phần của hợp đồng hiện hành. Không đổi các mã này chỉ vì đổi tên thư mục source.

### Quy tắc đặt tên thư mục con

- Dùng chữ thường và dấu gạch nối cho tên ghép, ví dụ `media-library`, `travel-planner`.
- Chỉ tạo thư mục con khi nó phân biệt được một domain hoặc nhóm trách nhiệm rõ ràng. Ví dụ `media-library/media/` và `media-library/albums/`.
- Tránh lặp lại tên thư mục cha trong tên con, trừ khi tên con cần thiết khi đọc độc lập.
- Không dùng tên chỉ có số, chữ viết tắt khó hiểu hoặc tên chung chung như `misc`, `common2`, `new-folder`.

### Quy tắc đặt tên route API

- Với thao tác API có đường dẫn cố định, đặt tên thư mục route theo đúng thao tác, ví dụ `src/app/api/auth/login/route.ts` và `src/app/api/backup/backups_create/route.ts`. Không gom nhiều thao tác cố định vào thư mục động chung như `[action]`.
- Đặt phần xử lý dùng chung trong thư mục riêng tư của App Router, ví dụ `src/app/api/auth/_handlers/route.ts`; route tĩnh chỉ chuyển tiếp request và gắn action tương ứng.
- Giữ đoạn động dạng `[param]` khi URL thực sự nhận một giá trị tài nguyên, ví dụ `[mediaId]`, `[bookId]` hoặc `[pageId]`. Tên tham số phải mô tả dữ liệu, không dùng `[id]` chung chung nếu đã biết loại tài nguyên.
- Không đổi URL API công khai chỉ để bỏ cú pháp ngoặc vuông; cấu trúc `src/app` quyết định URL. Hãy giữ nguyên URL và chỉ làm tên thư mục source rõ hơn khi có thể.

## 3. Viết import ngắn, ổn định

- Alias TypeScript `@/*` hiện ánh xạ tới `src/*` trong `tsconfig.json`.
- Khi import qua các thư mục cấp cao hoặc qua ranh giới phân hệ, dùng alias như `@/server/...`, `@/domain/...` và `@/modules/<tên-thư-mục-nghiệp-vụ>/...`.
- Dùng import tương đối cho file cùng thư mục hoặc thư mục gần kề trong cùng phân hệ. Không viết đường dẫn tương đối có từ ba cấp `../` trở lên (`../../../`).
- Không chuyển hoặc làm phẳng thư mục App Router chỉ để rút ngắn import. Thư mục trong `src/app` xác định URL; hãy rút ngắn import bằng `@/`.
- Giữ import tường minh và phân giải được. Không thêm barrel file chỉ để che đường dẫn dài nếu phân hệ chưa có public API rõ ràng.

Ví dụ:

```ts
import { authRuntime } from "@/server/auth-runtime.server";
import { PhotobookService } from "@/modules/photobooks/service.server";
```

## 4. Giữ ranh giới phân hệ

- Đặt nghiệp vụ và thao tác dữ liệu do phân hệ sở hữu trong thư mục của phân hệ đó.
- File `src/app/**/route.ts` nên làm lớp nối mỏng cho Next.js. Đặt HTTP handler và runtime adapter dùng chung trong `src/server/`.
- Một phân hệ không tự ghi trực tiếp dữ liệu do phân hệ khác sở hữu. Hãy gọi service của phân hệ sở hữu dữ liệu hoặc dùng hợp đồng liên phân hệ đã xác định.
- Đặt primitive dùng chung về quyền truy cập trong `src/domain/`; không sao chép logic quyền vào từng route.
- Giữ đúng quy ước App Router của Next.js. Trước khi thay đổi cấu trúc route hoặc API của framework, đọc hướng dẫn của phiên bản Next.js đang cài tại `node_modules/next/dist/docs/`.

## 5. Quy tắc đặt tên và khả năng đọc

- Ưu tiên tên thể hiện nghiệp vụ hoặc hành động, ví dụ `photobook`, `media-library`, `restorePage`; tránh số thứ tự, chữ viết tắt khó hiểu và tên không nói rõ mục đích.
- Đặt tên file mô tả vai trò và nhất quán với code hiện tại. Các hậu tố `.server.ts`, `.test.ts`, `.tsx` và CSS module vẫn được dùng khi phù hợp.
- Tách biểu thức dài thành giá trị trung gian có tên khi việc đó giúp dễ kiểm tra quyền, thay đổi trạng thái hoặc xử lý lỗi.
- Tránh cú pháp rút gọn khó quét mắt nếu một block thông thường diễn đạt nghiệp vụ rõ hơn.

## 6. Phạm vi thay đổi và rà soát

- Khi đổi tên thư mục, cập nhật mọi import source và các bảng hướng dẫn đang dùng. Coi đường dẫn cũ trong báo cáo build/review đã hoàn tất là lịch sử; không viết lại bằng chứng cũ hoặc tài liệu nguồn đã duyệt chỉ để xóa đường dẫn cũ.
- Giữ phạm vi refactor tập trung. Bảo toàn thay đổi chưa commit của người dùng, lịch sử migration, URL API công khai và mã phân hệ đã duyệt.
- Trước khi kết thúc thay đổi cấu trúc, kiểm tra danh sách file thay đổi, tìm tham chiếu tới đường dẫn cũ và chạy các kiểm tra tĩnh phù hợp. Ghi rõ những kiểm tra không chạy.
