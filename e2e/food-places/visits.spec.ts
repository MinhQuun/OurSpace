import {
  test,
  expect,
  create,
  clickSave,
  confirmSave,
  button,
} from "./fixture";

test("Visits remain independent and participants confirm for themselves", async ({
  page,
  pair: { other },
}) => {
  const place = await create(page, "Công viên");
  await page.goto("/places?id=" + place);
  await confirmSave(page, "Cho phép xem");
  await page.getByRole("link", { name: "Ghi lần ghé" }).click();
  await page.getByLabel("Ngày thực tế").fill("2026-12-01");
  await page.getByLabel("Ghi chú").fill("Buổi sáng");
  await page.getByLabel("Đề xuất người đồng hành tham gia").check();
  const { id } = await clickSave(page, "Lưu lần ghé");
  await expect(page.getByText("Buổi sáng")).toBeVisible();
  const url = "/places/visits?id=" + id;
  await other.goto(url);
  await expect(other.locator("main").getByRole("alert")).toBeVisible();
  await confirmSave(page, "Cho phép xem");
  await other.reload();
  await expect(other.getByText("Được đề xuất")).toBeVisible();
  await clickSave(other, "Xác nhận tham gia");
  await expect(other.getByText("Được đề xuất")).toHaveCount(0);
  await page.goto("/places/visits?place=" + place);
  await page.getByLabel("Ngày thực tế").fill("2026-12-01");
  await expect(
    page.getByText("Có lần ghé cùng ngày.", { exact: false }),
  ).toBeVisible();
  await page.getByLabel("Ghi chú").fill("Buổi tối");
  await clickSave(page, "Lưu lần ghé");
  await expect(page.getByText("Buổi tối")).toBeVisible();
  await page.goto(url);
  await button(page, "Sửa lần ghé").click();
  await page.getByLabel("Ghi chú").fill("Buổi sáng đã sửa");
  await clickSave(page, "Lưu lần ghé");
  await expect(page.getByText("Buổi sáng đã sửa")).toBeVisible();
  await confirmSave(page, "Xóa lần ghé");
  await other.reload();
  await expect(other.locator("main").getByRole("alert")).toBeVisible();
  await page.goto("/places?id=" + place);
  await expect(page.getByRole("heading", { name: "Công viên" })).toBeVisible();
});
