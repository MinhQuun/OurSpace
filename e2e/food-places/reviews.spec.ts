import {
  test,
  expect,
  create,
  write,
  clickSave,
  confirmSave,
  button,
} from "./fixture";

test("Reviews have independent authors and visible-only averages", async ({
  page,
  pair: { other },
}) => {
  const place = await create(page, "Bảo tàng", "culture");
  const info = await (await page.request.get("/api/places?id=" + place)).json();
  await write(page, {
    op: "grant",
    id: place,
    version: 1,
    role: "viewer",
    confirmed: true,
    space: info.partner.space,
    recipient: info.partner.recipient,
  });
  const visit = await write(page, {
    op: "visit",
    place,
    date: "2026-12-01",
    visibility: "shared",
    role: "viewer",
    confirmed: true,
    proposePartner: true,
  });
  const url = "/places/visits?id=" + visit;
  await page.goto(url);
  await button(page, "Thêm đánh giá").click();
  await page.getByLabel("Điểm tổng thể").fill("4.5");
  await page.getByLabel("Nhận xét").fill("Góc nhìn A");
  await clickSave(page, "Lưu đánh giá");
  await expect(
    page.getByText("Trung bình 4.50/5 · 1 đánh giá · 1 lần ghé"),
  ).toBeVisible();
  await other.goto(url);
  await expect(other.getByText("Góc nhìn A")).toHaveCount(0);
  await button(other, "Thêm đánh giá").click();
  await other.getByLabel("Điểm tổng thể").fill("4");
  await other.getByLabel("Nhận xét").fill("Góc nhìn B");
  await clickSave(other, "Lưu đánh giá");
  await expect(other.getByText("Góc nhìn B")).toBeVisible();
  await confirmSave(page, "Cho phép xem");
  await confirmSave(other, "Cho phép xem");
  await page.reload();
  await expect(
    page.getByText("Trung bình 4.25/5 · 2 đánh giá · 1 lần ghé"),
  ).toBeVisible();
  await expect(page.getByText("Góc nhìn B")).toBeVisible();
  await expect(button(page, "Sửa đánh giá")).toBeVisible();
  await confirmSave(other, "Thu hồi quyền");
  await page.reload();
  await expect(page.getByText("Góc nhìn B")).toHaveCount(0);
  await expect(
    page.getByText("Trung bình 4.50/5 · 1 đánh giá · 1 lần ghé"),
  ).toBeVisible();
  await button(page, "Sửa đánh giá").click();
  await page.getByLabel("Điểm tổng thể").fill("5");
  await clickSave(page, "Lưu đánh giá");
  await page.getByText("Lịch sử sửa của tôi").click();
  await expect(
    page.getByText("Phiên bản 2 · 4.5/5 · Góc nhìn A"),
  ).toBeVisible();
});
