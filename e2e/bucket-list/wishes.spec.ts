import { expect } from "@playwright/test";
import { test, btn, commit, endpoint, post } from "./fixture";

test("Wish riêng tư, chỉnh sửa, phân quyền và thu hồi trong phiên khác", async ({
  page,
  pair,
}) => {
  const b = pair.other;
  await page.goto("/bucket-list");
  await btn(page, "+ Thêm ước muốn").click();
  const title = page.getByLabel("Tên ước muốn");
  await title.fill("  ");
  await title.press("Enter");
  await expect(page.getByText("Cần nhập tên.")).toBeVisible();
  await title.fill("Cực quang");
  const id = await commit(page, "Lưu");
  await expect(page.getByText(/Riêng tư · Chủ sở hữu/)).toBeVisible();
  await expect(page.getByText("Muốn thực hiện", { exact: true })).toBeVisible();
  const url = "/bucket-list?id=" + id;
  await b.goto(url);
  await expect(b.getByText(/Quyền truy cập đã thay đổi/)).toBeVisible();
  await expect(b.getByText("Cực quang")).toHaveCount(0);
  await btn(page, "Chỉnh sửa").click();
  await page.getByLabel("Danh mục").fill("Khám phá");
  await page.getByLabel("Thẻ,").fill("đêm, tuyết");
  await page.getByLabel("Trạng thái ước muốn").selectOption("fulfilled");
  await commit(page, "Lưu");
  await expect(page.getByText("Đã thực hiện", { exact: true })).toBeVisible();
  await page.getByLabel("Quyền của Nam").selectOption("editor");
  await commit(page, "Chia sẻ với Nam");
  await b.goto(url);
  await btn(b, "Chỉnh sửa").click();
  await b.getByLabel("Tên ước muốn").fill("Đêm Bắc Âu");
  await commit(b, "Lưu");
  await page.reload();
  await expect(page.getByRole("heading", { name: "Đêm Bắc Âu" })).toBeVisible();
  await btn(b, "Chỉnh sửa").click();
  await b.getByLabel("Tên ước muốn").fill("Bản chưa lưu");
  await commit(page, "Thu hồi quyền");
  await btn(b, "Lưu").click();
  await expect(b.getByText(/Chưa xác nhận lưu.*Quyền truy cập/)).toBeVisible();
  await expect(b.getByLabel("Tên ước muốn")).toHaveValue("Bản chưa lưu");
  await commit(page, "Lưu trữ");
  await btn(page, "← Danh sách").click();
  await btn(page, "Lưu trữ").click();
  await page.getByLabel("Tìm kiếm").fill("tuyết khám phá");
  await page.getByRole("button", { name: /Đêm Bắc Âu/ }).click();
  await commit(page, "Bỏ lưu trữ");
  expect(await (await b.request.get(endpoint)).json()).toEqual([]);
  expect(
    await page.evaluate(
      () => document.documentElement.scrollWidth <= window.innerWidth,
    ),
  ).toBe(true);
});

test("Viewer và phiên ngắt kết nối không ghi được, lỗi mạng không báo đã lưu", async ({
  page,
  pair,
}) => {
  await page.goto("/bucket-list");
  await btn(page, "+ Thêm ước muốn").click();
  await page.getByLabel("Tên ước muốn").fill("Chèo thuyền");
  await page.route(endpoint, (route) => route.abort(), { times: 1 });
  await btn(page, "Lưu").click();
  await expect(page.getByText(/Chưa xác nhận lưu/)).toBeVisible();
  await expect(page.getByRole("status")).not.toHaveText("Đã lưu");
  const id = await commit(page, "Lưu");
  await commit(page, "Chia sẻ với Nam");
  const url = endpoint + "?id=" + id;
  const [wish] = await (await pair.other.request.get(url)).json();
  expect(wish.role).toBe("viewer");
  const edit = { op: "edit", id, version: wish.version, title: "Sai" };
  expect((await post(pair.other, edit)).status()).toBe(403);
  await commit(page, "Thu hồi quyền");
  await page.getByLabel("Quyền của Nam").selectOption("editor");
  await commit(page, "Chia sẻ với Nam");
  const [fresh] = await (await pair.other.request.get(url)).json();
  await pair.db.query("BEGIN");
  await pair.db.query(
    "INSERT INTO account_platform.space_disconnects(space_id,initiated_by) VALUES ($1,$2)",
    [pair.space, pair.accounts[0]],
  );
  for (const state of ["disconnecting", "frozen"])
    await pair.db.query(
      "UPDATE account_platform.couple_spaces SET state=$1 WHERE id=$2",
      [state, pair.space],
    );
  await pair.db.query("COMMIT");
  for (const client of [page, pair.other])
    expect(
      (await post(client, { ...edit, version: fresh.version })).status(),
    ).toBe(403);
});
