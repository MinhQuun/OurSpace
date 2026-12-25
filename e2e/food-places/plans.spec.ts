import { randomUUID } from "node:crypto";
import {
  test,
  expect,
  button,
  clickSave,
  confirmSave,
  create,
  write,
} from "./fixture";

test("Place detail creates an Idea, schedules, reschedules and reconciles M05", async ({
  page,
  pair: { db, accounts, hashes, other },
}) => {
  const place = await create(page, "Quán Trăng", "cafe");
  const collection = await write(page, {
    op: "list.create",
    name: "Mùa đông",
    wishlist: true,
  });
  await page.goto("/places?id=" + place);
  await page.getByRole("link", { name: "Lập kế hoạch hẹn" }).click();
  await expect(page.getByRole("heading", { name: "Kế hoạch mới" })).toBeVisible();
  await page.getByLabel("Tên kế hoạch").fill("Hẹn cuối năm");
  await page.getByLabel("Ghi chú").fill("Ngồi cửa sổ");
  await page.getByLabel("Ngân sách dự kiến").fill("250000");
  await page.getByLabel("Danh sách liên quan").selectOption(collection);
  await page
    .getByLabel("Đề xuất người đồng hành tham gia (chưa xác nhận)")
    .check();
  const { id } = await clickSave(page, "Lưu ý tưởng");
  const url = "/places/plans?id=" + id;
  await expect(page).toHaveURL(new RegExp("id=" + id));
  await expect(page.getByText("Ý tưởng · Riêng tư")).toBeVisible();
  await expect(
    page.getByText("Chưa có lịch. Kế hoạch đang ở trạng thái Ý tưởng."),
  ).toBeVisible();
  await expect(page.getByRole("link", { name: /Mùa đông/ })).toBeVisible();
  const noEvents = await db.query(
    "SELECT count(*)::int AS n FROM couple_calendar.events WHERE owner_id=$1",
    [accounts[0]],
  );
  expect(noEvents.rows[0].n).toBe(0);
  expect((await other.request.get("/api/places?view=plans&plan=" + id)).status()).toBe(403);

  await page.getByLabel("Ngày").fill("2027-01-10");
  await page.getByLabel("Giờ", { exact: true }).fill("19:30");
  const scheduled = await clickSave(page, "Đặt lịch");
  expect(scheduled.id).toBe(id);
  await expect(page.getByText("Đã đồng bộ với Lịch M05.")).toBeVisible();
  await expect(page.getByText("10/01/2027 · 19:30")).toBeVisible();
  let events = await db.query(
    "SELECT id,start_local::text,version FROM couple_calendar.events WHERE owner_id=$1",
    [accounts[0]],
  );
  expect(events.rows).toHaveLength(1);
  const eventId = events.rows[0].id as string;
  expect(events.rows[0].start_local).toBe("2027-01-10 19:30:00");
  const links = await db.query(
    "SELECT id,event_id,state FROM couple_calendar.event_source_links WHERE source_resource_id=$1",
    [id],
  );
  expect(links.rows).toHaveLength(1);
  expect(links.rows[0].state).toBe("linked");

  await page.getByLabel("Ngày").fill("2027-01-12");
  await page.getByLabel("Giờ", { exact: true }).fill("18:00");
  await clickSave(page, "Dời lịch");
  await expect(page.getByText("12/01/2027 · 18:00")).toBeVisible();
  events = await db.query(
    "SELECT id,start_local::text FROM couple_calendar.events WHERE owner_id=$1",
    [accounts[0]],
  );
  expect(events.rows).toHaveLength(1);
  expect(events.rows[0].id).toBe(eventId);
  expect(events.rows[0].start_local).toBe("2027-01-12 18:00:00");

  let failOnce = true;
  await page.route("**/api/places*", async (route) => {
    if (
      failOnce &&
      route.request().method() === "POST" &&
      route.request().postDataJSON().op === "plan.schedule"
    ) {
      failOnce = false;
      await route.fulfill({ status: 503, contentType: "application/json", body: "{}" });
      return;
    }
    await route.continue();
  });
  await page.getByLabel("Ngày").fill("2027-01-13");
  await page.getByLabel("Giờ", { exact: true }).fill("20:00");
  await clickSave(page, "Dời lịch", 503);
  await expect(page.locator("main").getByRole("alert")).toContainText(
    "Chưa nhận được xác nhận",
  );
  await clickSave(page, "Dời lịch");
  await expect(page.getByText("13/01/2027 · 20:00")).toBeVisible();
  await page.unroute("**/api/places*");
  events = await db.query(
    "SELECT id,start_local::text FROM couple_calendar.events WHERE owner_id=$1",
    [accounts[0]],
  );
  expect(events.rows).toHaveLength(1);
  expect(events.rows[0].id).toBe(eventId);
  expect(events.rows[0].start_local).toBe("2027-01-13 20:00:00");

  const current = await db.query(
    "SELECT version FROM couple_calendar.events WHERE id=$1",
    [eventId],
  );
  await db.query(
    `SELECT app_internal.edit_calendar_event(
      $1::text,$2::uuid,$3::uuid,$4::bigint,'Hẹn cuối năm'::text,'couple_date'::text,
      'Ngồi cửa sổ'::text,false,'2027-01-14'::date,NULL::date,'Asia/Ho_Chi_Minh'::text,
      '2027-01-14 20:00:00'::timestamp,'2027-01-14 13:00:00+00'::timestamptz,420::smallint,
      NULL::timestamp,NULL::timestamptz,NULL::smallint,'{}'::jsonb)`,
    [hashes[0], randomUUID(), eventId, current.rows[0].version],
  );
  await page.reload();
  await expect(page.getByText("14/01/2027 · 20:00")).toBeVisible();
  await expect(page.getByText("Đang chờ đồng bộ (Pending Sync)")).toBeVisible();
  await clickSave(page, "Xác nhận giờ từ Lịch");
  await expect(page.getByText("Đã đồng bộ lại kế hoạch với Lịch M05.")).toBeVisible();
  await expect(page.getByText("Đã đồng bộ với Lịch M05.")).toBeVisible();
  await expect(page.getByText("14/01/2027 · 20:00")).toBeVisible();

  await other.goto(url);
  await expect(other.locator("main").getByRole("alert")).toBeVisible();
  await confirmSave(page, "Cho phép xem");
  await other.reload();
  await expect(other.getByRole("heading", { name: "Hẹn cuối năm" })).toBeVisible();
  await expect(other.getByText("Người đồng hành · Chỉ xem")).toBeVisible();
  expect(
    await page.evaluate(() => document.documentElement.scrollWidth <= innerWidth),
  ).toBe(true);
});

