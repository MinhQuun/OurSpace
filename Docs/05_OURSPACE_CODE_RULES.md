# Our Space — Quy tắc code

## Mục đích

Tài liệu này quy định cách trình bày code, đặt tên thư mục theo nghiệp vụ, viết import ngắn và giữ ranh giới giữa các phân hệ. Áp dụng cho code mới và những file được sửa khi bảo trì. Các quy tắc này không thay đổi nghiệp vụ đã duyệt, BRD, quyền truy cập dữ liệu hay hợp đồng database hiện có.

## 1. Định dạng code khi lưu

- VS Code được cấu hình format-on-save. Chọn extension `esbenp.prettier-vscode` rõ ràng cho TypeScript, TSX, JavaScript, JSX, CSS và SCSS để nhấn `Ctrl+S` sẽ định dạng bằng cùng một formatter. VS Code đề xuất extension này qua `.vscode/extensions.json`.
- Cấu hình định dạng nằm trong `.prettierrc.json` và `.editorconfig`: thụt lề 2 dấu cách, độ rộng dòng ưu tiên 80 ký tự, dấu chấm phẩy, dấu nháy kép và xuống dòng cuối file. Prettier giữ kiểu xuống dòng hiện có (`endOfLine: auto`). `printWidth` là ngưỡng ưu tiên; một số chuỗi, biểu thức và kiểu dữ liệu có thể dài hơn nếu Prettier không thể ngắt chúng an toàn.
- Tách câu lệnh và thuộc tính object thành nhiều dòng khi cách đó giúp dễ đọc. Không dồn cả hàm, điều kiện hoặc nhiều câu lệnh không liên quan lên một dòng chỉ để giảm số dòng. Có thể để biểu thức ngắn hoặc object đơn giản trên một dòng nếu vẫn dễ quét mắt.
- Khi có yêu cầu format toàn bộ source, chạy Prettier trên `src/`; trong thay đổi thông thường chỉ format file thuộc phần việc đang sửa.
- Nếu formatter không có hoặc tạo ra xung đột với code hiện tại, giữ code dễ đọc và ghi rõ giới hạn; không tự áp dụng một phép format hàng loạt chưa được kiểm chứng.

### Quy tắc riêng cho CSS/SCSS

- Áp dụng cho `.css`, `.module.css`, `.scss` và `.module.scss`. Dùng Prettier khi lưu trong VS Code; thụt lề 2 dấu cách theo `.editorconfig`.
- Mỗi selector có block riêng; khi nhóm selector dài, xuống dòng để mỗi selector dễ đọc. Mỗi khai báo CSS đặt trên một dòng, không nén nhiều khai báo vào một dòng.
- Chừa một dòng trống giữa các nhóm rule hoặc `@media` không liên quan; giữ các khai báo liên quan gần nhau. Không bắt buộc sắp xếp thuộc tính theo alphabet hay thêm plugin sắp xếp.
- Đặt CSS Module cạnh feature/component sử dụng nó. Chỉ giữ reset, design tokens và quy tắc thật sự toàn ứng dụng trong `src/app/globals.css`.
- Khi chuyển component sang module sở hữu nghiệp vụ, chuyển CSS Module cùng component và cập nhật import; không đổi class hoặc giao diện chỉ vì đổi vị trí file.

## 2. Đặt tên thư mục theo nghiệp vụ

### Tổ chức script Python

- Khi một script chứa nhiều nhóm nghiệp vụ, chia phần triển khai vào package có tên mô tả trách nhiệm. Giữ script đầu vào ổn định cho các lệnh npm và CI đang sử dụng.
- Với kiểm thử `unittest`, nhóm phương thức theo feature trong các lớp dùng chung, rồi tập hợp vào lớp kiểm thử hiện tại. Giữ tên lớp và phương thức để có thể chọn từng ca như trước.
- Đặt thiết lập và hàm hỗ trợ ở module dùng chung của nhóm. Rà các phương thức trùng tên và thứ tự kế thừa khi di chuyển để giữ hành vi hiện có.
- Chỉ chia khi có ranh giới trách nhiệm rõ. Script ngắn có một nhiệm vụ có thể giữ nguyên.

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

Hiện code đã có các thư mục `photobooks`, `media-library`, `couple-calendar` và `account-platform`. Các thư mục còn lại là quy ước cho lúc triển khai; không tạo thư mục rỗng chỉ để đủ danh sách. Khi bắt đầu một phân hệ, tạo thư mục theo bảng trên và đặt các thư mục con theo domain thật sự cần thiết.

