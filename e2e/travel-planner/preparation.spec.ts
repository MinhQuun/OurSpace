import { test, expect, createTripApi, origin, postTrip } from "./fixture";

const planning = { status: "planning", dateCertainty: "unknown" };
test("Packing A/B, preparation deadline, copy and explicit completion", async ({
  page,
  pair,
}) => {
  const tripId = await createTripApi(page, { title: "Tokyo", ...planning });
  const b = pair.other;
  expect(
    (
      await postTrip(page, {
        op: "trip.grant",
        id: tripId,
        version: 1,
        recipient: pair.accounts[1],
        space: pair.space,
        role: "editor",
        confirmed: true,
      })
    ).status(),
  ).toBe(200);
  const open = async (p: typeof page, id = tripId) => {
    await p.goto("/trips/" + id);
    await p.getByRole("tab", { name: "Chuẩn bị" }).click();
    await expect(p.getByLabel("Tên danh sách")).toBeVisible();
  };
  await open(page);
  await page.getByLabel("Tên danh sách").fill("Vali");
  await page.getByText("Tạo danh sách", { exact: true }).click();
  await page.getByLabel("Tên mục").fill("Nón");
  await page.getByLabel("Phân công").selectOption({ label: "Nam" });
  await page.getByText("Thêm mục", { exact: true }).click();
  await expect(page.getByText(/× 1 · Nam/)).toBeVisible();
  const read = async () =>
    (
      await page.request.get(
        origin + "/api/trips?view=preparation&id=" + tripId,
      )
    ).json();
  const listId = (await read()).lists[0].id;
  await Promise.all(
    Array.from({ length: 9 }, async (_, i) => {
      expect(
        (
          await postTrip(i < 5 ? page : b, {
            op: "item.save",
            tripId,
            listId,
            title: "Đồ " + i,
          })
        ).status(),
      ).toBe(200);
    }),
  );
  await Promise.all([open(page), open(b)]);
  await Promise.all([
    page.getByLabel("Nón", { exact: true }).click(),
    b.getByLabel("Đồ 5", { exact: true }).click(),
  ]);
  await expect
    .poll(
      async () =>
        (await read()).lists[0].items.filter(
          (x: { is_done: boolean }) => x.is_done,
        ).length,
    )
    .toBe(2);
  const items = (await read()).lists[0].items;
  for (const item of items)
    if (!item.is_done)
      expect(
        (
          await postTrip(+item.title.slice(-1) < 5 ? page : b, {
            op: "item.tick",
            listId,
            tripId,
            id: item.id,
            version: 1,
            done: true,
          })
        ).status(),
      ).toBe(200);
  await open(page);
  await expect(page.getByText("Vali · 10/10")).toBeVisible();
  expect(
    (
      await (
        await page.request.get(origin + "/api/trips?view=detail&id=" + tripId)
      ).json()
    ).status,
  ).toBe("planning");
  await page.getByLabel("Tên danh sách").fill("Hồ sơ");
  await page.getByLabel("Loại danh sách").selectOption("preparation");
  await page.getByText("Tạo danh sách", { exact: true }).click();
  const todo = page
    .locator("section")
    .filter({ has: page.getByRole("heading", { name: /Hồ sơ ·/ }) })
    .last();
  await todo.getByLabel("Tên mục").fill("Visa");
  await todo.getByLabel("Hạn chuẩn bị").fill("2020-01-01");
  await todo.getByText("Thêm mục").click();
  await expect(todo.getByText(/Quá hạn/)).toBeVisible();
  await todo.getByText("Sửa mục").click();
  await todo.getByLabel("Tên mục").first().fill("Đổi Visa");
  await todo.getByText("Lưu mục").click();
  await expect(todo.getByLabel("Đổi Visa")).toBeVisible();
  await todo.getByText("Xóa mục").click();
  await todo.getByText("Khôi phục Đổi Visa").click();
  await expect(todo.getByLabel("Đổi Visa")).toBeVisible();
  await open(page, await createTripApi(page, { title: "Kyoto", ...planning }));
  await page.getByText("Sao chép từ chuyến đi").click();
  await page.getByLabel("Danh sách nguồn").selectOption(listId);
  await page.getByLabel("Tên bản sao").fill("Vali mới");
  page.once("dialog", (d) => d.accept());
  await page.getByText("Tạo bản sao", { exact: true }).click();
  await expect(page.getByText("Vali mới · 0/10")).toBeVisible();
});
test("M07 real expense stays private and separate from the trip budget", async ({
  page,
  pair,
}) => {
  const id = await createTripApi(page, { title: "Asia", ...planning });
  expect(
    (
      await postTrip(page, {
        op: "trip.grant",
        id,
        version: 1,
        recipient: pair.accounts[1],
        space: pair.space,
        role: "editor",
        confirmed: true,
      })
    ).status(),
  ).toBe(200);
  for (const p of [page, pair.other]) {
    await p.goto("/trips/" + id);
    await p.getByRole("tab", { name: "Ngân sách" }).click();
    if (p === page) {
      const plan = p.locator("form").filter({ hasText: "Thêm dự toán" });
      await plan.getByLabel("Danh mục").fill("Tàu");
      await plan.getByLabel("Số tiền").fill("45");
      await plan.getByLabel("Tiền tệ").fill("USD");
      await plan.getByRole("button").click();
      await expect(p.getByText(/USD · Dự kiến 45/)).toBeVisible();
      const expense = p
        .locator("form")
        .filter({ hasText: "Ghi khoản đã tự trả" });
      await expense.getByLabel("Tên khoản").fill("Vé bí mật");
      await expense.getByLabel("Ngày chi").fill("2026-10-10");
      await expense.getByLabel("Số tiền").fill("12.25");
      await expense.getByLabel("Tiền tệ").fill("USD");
      p.on("dialog", (d) => d.accept());
      await expense.getByRole("button").click();
      await expect(p.getByText(/Còn lại 32.75/)).toBeVisible();

      // Link same USD expense to an activity -> single-count stays 12.25; add JPY expense -> separate currency totals
      const actRes = await postTrip(p, {
        op: "activity.save",
        tripId: id,
        title: "Ga tàu trung tâm",
      });
      expect(actRes.status()).toBe(200);
      const actId = ((await actRes.json()) as { id: string }).id;
      const prepData = await (
        await p.request.get(`${origin}/api/trips?view=preparation&id=${id}`)
      ).json();
      const usdExpenseId = prepData.budget.actual[0].id as string;
      expect(
        (
          await postTrip(p, {
            op: "expense.link",
            tripId: id,
            source: actId,
            expense: usdExpenseId,
            confirmed: true,
          })
        ).status(),
      ).toBe(200);
      expect(
        (
          await postTrip(p, {
            op: "expense.create",
            tripId: id,
            source: id,
            title: "Suica JPY",
            amount: "1500",
            currency: "JPY",
            date: "2026-10-10",
            payer: "self",
            confirmed: true,
          })
        ).status(),
      ).toBe(200);
      await p.getByRole("button", { name: "Làm mới", exact: true }).click();
      await expect(p.getByText(/USD · Dự kiến 45\.00 · Đã chi 12\.25 · Còn lại 32\.75/)).toBeVisible();
      await expect(p.getByText(/JPY · Dự kiến 0 · Đã chi 1500\.00 · Còn lại -1500\.00/)).toBeVisible();
    } else {
      await expect(p.getByText(/Còn lại 45/)).toBeVisible();
      await expect(p.locator("body")).not.toContainText("Vé bí mật");
      await expect(p.locator("body")).not.toContainText("Suica JPY");
    }
  }
  const usdCard = page.locator("article").filter({ hasText: "Vé bí mật" });
  await expect(usdCard.getByRole("button", { name: "Gỡ liên kết" })).toHaveCount(2);
  await usdCard.getByRole("button", { name: "Gỡ liên kết" }).first().click();
  await expect(usdCard.getByRole("button", { name: "Gỡ liên kết" })).toHaveCount(1);
  await expect(page.getByText(/Còn lại 32\.75/)).toBeVisible();
  await usdCard.getByRole("button", { name: "Gỡ liên kết" }).first().click();
  await expect(page.getByText(/Còn lại 45/)).toBeVisible();
  await page.getByLabel("Khoản chi đã có").selectOption({ label: "Vé bí mật · 12.25 USD" });
  await page.getByRole("button", { name: "Liên kết khoản chi" }).click();
  await expect(page.getByText(/Còn lại 32\.75/)).toBeVisible();
});
