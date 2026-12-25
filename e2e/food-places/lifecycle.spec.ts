import {
  test,
  expect,
  button,
  clickSave,
  confirmSave,
  create,
  write,
} from "./fixture";

async function scheduleThroughUi(
  page: import("@playwright/test").Page,
  day: string,
) {
  await page.getByLabel("Ngày").fill(day);
  await page.getByLabel("Giờ", { exact: true }).fill("19:00");
  await clickSave(page, "Đặt lịch");
}

test("Plan lifecycle postpones, completes and keeps Visit separate", async ({
  page,
  pair: { db, accounts },
}) => {
  const place = await create(page, "Quán Lifecycle", "cafe");
  await page.goto("/places?id=" + place);
  await page.getByRole("link", { name: "Lập kế hoạch hẹn" }).click();
  await page.getByLabel("Tên kế hoạch").fill("Hẹn mùa hè");
  await page.getByLabel("Ghi chú").fill("Mang hoa");
  const { id } = await clickSave(page, "Lưu ý tưởng");
  await expect(page.getByText("Ý tưởng · Riêng tư")).toBeVisible();

  await button(page, "Hoãn kế hoạch").click();
  await expect(page.getByText("Đã hoãn · Riêng tư")).toBeVisible();
  await expect(page.getByText(/Thông tin địa điểm, ghi chú/)).toBeVisible();
  await expect(
    page.locator("main p").filter({ hasText: /^Mang hoa$/ }),
  ).toBeVisible();

  await scheduleThroughUi(page, "2027-07-01");
  await expect(page.getByText("Đã lên lịch · Riêng tư")).toBeVisible();
  const events = await db.query(
    "SELECT id,status FROM couple_calendar.events WHERE owner_id=$1",
    [accounts[0]],
  );
  expect(events.rows).toHaveLength(1);
  const eventId = events.rows[0].id as string;

  await button(page, "Hoãn kế hoạch").click();
  await expect(page.getByText("Đã hoãn · Riêng tư")).toBeVisible();
  await expect(page.getByText(/Lịch M05 hiện có vẫn được giữ/)).toBeVisible();
  await page.getByLabel("Ngày").fill("2027-07-03");
  await page.getByLabel("Giờ", { exact: true }).fill("18:30");
  await clickSave(page, "Dời lịch");
  await expect(page.getByText("Đã lên lịch · Riêng tư")).toBeVisible();
  await expect(page.getByText("03/07/2027 · 18:30")).toBeVisible();
  const moved = await db.query(
    "SELECT id,start_local::text FROM couple_calendar.events WHERE owner_id=$1",
    [accounts[0]],
  );
  expect(moved.rows).toHaveLength(1);
  expect(moved.rows[0].id).toBe(eventId);
  expect(moved.rows[0].start_local).toBe("2027-07-03 18:30:00");

  await confirmSave(page, "Đánh dấu hoàn thành");
  await expect(page.getByText("Hoàn thành · Riêng tư")).toBeVisible();
  await expect(
    page.getByText(/Không có Visit nào được tạo tự động/),
  ).toBeVisible();
  await expect(
    page.getByRole("link", { name: "Thêm Visit riêng" }),
  ).toBeVisible();
  await expect(button(page, "Xác nhận hủy kế hoạch")).toHaveCount(0);
  const completed = await db.query(
    "SELECT status FROM couple_calendar.events WHERE id=$1",
    [eventId],
  );
  expect(completed.rows[0].status).toBe("confirmed");
  const planRow = await db.query(
    "SELECT status FROM food_places.date_plans WHERE id=$1",
    [id],
  );
  expect(planRow.rows[0].status).toBe("completed");
  const placeDetail = await page.request.get("/api/places?id=" + place);
  expect(placeDetail.status()).toBe(200);
  expect(
    await page.evaluate(
      () => document.documentElement.scrollWidth <= innerWidth,
    ),
  ).toBe(true);
});