Khi thêm hoặc đổi đối tượng PostgreSQL, áp dụng [quy tắc tổ chức, định dạng và đặt tên SQL](06_OURSPACE_SQL_RULES.md). Mở [hướng dẫn database](../db/README.md) để tìm file tạo bảng chung và nhóm hàm theo nghiệp vụ. SQL dùng 4 dấu cách. Thay đổi sau mốc khởi tạo dùng migration mới.

### Quy tắc đặt tên thư mục con

- Dùng chữ thường và dấu gạch nối cho tên ghép, ví dụ `media-library`, `travel-planner`.
- Chỉ tạo thư mục con khi nó phân biệt được một domain hoặc nhóm trách nhiệm rõ ràng. Ví dụ `media-library/media/` và `media-library/albums/`.
- Áp dụng quy tắc chia feature cho mọi phân hệ và cả `src/server/<business-domain>/`: khi một thư mục có khoảng 10 file trực tiếp trở lên, rà soát xem chúng thuộc các nhóm nghiệp vụ riêng hay không. Đây là ngưỡng rà soát, không phải yêu cầu tự động tách.
- Nếu có các nhóm rõ ràng, tạo thư mục con theo feature như `library`, `editor`, `uploads`, `exports` hoặc `delivery`. Đặt component, CSS Module, kiểu dữ liệu, service và test cạnh nhóm sở hữu chúng; cập nhật tất cả import khi di chuyển.
- Nếu các file cùng phục vụ một trách nhiệm, giữ chúng cùng nhau dù số lượng lớn. Không chia chỉ để đạt số file thấp, không tạo cây thư mục sâu chỉ có một file và không tạo thư mục rỗng.
- Tránh lặp lại tên thư mục cha trong tên con, trừ khi tên con cần thiết khi đọc độc lập.
- Không dùng tên chỉ có số, chữ viết tắt khó hiểu hoặc tên chung chung như `misc`, `common2`, `new-folder`.

### Quy tắc tổ chức kiểm thử E2E

- Áp dụng nguyên tắc chia theo feature cho toàn bộ `e2e/`, không để tất cả spec phẳng ở thư mục gốc. Nhóm theo phân hệ và nghiệp vụ con, ví dụ `account-platform/identity/`, `media-library/albums/`, `photobooks/books/`.
- Khi một nhóm E2E có khoảng 10 spec trực tiếp trở lên, rà soát các nghiệp vụ con để chia tiếp nếu có ranh giới rõ. Đây là ngưỡng xem xét, không phải yêu cầu phải chia; không tạo thư mục rỗng hoặc chia chỉ để giảm số file.
- Tên thư mục phải mô tả phân hệ/feature. Khi thư mục cha đã nêu domain, bỏ tiền tố lặp trong tên spec, ví dụ `media-library/viewer/image-editor.spec.ts` thay cho `media-image-editor-ui.spec.ts`.
- Giữ test helper dùng chung trong `e2e/support/`; đặt fixture riêng của feature trong thư mục feature đó. Cập nhật tất cả test match của Playwright, CI và đường dẫn fixture khi di chuyển.
- Không đổi assertion, dữ liệu nghiệp vụ, project desktop/mobile hay phạm vi suite chỉ vì sắp xếp lại file. Giữ nguyên `testDir` phù hợp và dùng đường dẫn tương đối từ `e2e/` trong `testMatch`.

### Tham khảo cách tổ chức từ QLVB

Project mẫu `D:/MinhQuun/HUIT/Work/QLVB` dùng `FE-EOffice/src/app/core`, `features`, `layout`, `shared` để tách nền tảng, feature, vỏ giao diện và phần tái sử dụng. Bên API .NET, `QLVanBanAPI` tách `Controllers`, `Business`, `Services`, `Model`, `Filters`, `Consumers` và một số nhóm theo nghiệp vụ. Những phần này cho thấy lợi ích của việc đặt code gần feature sở hữu và đặt tên theo trách nhiệm.

OurSpace chỉ tiếp nhận các nguyên tắc áp dụng được; không sao chép cấu trúc .NET hoặc tên thư mục tiếng Việt vào ứng dụng Next.js. Cây thư mục đích:

```text
src/
  app/                         # Next.js page/layout/route entrypoints, giữ nguyên URL
  modules/
    <business-domain>/
      <feature>/                # UI, CSS Module, logic, kiểu và test của feature
  domain/                       # primitive nghiệp vụ dùng chung giữa các module
  server/
    <business-domain>/          # HTTP/runtime adapters nhóm theo module sở hữu
    shared/                     # hạ tầng chỉ dùng chung thật sự
```

