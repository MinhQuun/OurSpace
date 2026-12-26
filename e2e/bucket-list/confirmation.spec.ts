import { expect } from "@playwright/test";
import { btn, commit, post, test } from "./fixture";
import { addGoal, addTask, getItem, viewGoal, shareGoal } from "./goal-fixture";

test("S02 · 3/3 vẫn chờ hai tài khoản xác nhận đúng phiên bản", async ({
  page,
  pair,
}) => {
  const b = pair.other;
  await page.goto("/bucket-list");
  await btn(page, "+ Tạo mục tiêu").click();
  await page.getByLabel("Tên mục tiêu").fill("Đỉnh núi");
  await page.getByLabel("Phương pháp đo").selectOption("checklist");
  await page.getByLabel("Tiêu chí hoàn thành").fill("Chuẩn bị đủ hành lý");
  await page.getByLabel("Cách xác nhận hoàn thành").selectOption("both");
  await page.getByLabel("Kích hoạt ngay sau khi lưu").check();
  const id = await commit(page, "Lưu");
  await shareGoal(page);
  for (const title of ["Vé", "Lều", "Nước"]) {
    await addTask(page, title);
    await commit(page, "Hoàn thành " + title);
  }
  await expect(page.getByText("Tiến độ: 3/3 công việc")).toBeVisible();
  const item = await getItem(page, id);
  expect(item.goal?.state).toBe("active");
  expect(item.achievements).toEqual([]);
  expect(
    (
      await post(page, {
        id,
        op: "goal.confirm",
        version: item.version,
        actorId: pair.accounts[1],
      })
    ).status(),
  ).toBe(403);
  await commit(page, "Xác nhận hoàn thành");
  await expect(page.getByText(/Bạn đã xác nhận phiên bản/)).toBeVisible();
  const one = await getItem(b, id);
  expect(one.goal?.state).toBe("active");
  expect(one.goal?.confirmations?.map((c) => c.actorId)).toEqual([
    pair.accounts[0],
  ]);
  await viewGoal(b, id);
  await commit(b, "Xác nhận hoàn thành");
  await expect(b.getByText(/Đã hoàn thành · Danh sách/)).toBeVisible();
  const done = await getItem(page, id);
  expect(done.goal?.confirmations?.map((c) => c.actorId).sort()).toEqual(
    [...pair.accounts].sort(),
  );
  expect(done.goal?.state).toBe("completed");
  expect(done.achievements).toEqual([]);
});

test("S05 · gia hạn từ 12 lên 20 giữ nguyên thành tựu và lịch sử", async ({
  page,
  pair,
}) => {
  const id = await addGoal(page, {
    method: "numeric",
    target: 12,
    current: 12,
    unit: "cuốn",
  });
  await shareGoal(page);
  await viewGoal(pair.other, id);
  await expect(btn(pair.other, "Xác nhận hoàn thành")).toHaveCount(0);
  await commit(page, "Xác nhận hoàn thành");
  await page.getByLabel("Tên thành tựu").fill("Đủ sách");
  await page.getByLabel("Ngày đạt").fill("2026-04-01");
  await commit(page, "Lưu thành tựu");
  const before = (await getItem(page, id)).achievements;
  expect(before).toHaveLength(1);
  await page.getByLabel("Mục tiêu mới").fill("20");
  await commit(page, "Mở lại mục tiêu");
  await expect(page.getByText("Tiến độ: 12/20 cuốn")).toBeVisible();
  await expect(page.getByText("Kết quả đã đạt · 12/12 cuốn")).toBeVisible();
  const after = await getItem(page, id);
  expect(after.goal).toMatchObject({
    definition: 2,
    ready: false,
    state: "active",
    confirmations: [],
  });
  expect(after.achievements).toEqual(before);
  await expect(btn(page, "Xác nhận hoàn thành")).toHaveCount(0);
  await commit(page, "Xóa thành tựu Đủ sách");
  expect((await getItem(page, id)).achievements).toEqual([]);
});

test("Đổi điều kiện và undo làm mất hiệu lực xác nhận đang chờ", async ({
  page,
  pair,
}) => {
  const id = await addGoal(page, { confirmationMode: "both" });
  await shareGoal(page);
  await addTask(page, "Gói quà");
  await commit(page, "Hoàn thành Gói quà");
  await commit(page, "Xác nhận hoàn thành");
  const stale = await getItem(pair.other, id);
  await commit(page, "Hoàn tác Gói quà");
  await commit(page, "Hoàn thành Gói quà");
  expect(
    (
      await post(pair.other, { id, op: "goal.confirm", version: stale.version })
    ).status(),
  ).toBe(409);
  await viewGoal(pair.other, id);
  await commit(pair.other, "Xác nhận hoàn thành");
  const current = await getItem(page, id);
  expect(current.goal?.state).toBe("active");
  expect(current.goal?.confirmations?.map((c) => c.actorId)).toEqual([
    pair.accounts[1],
  ]);
});
