import {
  test,
  expect,
  createTripApi,
  createPlaceApi,
  postTrip,
  origin,
} from "./fixture";

test("Itinerary supports Place Picker, TZ display, reorder, A/B collaboration, conflict, revoke and poor network", async ({
  page,
  pair,
}) => {
  const placeId = await createPlaceApi(page, "Kyoto Tea House", "cafe", {
    address: "10 Gion St, Kyoto",
    coordinates: "35.0037,135.7785",
  });
  const tripId = await createTripApi(page, {
    title: "Kyoto Escape",
    tripKind: "international",
    status: "planning",
    dateCertainty: "confirmed",
    startDate: "2027-11-01",
    endDate: "2027-11-02",
    timeZone: "Asia/Tokyo",
  });

  const detail = await (
    await page.request.get(`${origin}/api/trips?view=detail&id=${tripId}`)
  ).json();
  // Grant B as editor
  const grantRes = await postTrip(page, {
    op: "trip.grant",
    id: tripId,
    version: detail.version,
    space: pair.space,
    recipient: pair.accounts[1],
    role: "editor",
    confirmed: true,
  });
  expect(grantRes.status()).toBe(200);

  // Add Activity with Place Picker (confirm private place) & Tokyo time
  await page.goto(`/trips/${tripId}`);
  await page.getByRole("tab", { name: "Lịch trình" }).click();
  await page
    .getByRole("button", { name: "Thêm hoạt động", exact: true })
    .click();
  await page.getByRole("button", { name: "Chọn Place M03" }).click();
  await page.getByRole("button", { name: "Chọn", exact: true }).first().click();
  await page
    .getByRole("button", { name: "Xác nhận gắn Place Riêng tư" })
    .click();
  await page
    .getByLabel("Đặt giờ địa phương cụ thể (để trống nếu chưa chọn giờ)")
    .check();
  await page.getByLabel("Giờ bắt đầu (local)").fill("2027-11-01T09:00");
  const saveAct = page.waitForResponse(
    (r) => r.request().method() === "POST" && r.url().includes("/api/trips"),
  );
  await page
    .getByRole("button", { name: "Lưu hoạt động", exact: true })
    .click();
  expect((await saveAct).status()).toBe(200);

  await expect(page.getByText("2027-11-01 09:00 (Asia/Tokyo)")).toBeVisible();

  // Partner B opens same Trip: sees local Tokyo time, CANNOT see Private Place metadata
  await pair.other.goto(`/trips/${tripId}`);
  await pair.other.getByRole("tab", { name: "Lịch trình" }).click();
  await expect(
    pair.other.getByText("2027-11-01 09:00 (Asia/Tokyo)"),
  ).toBeVisible();
  await expect(
    pair.other.getByText("Địa điểm không còn khả dụng"),
  ).toBeVisible();
  await expect(pair.other.getByText("10 Gion St")).toHaveCount(0);

  await expect(pair.other.getByText("Kyoto Tea House")).toHaveCount(0);
  const hidden = await pair.other.request.get(
    origin + "/api/trips?view=itinerary&id=" + tripId,
  );
  expect(hidden.status()).toBe(200);
  for (const secret of [placeId, "Kyoto Tea House", "10 Gion St", "35.0037"]) {
    expect(await hidden.text()).not.toContain(secret);
  }

  // Directions tab shows external link for A without fake ETA
  await page.getByRole("tab", { name: "Địa điểm & chỉ đường" }).click();
  await expect(
    page.getByRole("link", { name: "Mở chỉ đường" }),
  ).toHaveAttribute("href", /google\.com\/maps\/dir/);

  // Verify poor-network failure does NOT report Saved and keeps draft
  await page.getByRole("tab", { name: "Lịch trình" }).click();
  await page
    .getByRole("button", { name: "Thêm hoạt động", exact: true })
    .click();
  await page.getByLabel("Tên hoạt động *").fill("Offline test activity");
  await page.route("**/api/trips", async (route) => {
    if (route.request().method() === "POST") {
      await route.abort("failed");
    } else {
      await route.continue();
    }
  });
  await page
    .getByRole("button", { name: "Lưu hoạt động", exact: true })
    .click();
  await expect(page.locator("form").getByRole("alert")).toBeVisible();
  await expect(page.getByLabel("Tên hoạt động *")).toHaveValue(
    "Offline test activity",
  );
  await page.unroute("**/api/trips");

  // Retry succeeds cleanly without duplicate
  const retrySave = page.waitForResponse(
    (r) => r.request().method() === "POST" && r.url().includes("/api/trips"),
  );
  await page
    .getByRole("button", { name: "Lưu hoạt động", exact: true })
    .click();
  expect((await retrySave).status()).toBe(200);
  await expect(page.getByText("Offline test activity")).toHaveCount(1);

  const read = async () =>
    (
      await page.request.get(origin + "/api/trips?view=itinerary&id=" + tripId)
    ).json();
  const first = (await read()).activities.find(
    (item: { title: string }) => item.title === "Điểm dừng",
  );
  expect(first.place.id).toBe(placeId);
  const dayId = detail.days[0].id;
  const additions = await Promise.all(
    [page, pair.other].map((actor, i) =>
      postTrip(actor, {
        op: "activity.save",
        tripId,
        dayId,
        title: "Walk " + i,
        notes: "Notes " + i,
      }),
    ),
  );
  for (const response of additions) expect(response.status()).toBe(200);
  // Promise.all preserves request order, while either account can commit first.
  const created = await Promise.all(additions.map((response) => response.json()));
  const titles = new Map<string, string>(
    created.map(({ id }, index) => [id, "Walk " + index]),
  );
  const dayRows = async (): Promise<{ id: string; title: string }[]> =>
    (await read()).activities
      .filter((item: { dayId: string }) => item.dayId === dayId)
      .map(({ id, title }: { id: string; title: string }) => ({ id, title }));
  const initial = await dayRows();
  const ids = initial.map(({ id }) => id);
  expect(titles.size).toBe(2);
  expect([...ids].sort()).toEqual([...titles.keys()].sort());
  expect(initial).toEqual(ids.map((id) => ({ id, title: titles.get(id) })));
  const reversed = [...initial].reverse();
  const reorder = {
    op: "activity.reorder",
    tripId,
    dayId,
    ids: [...ids].reverse(),
    baseOrder: ids,
  };
  const reordered = await Promise.all([
    postTrip(page, reorder),
    postTrip(pair.other, reorder),
  ]);
  expect(reordered.map((r) => r.status()).sort()).toEqual([200, 409]);
  expect(await dayRows()).toEqual(reversed);
  await page.getByRole("button", { name: "Tải lại lịch trình" }).click();
  const day = page
    .locator("section")
    .filter({ has: page.getByRole("heading", { name: /Ngày 1 ·/ }) })
    .last();
  await expect(day.locator("article strong")).toHaveText(
    reversed.map(({ title }) => title),
  );
  await day.getByRole("button", { name: "Lên", exact: true }).last().click();
  await expect(day.locator("article strong")).toHaveText(
    initial.map(({ title }) => title),
  );
  expect(await dayRows()).toEqual(initial);
  await page
    .getByLabel("Chuyển ngày cho Walk 0")
    .selectOption(detail.days[1].id);
  await expect(day.locator("article strong")).toHaveText(["Walk 1"]);
  expect(
    (await read()).activities.find(
      (x: { title: string }) => x.title === "Walk 0",
    ),
  ).toMatchObject({ dayId: detail.days[1].id, notes: "Notes 0" });

  // B has a stale draft. A commits a change while B is offline.
  // First verify independent field merge on Walk 1: A edits title, B edits notes from same base.
  const mergeBase = (await read()).activities.find(
    (x: { title: string }) => x.title === "Walk 1",
  );
  const mergeSaves = await Promise.all([
    postTrip(page, {
      op: "activity.save",
      tripId,
      id: mergeBase.id,
      base: mergeBase,
      title: "Walk 1 renamed",
      notes: mergeBase.notes,
    }),
    postTrip(pair.other, {
      op: "activity.save",
      tripId,
      id: mergeBase.id,
      base: mergeBase,
      title: mergeBase.title,
      notes: "Notes merged by B",
    }),
  ]);
  for (const res of mergeSaves) expect(res.status()).toBe(200);
  const afterMerge = (await read()).activities.find(
    (x: { id: string }) => x.id === mergeBase.id,
  );
  expect(afterMerge.title).toBe("Walk 1 renamed");
  expect(afterMerge.notes).toBe("Notes merged by B");

  await pair.other.getByRole("button", { name: "Tải lại lịch trình" }).click();
  const walk = pair.other.locator("article").filter({ hasText: "Walk 1 renamed" });
  await walk.getByRole("button", { name: "Sửa", exact: true }).click();
  await pair.other.getByLabel("Ghi chú hoạt động").fill("B offline");
  const current = (await read()).activities.find(
    (x: { title: string }) => x.title === "Walk 1 renamed",
  );
  await pair.other.context().setOffline(true);
  await pair.other.getByRole("button", { name: "Lưu hoạt động" }).click();
  await expect(pair.other.getByText(/Chưa nhận được xác nhận/)).toBeVisible();
  expect(
    (
      await postTrip(page, {
        op: "activity.save",
        tripId,
        id: current.id,
        base: current,
        title: current.title,
        notes: "A saved",
      })
    ).status(),
  ).toBe(200);
  await pair.other.context().setOffline(false);
  const saveB = () =>
    pair.other.waitForResponse(
      (r) => r.request().method() === "POST" && r.url().endsWith("/api/trips"),
    );
  const conflict = saveB();
  await pair.other.getByRole("button", { name: "Lưu hoạt động" }).click();
  expect((await conflict).status()).toBe(409);
  await expect(pair.other.getByText("Bản đã lưu trên máy chủ")).toBeVisible();
  await expect(pair.other.getByLabel("Ghi chú hoạt động")).toHaveValue(
    "B offline",
  );
  const latest = await (
    await page.request.get(origin + "/api/trips?view=detail&id=" + tripId)
  ).json();
  expect(
    (
      await postTrip(page, {
        op: "trip.revoke",
        id: tripId,
        version: latest.version,
        grant: latest.grant.id,
        confirmed: true,
      })
    ).status(),
  ).toBe(200);
  const blocked = saveB();
  await pair.other.getByRole("button", { name: "Lưu hoạt động" }).click();
  expect((await blocked).status()).toBe(403);
  await expect(pair.other.getByText(/Bạn không còn quyền/)).toBeVisible();
  expect(
    (await read()).activities.find((x: { id: string }) => x.id === current.id)
      .notes,
  ).toBe("A saved");
});

