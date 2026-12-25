import { createHash, randomUUID } from "node:crypto";
import sharp from "sharp";
import {
  test,
  expect,
  createTripApi,
  createPlaceApi,
  postTrip,
  origin,
} from "./fixture";

test("Place → Activity → Calendar → Visit → original M02 image → M01 Diary and editable Travel Draft", async ({
  page,
  pair,
}) => {
  test.setTimeout(90000);
  page.setDefaultTimeout(15000);
  const placeId = await createPlaceApi(page, "Dốc trà");
  const tripId = await createTripApi(page, {
    title: "Kyoto",
    status: "planning",
    dateCertainty: "confirmed",
    startDate: "2025-04-05",
    endDate: "2025-04-05",
    timeZone: "Asia/Tokyo",
  });
  const read = async (view: string) =>
    (
      await page.request.get(
        origin + "/api/trips?view=" + view + "&id=" + tripId,
      )
    ).json();
  const created = await postTrip(page, {
    op: "activity.save",
    dayId: (await read("detail")).days[0].id,
    placeId,
    title: "Trà chiều",
    tripId,
    timing: {
      kind: "timed",
      timeZone: "Asia/Tokyo",
      startLocal: "2025-04-05T14:00",
    },
  });
  expect(created.status()).toBe(200);
  const activity = (await created.json()).id;
  page.on("dialog", (d) => d.accept());
  await page.goto("/trips/" + tripId);
  await page.getByRole("tab", { name: "Lịch trình" }).click();
  await page.getByRole("button", { name: "Thêm vào Lịch" }).click();
  await expect(page.getByText(/Lịch · Trà chiều/)).toBeVisible();
  const status = page.getByLabel("Trạng thái cho Trà chiều");
  await status.selectOption("confirmed");
  await expect(status).toHaveValue("confirmed");
  await status.selectOption("completed");
  await expect(page.getByText(/Bạn đã đến đây/)).toBeVisible();
  expect((await read("recap")).visits).toEqual([]);
  await page.getByText("Liên kết Lịch và lượt ghé").click();
  await page.getByLabel("Ngày thực sự ghé").fill("2025-04-05");
  await page.getByRole("button", { name: "Ghi lượt ghé mới" }).click();
  await expect(page.getByText(/Đã liên kết lượt ghé/)).toBeVisible();
  await page.getByRole("tab", { name: "Tổng quan" }).click();
  await page.getByLabel(/Chuyển trạng thái/).selectOption("completed");
  await expect(page.getByLabel(/Chuyển trạng thái/)).toHaveValue("completed");
  const grant = await postTrip(page, {
    op: "trip.grant",
    id: tripId,
    version: (await read("detail")).version,
    confirmed: true,
    role: "editor",
    recipient: pair.accounts[1],
    space: pair.space,
  });
  expect(grant.status()).toBe(200);
  const image = await sharp({
    create: { width: 120, height: 90, channels: 3, background: "#986738" },
  })
    .png()
    .toBuffer();
  const hash = createHash("sha256").update(image).digest("hex");
  const start = await page.request.post(origin + "/api/media/upload", {
    headers: { origin },
    data: {
      commandId: randomUUID(),
      title: "Tách trà riêng",
      originalName: "cup.png",
      mimeType: "image/png",
      byteSize: image.length,
      sha256: hash,
    },
  });
  expect(start.status()).toBe(200);
  const upload = await page.request.put(
    origin + "/api/media/upload?uploadId=" + (await start.json()).uploadId,
    {
      headers: { origin, "Content-Type": "application/octet-stream" },
      data: image,
    },
  );
  expect(upload.status()).toBe(200);
  const mediaId = (await upload.json()).mediaId;
  await page.reload();
  await page.getByRole("tab", { name: /Kỷ niệm/ }).click();
  await expect(page.getByText("1 Nơi đã ghé")).toBeVisible();
  const picking = page.waitForResponse((r) =>
    r.url().includes("/api/media/picker"),
  );
  await page.getByRole("button", { name: "Chọn Media" }).click();
  expect((await picking).status()).toBe(200);
  await expect(page.getByLabel("Gắn vào")).toBeVisible();
  await page.getByLabel("Gắn vào").selectOption(activity);
  await page.getByRole("button", { name: "Gắn Tách trà riêng" }).click();
  await expect(
    page.getByRole("link", { name: "Tách trà riêng" }),
  ).toBeVisible();
  await expect
    .poll(() =>
      page
        .getByAltText("Tách trà riêng")
        .evaluate((img: HTMLImageElement) => img.naturalWidth),
    )
    .toBeGreaterThan(0);
  await page.getByLabel("Ngày kỷ niệm").fill("2025-04-05");
  await page.getByLabel("Tiêu đề nhật ký").fill("Chiều bên dốc");
  await page.getByLabel("Cảm nghĩ").fill("Một chiều lặng gió");
  await page.getByRole("button", { name: "Lưu nhật ký riêng tư" }).click();
  await expect(page.getByRole("link", { name: "Chiều bên dốc" })).toBeVisible();
  await page.getByLabel("Tên sách").fill("Dấu chân Kyoto");
  for (const label of [/Ảnh · Tách trà/, /Nhật ký · Chiều/, /Lượt ghé · Dốc/])
    await page.getByLabel(label).check();
  await page.getByRole("button", { name: "Tạo bản nháp sách ảnh" }).click();
  const open = page.getByRole("link", { name: /Dấu chân Kyoto · Mở bản nháp/ });
  await expect(open).toBeVisible();
  const recap = await read("recap");
  expect(recap.media[0].media_id).toBe(mediaId);
  expect(recap.visits[0].place_id).toBe(placeId);
  expect(recap.days).toBe(1);
  const book = recap.books[0].id;
  const b = pair.other;
  await b.goto("/trips/" + tripId);
  await b.getByRole("tab", { name: /Kỷ niệm/ }).click();
  await expect(b.getByText("0 Nơi đã ghé")).toBeVisible();
  const denied = await b.request.get(
    origin + "/api/trips?view=recap&id=" + tripId,
  );
  expect(denied.status()).toBe(200);
  for (const token of [
    book,
    mediaId,
    placeId,
    recap.diaries[0].id,
    "Chiều bên dốc",
    "Tách trà riêng",
    "Dốc trà",
  ]) {
    expect(await denied.text()).not.toContain(token);
    await expect(b.locator("body")).not.toContainText(token);
  }
  expect(
    (await b.request.get(origin + "/api/media/preview/" + mediaId)).ok(),
  ).toBe(false);
  const original = async () =>
    (
      await pair.db.query(
        "SELECT to_jsonb(m) AS data FROM media_library.media m WHERE id=$1",
        [mediaId],
      )
    ).rows[0].data;
  const before = await original();
  const imagePage = async () =>
    (
      await pair.db.query(
        "SELECT p.id,x.value FROM photobooks.pages p CROSS JOIN jsonb_array_elements(p.content->'elements') x WHERE p.book_id=$1 AND x.value->>'mediaId'=$2",
        [book, mediaId],
      )
    ).rows[0];
  const picture = await imagePage();
  await open.click();
  await page.waitForURL("**/photobooks/" + book);
  await page.goto("/photobooks/" + book + "#page=" + picture.id);
  const editor = page.getByRole("region", { name: "Bố cục nâng cao" });
  const row = editor
    .getByLabel("Các lớp trên trang")
    .locator('[data-element-id="' + picture.value.id + '"]');
  await row.locator("button[aria-pressed]").click({ timeout: 10000 });
  await editor.getByLabel("Độ dày viền ảnh (px)").fill("6");
  await editor
    .getByRole("button", { name: "Lưu kiểu ảnh", exact: true })
    .click();
  await expect.poll(async () => (await imagePage()).value.borderWidth).toBe(6);
  expect(await original()).toEqual(before);
  expect(await read("recap")).toEqual(recap);
});
