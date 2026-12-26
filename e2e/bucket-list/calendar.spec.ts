import { expect } from "@playwright/test";
import { randomUUID } from "node:crypto";
import { btn, commit, test } from "./fixture";
import { addGoal, getItem, viewGoal } from "./goal-fixture";

test("S06 · đổi hạn, xử lý xung đột, thử lại và xóa sự kiện", async ({
  page,
  pair,
}) => {
  const { db, hashes, accounts } = pair;
  const goal = await addGoal(page, {
    title: "Sự kiện riêng",
    deadline: "2027-01-01",
  });
  await commit(page, "Thêm hạn mục tiêu vào lịch riêng");
  const calendar = async () => (await getItem(page, goal)).calendar![goal];
  const id = (await calendar()).id;
  async function update(day: string) {
    await btn(page, "Chỉnh sửa").click();
    await page.getByLabel("Hạn mục tiêu (tùy chọn)").fill(day);
  }
  for (const day of ["2027-01-02", "2027-01-03"]) {
    await update(day);
    await commit(page, "Lưu");
    await expect(
      page.getByRole("link", { name: "Xem lịch ngày " + day }),
    ).toHaveAttribute("href", "/calendar/events/" + id);
  }
  expect(
    (
      await db.query(
        "SELECT id FROM couple_calendar.events WHERE owner_id=$1",
        [accounts[0]],
      )
    ).rows,
  ).toEqual([{ id }]);
  await db.query(
    `SELECT app_internal.edit_calendar_event($1,$2,$3,3,
    'Hạn riêng','personal',NULL,true,'2027-02-01'::date,NULL,NULL,NULL,NULL,NULL,NULL,NULL,NULL,'{}'::jsonb)`,
    [hashes[0], randomUUID(), id],
  );
  await viewGoal(page, goal);
  await expect(page.getByText(/Ngày trên lịch đã thay đổi/)).toBeVisible();
  await update("2027-01-04");
  await btn(page, "Lưu").click();
  await expect(page.getByRole("status")).toHaveText(
    "Đã lưu mục tiêu. Kiểm tra liên kết lịch.",
  );
  await expect(page.getByText(/Chưa đồng bộ với lịch/)).toBeVisible();
  expect(await calendar()).toMatchObject({
    id,
    state: "pending",
    date: "2027-02-01",
  });
  page.once("dialog", (d) => d.accept());
  await commit(page, "Đồng bộ lại hạn mục tiêu");
  expect(await calendar()).toMatchObject({
    id,
    state: "synced",
    date: "2027-01-04",
  });
  await db.query(
    "SELECT app_internal.trash_calendar_event($1,$2,$3,5,'event',true)",
    [hashes[0], randomUUID(), id],
  );
  await viewGoal(page, goal);
  await expect(page.getByText("Sự kiện không còn khả dụng.")).toBeVisible();
  await expect(page.getByText("Hạn: 2027-01-04")).toBeVisible();
  page.once("dialog", (d) => d.accept());
  await commit(page, "Gỡ lịch hạn mục tiêu");
  await expect(btn(page, "Thêm hạn mục tiêu vào lịch riêng")).toBeVisible();
  expect(await calendar()).toBeUndefined();
});
