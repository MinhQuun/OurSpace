import {
  test,
  expect,
  button,
  post,
  clickSave,
  confirmSave,
  create,
} from "./fixture";
test("All eight groups work without optional fields and stay private", async ({
  page,
  pair: { other },
}) => {
  const data = [
    "restaurant",
    "cafe",
    "entertainment",
    "culture",
    "nature",
    "shopping",
    "activity",
    "other",
  ];
  await page.goto("/places");
  for (const category of data) {
    await button(page, "Thêm địa điểm").click();
    await page.getByLabel("Tên địa điểm").fill("Nơi " + category);
    await page.locator('input[name=groups][value="' + category + '"]').check();
    const { id } = await clickSave(page, "Lưu địa điểm");
    await expect(
      page.getByRole("heading", { name: "Nơi " + category }),
    ).toBeVisible();
    await expect(page.getByRole("link", { name: /Mở chỉ đường/ })).toHaveCount(
      0,
    );
    expect((await other.request.get("/api/places?id=" + id)).status()).toBe(
      403,
    );
    await button(page, "Tất cả địa điểm").click();
  }
  await expect(page.getByText("8 địa điểm", { exact: true })).toBeVisible();
  expect((await (await other.request.get("/api/places")).json()).count).toBe(0);
});
test("Private branches, approved suggestions, tags, directions and archive", async ({
  page,
  pair,
}) => {
  const other = pair.other;
  await page.goto("/places");
  await button(page, "Thêm địa điểm").click();
  await page.getByLabel("Tên địa điểm").fill("   ");
  await page.getByLabel(/Nghệ thuật/).check();
  await button(page, "Lưu địa điểm").click();
  await expect(page.locator("main").getByRole("alert")).toContainText(
    "nhập tên",
  );
  await page.getByLabel("Ghi chú").fill("Tranh lụa");
  await page
    .getByLabel("Liên kết bản đồ")
    .fill("https://www.google.com/maps/place/Bao+Tang");
  await page.getByRole("button", { name: /Dùng tên gợi ý/ }).click();
  await page.getByLabel("Liên kết nguồn").fill("javascript:alert(1)");
  await button(page, "Lưu địa điểm").click();
  await expect(page.locator("main").getByRole("alert")).toContainText("HTTPS");
  await page.getByLabel("Liên kết nguồn").fill("https://example.org/gallery");
  await page.getByLabel(/Thẻ, cách/).fill("Đà Lạt, tranh");
  await page.getByLabel("Chi nhánh").fill("Nam");
  const { id } = await clickSave(page, "Lưu địa điểm");
  await expect(page.getByText("Tranh lụa")).toBeVisible();
  await expect(page.getByText("Riêng tư", { exact: true })).toBeVisible();
  await expect(
    page.getByRole("link", { name: /Mở chỉ đường/ }),
  ).toHaveAttribute("href", "https://www.google.com/maps/place/Bao+Tang");
  expect((await other.request.get("/api/places?id=" + id)).status()).toBe(403);
  await other.goto("/places?id=" + id);
  await expect(other.locator("main").getByRole("alert")).toContainText(
    "không còn quyền",
  );
  await expect(other.getByText(/Bao Tang/)).toHaveCount(0);
  await button(page, "Tất cả địa điểm").click();
  await button(page, "Thêm địa điểm").click();
  await page.getByLabel("Tên địa điểm").fill("Bao Tang");
  await page.getByLabel("Chi nhánh").fill("Bắc");
  await page.getByLabel(/Nghệ thuật/).check();
  page.once("dialog", (d) => d.accept());
  let lost = false;
  await page.route("**/api/places*", async (route) => {
    if (
      !lost &&
      route.request().method() === "POST" &&
      route.request().postDataJSON().distinctBranch
    ) {
      lost = true;
      const response = await route.fetch();
      expect(response.status()).toBe(200);
      await route.abort("failed");
    } else await route.continue();
  });
  await clickSave(page, "Lưu địa điểm", 409);
  await expect(page.locator("main").getByRole("alert")).toContainText(
    "Chưa nhận được",
  );
  await clickSave(page, "Lưu địa điểm");
  expect((await (await page.request.get("/api/places")).json()).count).toBe(2);
  await expect(
    page.getByRole("heading", { name: "Bao Tang · Bắc" }),
  ).toBeVisible();
  await expect(page.getByText(/Thêm địa chỉ/)).toBeVisible();
  expect(page.url()).not.toContain(id);
  await clickSave(page, "Lưu trữ");
  await expect(button(page, "Đưa về danh sách")).toBeVisible();
  await button(page, "Tất cả địa điểm").click();
  await page.getByLabel("Tìm địa điểm").fill("Đà Lạt");
  await button(page, "Tìm kiếm").click();
  await expect(
    page.getByRole("heading", { name: "Bao Tang · Nam" }),
  ).toBeVisible();
  await button(page, "Xem Bao Tang").click();
  await expect(button(page, "Sửa địa điểm")).toBeVisible();
  await page.goBack();
  await expect(page.getByLabel("Tìm địa điểm")).toHaveValue("Đà Lạt");
  expect(
    await page.evaluate(
      () => document.documentElement.scrollWidth <= innerWidth,
    ),
  ).toBe(true);
});
test("Viewer, editor, conflict reconciliation and live revocation", async ({
  page,
  pair: { other },
}) => {
  const id = await create(page);
  const url = "/places?id=" + id;
  await page.goto(url);
  await confirmSave(page, "Cho phép xem");
  await other.goto(url);
  await expect(other.getByText("Bạn có thể xem")).toBeVisible();
  await expect(button(other, "Sửa địa điểm")).toHaveCount(0);
  expect(
    (
      await post(other, {
        op: "place",
        name: "Bad",
        categories: ["other"],
        tags: [],
        details: {},
        id,
        version: 2,
      })
    ).status(),
  ).toBe(403);
  await confirmSave(page, "Thu hồi quyền");
  await confirmSave(page, "Cho phép chỉnh sửa");
  await other.reload();
  await button(other, "Sửa địa điểm").click();
  await other.getByLabel(/Thẻ, cách/).fill("bình minh");
  await button(page, "Sửa địa điểm").click();
  await page.getByLabel("Tên địa điểm").fill("Hồ mới");
  await clickSave(page, "Lưu địa điểm");
  await clickSave(other, "Lưu địa điểm", 409);
  await expect(other.getByLabel(/Thẻ, cách/)).toHaveValue("bình minh");
  await expect(other.locator("aside")).toContainText("Hồ mới");
  await button(other, "Giữ nháp để chỉnh và lưu lại").click();
  await other.getByLabel("Tên địa điểm").fill("Hồ mới");
  await clickSave(other, "Lưu địa điểm");
  await expect(other.getByText("#bình minh")).toBeVisible();
  await button(other, "Sửa địa điểm").click();
  await page.reload();
  await confirmSave(page, "Thu hồi quyền");
  await clickSave(other, "Lưu địa điểm", 403);
  await expect(other.locator("main").getByRole("alert")).toContainText(
    "không còn quyền",
  );
});
test("Frozen Place is read-only until the owner revokes sharing", async ({
  page,
  pair: { db, accounts },
}) => {
  const id = await create(page);
  await page.goto("/places?id=" + id);
  await confirmSave(page, "Cho phép chỉnh sửa");
  await expect(button(page, "Thu hồi quyền")).toBeVisible();
  const space = (
    await db.query(
      "SELECT space_id FROM account_platform.couple_memberships WHERE account_id=$1",
      [accounts[0]],
    )
  ).rows[0].space_id;
  await db.query("BEGIN");
  await db.query(
    "INSERT INTO account_platform.space_disconnects(space_id,initiated_by) VALUES ($1,$2)",
    [space, accounts[0]],
  );
  for (const state of ["disconnecting", "frozen"])
    await db.query(
      "UPDATE account_platform.couple_spaces SET state=$1 WHERE id=$2",
      [state, space],
    );
  await db.query("COMMIT");
  await page.reload();
  await expect(page.getByText(/Không gian đã tạm dừng/)).toBeVisible();
  await expect(button(page, "Sửa địa điểm")).toHaveCount(0);
  await expect(button(page, "Lưu trữ")).toHaveCount(0);
  await confirmSave(page, "Thu hồi quyền");
  await expect(button(page, "Sửa địa điểm")).toBeVisible();
});
