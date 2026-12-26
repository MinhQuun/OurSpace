import { expect } from "@playwright/test";
import { test, btn, commit, endpoint, post } from "./fixture";

test("Numeric Goal: nháp, kiểm tra Active, vượt đích, Pause/Resume, xung đột và phiên bản định nghĩa", async ({
  page,
  pair,
}) => {
  const b = pair.other;
  await page.goto("/bucket-list");
  await btn(page, "+ Tạo mục tiêu").click();
  await expect(
    page.getByRole("heading", { name: "Tạo mục tiêu", exact: true }),
  ).toBeVisible();
  await btn(page, "Lưu").click();
  await expect(page.locator("main [role=alert]")).toHaveText("Cần nhập tên mục tiêu.");
  await page.getByLabel("Tên mục tiêu").fill("Đọc sách");
  await page.getByLabel("Mục tiêu", { exact: true }).fill("12");
  await page.getByLabel("Đơn vị đo").fill("cuốn");
  await page.getByLabel("Giá trị hiện tại").fill("0");
  const goal = await commit(page, "Lưu");
  await expect(page.getByRole("heading", { name: "Đọc sách" })).toBeVisible();
  await expect(
    page.getByText(/Bản nháp · Định lượng · phiên bản định nghĩa 1/),
  ).toBeVisible();
  await expect(page.getByText("Tiến độ: 0/12 cuốn")).toBeVisible();

  await btn(page, "Chỉnh sửa").click();
  await page.getByLabel("Mục tiêu", { exact: true }).fill("0");
  await page.getByLabel("Kích hoạt ngay sau khi lưu").check();
  const rejected = page.waitForResponse(
    (response) =>
      response.url() === endpoint && response.request().method() === "POST",
  );
  await btn(page, "Lưu").click();
  expect((await rejected).status()).toBe(400);
  await expect(page.locator("main [role=alert]")).toContainText(
    "Hãy kiểm tra lại dữ liệu đã nhập.",
  );
  await expect(page.getByLabel("Mục tiêu", { exact: true })).toHaveValue("0");
  await page.getByLabel("Mục tiêu", { exact: true }).fill("12");
  await commit(page, "Lưu");
  await expect(
    page.getByText(/Đang thực hiện · Định lượng · phiên bản định nghĩa 1/),
  ).toBeVisible();
  await expect(page.getByText("Tiến độ: 0/12 cuốn")).toBeVisible();

  await page.getByLabel("Quyền của Nam").selectOption("editor");
  await commit(page, "Chia sẻ với Nam");
  const goalUrl = "/bucket-list?id=" + goal;
  await b.goto(goalUrl);
  await expect(b.getByRole("heading", { name: "Đọc sách" })).toBeVisible();
  await b.getByLabel("Giá trị hiện tại").fill("14");
  await b.getByLabel("Lý do (tùy chọn)").fill("Vượt chỉ tiêu");
  await commit(b, "Cập nhật tiến độ");
  await expect(b.getByText("Tiến độ: 14/12 cuốn")).toBeVisible();
  await expect(b.getByText(/Đã đạt chỉ tiêu/)).toBeVisible();
  await expect(b.locator("progress")).toHaveAttribute("value", "100");
  await expect(
    b.getByText(/Đang thực hiện · Định lượng · phiên bản định nghĩa 1/),
  ).toBeVisible();

  await page.getByLabel("Giá trị hiện tại").fill("7");
  const conflict = page.waitForResponse(
    (response) =>
      response.url() === endpoint && response.request().method() === "POST",
  );
  await btn(page, "Cập nhật tiến độ").click();
  expect((await conflict).status()).toBe(409);
  await expect(page.locator("main [role=alert]")).toContainText(
    "Phiên bản đã thay đổi. Hãy kiểm tra lại trước khi lưu.",
  );
  await expect(page.getByRole("status")).not.toHaveText("Đã lưu");
  page.once("dialog", (dialog) => dialog.accept());
  await btn(page, "Tải lại").click();
  await expect(page.getByText("Tiến độ: 14/12 cuốn")).toBeVisible();
  await page.getByLabel("Giá trị hiện tại").fill("7");
  await page.getByLabel("Lý do (tùy chọn)").fill("Sửa dữ liệu");
  await commit(page, "Cập nhật tiến độ");
  await expect(page.getByText("Tiến độ: 7/12 cuốn")).toBeVisible();
  await page.locator("summary", { hasText: "Lịch sử" }).click();
  const history = page.locator("details p").filter({ hasText: "Sửa dữ liệu" });
  await expect(history).toContainText("goal.progress");
  await expect(history).toContainText("14");
  await expect(history).toContainText("7");

  await commit(page, "Tạm dừng");
  await expect(page.getByText(/Tạm dừng · Định lượng/)).toBeVisible();
  await expect(page.getByLabel("Giá trị hiện tại")).toHaveCount(0);
  await commit(page, "Tiếp tục thực hiện");
  await expect(btn(page, "Tạm dừng")).toBeVisible();

  await btn(page, "Chỉnh sửa").click();
  await page.getByLabel("Mục tiêu", { exact: true }).fill("20");
  const confirmation = page.waitForResponse(
    (response) =>
      response.url() === endpoint && response.request().method() === "POST",
  );
  await btn(page, "Lưu").click();
  expect((await confirmation).status()).toBe(400);
  await expect(page.locator("main [role=alert]")).toContainText(
    "Hãy kiểm tra lại dữ liệu đã nhập.",
  );
  await page
    .getByLabel(/Tôi hiểu thay đổi định nghĩa/)
    .check();
  await page.getByLabel("Hạn mục tiêu (tùy chọn)").fill("2020-01-10");
  await commit(page, "Lưu");
  await expect(page.getByText("Tiến độ: 7/20 cuốn")).toBeVisible();
  await expect(
    page.getByText(/Đang thực hiện · Định lượng · phiên bản định nghĩa 2/),
  ).toBeVisible();
  await expect(page.getByText("Hạn: 2020-01-10")).toBeVisible();
  await expect(page.getByText(/Quá hạn dự kiến/)).toBeVisible();
  await expect(page.locator("progress")).toHaveAttribute("value", "35");

  await btn(page, "Chỉnh sửa").click();
  await page.getByLabel("Tên mục tiêu").fill("Đọc sách 2026");
  await page.getByLabel("Mô tả").fill("Mục tiêu năm");
  await commit(page, "Lưu");
  await expect(
    page.getByRole("heading", { name: "Đọc sách 2026" }),
  ).toBeVisible();
  await expect(
    page.getByText(/Đang thực hiện · Định lượng · phiên bản định nghĩa 2/),
  ).toBeVisible();

  await commit(page, "Hủy mục tiêu");
  await expect(
    page.getByText(/Đã hủy · Định lượng · phiên bản định nghĩa 2/),
  ).toBeVisible();
  await expect(btn(page, "Chỉnh sửa")).toHaveCount(0);
  await expect(page.getByLabel("Giá trị hiện tại")).toHaveCount(0);
  expect(
    await page.evaluate(
      () => document.documentElement.scrollWidth <= window.innerWidth,
    ),
  ).toBe(true);
});

