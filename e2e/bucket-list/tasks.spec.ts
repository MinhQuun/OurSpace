import { expect } from "@playwright/test";
import { btn, commit, post, test, endpoint } from "./fixture";
import {
  addGoal,
  getItem,
  viewGoal,
  prepareTask,
  shareGoal,
} from "./goal-fixture";

test("S07 · hai phiên thêm việc, tranh chấp chỉ tiêu và thu hồi Editor", async ({
  page,
  pair,
}) => {
  const b = pair.other;
  const id = await addGoal(page, {
    method: "numeric",
    unit: "km",
    target: 12,
    current: 1,
  });
  await shareGoal(page);
  await viewGoal(b, id);
  await Promise.all([prepareTask(page, "Chạy"), prepareTask(b, "Đi bộ")]);
  await Promise.all([
    commit(page, "Thêm công việc"),
    commit(b, "Thêm công việc"),
  ]);
  const tasks = (await getItem(page, id)).goal!.tasks!;
  expect(tasks.map((t) => t.title).sort()).toEqual(["Chạy", "Đi bộ"].sort());
  expect(new Set(tasks.map((t) => t.id)).size).toBe(2);
  await viewGoal(page, id);
  await commit(page, "Xuống " + tasks[0].title);
  expect((await getItem(page, id)).goal!.tasks!.map((t) => t.id)).toEqual(
    tasks.map((t) => t.id).reverse(),
  );
  for (const [client, target] of [
    [page, "15"],
    [b, "20"],
  ] as const) {
    await viewGoal(client, id);
    await btn(client, "Chỉnh sửa").click();
    await client.getByLabel("Mục tiêu", { exact: true }).fill(target);
    await client.getByLabel(/Tôi hiểu thay đổi/).check();
  }
  await commit(page, "Lưu");
  const error = async (status: number) => {
    const response = b.waitForResponse(
      (r) => r.url() === endpoint && r.request().method() === "POST",
    );
    await btn(b, "Lưu").click();
    expect((await response).status()).toBe(status);
    await expect(b.locator("main [role=alert]")).toContainText(
      "Chưa xác nhận lưu",
    );
    await expect(b.getByLabel("Mục tiêu", { exact: true })).toHaveValue("20");
  };
  await error(409);
  await commit(page, "Thu hồi quyền");
  await error(403);
  expect((await getItem(page, id)).goal?.target).toBe(15);
});

test("Mốc, phân công Contributor, Undo và chuyển lên Goal giữ ID", async ({
  page,
  pair,
}) => {
  const b = pair.other;
  const id = await addGoal(page);
  await shareGoal(page, "contributor");
  await page.getByLabel("Tên mốc", { exact: true }).fill("Xuất phát");
  await commit(page, "Thêm mốc");
  const form = await prepareTask(page, "Mang nước", true);
  await form.getByLabel("Thuộc mốc").selectOption({ label: "Xuất phát" });
  await commit(page, "Thêm công việc");
  await viewGoal(b, id);
  const item = await getItem(b, id);
  expect(item.role).toBe("contributor");
  const task = item.goal!.tasks![0];
  expect(task.assignedToMe).toBe(true);
  expect(task.milestoneId).toBeTruthy();
  expect(
    (
      await post(b, {
        id,
        version: item.version,
        op: "goal.edit",
        title: "Không được",
        method: "numeric",
      })
    ).status(),
  ).toBe(403);
  await commit(b, "Hoàn thành Mang nước");
  await commit(b, "Hoàn tác Mang nước");
  await viewGoal(page, id);
  await btn(page, "Xóa mốc Xuất phát").click();
  await page.getByLabel("Xử lý công việc trong mốc").selectOption("detach");
  await commit(page, "Xác nhận xóa mốc");
  expect((await getItem(page, id)).goal?.tasks?.[0]).toMatchObject({
    id: task.id,
    milestoneId: null,
    status: "todo",
    completedAt: null,
  });
  await commit(page, "Bỏ qua Mang nước");
  await expect(page.getByText("Tiến độ: 0/1 công việc")).toBeVisible();
  await commit(page, "Ngoài phạm vi Mang nước");
  await expect(
    page.getByText("Chưa có công việc để tính tiến độ."),
  ).toBeVisible();
  expect(
    await page.evaluate(
      () => document.documentElement.scrollWidth <= window.innerWidth,
    ),
  ).toBe(true);
});

test("EX45 · sắp xếp qua trang giữ đủ mã và tìm được mục thứ 101", async ({
  page,
  pair,
}) => {
  const id = await addGoal(page);
  await pair.db.query(
    `INSERT INTO bucket_list.tasks(goal_id,title,position)
    SELECT $1, 'Việc '||n, n FROM generate_series(1,21) n`,
    [id],
  );
  await pair.db.query(
    `INSERT INTO bucket_list.milestones(goal_id,title,position)
    SELECT $1, 'Mốc '||n, n FROM generate_series(1,21) n`,
    [id],
  );
  const before = (await getItem(page, id)).goal!.tasks!.map((t) => t.id);
  await viewGoal(page, id);
  await expect(btn(page, "Xuống Việc 21")).toHaveCount(0);
  await commit(page, "Xuống Việc 20");
  await btn(page, "Xem thêm công việc (20/21)").click();
  await expect(btn(page, "Lên Việc 20")).toBeVisible();
  expect((await getItem(page, id)).goal!.tasks!.map((t) => t.id)).toEqual([
    ...before.slice(0, 19),
    before[20],
    before[19],
  ]);
  await btn(page, "Xem thêm mốc").click();
  await expect(btn(page, "Xóa mốc Mốc 21")).toBeVisible();
  await pair.db.query(
    `WITH created AS (
    INSERT INTO account_platform.resources(id,module,kind,owner_id)
    SELECT gen_random_uuid(),'M06','wish',$1 FROM generate_series(1,101)
    RETURNING id)
    INSERT INTO bucket_list.items(id,title,status)
    SELECT id,'Danh sách dài '||row_number() OVER (), 'wishlisted' FROM created`,
    [pair.accounts[0]],
  );
  await page.goto("/bucket-list");
  await page.getByLabel("Tìm kiếm").fill("Danh sách dài");
  await expect(page.getByText("101 kết quả", { exact: true })).toBeVisible();
  for (let offset = 12; offset <= 96; offset += 12) {
    await btn(page, "Trang sau").click();
    await expect(
      page.getByText(`${offset + 1}–${Math.min(101, offset + 12)} / 101`),
    ).toBeVisible();
  }
  await expect(btn(page, "Trang sau")).toBeDisabled();
  await btn(page, "Trang trước").click();
  await expect(page.getByText("85–96 / 101")).toBeVisible();
});
