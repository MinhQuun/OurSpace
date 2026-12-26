import { test, expect, origin, postTrip, createPlaceApi } from "./fixture";

test("Dream trip stays private, persists across reload, shares by role and reschedules with preview", async ({
  page,
  pair,
}) => {
  await page.goto("/trips");
  await page.getByRole("button", { name: "Tạo chuyến đi", exact: true }).click();
  await page.getByLabel("Tên chuyến đi *").fill("Đà Lạt mơ ước");
  await page.getByLabel("Điểm đến (phân tách bằng dấu phẩy, tùy chọn)").fill("Đà Lạt");

  const createResp = page.waitForResponse(
    (r) => r.request().method() === "POST" && r.url().includes("/api/trips"),
  );
  await page.getByRole("button", { name: "Lưu chuyến đi", exact: true }).click();
  const created = await createResp;
  expect(created.status()).toBe(200);
  const tripId = ((await created.json()) as { id: string }).id;

  await page.waitForURL(`**/trips/${tripId}`);
  await expect(page.getByRole("heading", { name: "Đà Lạt mơ ước" })).toBeVisible();
  await expect(page.getByText("Riêng tư")).toBeVisible();
  await expect(page.getByText("Chưa chốt ngày").first()).toBeVisible();

  // Reload keeps persisted data
  await page.reload();
  await expect(page.getByRole("heading", { name: "Đà Lạt mơ ước" })).toBeVisible();

  // Partner cannot access private trip URL or API
  await pair.other.goto(`/trips/${tripId}`);
  await expect(
    pair.other.locator("main").getByRole("alert"),
  ).toBeVisible();
  const deniedApi = await pair.other.request.get(
    `${origin}/api/trips?view=detail&id=${tripId}`,
  );
  expect(deniedApi.status()).toBe(403);

  // Reschedule flow converts to confirmed dates with impact preview
  await page.getByRole("button", { name: "Dời ngày chuyến đi", exact: true }).click();
  await page.getByLabel("Ngày bắt đầu mới").fill("2027-05-01");
  await page.getByLabel("Ngày kết thúc mới").fill("2027-05-03");
  await page.getByRole("button", { name: "Xem trước tác động", exact: true }).click();
  await expect(page.getByText("Tóm tắt tác động")).toBeVisible();
  await page
    .getByLabel(
      "Tôi hiểu thay đổi này không tự dời vé/phòng với nhà cung cấp bên ngoài",
    )
    .check();
  const reschedResp = page.waitForResponse(
    (r) => r.request().method() === "POST" && r.url().includes("/api/trips"),
  );
  const refreshAfterResched = page.waitForResponse(
    (r) =>
      r.request().method() === "GET" &&
      r.url().includes(`/api/trips?view=detail&id=${tripId}`),
  );
  await page.getByRole("button", { name: "Xác nhận dời ngày", exact: true }).click();
  expect((await reschedResp).status()).toBe(200);
  expect((await refreshAfterResched).status()).toBe(200);
  await expect(page.getByText("2027-05-01 → 2027-05-03")).toBeVisible();

  // Share as commenter -> partner reads but cannot edit
  await page.getByRole("tab", { name: "Quyền & lịch sử" }).click();
  await page.getByLabel("Vai trò").selectOption("commenter");
  await page
    .getByLabel("Tôi xác nhận cấp quyền Người bình luận cho chuyến đi này")
    .check();
  const grantResp = page.waitForResponse(
    (r) => r.request().method() === "POST" && r.url().includes("/api/trips"),
  );
  await page.getByRole("button", { name: "Cấp quyền chia sẻ", exact: true }).click();
  expect((await grantResp).status()).toBe(200);

  await pair.other.goto(`/trips/${tripId}`);
  await expect(pair.other.getByRole("heading", { name: "Đà Lạt mơ ước" })).toBeVisible();
  await expect(pair.other.getByRole("button", { name: "Sửa thông tin" })).toHaveCount(0);
});

