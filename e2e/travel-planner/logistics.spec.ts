import { test, expect, createTripApi, origin, postTrip } from "./fixture";
import { randomUUID } from "node:crypto";

test("International legs, stays and booking documents enforce live grants on both accounts", async ({
  page,
  pair,
}) => {
  const tripId = await createTripApi(page, {
    title: "Pacific",
    tripKind: "international",
    status: "planning",
    dateCertainty: "confirmed",
    startDate: "2027-05-10",
    endDate: "2027-05-12",
    timeZone: "Asia/Tokyo",
  });
  const detail = async () =>
    (
      await page.request.get(origin + "/api/trips?view=detail&id=" + tripId)
    ).json();
  const grant = async () =>
    expect(
      (
        await postTrip(page, {
          op: "trip.grant",
          id: tripId,
          version: (await detail()).version,
          space: pair.space,
          recipient: pair.accounts[1],
          role: "editor",
          confirmed: true,
        })
      ).status(),
    ).toBe(200);
  await grant();
  const pdf = await page.pdf();
  await page.goto("/trips/" + tripId);
  const tab = (name: string) =>
    page.getByRole("tab", { name, exact: true }).click();
  const add = async (title: string, type: string) => {
    await page.getByRole("button", { name: "Thêm dịch vụ" }).click();
    await page.getByLabel("Tên dịch vụ").fill(title);
    await page.getByLabel("Loại dịch vụ").fill(type);
  };
  const save = async (title: string) => {
    const result = page.waitForResponse(
      (r) =>
        r.request().method() === "POST" && r.url() === origin + "/api/trips",
    );
    await page.getByRole("button", { name: "Lưu dịch vụ" }).click();
    expect((await result).status()).toBe(200);
    await expect(page.getByRole("heading", { name: title })).toBeVisible();
  };
  await tab("Đặt chỗ & tài liệu");
  await add("Pacific flight", "Vé");
  await page.getByLabel("Trạng thái dịch vụ").selectOption("confirmed");
  await page.getByLabel(/Mã đặt chỗ hoặc/).fill("hidden-code-42");
  await save("Pacific flight");
  await tab("Di chuyển");
  await add("Tokyo to LA", "Máy bay");
  await page.getByLabel("Nơi đi").fill("Tokyo");
  await page.getByLabel("Nơi đến").fill("Los Angeles");
  await page.getByLabel("Có giờ Khởi hành").check();
  await page.getByLabel("Có giờ Đến nơi").check();
  await page.getByLabel("Múi giờ Đến nơi").fill("America/Los_Angeles");
  await page.getByLabel("Khởi hành", { exact: true }).fill("2027-05-10T18:00");
  await page.getByLabel("Đến nơi", { exact: true }).fill("2027-05-10T13:00");
  await page
    .getByLabel("Đặt chỗ liên kết")
    .selectOption({ label: "Pacific flight" });
  await save("Tokyo to LA");
  const clocks =
    /Tokyo 2027-05-10 18:00 Asia\/Tokyo.*Los Angeles 2027-05-10 13:00 America\/Los_Angeles/;
  await expect(page.getByText(clocks)).toBeVisible();
  const firstDay = (await detail()).days[0].id as string;
  expect(
    (
      await postTrip(page, {
        op: "activity.save",
        tripId,
        dayId: firstDay,
        title: "Asakusa morning",
        timing: {
          kind: "timed",
          timeZone: "Asia/Tokyo",
          startLocal: "2027-05-10T09:30",
        },
      })
    ).status(),
  ).toBe(200);
  const cdp = await page.context().newCDPSession(page);
  await cdp.send("Emulation.setTimezoneOverride", {
    timezoneId: "Europe/London",
  });
  await page.reload();
  await tab("Di chuyển");
  await expect(page.getByText(clocks)).toBeVisible();
  await tab("Lịch trình");
  await expect(page.getByText("2027-05-10 09:30 (Asia/Tokyo)")).toBeVisible();
  await tab("Chỗ ở");
  await add("First room", "Hotel");
  await page.getByLabel("Nhận phòng", { exact: true }).fill("2027-05-10");
  await page.getByLabel("Trả phòng", { exact: true }).fill("2027-05-09");
  await page.getByRole("button", { name: "Lưu dịch vụ" }).click();
  await expect(page.locator("form").getByRole("alert")).toContainText(
    "kết thúc",
  );
  await page.getByLabel("Trả phòng", { exact: true }).fill("2027-05-11");
  await save("First room");
  await add("Second room", "Hotel");
  await page.getByLabel("Nhận phòng", { exact: true }).fill("2027-05-11");
  await page.getByLabel("Trả phòng", { exact: true }).fill("2027-05-12");
  await save("Second room");
  await expect(page.getByRole("heading", { name: "First room" })).toBeVisible();
  await expect(page.getByRole("heading", { name: "Second room" })).toBeVisible();
  await tab("Đặt chỗ & tài liệu");
  const docs = origin + "/api/trips/documents";
  await page
    .getByLabel("Gắn tài liệu với")
    .selectOption({ label: "Pacific flight" });
  const file = page.getByLabel(/Tệp PDF/);
  const upload = async (buffer: Buffer) => {
    await file.setInputFiles({
      name: "private-tour.pdf",
      mimeType: "application/pdf",
      buffer,
    });
    const result = page.waitForResponse(
      (r) => r.url() === docs && r.request().method() === "POST",
    );
    await page.getByRole("button", { name: "Tải lên riêng tư" }).click();
    return result;
  };
  expect((await upload(Buffer.from("wrong file"))).status()).toBe(400);
  await expect(
    page.getByRole("heading", { name: "Pacific flight" }),
  ).toBeVisible();
  const response = await upload(pdf);
  expect(response.status()).toBe(200);
  const { id } = await response.json();
  const preview = docs + "?op=preview&id=" + id;
  const download = docs + "?op=download&id=" + id;
  expect((await page.request.get(preview)).status()).toBe(200);
  const b = pair.other;
  const cost = await postTrip(page, {
    op: "expense.create",
    tripId,
    source: tripId,
    title: "Solo ferry",
    amount: "373.91",
    currency: "USD",
    date: "2027-05-10",
    payer: "self",
    confirmed: true,
  });
  expect(cost.status()).toBe(200);
  const expense = (await cost.json()).id;
  const job = await postTrip(b, { op: "trip.export", tripId, confirmed: true });
  expect(job.status()).toBe(200);
  const exportUrl =
    origin + "/api/trips?view=export_download&job=" + (await job.json()).id;
  expect((await page.request.get(exportUrl)).status()).toBe(403);
  const denied = async () => {
    for (const url of [
      exportUrl,
      ...["recap", "preparation", "detail"].map(
        (view) => origin + "/api/trips?view=" + view + "&id=" + tripId,
      ),
    ]) {
      const response = await b.request.get(url);
      expect(response.status()).toBe(200);
      const data = await response.text();
      expect(data).not.toMatch(/private-tour|hidden-code|Solo ferry|373\.91/);
      expect(data).not.toContain(expense);
      expect(data).not.toContain(id);
      if (url === exportUrl) expect(data).toContain("Pacific flight");
    }
    for (const url of [preview, download])
      expect((await b.request.get(url)).status()).toBe(403);
    const summary = await b.request.get(
      origin + "/api/trips?view=logistics&id=" + tripId,
    );
    expect(summary.status()).toBe(200);
    expect(await summary.text()).not.toMatch(/private-tour|hidden-code/);
    expect(await summary.text()).not.toContain(id);
  };
  await denied();
  for (const text of ["private-tour", "hidden-code", "Solo ferry"]) {
    const search = await b.request.get(
      origin + "/api/trips?view=library&text=" + text,
    );
    expect(search.status()).toBe(200);
    expect((await search.json()).count).toBe(0);
  }
  await b.goto("/trips/" + tripId);
  await b.getByRole("tab", { name: "Đặt chỗ & tài liệu" }).click();
  await expect(
    b.getByRole("heading", { name: "Pacific flight" }),
  ).toBeVisible();
  await expect(b.getByText(/hidden-code|private-tour/)).toHaveCount(0);
  const object = (
    await pair.db.query(
      "SELECT object_key FROM travel_planner.documents WHERE id=$1",
      [id],
    )
  ).rows[0].object_key;
  expect(
    (
      await b.request.get(
        "http://127.0.0.1:55435/object/public/trip-documents/" + object,
      )
    ).ok(),
  ).toBe(false);
  const access = page.getByLabel("Quyền của người đồng hành");
  async function share(mode: string) {
    page.once("dialog", (d) => d.accept());
    await access.selectOption(mode);
    await expect(access).toHaveValue(mode);
  }
  await share("preview");
  expect((await b.request.get(preview)).status()).toBe(200);
  expect((await b.request.get(download)).status()).toBe(403);
  await share("download");
  const allowed = await b.request.get(download);
  expect(allowed.status()).toBe(200);
  expect(allowed.headers()["content-disposition"]).toMatch(/^attachment/);
  expect((await allowed.body()).equals(pdf)).toBe(true);
  await share("private");
  await denied();
  await share("download");
  const current = await detail();
  expect(
    (
      await postTrip(page, {
        op: "trip.revoke",
        id: tripId,
        version: current.version,
        grant: current.grant.id,
        confirmed: true,
      })
    ).status(),
  ).toBe(200);
  expect((await b.request.get(preview)).status()).toBe(403);
  expect((await b.request.get(exportUrl)).status()).toBe(403);
  await grant();
  await denied();
  expect(
    (
      await b.request.post(docs, {
        headers: {
          origin,
          "X-Command-Id": randomUUID(),
          "X-Trip-Id": tripId,
          "X-File-Name": "wrong.pdf",
          "Content-Type": "application/pdf",
        },
        data: Buffer.from("invalid"),
      })
    ).status(),
  ).toBe(400);
});