test("Shared date plan requires explicit consent and keeps private Place hidden", async ({
  page,
  pair: { other },
}) => {
  const place = await create(page, "Vườn Đêm", "nature");
  const privatePlan = await write(page, {
    op: "plan",
    place,
    name: "Kế hoạch riêng",
  });
  await other.goto("/places/plans?id=" + privatePlan);
  await expect(other.locator("main").getByRole("alert")).toBeVisible();
  expect(
    (await other.request.get("/api/places?view=plans&plan=" + privatePlan)).status(),
  ).toBe(403);

  await page.goto("/places/plans?place=" + place);
  await page.getByLabel("Tên kế hoạch").fill("Kế hoạch chung");
  await page.getByLabel("Hiển thị").selectOption("shared");
  await button(page, "Lưu ý tưởng").click();
  await expect(page.locator("main").getByRole("alert")).toContainText(
    "Cần xác nhận rõ việc chia sẻ kế hoạch",
  );
  await page
    .getByLabel("Tôi đồng ý chia sẻ kế hoạch này với người đồng hành")
    .check();
  const { id } = await clickSave(page, "Lưu ý tưởng");
  await expect(page.getByText("Ý tưởng · Đã chia sẻ")).toBeVisible();

  const sharedUrl = "/places/plans?id=" + id;
  await other.goto(sharedUrl);
  await expect(other.getByRole("heading", { name: "Kế hoạch chung" })).toBeVisible();
  await expect(other.getByText("Người đồng hành · Có thể chỉnh sửa")).toBeVisible();
  await expect(other.getByText("Không khả dụng hoặc riêng tư")).toBeVisible();
  await expect(other.getByText("Cần quyền truy cập địa điểm chính")).toBeVisible();

  await page.goto("/places?id=" + place);
  await confirmSave(page, "Cho phép xem");
  await other.reload();
  await expect(other.getByText("Vườn Đêm")).toBeVisible();
  await other.getByLabel("Ghi chú").fill("Mang áo ấm");
  await clickSave(other, "Lưu thông tin kế hoạch");
  await expect(other.getByText("Đã lưu thông tin kế hoạch.")).toBeVisible();
  await page.goto(sharedUrl);
  await expect(
    page.locator("main p").filter({ hasText: /^Mang áo ấm$/ }),
  ).toBeVisible();
  await confirmSave(page, "Thu hồi quyền");
  await expect(page.getByText("Riêng tư", { exact: true })).toBeVisible();
  await other.reload();
  await expect(other.locator("main").getByRole("alert")).toBeVisible();
});
