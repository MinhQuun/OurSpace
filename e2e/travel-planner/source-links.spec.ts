import { randomUUID } from "node:crypto";
import {
  test,
  expect,
  createTripApi,
  createPlaceApi,
  postTrip,
  origin,
} from "./fixture";

test("Trip dates, booking, partial calendar conflict and retry keep the original IDs", async ({
  page,
  pair,
}) => {
  const tripId = await createTripApi(page, {
    title: "Rail",
    status: "planning",
    dateCertainty: "confirmed",
    startDate: "2027-04-01",
    endDate: "2027-04-02",
    timeZone: "Asia/Tokyo",
  });
  const read = async (view: string) =>
    (
      await page.request.get(
        origin + "/api/trips?view=" + view + "&id=" + tripId,
      )
    ).json();
  const dayId = (await read("detail")).days[0].id;
  const ids: string[] = [];
  for (const [i, title] of ["Kyoto", "Osaka"].entries()) {
    const created = await postTrip(page, {
      op: "activity.save",
      tripId,
      dayId,
      title,
      timing: {
        kind: "timed",
        timeZone: "Asia/Tokyo",
        startLocal: "2027-04-01T1" + i + ":00",
      },
    });
    expect(created.status()).toBe(200);
    ids.push((await created.json()).id);
  }
  expect(
    (
      await postTrip(page, {
        op: "service.save",
        tripId,
        title: "JR ticket",
        kind: "booking",
        service_type: "train",
        participants: "both",
        status: "confirmed",
        activities: ids,
      })
    ).status(),
  ).toBe(200);
  page.on("dialog", (d) => d.accept());
  await page.goto("/trips/" + tripId);
  const planner = () => page.getByRole("tab", { name: "Lịch trình" }).click();
  await planner();
  const cards = page.locator("article");
  for (const city of ["Kyoto", "Osaka"]) {
    const card = cards.filter({ hasText: city });
    await card.getByRole("button", { name: "Thêm vào Lịch" }).click();
    await expect(
      card.getByText("Lịch · " + city, { exact: false }),
    ).toBeVisible();
  }
  const events = async () =>
    (
      await pair.db.query(
        "SELECT id,title,start_local::text AS start FROM couple_calendar.events WHERE owner_id=$1 ORDER BY title",
        [pair.accounts[0]],
      )
    ).rows;
  const prior = await events();
  expect(prior).toHaveLength(2);
  await pair.db.query(
    `SELECT app_internal.edit_calendar_event($1,$2,$3,1,'Osaka','trip',NULL,false,
 '2027-04-01',NULL,'Asia/Tokyo','2027-04-01 15:00','2027-04-01 06:00Z',540::smallint,NULL,NULL,NULL,'{}'::jsonb)`,
    [pair.hashes[0], randomUUID(), prior[1].id],
  );
  await page.reload();
  await page
    .getByRole("button", { name: "Dời ngày chuyến đi", exact: true })
    .click();
  await page.getByLabel("Ngày bắt đầu mới").fill("2027-04-03");
  await page.getByLabel("Ngày kết thúc mới").fill("2027-04-04");
  await page.getByRole("button", { name: "Xem trước tác động" }).click();
  await expect(page.getByText(/JR ticket \(confirmed\)/)).toBeVisible();
  await page.getByLabel(/Dời giờ các sự kiện/).check();
  await page.getByLabel(/Tôi hiểu thay đổi này/).check();
  await page.getByRole("button", { name: "Xác nhận dời ngày" }).click();
  await expect(page.getByText("2027-04-03 → 2027-04-04")).toBeVisible();
  await page.getByRole("tab", { name: "Đặt chỗ & tài liệu" }).click();
  await expect(
    page.getByText("Cần kiểm tra lại với nhà cung cấp"),
  ).toBeVisible();
  await page.getByRole("tab", { name: "Lịch chuyến đi" }).click();
  await expect(page.getByText(/Giờ trên Lịch đã đổi/)).toBeVisible();
  expect((await events()).map((e) => e.start)).toEqual([
    "2027-04-03 10:00:00",
    "2027-04-01 15:00:00",
  ]);
  await page.route("**/api/trips", (r) => r.abort("failed"), { times: 1 });
  const retry = page.getByRole("button", { name: "Thử đồng bộ lại" });
  await retry.click();
  await expect(page.getByText(/Đồng bộ thất bại/)).toBeVisible();
  await retry.click();
  await expect(page.getByText(/Xung đột giờ/)).toBeVisible();
  await page.getByRole("button", { name: "Dùng giờ hoạt động" }).click();
  await expect(page.getByText(/Lịch · Osaka · 2027-04-03T11:00/)).toBeVisible();
  expect((await events()).map((e) => e.id)).toEqual(prior.map((e) => e.id));
  const kyoto = cards.filter({ hasText: "Kyoto" });
  await pair.db.query(
    `SELECT app_internal.edit_calendar_event($1,$2,$3,2,'Kyoto','trip',NULL,false,
 '2027-04-04',NULL,'Asia/Tokyo','2027-04-04 15:00','2027-04-04 06:00Z',540::smallint,NULL,NULL,NULL,'{}'::jsonb)`,
    [pair.hashes[0], randomUUID(), prior[0].id],
  );
  await page.getByRole("button", { name: "Làm mới Lịch" }).click();
  await kyoto.getByRole("button", { name: "Dùng giờ trên Lịch" }).click();
  await expect(kyoto.getByText(/2027-04-04 15:00/)).toBeVisible();
  await kyoto.getByText("Liên kết Lịch và lượt ghé").click();
  await kyoto.getByRole("button", { name: "Gỡ liên kết Lịch" }).click();
  await expect(kyoto.getByText(/Lịch · Kyoto/)).toHaveCount(0);
  await page.reload();
  await page.getByRole("tab", { name: "Lịch chuyến đi" }).click();
  await kyoto.getByText("Liên kết Lịch và lượt ghé").click();
  await kyoto.getByLabel("Sự kiện đã có").selectOption(prior[0].id);
  await kyoto.getByRole("button", { name: "Liên kết sự kiện" }).click();
  await expect(kyoto.getByText(/Lịch · Kyoto/)).toBeVisible();
  await cards
    .filter({ hasText: "Osaka" })
    .getByText("Liên kết Lịch và lượt ghé")
    .click();
  await cards
    .filter({ hasText: "Osaka" })
    .getByRole("button", { name: "Chỉ hủy hoạt động" })
    .click();
  await expect(page.getByText(/Lịch · Osaka/)).toHaveCount(0);
  expect((await events()).map((e) => e.id)).toEqual(prior.map((e) => e.id));
});