test("Quick Dream to Full Plan preserves notes, ordered destinations, rejects stale edits on cancel and duplicates safely", async ({
  page,
  pair,
}) => {
  const placeId = await createPlaceApi(page, "Kiyomizu View");
  await page.goto("/trips");
  await page.getByRole("button", { name: "Tạo chuyến đi", exact: true }).click();
  await page.getByLabel("Tên chuyến đi *").fill("Dream Japan");
  await page.getByLabel("Độ chính xác ngày").selectOption("confirmed");
  await page.getByLabel("Ngày bắt đầu").fill("2027-10-10");
  await page.getByLabel("Ngày kết thúc").fill("2027-10-08");
  await page.getByRole("button", { name: "Lưu chuyến đi", exact: true }).click();
  await expect(page.locator("form").getByRole("alert")).toContainText("trước ngày bắt đầu");

  await page.getByLabel("Độ chính xác ngày").selectOption("unknown");
  await page.getByLabel("Mô tả / Ghi chú").fill("Kế hoạch mùa lá đỏ");
  await page
    .getByLabel("Điểm đến (phân tách bằng dấu phẩy, tùy chọn)")
    .fill("Kyoto");
  const createResp = page.waitForResponse(
    (r) => r.request().method() === "POST" && r.url().includes("/api/trips"),
  );
  await page.getByRole("button", { name: "Lưu chuyến đi", exact: true }).click();
  const tripId = ((await (await createResp).json()) as { id: string }).id;
  await page.waitForURL(`**/trips/${tripId}`);

  // Add 2 more destinations and reorder: Kyoto -> Tokyo -> Osaka
  for (const name of ["Osaka", "Tokyo"]) {
    await page.getByLabel("Tên điểm đến").fill(name);
    const destResp = page.waitForResponse(
      (r) => r.request().method() === "POST" && r.url().includes("/api/trips"),
    );
    await page.getByRole("button", { name: "Thêm điểm đến", exact: true }).click();
    expect((await destResp).status()).toBe(200);
  }
  const reorderResp = page.waitForResponse(
    (r) => r.request().method() === "POST" && r.url().includes("/api/trips"),
  );
  await page.getByRole("button", { name: "Chuyển Tokyo lên" }).click();
  expect((await reorderResp).status()).toBe(200);
  await expect(page.locator("ol li strong")).toHaveText(["Kyoto", "Tokyo", "Osaka"]);

  // Add a logical day before confirming dates
  await page.getByLabel("Tiêu đề ngày (tùy chọn)").fill("Ngày đầu ở Kyoto");
  const dayResp = page.waitForResponse(
    (r) => r.request().method() === "POST" && r.url().includes("/api/trips"),
  );
  await page.getByRole("button", { name: "Thêm ngày", exact: true }).click();
  expect((await dayResp).status()).toBe(200);
  const dayId = (
    await (
      await page.request.get(`${origin}/api/trips?view=detail&id=${tripId}`)
    ).json()
  ).days[0].id as string;

  // Seed activity (linked to Place), checklist (done), confirmed booking and real M07 expense
  expect(
    (
      await postTrip(page, {
        op: "activity.save",
        tripId,
        dayId,
        title: "Ngắm chùa sáng",
        placeId,
        notes: "Đi sớm",
      })
    ).status(),
  ).toBe(200);
  const listRes = await postTrip(page, {
    op: "list.create",
    tripId,
    kind: "packing",
    title: "Hành lý tay",
  });
  const listId = ((await listRes.json()) as { id: string }).id;
  const itemRes = await postTrip(page, {
    op: "item.save",
    tripId,
    listId,
    title: "Hộ chiếu",
  });
  const itemId = ((await itemRes.json()) as { id: string }).id;
  expect(
    (
      await postTrip(page, {
        op: "item.tick",
        tripId,
        listId,
        id: itemId,
        version: 1,
        done: true,
      })
    ).status(),
  ).toBe(200);
  expect(
    (
      await postTrip(page, {
        op: "service.save",
        tripId,
        kind: "booking",
        title: "Vé máy bay riêng",
        service_type: "flight",
        status: "confirmed",
        private_reference: "PNR-777",
      })
    ).status(),
  ).toBe(200);
  expect(
    (
      await postTrip(page, {
        op: "expense.create",
        tripId,
        source: tripId,
        title: "Chi phí đã trả",
        amount: "250.00",
        currency: "USD",
        date: "2027-01-05",
        payer: "self",
        confirmed: true,
      })
    ).status(),
  ).toBe(200);

  // Confirm dates and transition Dreaming -> Planning (reload after API seeding to avoid stale version)
  await page.reload();
  await page.getByRole("button", { name: "Dời ngày chuyến đi", exact: true }).click();
  await page.getByLabel("Ngày bắt đầu mới").fill("2027-10-15");
  await page.getByLabel("Ngày kết thúc mới").fill("2027-10-17");
  await page.getByRole("button", { name: "Xem trước tác động", exact: true }).click();
  await page.getByLabel(/Tôi hiểu thay đổi này/).check();
  const reschedResp = page.waitForResponse(
    (r) => r.request().method() === "POST" && r.url().includes("/api/trips"),
  );
  const refreshAfterResched = page.waitForResponse(
    (r) =>
      r.request().method() === "GET" &&
      r.url().includes(`/api/trips?view=detail&id=${tripId}`),
  );
  await page.getByRole("button", { name: "Xác nhận dời ngày", exact: true }).click();
  expect((await reschedResp).status()).toBe(200);
  expect((await refreshAfterResched).status()).toBe(200);
  await expect(page.getByText("2027-10-15 → 2027-10-17")).toBeVisible();

  page.once("dialog", (d) => d.accept());
  const statusResp = page.waitForResponse(
    (r) => r.request().method() === "POST" && r.url().includes("/api/trips"),
  );
  await page
    .getByLabel("Chuyển trạng thái (thủ công, không tự đổi theo ngày)")
    .selectOption("planning");
  expect((await statusResp).status()).toBe(200);

  await page.reload();
  await expect(page.getByText("Kế hoạch mùa lá đỏ")).toBeVisible();
  await expect(page.locator("ol li strong")).toHaveText(["Kyoto", "Tokyo", "Osaka"]);
  await expect(page.getByText("2027-10-15 → 2027-10-17")).toBeVisible();

  // Grant B editor, B opens edit form, A cancels Trip -> B save returns 409 conflict
  const currentVersion = (
    await (
      await page.request.get(`${origin}/api/trips?view=detail&id=${tripId}`)
    ).json()
  ).version as number;
  expect(
    (
      await postTrip(page, {
        op: "trip.grant",
        id: tripId,
        version: currentVersion,
        space: pair.space,
        recipient: pair.accounts[1],
        role: "editor",
        confirmed: true,
      })
    ).status(),
  ).toBe(200);
  await pair.other.goto(`/trips/${tripId}`);
  await pair.other.getByRole("button", { name: "Sửa thông tin", exact: true }).click();
  await pair.other.getByLabel("Tên chuyến đi *").fill("B tries stale save");

  const cancelVersion = (
    await (
      await page.request.get(`${origin}/api/trips?view=detail&id=${tripId}`)
    ).json()
  ).version as number;
  expect(
    (
      await postTrip(page, {
        op: "trip.status",
        id: tripId,
        version: cancelVersion,
        status: "cancelled",
        confirmed: true,
      })
    ).status(),
  ).toBe(200);

  const staleSave = pair.other.waitForResponse(
    (r) => r.request().method() === "POST" && r.url().includes("/api/trips"),
  );
  await pair.other.getByRole("button", { name: "Lưu thay đổi", exact: true }).click();
  expect((await staleSave).status()).toBe(409);
  await expect(pair.other.locator("form").getByRole("alert")).toBeVisible();
  expect(
    (
      await (
        await page.request.get(`${origin}/api/trips?view=detail&id=${tripId}`)
      ).json()
    ).title,
  ).toBe("Dream Japan");

  // Reopen and duplicate via DuplicateTripDialog
  const reopenVersion = (
    await (
      await page.request.get(`${origin}/api/trips?view=detail&id=${tripId}`)
    ).json()
  ).version as number;
  expect(
    (
      await postTrip(page, {
        op: "trip.status",
        id: tripId,
        version: reopenVersion,
        status: "planning",
        confirmed: true,
      })
    ).status(),
  ).toBe(200);

  await page.reload();
  await page.getByRole("button", { name: "Nhân bản", exact: true }).click();
  await expect(page.getByRole("dialog")).toBeVisible();
  await page.getByLabel("Tên chuyến đi mới").fill("Dream Japan copy");
  const dupResp = page.waitForResponse(
    (r) => r.request().method() === "POST" && r.url().includes("/api/trips"),
  );
  await page.getByRole("button", { name: "Tạo bản sao chuyến đi", exact: true }).click();
  const dupId = ((await (await dupResp).json()) as { id: string }).id;
  await page.waitForURL(`**/trips/${dupId}`);

  await expect(page.getByRole("heading", { name: "Dream Japan copy" })).toBeVisible();
  await expect(page.getByText("Riêng tư")).toBeVisible();
  await expect(page.getByText("Chưa chốt ngày").first()).toBeVisible();
  await expect(page.locator("ol li strong")).toHaveText(["Kyoto", "Tokyo", "Osaka"]);
  await page.getByRole("tab", { name: "Lịch trình" }).click();
  await expect(page.getByText("Ngắm chùa sáng")).toBeVisible();
  await page.getByRole("tab", { name: "Chuẩn bị" }).click();
  await expect(page.getByText("Hành lý tay · 0/1")).toBeVisible();
  await page.getByRole("tab", { name: "Đặt chỗ & tài liệu" }).click();
  await expect(page.getByText("Vé máy bay riêng")).toHaveCount(0);
  await page.getByRole("tab", { name: "Ngân sách" }).click();
  await expect(page.getByText("Chi phí đã trả")).toHaveCount(0);
});