test("Outcome Goal, mất mạng, thu hồi quyền khi mở form và Viewer chỉ đọc", async ({
  page,
  pair,
}) => {
  const b = pair.other;
  await page.goto("/bucket-list");
  await btn(page, "+ Tạo mục tiêu").click();
  await page.getByLabel("Tên mục tiêu").fill("Ngắm cực quang thật");
  await page.getByLabel("Phương pháp đo").selectOption("outcome");
  await page
    .getByLabel("Tiêu chí hoàn thành")
    .fill("Nhìn thấy cực quang ngoài trời");
  await page.getByLabel("Kích hoạt ngay sau khi lưu").check();
  const goal = await commit(page, "Lưu");
  await expect(
    page.getByRole("heading", { name: "Ngắm cực quang thật" }),
  ).toBeVisible();
  await expect(
    page.getByText(/Đang thực hiện · Kết quả · phiên bản định nghĩa 1/),
  ).toBeVisible();
  await commit(page, "Đánh dấu đạt kết quả");
  await expect(
    page.getByText(/Kết quả đã được đánh dấu đạt/),
  ).toBeVisible();

  await page.route(endpoint, (route) => route.abort(), { times: 1 });
  await btn(page, "Bỏ đánh dấu kết quả").click();
  await expect(page.locator("main [role=alert]")).toContainText("Chưa xác nhận lưu");
  await expect(page.getByRole("status")).not.toHaveText("Đã lưu");
  await expect(
    page.getByText(/Kết quả đã được đánh dấu đạt/),
  ).toBeVisible();
  await commit(page, "Bỏ đánh dấu kết quả");
  await expect(page.getByText(/Kết quả chưa đạt/)).toBeVisible();

  await page.getByLabel("Quyền của Nam").selectOption("editor");
  await commit(page, "Chia sẻ với Nam");
  const goalUrl = "/bucket-list?id=" + goal;
  await b.goto(goalUrl);
  await expect(
    b.getByRole("heading", { name: "Ngắm cực quang thật" }),
  ).toBeVisible();
  await btn(b, "Chỉnh sửa").click();
  await b.getByLabel("Tên mục tiêu").fill("B sửa");
  await b.getByLabel("Mô tả").fill("B nháp");
  await commit(page, "Thu hồi quyền");
  const denied = b.waitForResponse(
    (response) =>
      response.url() === endpoint && response.request().method() === "POST",
  );
  await btn(b, "Lưu").click();
  expect((await denied).status()).toBe(403);
  await expect(b.locator("main [role=alert]")).toContainText(
    "Chưa xác nhận lưu. Quyền truy cập đã thay đổi.",
  );
  await expect(b.getByLabel("Tên mục tiêu")).toHaveValue("B sửa");
  await expect(b.getByRole("status")).not.toHaveText("Đã lưu");
  b.once("dialog", (dialog) => dialog.accept());
  await btn(b, "Hủy").click();

  const [current] = await (
    await page.request.get(endpoint + "?id=" + goal)
  ).json();
  expect(
    (
      await post(b, {
        op: "goal.edit",
        id: goal,
        version: current.version,
        title: "Không quyền",
        method: "outcome",
        criteria: "Không",
      })
    ).status(),
  ).toBe(403);
  expect(
    (
      await post(b, {
        op: "goal.progress",
        id: goal,
        version: current.version,
        met: true,
      })
    ).status(),
  ).toBe(403);
  await b.goto(goalUrl);
  await expect(b.locator("main [role=alert]")).toContainText(
    "Quyền truy cập đã thay đổi",
  );
  await expect(
    b.getByRole("heading", { name: "Ngắm cực quang thật" }),
  ).toHaveCount(0);

  await page.getByLabel("Quyền của Nam").selectOption("viewer");
  await commit(page, "Chia sẻ với Nam");
  await b.goto(goalUrl);
  await expect(
    b.getByRole("heading", { name: "Ngắm cực quang thật" }),
  ).toBeVisible();
  await expect(b.getByText(/Kết quả chưa đạt/)).toBeVisible();
  for (const label of [
    "Chỉnh sửa",
    "Đánh dấu đạt kết quả",
    "Hủy mục tiêu",
    "Thu hồi quyền",
    "Chia sẻ với Nam",
  ])
    await expect(btn(b, label)).toHaveCount(0);
  const [viewerGoal] = await (
    await b.request.get(endpoint + "?id=" + goal)
  ).json();
  expect(
    (
      await post(b, {
        op: "goal.progress",
        id: goal,
        version: viewerGoal.version,
        met: true,
      })
    ).status(),
  ).toBe(403);
  expect(
    await page.evaluate(
      () => document.documentElement.scrollWidth <= window.innerWidth,
    ),
  ).toBe(true);
});