test("DEC-05 cancel choices keep or cancel Event explicitly", async ({
  page,
  pair: { db, accounts },
}) => {
  const place = await create(page, "Nhà DEC05", "nature");

  const keep = await write(page, {
    op: "plan",
    place,
    name: "Giữ Event",
  });
  await page.goto("/places/plans?id=" + keep);
  await scheduleThroughUi(page, "2027-07-10");
  await expect(page.getByText("Đã lên lịch · Riêng tư")).toBeVisible();
  const keepEvent = await db.query(
    "SELECT e.id FROM couple_calendar.events e JOIN couple_calendar.event_source_links l ON l.event_id=e.id WHERE l.source_resource_id=$1 AND l.state='linked'",
    [keep],
  );
  const keepEventId = keepEvent.rows[0].id as string;
  await expect(
    page.getByRole("radio", {
      name: "Hủy kế hoạch, giữ Lịch M05 (khuyên dùng)",
    }),
  ).toBeChecked();
  await expect(button(page, "Xác nhận hủy kế hoạch")).toBeDisabled();
  await page.getByLabel("Tôi xác nhận hủy theo lựa chọn trên").check();
  await clickSave(page, "Xác nhận hủy kế hoạch");
  await expect(page.getByText("Đã hủy · Riêng tư")).toBeVisible();
  await expect(page.getByText(/Lịch M05 vẫn còn trên Calendar/)).toBeVisible();
  await expect(button(page, "Xác nhận hủy kế hoạch")).toHaveCount(0);
  const keptEvent = await db.query(
    "SELECT e.status,l.state FROM couple_calendar.events e JOIN couple_calendar.event_source_links l ON l.event_id=e.id WHERE e.id=$1",
    [keepEventId],
  );
  expect(keptEvent.rows[0].status).toBe("confirmed");
  expect(keptEvent.rows[0].state).toBe("unlinked");
  expect((await page.request.get("/api/places?id=" + place)).status()).toBe(
    200,
  );

  const both = await write(page, {
    op: "plan",
    place,
    name: "Hủy cả hai",
  });
  await page.goto("/places/plans?id=" + both);
  await scheduleThroughUi(page, "2027-07-11");
  await expect(page.getByText("Đã lên lịch · Riêng tư")).toBeVisible();
  const bothEvent = await db.query(
    "SELECT e.id FROM couple_calendar.events e JOIN couple_calendar.event_source_links l ON l.event_id=e.id WHERE l.source_resource_id=$1 AND l.state='linked'",
    [both],
  );
  const bothEventId = bothEvent.rows[0].id as string;
  await page
    .getByRole("radio", {
      name: "Hủy kế hoạch và yêu cầu hủy Lịch M05",
    })
    .check();
  await page.getByLabel("Tôi xác nhận hủy theo lựa chọn trên").check();
  await clickSave(page, "Xác nhận hủy kế hoạch");
  await expect(page.getByText("Đã hủy · Riêng tư")).toBeVisible();
  await expect(
    page.getByText("Đã hủy kế hoạch và hủy Lịch M05 liên kết."),
  ).toBeVisible();
  const cancelledBoth = await db.query(
    "SELECT e.status,l.state FROM couple_calendar.events e JOIN couple_calendar.event_source_links l ON l.event_id=e.id WHERE e.id=$1",
    [bothEventId],
  );
  expect(cancelledBoth.rows[0].status).toBe("cancelled");
  expect(cancelledBoth.rows[0].state).toBe("unlinked");

  const eventOnly = await write(page, {
    op: "plan",
    place,
    name: "Chỉ hủy Event",
  });
  await page.goto("/places/plans?id=" + eventOnly);
  await scheduleThroughUi(page, "2027-07-12");
  await expect(page.getByText("Đã lên lịch · Riêng tư")).toBeVisible();
  const eventOnlyRow = await db.query(
    "SELECT e.id FROM couple_calendar.events e JOIN couple_calendar.event_source_links l ON l.event_id=e.id WHERE l.source_resource_id=$1 AND l.state='linked'",
    [eventOnly],
  );
  const eventOnlyId = eventOnlyRow.rows[0].id as string;
  await page
    .getByRole("radio", { name: "Giữ kế hoạch, chỉ hủy Lịch M05" })
    .check();
  await page.getByLabel("Tôi xác nhận hủy theo lựa chọn trên").check();
  await clickSave(page, "Xác nhận hủy kế hoạch");
  await expect(page.getByText("Đã lên lịch · Riêng tư")).toBeVisible();
  await expect(
    page.getByText(
      "Đã hủy Lịch M05 và gỡ liên kết. Kế hoạch vẫn được giữ nguyên.",
    ),
  ).toBeVisible();
  const eventOnlyResult = await db.query(
    "SELECT e.status,l.state FROM couple_calendar.events e JOIN couple_calendar.event_source_links l ON l.event_id=e.id WHERE e.id=$1",
    [eventOnlyId],
  );
  expect(eventOnlyResult.rows[0].status).toBe("cancelled");
  expect(eventOnlyResult.rows[0].state).toBe("unlinked");

  await page.getByLabel("Ngày").fill("2027-07-13");
  await page.getByLabel("Giờ", { exact: true }).fill("20:00");
  await clickSave(page, "Đặt lịch");
  await expect(page.getByText("13/07/2027 · 20:00")).toBeVisible();
  const replacement = await db.query(
    "SELECT count(*)::int AS n, min(e.id::text) AS id FROM couple_calendar.events e JOIN couple_calendar.event_source_links l ON l.event_id=e.id WHERE e.owner_id=$1 AND l.source_resource_id=$2 AND l.state='linked'",
    [accounts[0], eventOnly],
  );
  expect(replacement.rows[0].n).toBe(1);
  expect(replacement.rows[0].id).not.toBe(eventOnlyId);
});

