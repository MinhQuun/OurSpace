import {
  test,
  expect,
  create,
  clickSave,
  confirmSave,
  button,
} from "./fixture";

test("Wishlist respects both grants, entry order and private recovery", async ({
  page,
  pair: { other },
}) => {
  const place = await create(page);
  await create(other, "Vườn hoa");
  await page.goto("/places?id=" + place);
  await page.getByText("Thêm vào Wishlist hoặc bộ sưu tập").click();
  await page.getByLabel("Tên danh sách").fill("Cuối tuần");
  const { id } = await clickSave(page, "Tạo danh sách riêng");
  const url = "/places/collections?id=" + id;
  await expect(
    page.getByText("Chưa có địa điểm nào hiển thị trong danh sách này."),
  ).toBeVisible();
  await expect(button(page, "Thêm mục đã chọn")).toBeVisible();
  await clickSave(page, "Thêm Hồ sen");
  await expect(button(page, "Gỡ Hồ sen khỏi danh sách")).toBeVisible();
  await other.goto(url);
  await expect(other.locator("main").getByRole("alert")).toBeVisible();
  await confirmSave(page, "Cho phép xem");
  await other.reload();
  await expect(other.getByRole("heading", { name: "Cuối tuần" })).toBeVisible();
  await expect(other.getByText("Hồ sen")).toHaveCount(0);
  await expect(button(other, "Thêm mục đã chọn")).toHaveCount(0);
  await confirmSave(page, "Thu hồi quyền");
  await confirmSave(page, "Cho phép chỉnh sửa");
  await page.goto("/places?id=" + place);
  await confirmSave(page, "Cho phép xem");
  await other.reload();
  await other.getByLabel("Vườn hoa").check();
  await clickSave(other, "Thêm mục đã chọn");
  await clickSave(other, "Đưa Vườn hoa lên");
  await expect(button(other, "Đưa Hồ sen lên")).toBeVisible();
  const entry = other
    .locator("article")
    .filter({ has: other.getByRole("link", { name: "Hồ sen" }) });
  await entry.getByText("Ghi chú và ưu tiên").click();
  await entry.locator("textarea").fill("Ngắm sen");
  await entry.locator("select").selectOption("2");
  await clickSave(other, "Lưu ghi chú");
  const note = (target: typeof page) =>
    target.locator("article p").filter({ hasText: /^Ngắm sen$/ });
  await expect(note(other).first()).toBeVisible();
  await page.goto(url);
  await expect(note(page)).toBeVisible();
  await confirmSave(page, "Xóa danh sách");
  await confirmSave(page, "Khôi phục Cuối tuần");
  await expect(note(page)).toBeVisible();
  await other.reload();
  await expect(other.locator("main").getByRole("alert")).toBeVisible();
  await clickSave(page, "Gỡ Hồ sen khỏi danh sách");
  await expect(page.getByRole("checkbox", { name: "Hồ sen" })).toBeEnabled();
  await page.goto("/places?id=" + place);
  await expect(button(page, "Thu hồi quyền")).toBeVisible();
});