test("Destination and day forms wait for the new revision and retain rejected input", async ({
  page,
  pair,
}) => {
  await page.goto("/trips");
  await page
    .getByRole("button", { name: "Tạo chuyến đi", exact: true })
    .click();
  await page.getByLabel("Tên chuyến đi *").fill("Slow connection");
  await page
    .getByRole("button", { name: "Lưu chuyến đi", exact: true })
    .click();
  const destination = page.getByLabel("Tên điểm đến");
  const submit = page.getByRole("button", {
    name: "Thêm điểm đến",
    exact: true,
  });
  const day = page.getByRole("button", { name: "Thêm ngày", exact: true });
  await destination.fill("Osaka");
  const tripId = page.url().split("/").pop()!;
  const detailUrl = origin + "/api/trips?view=detail&id=" + tripId;
  // Hold the real read after the commit. The previous version must not be usable.
  let release!: () => void;
  const gate = new Promise<void>((resolve) => {
    release = resolve;
  });
  await page.route(
    detailUrl,
    async (route) => {
      await gate;
      await route.continue();
    },
    { times: 1 },
  );
  const refresh = page.waitForRequest(detailUrl);
  await submit.click();
  await refresh;
  try {
    expect(await submit.isDisabled()).toBe(true);
    expect(await day.isDisabled()).toBe(true);
  } finally {
    release();
  }
  await expect(page.locator("ol li strong")).toHaveText(["Osaka"]);
  await expect(submit).toBeEnabled();

  // An independent confirmed write must still cause a real conflict.
  const version = (await (await page.request.get(detailUrl)).json()).version;
  const concurrent = await postTrip(page, {
    op: "destination.save",
    id: tripId,
    version,
    name: "Nara",
  });
  expect(concurrent.status()).toBe(200);
  await destination.fill("Tokyo");
  await page.getByLabel("Quốc gia / Vùng").fill("Nhật Bản");
  const response = page.waitForResponse(
    (r) => r.request().method() === "POST" && r.url() === origin + "/api/trips",
  );
  await submit.click();
  expect((await response).status()).toBe(409);
  await expect(page.locator("main").getByRole("alert")).toContainText("xung đột");
  await expect(destination).toHaveValue("Tokyo");
  await expect(page.getByLabel("Quốc gia / Vùng")).toHaveValue("Nhật Bản");
  expect((await pair.other.request.get(detailUrl)).status()).toBe(403);
  await page.reload();
  await expect(page.locator("ol li strong")).toHaveText(["Osaka", "Nara"]);
  const title = page.getByLabel("Tiêu đề ngày (tùy chọn)");
  await title.fill("Đi dạo");
  await page.context().setOffline(true);
  try {
    await day.click();
    await expect(page.locator("main").getByRole("alert")).toContainText(
      "Chưa nhận được xác nhận",
    );
    await expect(title).toHaveValue("Đi dạo");
  } finally {
    await page.context().setOffline(false);
  }
  await day.click();
  await expect(page.getByText(/Ngày 1.*Đi dạo/)).toHaveCount(1);
  await expect(title).toHaveValue("");
});