- Page và API route trong `src/app` làm entrypoint mỏng, gọi feature/module tương ứng. Không di chuyển hoặc đổi tên route theo cách làm đổi URL Next.js.
- Trong `src/modules/<business-domain>` và `src/server/<business-domain>`, đặt các file gần feature chịu trách nhiệm và áp dụng ngưỡng rà soát cùng quy tắc nhóm ở phần **Quy tắc đặt tên thư mục con**. Không tạo sẵn `components`, `services`, `types` rỗng cho mọi feature.
- UI dùng chung toàn ứng dụng thuộc layout hoặc shared UI phù hợp; code chỉ được nhiều feature trong cùng module dùng thì nằm trong module đó. Không biến `shared` thành nơi chứa code chưa xác định chủ sở hữu.
- Chia sẻ giữa module phải qua primitive/hợp đồng rõ trong `src/domain` hoặc adapter được sở hữu trong `src/server`; tránh gom nghiệp vụ mọi module vào một thư mục `Business`, `Services` hay `Models` toàn cục.
- Giữ `M01`–`M10` làm mã truy vết trong tài liệu và task; tên thư mục source vẫn dùng tiếng Anh theo bảng module ở trên.

### Quy tắc đặt tên route API

- Với thao tác API có đường dẫn cố định, đặt tên thư mục route theo đúng thao tác, ví dụ `src/app/api/auth/login/route.ts` và `src/app/api/backup/backups_create/route.ts`. Không gom nhiều thao tác cố định vào thư mục động chung như `[action]`.
- Đặt HTTP handler dùng chung trong `src/server/<business-domain>/`; route tĩnh trong `src/app/api` chỉ chuyển tiếp request và gắn action tương ứng.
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
import { authRuntime } from "@/server/account-platform/auth-runtime.server";
import { PhotobookService } from "@/modules/photobooks/service.server";
```

## 4. Giữ ranh giới phân hệ

- Đặt nghiệp vụ và thao tác dữ liệu do phân hệ sở hữu trong thư mục của phân hệ đó.
- File `src/app/**/page.tsx` và `route.ts` làm entrypoint mỏng cho Next.js; UI và nghiệp vụ đặt trong feature/module sở hữu. Đặt HTTP handler và runtime adapter dùng chung trong `src/server/<business-domain>/`; chỉ giữ hạ tầng dùng chung thật sự trong `src/server/shared/`.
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

## 7. Quy tắc CI/CD và kiểm chứng

- CI là bằng chứng cuối cùng cho commit được kiểm tra. Sau khi push, đối chiếu workflow run với đúng SHA mới nhất; không dùng run của commit cũ hoặc chỉ rerun workflow cũ để kết luận thay đổi mới đã xanh.
- Chỉ báo CI thành công khi mọi job và bước bắt buộc của đúng commit đều hoàn tất thành công. Kiểm tra các bước bị bỏ qua; không xem lỗi hoặc test chưa chạy là thành công.
- Trước khi push, chạy lệnh gây lỗi và các kiểm tra liên quan tại chỗ nếu môi trường cho phép. Sau khi sửa, chạy lint, typecheck, unit tests và build theo phạm vi workflow; ghi rõ những kiểm tra bị chặn bởi môi trường.
- Giữ runner và phiên bản browser ổn định theo phiên bản đã được kiểm chứng. Khi thay đổi runner, browser hoặc bước cài dependency, xác nhận run mới thực sự dùng cấu hình đó.
- Đặt timeout đủ cho toàn bộ workflow và các bước cài đặt chậm, dựa trên thời gian quan sát được. Khi tăng timeout, nêu rõ bước nào cần thời gian; không dùng timeout lớn để che một bước bị treo.
- Với Playwright, đăng ký `waitForResponse` trước thao tác kích hoạt request. Dùng assertion chờ trạng thái giao diện cuối cùng thay vì đọc ngay sau click, reload hoặc animation.
- So sánh kết quả với nguồn dữ liệu có độ chính xác tương ứng. Ví dụ, input phần trăm có thể làm tròn còn layout trong database giữ số thập phân; không so hai giá trị bằng nhau nếu khác độ chính xác.
- Giữ fixture hợp lệ cho luồng thành công. Chỉ đưa nội dung tràn trang hoặc tài nguyên lỗi vào fixture của bài kiểm tra chuyên về lỗi đó.
- Không che CI đỏ bằng cách bỏ test, thêm skip, retry mù hoặc nới kỳ vọng. Sửa nguyên nhân gốc, giữ regression test cho lỗi đã gặp và chạy lại trên commit mới.
- Không thể bảo đảm mọi lần chạy CI đều thành công vì runner và dịch vụ bên ngoài có thể lỗi tạm thời. Quy tắc này yêu cầu lỗi phải được nhìn thấy, truy đúng commit, sửa hoặc ghi rõ giới hạn; không báo xanh khi chưa có bằng chứng.
