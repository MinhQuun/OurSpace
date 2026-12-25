import { randomUUID } from "node:crypto";
import { test, expect, create, write, confirmSave, button } from "./fixture";

test("Trip uses the Place ID and Visit expense retries without duplication", async ({
  page,
  pair,
}) => {
  const place = await create(page, "Trip garden");
  const trip = randomUUID();
  await pair.db.query(
    "INSERT INTO account_platform.resources(id,module,kind,owner_id) VALUES ($1,'M04','trip',$2)",
    [trip, pair.accounts[0]],
  );
  await pair.db.query(
    "INSERT INTO travel_planner.trips(id,title) VALUES ($1,'Weekend trip')",
    [trip],
  );
  await page.goto("/places?id=" + place);
  await button(page, "Chọn chuyến đi").click();
  await confirmSave(page, "Weekend trip");
  const stop = await pair.db.query(
    "SELECT place_id FROM travel_planner.trip_stops WHERE trip_id=$1",
    [trip],
  );
  expect(stop.rows).toEqual([{ place_id: place }]);
  const visits = await pair.db.query(
    "SELECT count(*)::int AS count FROM food_places.visits WHERE place_id=$1",
    [place],
  );
  expect(visits.rows[0].count).toBe(0);
  const visit = await write(page, { op: "visit", place, date: "2026-12-01" });
  await page.goto("/places/visits?id=" + visit);
  await page.getByLabel("Tên chi phí").fill("Lunch");
  await page.getByLabel("Số tiền").fill("600000");
  let interrupted = false;
  await page.route("**/api/places?*", async (route) => {
    const req = route.request();
    if (
      !interrupted &&
      req.method() === "POST" &&
      req.postDataJSON()?.op === "expense.create"
    ) {
      interrupted = true;
      const result = await route.fetch();
      expect(result.status()).toBe(200);
      await route.abort();
    } else await route.continue();
  });
  page.once("dialog", (dialog) => dialog.accept());
  await button(page, "Xác nhận chi phí cá nhân").click();
  await expect(page.getByRole("alert")).toBeVisible();
  page.once("dialog", (dialog) => dialog.accept());
  await button(page, "Xác nhận chi phí cá nhân").click();
  await expect(page.getByText("Lunch · 600000.00 VND")).toBeVisible();
  const expense = await pair.db.query(
    "SELECT count(*)::int AS count FROM budget_savings.expense_sources WHERE source_id=$1",
    [visit],
  );
  expect(expense.rows[0].count).toBe(1);
  await confirmSave(page, "Gỡ chi phí");
  await expect(page.getByText("Lunch · 600000.00 VND")).toHaveCount(0);
});
