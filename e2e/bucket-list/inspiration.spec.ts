import { expect } from "@playwright/test";
import { randomUUID } from "node:crypto";
import { test, create, btn, commit, endpoint } from "./fixture";
import { addGoal, getItem, shareGoal, viewGoal } from "./goal-fixture";
import { attachPhoto } from "./media-fixture";
import { origin } from "../travel-planner/fixture";

test("S01 · chia sẻ Wish không cấp quyền ảnh, kể cả bìa, URL và file xuất", async ({
  page,
  pair,
}) => {
  const { other, accounts, db, space } = pair;
  const id = await create(page, "wish", "Đi ngắm hoa");
  await viewGoal(page, id);
  const media = await attachPhoto(page);
  const pin = (await getItem(page, id)).pins![0];
  const preview = endpoint + "?view=boardMedia&id=" + id + "&pin=" + pin.id;
  expect((await page.request.get(preview)).status()).toBe(200);
  expect((await other.request.get(preview)).status()).toBe(404);
  await shareGoal(page, "viewer");
  await viewGoal(other, id);
  const denied = async () => {
    const hidden = await getItem(other, id);
    expect(hidden.pins).toEqual([]);
    const download = await other.request.get(endpoint + "?view=export");
    expect(download.status()).toBe(200);
    expect(download.headers()["cache-control"]).toContain("no-store");
    const contents = await download.text();
    for (const value of [
      media,
      pin.id,
      "Tách trà riêng",
      "cup.png",
      "Ghi chú ảnh riêng",
    ]) {
      expect(JSON.stringify(hidden)).not.toContain(value);
      expect(contents).not.toContain(value);
    }
    expect((await other.request.get(preview)).status()).toBe(404);
    expect(
      (
        await other.request.get(origin + "/api/media/preview/" + media)
      ).status(),
    ).toBe(404);
    await expect(other.locator("article img")).toHaveCount(0);
  };
  await denied();
  const grant = async () =>
    db.query(
      "INSERT INTO account_platform.resource_grants(id,resource_id,granted_by,grantee_id,space_id,role) VALUES ($1,$2,$3,$4,$5,'viewer')",
      [randomUUID(), media, ...accounts, space],
    );
  await grant();
  await viewGoal(other, id);
  await expect(other.getByRole("img", { name: "Ảnh bìa" })).toBeVisible();
  expect((await other.request.get(preview)).status()).toBe(200);
  await db.query(
    "UPDATE account_platform.resource_grants SET revoked_at=clock_timestamp() WHERE resource_id=$1 AND revoked_at IS NULL",
    [media],
  );
  const checked = other.waitForResponse(
    (r) => r.url() === endpoint && r.request().method() === "GET",
  );
  await other.evaluate(() => window.dispatchEvent(new Event("focus")));
  expect((await checked).status()).toBe(200);
  await denied();
  await grant();
  await commit(page, "Thu hồi quyền");
  await other.evaluate(() => window.dispatchEvent(new Event("focus")));
  await expect(other.locator("main [role=alert]")).toContainText(
    "Quyền truy cập đã thay đổi",
  );
  await expect(other.locator("main")).not.toContainText("Đi ngắm hoa");
  expect((await other.request.get(preview)).status()).toBe(404);
  expect((await other.request.get(endpoint + "?id=" + id)).status()).toBe(403);
  expect(
    (await (await other.request.get(endpoint + "?view=export")).json()).items,
  ).toEqual([]);
  expect(
    (
      await db.query(
        "SELECT id FROM media_library.media WHERE title='Tách trà riêng' AND id=$1",
        [media],
      )
    ).rows,
  ).toEqual([{ id: media }]);
});

test("Ghim ghi chú, sắp xếp, sửa và gỡ bằng bàn phím", async ({
  page,
  pair,
}) => {
  void pair;
  const id = await create(page, "wish", "Góc đọc");
  await viewGoal(page, id);
  for (const note of ["Hoa", "Trà"]) {
    await btn(page, "Thêm cảm hứng").click();
    await page.getByLabel("Loại nội dung").selectOption("note");
    await page.getByRole("textbox", { name: "Lời ghi chú" }).fill(note);
    await commit(page, "Ghim vào bảng");
  }
  await commit(page, "Đưa lên");
  expect((await getItem(page, id)).pins!.map((p) => p.description)).toEqual([
    "Trà",
    "Hoa",
  ]);
  await page
    .locator("summary")
    .filter({ hasText: "Sửa ghi chú hoặc đường dẫn" })
    .first()
    .press("Enter");
  await page.getByLabel("Lời ghi chú").first().fill("Trà nhài");
  await commit(page, "Lưu nội dung ghim");
  await expect(page.getByText("Trà nhài", { exact: true })).toBeVisible();
  await btn(page, "Gỡ ghim").first().press("Enter");
  await expect(page.getByText("Trà nhài", { exact: true })).toHaveCount(0);
  expect((await getItem(page, id)).pins!.map((p) => p.description)).toEqual([
    "Hoa",
  ]);
});

