import { randomUUID } from "node:crypto";
import { readFile } from "node:fs/promises";
import {
  test,
  expect,
  createTripApi,
  createPlaceApi,
  origin,
  postTrip,
} from "./fixture";

test("Export, archive, restore privately after loss of Place, hide the trip without deleting its document", async ({
  page,
  pair,
}) => {
  const title = "Autumn recovery";
  const tripId = await createTripApi(page, {
    title,
    status: "planning",
    dateCertainty: "unknown",
  });
  const placeId = await createPlaceApi(page, "Hilltop");
  const activity = await postTrip(page, {
    op: "activity.save",
    tripId,
    title: "Viewpoint",
    placeId,
  });
  expect(activity.status()).toBe(200);
  const activityId = (await activity.json()).id;
  const detail = origin + "/api/trips?view=detail&id=" + tripId;
  expect(
    (
      await postTrip(page, {
        op: "trip.grant",
        id: tripId,
        version: (await (await page.request.get(detail)).json()).version,
        role: "viewer",
        space: pair.space,
        recipient: pair.accounts[1],
        confirmed: true,
      })
    ).status(),
  ).toBe(200);
  expect((await pair.other.request.get(detail)).status()).toBe(200);
  const content = Buffer.from("Synthetic boarding instructions");
  const response = await page.request.post(origin + "/api/trips/documents", {
    headers: {
      origin,
      "X-Trip-Id": tripId,
      "X-Command-Id": randomUUID(),
      "Content-Type": "text/plain",
      "X-File-Name": "boarding.txt",
    },
    data: content,
  });
  expect(response.status()).toBe(200);
  const doc = (await response.json()).id;
  const bytes = origin + "/api/trips/documents?op=download&id=" + doc;
  const { object_key } = (
    await pair.db.query(
      "SELECT object_key FROM travel_planner.documents WHERE id=$1",
      [doc],
    )
  ).rows[0];
  const address = "/trips/" + tripId;
  await page.goto(address);
  const confirm = async (name: string) => {
    page.once("dialog", (d) => d.accept());
    await page.getByRole("button", { name, exact: true }).click();
  };
  const download = page.waitForEvent("download");
  await confirm("Xuất JSON");
  const exported = JSON.parse(
    await readFile(await (await download).path(), "utf8"),
  );
  expect(exported.activities[0]).toMatchObject({
    id: activityId,
    place: { id: placeId, name: "Hilltop" },
  });
  expect(JSON.stringify(exported)).not.toContain("boarding.txt");
  await confirm("Lưu trữ");
  await expect(page.getByRole("button", { name: "Bỏ lưu trữ" })).toBeVisible();
  await page.goto("/trips");
  await page.getByRole("tab", { name: "Đã lưu trữ" }).click();
  await page.getByText(title, { exact: true }).click();
  await confirm("Bỏ lưu trữ");
  await expect(
    page.getByRole("button", { name: "Lưu trữ", exact: true }),
  ).toBeVisible();
  const trash = async () => {
    await confirm("Chuyển vào Thùng rác");
    await expect(page).toHaveURL(/account\/trash/);
    await expect(page.getByText(title, { exact: true })).toBeVisible();
    expect((await page.request.get(bytes)).status()).toBe(403);
  };
  await trash();
  const lost = await page.request.post(origin + "/api/places", {
    headers: { origin },
    data: {
      op: "place.trash",
      id: placeId,
      commandId: randomUUID(),
      version: 1,
      confirmed: true,
    },
  });
  expect(lost.status()).toBe(200);
  const row = page.getByRole("listitem").filter({ hasText: title });
  await row.getByRole("button", { name: "Khôi phục" }).click();
  await expect(page.getByText("Đã khôi phục nội dung.")).toBeVisible();
  await page.goto(address);
  await expect(page.getByText(/Một số liên kết khi khôi phục/)).toBeVisible();
  expect((await pair.other.request.get(detail)).status()).toBe(403);
  expect((await (await page.request.get(bytes)).body()).equals(content)).toBe(
    true,
  );
  const plan = await page.request.get(
    origin + "/api/trips?view=itinerary&id=" + tripId,
  );
  expect((await plan.json()).activities[0]).toMatchObject({
    id: activityId,
    place: { unavailable: true },
  });
  await trash();
  await expect(row.getByRole("button", { name: "Ẩn khỏi Thùng rác" })).toBeDisabled();
  await pair.db.query(
    "UPDATE account_platform.trashed_items SET trashed_at=now()-interval '32 days', expires_at=now()-interval '2 days' WHERE source_id=$1 AND state='trashed'",
    [tripId],
  );
  await page.reload();
  await expect(row.getByRole("button", { name: "Khôi phục" })).toBeDisabled();
  page.once("dialog", (d) => d.accept());
  await row.getByRole("button", { name: "Ẩn khỏi Thùng rác" }).click();
  await expect(row).toHaveCount(0);
  expect((await page.request.get(detail)).status()).toBe(403);
  const pending = async () =>
    (
      await pair.db.query(
        "SELECT object_key FROM travel_planner.document_cleanup WHERE object_key=$1",
        [object_key],
      )
    ).rowCount;
  expect(await pending()).toBe(0);
  const retained = await pair.db.query(
    "SELECT id FROM travel_planner.documents WHERE object_key=$1 AND is_ready",
    [object_key],
  );
  expect(retained.rowCount).toBe(1);
  await page.reload();
  await expect(row).toHaveCount(0);
  expect(
    (
      await pair.db.query("SELECT id FROM food_places.places WHERE id=$1", [
        placeId,
      ])
    ).rowCount,
  ).toBe(1);
});
