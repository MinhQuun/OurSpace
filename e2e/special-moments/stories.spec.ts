import { expect, test } from "@playwright/test";
import { createHash, randomBytes, randomUUID } from "node:crypto";
import { readFileSync } from "node:fs";
import { Pool } from "pg";

test("Private drafts, timeline pages, revoked edits and a live M05 date", async ({
  browser,
  page,
  context,
}) => {
  test.setTimeout(150000);
  const db = new Pool({
    host: "127.0.0.1",
    port: 55432,
    database: process.env.OURSPACE_E2E_DATABASE ?? "ourspace",
    user: "ourspace_owner",
    password: readFileSync(".local/db-password", "utf8").trim(),
    max: 2,
  });
  const accounts = [randomUUID(), randomUUID()];
  const sessions = [randomUUID(), randomUUID()];
  const tokens = accounts.map(() => randomBytes(32).toString("base64url"));
  const hashes = tokens.map((token) =>
    createHash("sha256").update(token).digest("hex"),
  );
  const partner = await browser.newContext({
    viewport: page.viewportSize()!,
    baseURL: "http://127.0.0.1:3103",
  });
  const partnerPage = await partner.newPage();
  const origin = "http://127.0.0.1:3103";
  const invitation = randomUUID(),
    space = randomUUID();
  try {
    await db.query(
      "INSERT INTO account_platform.accounts(id,state) VALUES ($1,'active'),($2,'active')",
      accounts,
    );
    for (let index = 0; index < 2; index++) {
      await db.query(
        "INSERT INTO account_platform.sessions(id,account_id,token_hash,expires_at) VALUES ($1,$2,$3,now()+interval '1 hour')",
        [sessions[index], accounts[index], hashes[index]],
      );
      await [context, partner][index].addCookies([
        {
          name: "ourspace_session",
          value: `${sessions[index]}:${tokens[index]}`,
          url: origin,
          httpOnly: true,
          sameSite: "Lax",
        },
      ]);
    }
    await db.query("BEGIN");
    await db.query(
      "INSERT INTO account_platform.pairing_invitations(id,creator_id,token_hash) VALUES ($1,$2,$3)",
      [invitation, accounts[0], randomBytes(32).toString("hex")],
    );
    await db.query(
      "UPDATE account_platform.pairing_invitations SET state='awaiting_confirmation',accepted_by=$2,accepted_at=clock_timestamp() WHERE id=$1",
      [invitation, accounts[1]],
    );
    await db.query(
      "UPDATE account_platform.pairing_invitations SET state='consumed',confirmed_at=clock_timestamp(),ended_at=clock_timestamp() WHERE id=$1",
      [invitation],
    );
    await db.query(
      "INSERT INTO account_platform.couple_spaces(id,invitation_id) VALUES ($1,$2)",
      [space, invitation],
    );
    await db.query(
      "INSERT INTO account_platform.couple_memberships(space_id,account_id,slot) VALUES ($1,$2,1),($1,$3,2)",
      [space, ...accounts],
    );
    await db.query("COMMIT");
    const api = origin + "/api/special-moments/moments";
    const path = "/special-moments";
    const title = "Ánh đèn sân ga";
    // AC-M08-02 / EX-M08-01: API rejects missing or whitespace-only title with 400.
    for (const badTitle of ["", "   "]) {
      const bad = await context.request.post(api, {
        headers: { origin },
        data: {
          action: "create",
          commandId: randomUUID(),
          id: randomUUID(),
          title: badTitle,
          body: "Không hợp lệ",
          occurredOn: "2024-05-01",
          state: "published",
          shared: false,
        },
      });
      expect(bad.status()).toBe(400);
    }
    expect(
      (
        await db.query(
          "SELECT count(*)::int AS n FROM special_moments.moments WHERE owner_id=$1",
          [accounts[0]],
        )
      ).rows[0].n,
    ).toBe(0);
    await page.goto(path);
    await page.getByLabel("Tiêu đề").fill(title);
    await page.getByLabel("Ngày diễn ra").fill("2024-05-01");
    await page.getByLabel("Trạng thái").selectOption("draft");
    await page.route(api, async (route) => {
      if (route.request().method() !== "POST") return route.continue();
      const response = await route.fetch();
      expect(response.status()).toBe(201);
      await route.abort("connectionreset");
    });
    const save = page.getByRole("button", { name: "Lưu khoảnh khắc" });
    await save.click();
    await expect(page.getByRole("main").getByRole("alert")).toContainText(
      "Chưa xác nhận được kết quả",
    );
    await expect(page.getByLabel("Tiêu đề")).toHaveValue(title);
    await page.unroute(api);
    await save.click();
    const entry = page.locator("article", { hasText: title });
    await expect(entry).toHaveCount(1);
    await expect(entry).toContainText("Nháp");
    const records = await db.query(
      "SELECT id FROM special_moments.moments WHERE owner_id=$1",
      [accounts[0]],
    );
    expect(records.rows).toHaveLength(1);
    const id = records.rows[0].id;
    await entry.getByRole("button", { name: "Sửa", exact: true }).click();
    await page.getByLabel("Trạng thái").selectOption("published");
    await save.click();
    await expect(entry).toContainText("Đã đăng");
    const link = path + "?moment=" + id;
    await partnerPage.goto(link);
    await expect(
      partnerPage.getByText("Không thể mở khoảnh khắc này."),
    ).toBeVisible();
    expect(
      await (
        await partner.request.get(api + "?search=" + encodeURIComponent(title))
      ).json(),
    ).toEqual({ moments: [], next: null });
    await entry.getByText("Quyền xem và chỉnh sửa", { exact: true }).click();
    await entry.getByLabel("Quyền của người ấy").selectOption("editor");
    const share = entry.getByRole("button", {
      name: "Xác nhận thay đổi quyền",
    });
    await share.click();
    await expect(entry).toContainText("Chia sẻ");
    await partnerPage.reload();
    await partnerPage.getByRole("button", { name: "Sửa", exact: true }).click();
    // UC-M08-22 / EX-M08-04: concurrent edit conflict when A saves newer version first.
    const currentVersion = Number(
      (
        await db.query(
          "SELECT version FROM special_moments.moments WHERE id=$1",
          [id],
        )
      ).rows[0].version,
    );
    const ownerUpdate = await context.request.post(api, {
      headers: { origin },
      data: {
        action: "update",
        commandId: randomUUID(),
        id,
        title,
        body: "Bản mới của A",
        occurredOn: "2024-05-01",
        state: "published",
        expectedVersion: currentVersion,
      },
    });
    expect(ownerUpdate.status()).toBe(200);
    await partnerPage.getByLabel("Nội dung").fill("Bản cũ của B");
    await partnerPage.getByRole("button", { name: "Lưu khoảnh khắc" }).click();
    await expect(
      partnerPage.getByRole("main").getByRole("alert"),
    ).toContainText("Dữ liệu đã thay đổi");
    expect(
      (
        await db.query("SELECT body FROM special_moments.moments WHERE id=$1", [
          id,
        ])
      ).rows[0].body,
    ).toBe("Bản mới của A");
    await partnerPage.reload();
    await partnerPage.getByRole("button", { name: "Sửa", exact: true }).click();
    await partnerPage.getByLabel("Nội dung").fill("Ghi từ thẻ cũ");
    await page.reload();
    await entry.getByText("Quyền xem và chỉnh sửa", { exact: true }).click();
    await entry.getByLabel("Quyền của người ấy").selectOption("private");
    await share.click();
    await expect(entry).toContainText("Riêng tư");
    await partnerPage.getByRole("button", { name: "Lưu khoảnh khắc" }).click();
    await expect(
      partnerPage.getByRole("main").getByRole("alert"),
    ).toContainText("không có quyền");
    expect(
      (
        await db.query("SELECT body FROM special_moments.moments WHERE id=$1", [
          id,
        ])
      ).rows[0].body,
    ).toBe("Bản mới của A");
    expect(await (await partner.request.get(api + "?id=" + id)).json()).toEqual(
      { moments: [], next: null },
    );

    await db.query(
      "SELECT app_internal.create_moment($1,gen_random_uuid(),gen_random_uuid(),'Nhật ký '||i,'','2026-05-01',NULL,NULL,'published',false) FROM generate_series(1,14) i",
      [hashes[0]],
    );
    await page.getByRole("button", { name: "Dòng thời gian" }).click();
    await expect(page.locator("article")).toHaveCount(12);
    const first = await page.locator("article h3").allTextContents();
    await page.getByRole("button", { name: "Trang sau" }).click();
    await expect(page.locator("article")).toHaveCount(3);
    const second = await page.locator("article h3").allTextContents();
    expect(second.at(-1)).toBe(title);
    expect(new Set([...first, ...second]).size).toBe(15);
    await page.getByLabel("Tháng diễn ra").fill("2024-05");
    await expect(page.locator("article")).toHaveCount(1);
    await expect(entry).toBeVisible();
    const anniversary = (
      await db.query(
        "SELECT app_internal.register_anniversary($1,$2,'Mùa hạ','relationship','2024-05-02','UTC',true,'feb_28','elapsed') id",
        [hashes[0], randomUUID()],
      )
    ).rows[0].id;
    await page.getByRole("button", { name: "Dấu mốc", exact: true }).click();
    await page.getByLabel("Tên", { exact: true }).fill("Ngày gặp");
    await page.getByLabel("Ngày kỷ niệm từ Lịch").selectOption(anniversary);
    await page.getByRole("button", { name: "Lưu dấu mốc" }).click();
    const milestone = page.locator("article", { hasText: "Ngày gặp" });
    await expect(milestone).toContainText("02/05/2024");
    await db.query(
      "SELECT app_internal.update_anniversary_original_date($1,$2,$3,1,'2024-05-15')",
      [hashes[0], randomUUID(), anniversary],
    );
    await page.reload();
    await page.getByRole("button", { name: "Dấu mốc", exact: true }).click();
    await expect(milestone).toContainText("15/05/2024");
    await milestone.getByRole("button", { name: "Sửa dấu mốc" }).click();
    await page.getByRole("button", { name: "Bỏ liên kết" }).click();
    await page.getByLabel("Ngày diễn ra").fill("2024-05-16");
    await page.getByRole("button", { name: "Lưu dấu mốc" }).click();
    await expect(milestone).toContainText("16/05/2024");
    expect(
      await page.evaluate(
        () => document.documentElement.scrollWidth <= innerWidth,
      ),
    ).toBe(true);
  } finally {
    await partner.close();
    await db.end();
  }
});
