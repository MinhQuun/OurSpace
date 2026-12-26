import { expect } from "@playwright/test";
import { test, btn, commit, endpoint, post } from "./fixture";

test("Chuyển Wish thành Goal độc lập, giữ nguồn và Planned có chủ đích", async ({
  page,
  pair,
}) => {
  const wish = await (
    await post(page, { op: "create", kind: "wish", title: "Ngắm cực quang" })
  ).json();
  const wishId = wish.id as string;
  await page.goto("/bucket-list?id=" + wishId);
  await btn(page, "Tạo mục tiêu từ ước muốn").click();
  await expect(
    page.getByRole("heading", { name: "Tạo mục tiêu từ ước muốn" }),
  ).toBeVisible();
  await page.getByLabel("Tên mục tiêu").fill("Săn cực quang");
  await page.getByLabel("Mục tiêu", { exact: true }).fill("12");
  await page.getByLabel("Đơn vị đo").fill("lần");
  await page.getByLabel("Giá trị hiện tại").fill("0");
  await page
    .getByLabel("Chuyển ước muốn sang trạng thái Đã lên kế hoạch")
    .check();
  await page.getByLabel("Kích hoạt ngay sau khi lưu").check();
  const goal = await commit(page, "Lưu");
  await expect(page.getByRole("heading", { name: "Săn cực quang" })).toBeVisible();
  await expect(
    page.getByText(/Đang thực hiện · Định lượng · phiên bản định nghĩa 1/),
  ).toBeVisible();
  await expect(page.getByText("Tiến độ: 0/12 lần")).toBeVisible();
  await expect(
    btn(page, "Ngắm cực quang"),
  ).toBeVisible();
  expect(
    (await pair.other.request.get(endpoint + "?id=" + goal)).status(),
  ).toBe(403);
  expect(
    await (await pair.other.request.get(endpoint)).text(),
  ).not.toContain("Săn cực quang");

  await page.goto("/bucket-list?id=" + wishId);
  await expect(page.getByRole("heading", { name: "Ngắm cực quang" })).toBeVisible();
  await expect(page.getByText("Đã lên kế hoạch", { exact: true })).toBeVisible();

  await btn(page, "Tạo thêm mục tiêu").click();
  await page.getByLabel("Tên mục tiêu").fill("Mục tiêu phụ");
  await page.getByLabel("Vẫn tạo thêm mục tiêu khác").check();
  const second = await commit(page, "Lưu");
  expect(second).not.toBe(goal);
  await expect(page.getByRole("heading", { name: "Mục tiêu phụ" })).toBeVisible();
  await expect(page.getByText(/Bản nháp · Định lượng/)).toBeVisible();
  const [secondGoal] = await (
    await page.request.get(endpoint + "?id=" + second)
  ).json();
  expect(secondGoal.sourceIds).toEqual([wishId]);

  const [freshWish] = await (
    await page.request.get(endpoint + "?id=" + wishId)
  ).json();
  expect(
    (
      await post(page, {
        op: "goal.create",
        title: "Trùng nguồn",
        method: "numeric",
        wish: wishId,
        wishVersion: freshWish.version,
      })
    ).status(),
  ).toBe(409);
  expect(
    (
      await post(page, {
        op: "goal.create",
        title: "Thiếu định nghĩa",
        method: "numeric",
        activate: true,
        plan: true,
        wish: wishId,
        wishVersion: freshWish.version,
      })
    ).status(),
  ).toBe(400);
  const titles = (await (await page.request.get(endpoint)).json()).map(
    (item: { title: string }) => item.title,
  );
  expect(titles.sort()).toEqual(["Mục tiêu phụ", "Ngắm cực quang", "Săn cực quang"]);
  const [unchangedWish] = await (
    await page.request.get(endpoint + "?id=" + wishId)
  ).json();
  expect(unchangedWish.status).toBe("planned");
  expect(unchangedWish.version).toBe(freshWish.version);
  expect(
    await page.evaluate(
      () => document.documentElement.scrollWidth <= window.innerWidth,
    ),
  ).toBe(true);
});

test("Chuyển Wish theo ACL, Goal riêng tư và thu hồi nguồn ẩn provenance", async ({
  page,
  pair,
}) => {
  const b = pair.other;
  const wish = await (
    await post(page, { op: "create", kind: "wish", title: "Đêm sao" })
  ).json();
  const wishId = wish.id as string;
  const [sharedWish] = await (
    await page.request.get(endpoint + "?id=" + wishId)
  ).json();
  expect(
    (
      await post(page, {
        op: "grant",
        id: wishId,
        version: sharedWish.version,
        role: "editor",
        recipient: pair.accounts[1],
        space: pair.space,
      })
    ).status(),
  ).toBe(200);
  await b.goto("/bucket-list?id=" + wishId);
  await expect(b.getByRole("heading", { name: "Đêm sao" })).toBeVisible();
  await btn(b, "Tạo mục tiêu từ ước muốn").click();
  await b.getByLabel("Tên mục tiêu").fill("Mục tiêu của B");
  await b.getByLabel("Mục tiêu", { exact: true }).fill("3");
  await b.getByLabel("Đơn vị đo").fill("lần");
  await b.getByLabel("Giá trị hiện tại").fill("0");
  await b
    .getByLabel("Chuyển ước muốn sang trạng thái Đã lên kế hoạch")
    .check();
  await b.getByLabel("Kích hoạt ngay sau khi lưu").check();
  const goal = await commit(b, "Lưu");
  await expect(
    b.getByRole("heading", { name: "Mục tiêu của B" }),
  ).toBeVisible();
  await expect(btn(b, "Đêm sao")).toBeVisible();

  expect((await page.request.get(endpoint + "?id=" + goal)).status()).toBe(403);
  expect(await (await page.request.get(endpoint)).text()).not.toContain(
    "Mục tiêu của B",
  );
  const [freshWish] = await (
    await page.request.get(endpoint + "?id=" + wishId)
  ).json();
  expect(freshWish.status).toBe("planned");
  expect(
    (
      await post(page, {
        op: "revoke",
        id: wishId,
        version: freshWish.version,
        grant: freshWish.grant.id,
      })
    ).status(),
  ).toBe(200);
  expect(
    (await pair.other.request.get(endpoint + "?id=" + wishId)).status(),
  ).toBe(403);
  const [afterRevoke] = await (
    await b.request.get(endpoint + "?id=" + goal)
  ).json();
  expect(afterRevoke.sourceIds).toEqual([]);
  await b.goto("/bucket-list?id=" + goal);
  await expect(
    b.getByRole("heading", { name: "Mục tiêu của B" }),
  ).toBeVisible();
  await expect(b.getByText("Chưa liên kết ước muốn nào.")).toBeVisible();
  await expect(b.getByText("Đêm sao")).toHaveCount(0);
  const [freshGoal] = await (
    await b.request.get(endpoint + "?id=" + goal)
  ).json();
  expect(
    (
      await post(b, {
        op: "goal.create",
        title: "Trái quyền",
        method: "numeric",
        wish: wishId,
        wishVersion: freshWish.version + 1,
        another: true,
      })
    ).status(),
  ).toBe(403);
  expect((await (await b.request.get(endpoint)).json()).length).toBe(1);
  expect(freshGoal.title).toBe("Mục tiêu của B");
  await page.goto("/bucket-list?id=" + wishId);
  await expect(page.getByRole("heading", { name: "Đêm sao" })).toBeVisible();
  expect(
    await b.evaluate(
      () => document.documentElement.scrollWidth <= window.innerWidth,
    ),
  ).toBe(true);
});