test("Minh chứng M01 riêng tư và M08 chỉ hiển thị sau khi tiết lộ", async ({
  page,
  pair,
}) => {
  const { other, db, hashes, accounts } = pair;
  const id = await addGoal(page, {
    method: "numeric",
    target: 1,
    current: 1,
    unit: "lần",
  });
  await shareGoal(page);
  await commit(page, "Xác nhận hoàn thành");
  await page.getByLabel("Tên thành tựu").fill("Mùa hoa");
  await page.getByLabel("Ngày đạt").fill("2026-04-11");
  await commit(page, "Lưu thành tựu");
  const diary = (
    await db.query(
      "SELECT app_internal.create_diary_entry($1,$2,'2026-04-11','Nhật ký riêng','Không sao chép') AS id",
      [hashes[0], randomUUID()],
    )
  ).rows[0].id;
  const book = (
    await db.query(
      "SELECT app_internal.register_photobook($1,$2,'Sách riêng',NULL,'portrait') AS id",
      [hashes[0], randomUUID()],
    )
  ).rows[0].id;
  const surprise = randomUUID();
  await db.query(
    "SELECT app_internal.register_secret_surprise($1,$2,$3,$4,NULL,'Món quà','Nội dung bí mật',now()+interval '1 hour','UTC','secret',NULL)",
    [hashes[0], randomUUID(), surprise, accounts[1]],
  );
  async function add(kind: string, source: string) {
    await btn(page, "Thêm minh chứng").click();
    await page.getByLabel("Loại nội dung").selectOption(kind);
    await page.getByLabel("Chọn nội dung").selectOption(source);
    await commit(page, "Ghim vào bảng");
  }
  await add("diary", diary);
  await add("book", book);
  await expect(
    page.getByRole("link", { name: /Nhật ký riêng/ }),
  ).toHaveAttribute("href", "/diary/read?entry=" + diary);
  await expect(page.getByRole("link", { name: /Sách riêng/ })).toHaveAttribute(
    "href",
    "/photobooks/" + book,
  );
  const path = origin + "/api/special-moments/surprises/" + surprise;
  expect(
    (await other.request.get(origin + "/api/diary/" + diary)).status(),
  ).toBe(404);
  expect(
    (await other.request.get(origin + "/api/photobooks/" + book)).status(),
  ).toBe(404);
  expect((await other.request.get(path)).status()).toBe(403);
  expect(
    await (
      await page.request.get(endpoint + "?view=boardSources&kind=surprise")
    ).json(),
  ).toEqual([]);
  const exported = async () =>
    (await other.request.get(endpoint + "?view=export")).text();
  const blocked = await exported();
  for (const value of [
    diary,
    book,
    surprise,
    "Món quà",
    "Nhật ký riêng",
    "Sách riêng",
  ])
    expect(blocked).not.toContain(value);
  await db.query(
    "UPDATE special_moments.secret_surprises SET reveal_at=now()-interval '1 second' WHERE id=$1",
    [surprise],
  );
  expect((await other.request.get(path)).status()).toBe(200);
  await add("surprise", surprise);
  await viewGoal(other, id);
  await expect(other.getByRole("link", { name: /Món quà/ })).toHaveAttribute(
    "href",
    "/special-moments/surprises/" + surprise,
  );
  const visible = await exported();
  expect(visible).toContain(surprise);
  expect(visible).not.toContain("Nội dung bí mật");
  await db.query(
    "UPDATE account_platform.resource_grants SET revoked_at=clock_timestamp() WHERE resource_id=$1",
    [surprise],
  );
  expect(await exported()).not.toContain(surprise);
  expect((await other.request.get(path)).status()).toBe(403);
});