test("Completed activity requires separate visit consent and can reuse the existing visit", async ({
  page,
  pair,
}) => {
  const placeId = await createPlaceApi(page, "Tea House");
  const tripId = await createTripApi(page, {
    title: "Cafe",
    status: "planning",
    dateCertainty: "unknown",
  });
  expect(
    (
      await postTrip(page, {
        op: "activity.save",
        tripId,
        placeId,
        title: "Tea",
      })
    ).status(),
  ).toBe(200);
  const count = async () =>
    (
      await pair.db.query(
        "SELECT count(*)::int AS n FROM food_places.visits WHERE place_id=$1",
        [placeId],
      )
    ).rows[0].n;
  await page.goto("/trips/" + tripId);
  await page.getByRole("tab", { name: "Lịch trình" }).click();
  await page.getByLabel("Trạng thái cho Tea").selectOption("completed");
  await expect(page.getByText(/Bạn đã đến đây/)).toBeVisible();
  expect(await count()).toBe(0);
  await page.getByText("Liên kết Lịch và lượt ghé").click();
  await page.getByLabel("Ngày thực sự ghé").fill("2026-01-01");
  page.on("dialog", (d) => d.accept());
  await page.getByRole("button", { name: "Ghi lượt ghé mới" }).click();
  await expect(page.getByText(/Đã liên kết lượt ghé ngày/)).toBeVisible();
  expect(await count()).toBe(1);
  await page.getByRole("button", { name: "Gỡ liên kết lượt ghé" }).click();
  await expect(page.getByText(/Bạn đã đến đây/)).toBeVisible();
  await page.reload();
  await page.getByRole("tab", { name: "Lịch trình" }).click();
  await page.getByText("Liên kết Lịch và lượt ghé").click();
  await page.getByRole("button", { name: /Liên kết lượt ghé 2026/ }).click();
  await expect(page.getByText(/Đã liên kết lượt ghé ngày/)).toBeVisible();
  expect(await count()).toBe(1);
});
