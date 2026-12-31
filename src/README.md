[OurSpace](../README.md) / Mã nguồn

# Bản đồ mã nguồn OurSpace

Tra theo route đang mở hoặc mã module trong yêu cầu.

[Module](#module-m01m10) · [Các tầng mã nguồn](#ranh-giới-giữa-các-tầng) ·
[Ví dụ tra luồng album](#ví-dụ-tra-luồng-xem-chi-tiết-album-m02)

## Module M01–M10

| Module | Route giao diện | Mã nghiệp vụ và máy chủ | Dữ liệu và test |
| --- | --- | --- | --- |
| **M01** · Sách ảnh và nhật ký | [`/photobooks`](app/photobooks/) · [`/diary`](app/diary/) | [Module](modules/photobooks/) · [Máy chủ](server/photobooks/) | [SQL](../db/modules/photobooks/) · [E2E](../e2e/photobooks/) |
| **M02** · Thư viện ảnh và video | [`/media`](app/media/) | [Module](modules/media-library/) · [Máy chủ](server/media-library/) | [SQL](../db/modules/media_library/) · [E2E](../e2e/media-library/) |
| **M03** · Ăn uống và địa điểm | [`/places`](app/places/) | [Module](modules/food-places/) · [Máy chủ](server/food-places/) | [SQL](../db/modules/food_places/) · [E2E](../e2e/food-places/) |
| **M04** · Du lịch và lịch trình | [`/trips`](app/trips/) | [Module](modules/travel-planner/) · [Máy chủ](server/travel-planner/) | [SQL](../db/modules/travel_planner/) · [E2E](../e2e/travel-planner/) |
| **M05** · Lịch cặp đôi | [`/calendar`](app/calendar/) | [Module](modules/couple-calendar/) · [Máy chủ](server/couple-calendar/) | [SQL](../db/modules/couple_calendar/) · [E2E](../e2e/couple-calendar/) |
| **M06** · Mong muốn và mục tiêu | [`/bucket-list`](app/bucket-list/) | [Module](modules/bucket-list/) · [Máy chủ](server/bucket-list/) | [SQL](../db/modules/bucket_list/) · [E2E](../e2e/bucket-list/) |
| **M07** · Ngân sách và tiết kiệm | [`/budget-savings`](app/budget-savings/) | [Module](modules/budget-savings/) · [Máy chủ](server/budget-savings/) | [SQL](../db/modules/budget_savings/) · [E2E](../e2e/budget-savings/) |
| **M08** · Khoảnh khắc đặc biệt | [`/special-moments`](app/special-moments/) | [Module](modules/special-moments/) · [Máy chủ](server/special-moments/) | [SQL](../db/modules/special_moments/) · [E2E](../e2e/special-moments/) |
| **M09** · Tương tác cặp đôi | [`/interactions`](app/interactions/) | [Module](modules/couple-interaction/) · [Máy chủ](server/couple-interaction/) | [SQL](../db/modules/couple_interaction/) · [E2E](../e2e/couple-interaction/) |
| **M10** · Tài khoản, cá nhân hóa và cài đặt | [`/`](app/page.tsx) · [`/account`](app/account/) | [Module](modules/account-platform/) · [Máy chủ](server/account-platform/) | [SQL](../db/modules/account_platform/) · [E2E](../e2e/account-platform/) |

**Hướng dẫn theo module** · [M01 Cộng tác và khôi phục](modules/photobooks/README.md) ·
[M02 Upload, HEIC và export](modules/media-library/README.md)

## Ranh giới giữa các tầng

- [`app/`](app/) chứa `page.tsx`, layout và [route HTTP](app/api/) theo Next.js
  App Router. Đường dẫn trong thư mục này xác định URL.
- [`modules/`](modules/) chứa UI, CSS Module, kiểu dữ liệu, logic và unit test
  gần tính năng sở hữu chúng.
- [`server/`](server/) chứa handler và adapter chạy trên máy chủ.
  [`server/shared/`](server/shared/) chứa hạ tầng dùng chung như kết nối database và
  transport Storage riêng tư.
- [`domain/`](domain/) chứa các quy tắc dùng chung như quyền truy cập và sở hữu.
  [`types/`](types/) chứa khai báo kiểu bổ sung cho thư viện.

Dùng alias `@/` khi import qua các thư mục cấp cao hoặc ranh giới module. Xem
[quy ước mã nguồn](../Docs/05_OURSPACE_CODE_RULES.md) để tra cách đặt tên, bố trí
file và tách trách nhiệm. Xem [hướng dẫn kiểm thử](../e2e/README.md) khi cần chọn
config Playwright.

## Ví dụ tra luồng xem chi tiết album M02

1. Mở [trang `/media`](app/media/page.tsx) và
   [giao diện album](modules/media-library/features/media/albums/).
2. Theo [`GET /api/media/album?id=…`](app/api/media/album/route.ts) qua
   [runtime](server/account-platform/auth-runtime.server.ts) tới
   [`AlbumService.detail`](modules/media-library/albums/service.server.ts).
3. Xem [`app_internal.read_album_detail`](../db/modules/media_library/functions/album_reads.sql)
   và các bảng thuộc M02 trong [mục lục PostgreSQL](../db/README.md).
4. Đối chiếu hành vi thư viện và quyền truy cập trong
   [spec API media](../e2e/media-library/api/media.spec.ts). Dùng
   [hướng dẫn M02](modules/media-library/README.md) để chọn lệnh kiểm thử phù hợp.