test("Linked Goal hiển thị nguồn M03, không sửa tiến độ thủ công và Checklist chưa có Task", async ({
  page,
  pair,
}) => {
  void pair;
  await page.goto("/bucket-list");
  await btn(page, "+ Tạo mục tiêu").click();
  await page.getByLabel("Tên mục tiêu").fill("Khám phá quán");
  await page.getByLabel("Phương pháp đo").selectOption("linked");
  await page.getByLabel("Nguồn dữ liệu").selectOption("visits");
  await page.getByLabel("Mục tiêu", { exact: true }).fill("2");
  await page.getByLabel("Kích hoạt ngay sau khi lưu").check();
  const linked = await commit(page, "Lưu");
  await expect(
    page.getByRole("heading", { name: "Khám phá quán" }),
  ).toBeVisible();
  await expect(
    page.getByText(/Đang thực hiện · Liên kết · phiên bản định nghĩa 1/),
  ).toBeVisible();
  await expect(
    page.getByText(/0\/2 · Số lần ghé thăm · nguồn M03/),
  ).toBeVisible();
  await expect(page.getByLabel("Giá trị hiện tại")).toHaveCount(0);
  await expect(btn(page, "Cập nhật tiến độ")).toHaveCount(0);
  const [linkedItem] = await (
    await page.request.get(endpoint + "?id=" + linked)
  ).json();
  expect(linkedItem.goal.linked.value).toBe(0);
  for (const fields of [
    { metric: "visits", target: 0 },
    { metric: "visits", target: 2, from: "2026-12-10", until: "2026-12-01" },
  ])
    expect(
      (
        await post(page, {
          op: "goal.create",
          title: "Liên kết sai",
          method: "linked",
          activate: true,
          ...fields,
        })
      ).status(),
    ).toBe(400);

  await btn(page, "← Danh sách").click();
  await btn(page, "+ Tạo mục tiêu").click();
  await page.getByLabel("Tên mục tiêu").fill("Chuẩn bị hành lý");
  await page.getByLabel("Phương pháp đo").selectOption("checklist");
  await page.getByLabel("Tiêu chí hoàn thành").fill("Đủ hành lý");
  await commit(page, "Lưu");
  await expect(
    page.getByRole("heading", { name: "Chuẩn bị hành lý" }),
  ).toBeVisible();
  await expect(
    page.getByText(/Bản nháp · Danh sách công việc · phiên bản định nghĩa 1/),
  ).toBeVisible();
  await expect(page.getByText("Tiêu chí: Đủ hành lý")).toBeVisible();
  await expect(
    page.getByText("Chưa có công việc để tính tiến độ."),
  ).toBeVisible();
  await btn(page, "Chỉnh sửa").click();
  await page.getByLabel("Kích hoạt ngay sau khi lưu").check();
  await commit(page, "Lưu");
  await expect(
    page.getByText(
      /Đang thực hiện · Danh sách công việc · phiên bản định nghĩa 1/,
    ),
  ).toBeVisible();
  await expect(
    page.getByText("Chưa có công việc để tính tiến độ."),
  ).toBeVisible();
  expect(
    await page.evaluate(
      () => document.documentElement.scrollWidth <= window.innerWidth,
    ),
  ).toBe(true);
});
