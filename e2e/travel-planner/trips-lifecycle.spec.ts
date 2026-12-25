import { test, expect, origin } from "./fixture";

test("Dream trip stays private, persists across reload, shares by role and reschedules with preview", async ({
  page,
  pair,
}) => {
  await page.goto("/trips");
  await page.getByRole("button", { name: "Tạo chuyến đi", exact: true }).click();
  await page.getByLabel("Tên chuyến đi *").fill("Đà Lạt mơ ước");
  await page.getByLabel("Điểm đến (phân tách bằng dấu phẩy, tùy chọn)").fill("Đà Lạt");

  const createResp = page.waitForResponse(
    (r) => r.request().method() === "POST" && r.url().includes("/api/trips"),
  );
  await page.getByRole("button", { name: "Lưu chuyến đi", exact: true }).click();
  const created = await createResp;
  expect(created.status()).toBe(200);
  const tripId = ((await created.json()) as { id: string }).id;

  await page.waitForURL(`**/trips/${tripId}`);
  await expect(page.getByRole("heading", { name: "Đà Lạt mơ ước" })).toBeVisible();
  await expect(page.getByText("Riêng tư")).toBeVisible();
  await expect(page.getByText("Chưa chốt ngày").first()).toBeVisible();

  // Reload keeps persisted data
  await page.reload();
  await expect(page.getByRole("heading", { name: "Đà Lạt mơ ước" })).toBeVisible();

  // Partner cannot access private trip URL or API
  await pair.other.goto(`/trips/${tripId}`);
  await expect(pair.other.getByRole("alert")).toBeVisible();
  const deniedApi = await pair.other.request.get(
    `${origin}/api/trips?view=detail&id=${tripId}`,
  );
  expect(deniedApi.status()).toBe(403);

  // Reschedule flow converts to confirmed dates with impact preview
  await page.getByRole("button", { name: "Dời ngày chuyến đi", exact: true }).click();
  await page.getByLabel("Ngày bắt đầu mới").fill("2027-05-01");
  await page.getByLabel("Ngày kết thúc mới").fill("2027-05-03");
  await page.getByRole("button", { name: "Xem trước tác động", exact: true }).click();
  await expect(page.getByText("Tóm tắt tác động")).toBeVisible();
  await page
    .getByLabel(
      "Tôi hiểu thay đổi này không tự dời vé/phòng với nhà cung cấp bên ngoài",
    )
    .check();
  const reschedResp = page.waitForResponse(
    (r) => r.request().method() === "POST" && r.url().includes("/api/trips"),
  );
  await page.getByRole("button", { name: "Xác nhận dời ngày", exact: true }).click();
  expect((await reschedResp).status()).toBe(200);
  await expect(page.getByText("2027-05-01 → 2027-05-03")).toBeVisible();

  // Share as commenter -> partner reads but cannot edit
  await page.getByRole("tab", { name: "Quyền & lịch sử" }).click();
  await page.getByLabel("Vai trò").selectOption("commenter");
  await page
    .getByLabel("Tôi xác nhận cấp quyền Người bình luận cho chuyến đi này")
    .check();
  const grantResp = page.waitForResponse(
    (r) => r.request().method() === "POST" && r.url().includes("/api/trips"),
  );
  await page.getByRole("button", { name: "Cấp quyền chia sẻ", exact: true }).click();
  expect((await grantResp).status()).toBe(200);

  await pair.other.goto(`/trips/${tripId}`);
  await expect(pair.other.getByRole("heading", { name: "Đà Lạt mơ ước" })).toBeVisible();
  await expect(pair.other.getByRole("button", { name: "Sửa thông tin" })).toHaveCount(0);
});
