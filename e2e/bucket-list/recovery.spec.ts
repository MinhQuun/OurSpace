import { expect } from "@playwright/test";
import { randomUUID } from "node:crypto";
import { test, create, btn, commit, endpoint } from "./fixture";
import { addGoal, getItem, shareGoal, viewGoal } from "./goal-fixture";
import { attachPhoto } from "./media-fixture";

test("Search, Insights, Export và thông báo BG-13 bảo vệ dữ liệu Private", async ({
  page,
  pair,
}) => {
  const { other } = pair;
  const secretTitle = "Kế hoạch bí mật biển";
  const secretGoal = await addGoal(page, {
    method: "numeric",
    target: 10,
    current: 10,
    unit: "lần",
  });
  await page.getByRole("button", { name: "Chỉnh sửa" }).click();
  await page.getByLabel("Tên mục tiêu").fill(secretTitle);
  await page.getByRole("checkbox", { name: /Tôi hiểu thay đổi/ }).check();
  await commit(page, "Lưu");
  await btn(page, "Quản lý mục tiêu");
  await page.getByLabel("Tên mốc").fill("Mốc biển riêng");
  await commit(page, "Thêm mốc");
  await expect(page.getByText(/Chưa liên kết quỹ tiết kiệm/)).toBeVisible();
  await expect(page.getByRole("link", { name: "Quản lý quỹ tại M07" })).toHaveAttribute("href", "/budget-savings");
  await expect(page.getByRole("region", { name: "Tiến độ tiết kiệm" })).not.toContainText("VND");

  const shared = await create(page, "wish", "Đi ngắm trăng");
  await viewGoal(page, shared);
  await shareGoal(page, "viewer");

  await viewGoal(page, secretGoal);
  await page.getByRole("button", { name: "← Danh sách" }).click();
  await page.getByLabel("Tìm kiếm").fill("Mốc biển riêng");
  await expect(page.getByText(secretTitle)).toBeVisible();
  await expect(page.getByText("1 kết quả")).toBeVisible();

  await other.goto("/bucket-list");
  await other.getByLabel("Tìm kiếm").fill("Mốc biển riêng");
  await expect(other.getByText("0 kết quả")).toBeVisible();
  await expect(other.getByText(secretTitle)).toHaveCount(0);

  await other.getByRole("button", { name: "Thống kê" }).click();
  const insights = other.getByRole("region", { name: "Thống kê theo quyền" });
  await expect(insights).toBeVisible();
  await expect(
    insights.getByRole("button", { name: /Ước muốn.*1/ }),
  ).toBeVisible();
  await expect(
    insights.getByRole("button", { name: /Mục tiêu đang thực hiện.*0/ }),
  ).toBeVisible();

  await other.getByRole("button", { name: "Xuất JSON theo quyền" }).click();
  const exportRegion = other.getByRole("region", {
    name: "Xuất dữ liệu có cấu trúc",
  });
  await exportRegion.getByRole("button", { name: "Tạo bản xuất JSON" }).click();
  const downloadLink = exportRegion.getByRole("link", { name: "Tải tệp JSON" });
  await expect(downloadLink).toBeVisible();
  const href = (await downloadLink.getAttribute("href"))!;
  const jobId = new URL(href, endpoint).searchParams.get("job")!;
  expect(jobId).toBeTruthy();
  const beforeRevoke = await other.request.get(
    endpoint + "?view=export&job=" + jobId,
  );
  expect(beforeRevoke.status()).toBe(200);
  const beforeText = await beforeRevoke.text();
  expect(beforeText).toContain(shared);
  expect(beforeText).not.toContain(secretGoal);
  expect(beforeText).not.toContain(secretTitle);

  await viewGoal(page, shared);
  await commit(page, "Thu hồi quyền");
  const afterRevoke = await other.request.get(
    endpoint + "?view=export&job=" + jobId,
  );
  expect(afterRevoke.status()).toBe(200);
  expect(await afterRevoke.text()).not.toContain(shared);
  expect(
    (await page.request.get(endpoint + "?view=export&job=" + jobId)).status(),
  ).toBe(403);
});

test("S08 · Lưu trữ, thùng rác 30 ngày và khôi phục cảnh báo nguồn mất", async ({
  page,
  pair,
}) => {
  const { db, hashes } = pair;
  const trip = (
    await db.query(
      "SELECT app_internal.write_travel_planner($1,$2,jsonb_build_object('op','trip.create','title','Chuyến đi S08','status','planning','dateCertainty','unknown')) AS id",
      [hashes[0], randomUUID()],
    )
  ).rows[0].id as string;
  const id = await addGoal(page, {
    method: "linked",
    metric: "trip",
    sourceId: trip,
  });
  const media = await attachPhoto(page);
  await page.getByLabel("Hạn mục tiêu").count();

  await commit(page, "Lưu trữ");
  await expect(page.getByText("Đã lưu trữ")).toBeVisible();
  await commit(page, "Bỏ lưu trữ");

  page.once("dialog", (dialog) => dialog.accept());
  await commit(page, "Đưa vào thùng rác");
  await page.getByRole("button", { name: "Thùng rác" }).click();
  await page
    .getByRole("button", { name: /Mục tiêu liên kết|Mục tiêu/ })
    .first()
    .click();
  await expect(
    page.getByRole("note").filter({ hasText: /Giữ ít nhất 30 ngày/ }),
  ).toBeVisible();
  await expect(page.getByRole("button", { name: "Ẩn khỏi Thùng rác" })).toHaveCount(
    0,
  );
  expect(
    (await db.query("SELECT id FROM travel_planner.trips WHERE id=$1", [trip]))
      .rows,
  ).toEqual([{ id: trip }]);
  expect(
    (await db.query("SELECT id FROM media_library.media WHERE id=$1", [media]))
      .rows,
  ).toEqual([{ id: media }]);

  await db.query(
    "UPDATE account_platform.resources SET deleted_at=clock_timestamp() WHERE id=$1",
    [media],
  );
  await commit(page, "Khôi phục");
  await expect(
    page.getByText(
      /Một số liên kết nguồn không còn khả dụng sau khi khôi phục/,
    ),
  ).toBeVisible();
  const restored = await getItem(page, id);
  expect(restored.pins?.some((p) => p.unavailable)).toBe(true);
  expect(restored.goal?.linked?.id).toBe(trip);
});