test("Unavailable private Event is never exposed or changed by source cancel", async ({
  page,
  pair: { db, accounts, other },
}) => {
  const place = await create(page, "Vườn CHUNG", "nature");
  const shared = await write(page, {
    op: "plan",
    place,
    name: "Kế hoạch chung lifecycle",
    visibility: "shared",
    role: "editor",
    confirmed: true,
  });
  await page.goto("/places?id=" + place);
  await confirmSave(page, "Cho phép xem");

  await other.goto("/places/plans?id=" + shared);
  await expect(
    other.getByRole("heading", { name: "Kế hoạch chung lifecycle" }),
  ).toBeVisible();
  await scheduleThroughUi(other, "2027-08-01");
  await expect(
    other.getByText("Đã lên lịch · Người đồng hành · Có thể chỉnh sửa"),
  ).toBeVisible();
  const privateEvent = await db.query(
    "SELECT e.id,e.status,e.version FROM couple_calendar.events e JOIN couple_calendar.event_source_links l ON l.event_id=e.id WHERE e.owner_id=$1 AND l.source_resource_id=$2 AND l.state='linked'",
    [accounts[1], shared],
  );
  expect(privateEvent.rows).toHaveLength(1);
  const eventId = privateEvent.rows[0].id as string;
  const eventVersion = privateEvent.rows[0].version as number;

  await page.goto("/places/plans?id=" + shared);
  await expect(
    page.getByText("Lịch M05 liên kết không khả dụng với tài khoản này"),
  ).toBeVisible();
  await expect(
    page.getByRole("radio", {
      name: "Hủy kế hoạch, giữ Lịch M05 (khuyên dùng)",
    }),
  ).toHaveCount(0);
  await expect(
    page.getByText(
      /Chỉ có thể hủy kế hoạch và đánh dấu liên kết không khả dụng/,
    ),
  ).toBeVisible();
  await page.getByLabel("Tôi xác nhận hủy theo lựa chọn trên").check();
  await clickSave(page, "Xác nhận hủy kế hoạch");
  await expect(page.getByText("Đã hủy · Đã chia sẻ")).toBeVisible();
  await expect(
    page.getByText(
      /Lịch M05 không khả dụng với tài khoản này; liên kết đã được đánh dấu không khả dụng/,
    ),
  ).toBeVisible();
  const retained = await db.query(
    "SELECT e.status,e.version,l.state FROM couple_calendar.events e JOIN couple_calendar.event_source_links l ON l.event_id=e.id WHERE e.id=$1",
    [eventId],
  );
  expect(retained.rows[0].status).toBe("confirmed");
  expect(Number(retained.rows[0].version)).toBe(Number(eventVersion));
  expect(retained.rows[0].state).toBe("unavailable");
  expect(
    await page.evaluate(
      () => document.documentElement.scrollWidth <= innerWidth,
    ),
  ).toBe(true);
});