test("Day detail validates DST, preserves overnight local times and retries a lost acknowledgement once", async ({
  page,
  pair,
}) => {
  const id = await createTripApi(page, {
    title: "Autumn",
    status: "planning",
    tripKind: "international",
    dateCertainty: "confirmed",
    startDate: "2027-11-07",
    endDate: "2027-11-08",
    timeZone: "America/New_York",
  });
  await page.goto("/trips/" + id);
  await page.getByRole("tab", { name: "Lịch trình" }).click();
  await page
    .getByRole("button", { name: "+ Hoạt động", exact: true })
    .first()
    .click();
  await page.getByLabel("Tên hoạt động *").fill("Night train");
  await page.getByLabel(/Đặt giờ địa phương/).check();
  const save = page.getByRole("button", { name: "Lưu hoạt động", exact: true });
  await page.getByLabel("Giờ bắt đầu (local)").fill("2027-03-14T02:30");
  await save.click();
  await expect(page.locator("form").getByRole("alert")).toContainText("không tồn tại");
  await page.getByLabel("Giờ bắt đầu (local)").fill("2027-11-07T01:30");
  await save.click();
  await expect(page.locator("form").getByRole("alert")).toContainText("bị lặp");
  await page.getByLabel(/offset DST bắt đầu/).selectOption("-300");
  await page.getByLabel(/Giờ kết thúc/).fill("2027-11-08T00:10");
  await page.route(
    "**/api/trips",
    async (route) => {
      const response = await route.fetch();
      expect(response.status()).toBe(200);
      await route.abort("failed");
    },
    { times: 1 },
  );
  await save.click();
  await expect(page.locator("form").getByRole("alert")).toContainText("Chưa nhận được");
  await expect(page.getByText("Đã lưu hoạt động mới.")).toHaveCount(0);
  await save.click();
  await expect(page.getByText("Đã lưu hoạt động mới.")).toBeVisible();
  await page.getByRole("button", { name: "Timeline View" }).click();
  await page.getByLabel("Chi tiết ngày").selectOption({ index: 1 });
  await expect(page.getByText("Night train", { exact: true })).toHaveCount(1);
  await expect(
    page.getByText(/2027-11-07 01:30 .*America.*2027-11-08 00:10/),
  ).toBeVisible();
  const rows = await pair.db.query(
    "SELECT start_offset_minutes, end_local::date::text AS day FROM travel_planner.activities WHERE trip_id=$1",
    [id],
  );
  expect(rows.rows).toEqual([
    { start_offset_minutes: -300, day: "2027-11-08" },
  ]);
});
