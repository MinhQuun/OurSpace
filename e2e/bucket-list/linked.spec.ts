import { expect } from "@playwright/test";
import { btn, commit, test, endpoint } from "./fixture";
import { getItem, addGoal, shareGoal, viewGoal } from "./goal-fixture";
import {
  createPlaceApi,
  createTripApi,
  origin,
  postTrip,
} from "../travel-planner/fixture";
import { write } from "../food-places/fixture";

test("S03 · hai địa điểm, ba lần ghé và xóa lượt lặp", async ({
  page,
  pair,
}) => {
  void pair;
  const p = await createPlaceApi(page, "Vườn trà");
  const q = await createPlaceApi(page, "Quán cây");
  const visit = (place: string) =>
    write(page, { op: "visit", date: "2026-12-01", place });
  await visit(p);
  await visit(q);
  const repeated = await visit(p);
  const linked = {
    method: "linked",
    target: 4,
    from: "2026-01-01",
    until: "2026-12-31",
  };
  const places = await addGoal(page, {
    ...linked,
    title: "Nơi từng đến",
    metric: "places",
  });
  const value = (pattern: RegExp) =>
    expect(page.getByText(pattern)).toBeVisible();
  await value(/2\/4 · Số địa điểm khác nhau · nguồn M03/);
  const visits = await addGoal(page, {
    ...linked,
    title: "Lượt ghé",
    metric: "visits",
  });
  await value(/3\/4 · Số lần ghé thăm · nguồn M03/);
  await write(page, {
    op: "visit.delete",
    id: repeated,
    version: 1,
    confirmed: true,
  });
  await viewGoal(page, visits);
  await value(/2\/4 · Số lần ghé thăm · nguồn M03/);
  await viewGoal(page, places);
  await value(/2\/4 · Số địa điểm khác nhau · nguồn M03/);
  await page.context().setOffline(true);
  await expect(page.getByText(/2\/4 · Số địa điểm khác nhau/)).toHaveCount(0);
  await page.context().setOffline(false);
  await value(/2\/4 · Số địa điểm khác nhau · nguồn M03/);
});

test("M04 · Trip hoàn thành chờ xác nhận, thu hồi quyền nguồn ẩn dữ liệu", async ({
  page,
  pair,
}) => {
  const { other } = pair;
  const trip = await createTripApi(page, {
    title: "Cầu gió",
    status: "planning",
    dateCertainty: "confirmed",
    startDate: "2026-11-01",
    endDate: "2026-11-02",
  });
  await page.goto("/bucket-list");
  await btn(page, "+ Tạo mục tiêu").click();
  await page.getByLabel("Tên mục tiêu").fill("Mùa thu");
  await page.getByLabel("Phương pháp đo").selectOption("linked");
  await page.getByLabel("Nguồn dữ liệu").selectOption("trip");
  await page.getByLabel("Chuyến đi M04").selectOption(trip);
  await page.getByLabel("Kích hoạt ngay sau khi lưu").check();
  const goal = await commit(page, "Lưu");
  await expect(
    page.getByText(/Cầu gió · Đang lên kế hoạch · Trạng thái/),
  ).toBeVisible();
  await shareGoal(page);
  const detail = async () =>
    (
      await page.request.get(origin + "/api/trips?view=detail&id=" + trip)
    ).json();
  const change = async (op: string, fields: Record<string, unknown>) => {
    expect(
      (
        await postTrip(page, {
          op,
          id: trip,
          version: (await detail()).version,
          confirmed: true,
          ...fields,
        })
      ).status(),
    ).toBe(200);
  };
  await change("trip.status", { status: "completed" });
  expect((await getItem(page, goal)).goal).toMatchObject({
    state: "active",
    ready: true,
  });
  await change("trip.grant", {
    role: "viewer",
    recipient: pair.accounts[1],
    space: pair.space,
  });
  await viewGoal(other, goal);
  await expect(
    other.getByText(/Cầu gió · Đã hoàn thành · Trạng thái/),
  ).toBeVisible();
  await change("trip.revoke", { grant: (await detail()).grant.id });
  await other.evaluate(() => window.dispatchEvent(new Event("focus")));
  await expect(other.getByText(/Chưa cập nhật được từ nguồn/)).toBeVisible();
  const hidden = await getItem(other, goal);
  expect(hidden.goal?.linked).toMatchObject({ unavailable: true });
  expect(JSON.stringify(hidden)).not.toContain(trip);
  expect(JSON.stringify(hidden)).not.toContain("Cầu gió");
  expect(
    await (
      await other.request.get(endpoint + "?view=sources&kind=trip")
    ).json(),
  ).toEqual([]);
  await viewGoal(other, goal);
  await expect(other.locator("main")).not.toContainText("Cầu gió");
  await btn(other, "Chỉnh sửa").click();
  await expect(other.getByLabel("Chuyến đi M04")).toHaveValue("missing");
  await other.getByLabel("Tên mục tiêu").fill("Mùa thu mới");
  await commit(other, "Lưu");
  expect(JSON.stringify(await getItem(other, goal))).not.toContain(trip);
  const renamed = await getItem(page, goal);
  expect(renamed.title).toBe("Mùa thu mới");
  expect(renamed.goal?.linked?.id).toBe(trip);
});
