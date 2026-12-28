import { expect, test } from "@playwright/test";
import { createHash, randomBytes, randomUUID } from "node:crypto";
import { readFileSync } from "node:fs";
import { Pool } from "pg";
import { moveClock } from "./clock";

test("Cancelled capsule stays sealed through a lost restore response after its due time", async ({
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
  const origin = "http://127.0.0.1:3103";
  const invitation = randomUUID(),
    space = randomUUID();
  const id = randomUUID(),
    title = "Restore " + id.slice(0, 7);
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

    const api = origin + "/api/special-moments";
    const write = async (action: string, data: Record<string, unknown>) => {
      const res = await context.request.post(api + "/capsule-builder", {
        headers: { origin },
        data: {
          action,
          commandId: randomUUID(),
          id,
          ...data,
        },
      });
      expect(res.ok(), await res.text()).toBeTruthy();
    };
    await write("create", {
      title,
      unlockAt: new Date(Date.now() + 3600000).toISOString(),
      timezone: "UTC",
    });
    await write("item", {
      kind: "text",
      text: "Must remain sealed",
      position: 0,
      expectedVersion: 1,
    });
    await write("recipients", {
      recipientIds: [accounts[1]],
      expectedVersion: 2,
    });
    await write("confirm", { revision: 3 });
    await write("seal", { revision: 3, confirmed: true });
    const snapshot = async () =>
      (
        await db.query(
          "SELECT * FROM special_moments.time_capsule_snapshots WHERE capsule_id=$1",
          [id],
        )
      ).rows;
    const before = await snapshot();
    expect(before).toHaveLength(1);
    await page.goto("/special-moments");
    const tab = (name: string) =>
      page.getByRole("button", { name, exact: true }).click();
    await tab("Xuất / Sao lưu");
    await tab("Tạo bản sao lưu");
    await expect(page.getByRole("status")).toContainText("Đã tạo bản sao lưu.");
    await tab("Hộp thời gian");
    await tab("Quản lý hủy hộp");
    await page.getByText("Hủy hộp", { exact: true }).click();
    await tab("Xác nhận hủy hộp");
    await expect(
      page.getByText("Đã hủy hộp thời gian.", { exact: true }),
    ).toBeVisible();
    await tab("Hộp của bạn");
    const card = page.locator("article", { hasText: title });
    await expect(card).toContainText("Đã hủy");
    await card.getByRole("button", { name: "Quản lý" }).click();
    await tab("Chuyển hộp đã hủy vào thùng rác");
    await expect(page.getByRole("status")).toContainText(
      "Đã chuyển hộp đã hủy vào thùng rác.",
    );
    await moveClock(db, "after");
    await tab("Thùng rác");
    const trashed = page.locator("article", { hasText: title });
    await expect(trashed).toContainText("Khôi phục không mở hộp");
    const restoreUrl = origin + "/api/special-moments/trash";
    const restoreIds: string[] = [];
    await page.route(restoreUrl, async (route) => {
      if (route.request().method() !== "POST") return route.continue();
      const body = route.request().postDataJSON();
      expect(body.action).toBe("restore");
      restoreIds.push(body.commandId);
      if (restoreIds.length !== 1) return route.continue();
      const saved = await route.fetch();
      expect(saved.ok(), await saved.text()).toBeTruthy();
      return route.abort("connectionreset");
    });
    await trashed.getByRole("button", { name: "Khôi phục" }).click();
    await expect(page.getByRole("main").getByRole("alert")).toContainText(
      "Chưa xác nhận",
    );
    await trashed.getByRole("button", { name: "Khôi phục" }).click();
    await expect(trashed).toHaveCount(0);
    await page.unroute(restoreUrl);
    expect(restoreIds).toHaveLength(2);
    expect(restoreIds[1]).toBe(restoreIds[0]);
    expect(
      (
        await db.query(
          "SELECT count(*)::int n FROM app_internal.audit_events WHERE command_id=$1 AND action='trash.item.restore'",
          [restoreIds[0]],
        )
      ).rows[0].n,
    ).toBe(1);
    await expect(page.getByRole("status")).toContainText("Đã khôi phục.");
    await tab("Hộp thời gian");
    await expect(card).toContainText("Đã hủy");
    const trashAgain = async () => {
      await card.getByRole("button", { name: "Quản lý" }).click();
      await tab("Chuyển hộp đã hủy vào thùng rác");
      await expect(page.getByRole("status")).toContainText(
        "Đã chuyển hộp đã hủy",
      );
      await tab("Xuất / Sao lưu");
    };
    await trashAgain();
    await tab("Khôi phục");
    await expect(page.getByRole("status")).toContainText(
      "Đã khôi phục bản sao lưu. Số mục đã khôi phục là 1.",
    );
    await tab("Hộp thời gian");
    await expect(card).toContainText("Đã hủy");
    await trashAgain();
    const backupUrl = api + "/backup";
    const commands: string[] = [];
    await page.route(backupUrl, async (route) => {
      if (route.request().method() !== "POST") return route.continue();
      const data = route.request().postDataJSON();
      expect(data.action).toBe("restore");
      commands.push(data.commandId);
      if (commands.length > 1) return route.continue();
      const res = await route.fetch();
      expect((await res.json()).restored.total).toBe(1);
      return route.abort("connectionreset");
    });
    await tab("Khôi phục");
    await expect(page.getByRole("main").getByRole("alert")).toContainText(
      "Chưa xác nhận",
    );
    await tab("Khôi phục");
    await expect(page.getByRole("status")).toContainText(
      "Đã xử lý yêu cầu khôi phục trước đó",
    );
    await page.unroute(backupUrl);
    expect(commands).toEqual([commands[0], commands[0]]);
    expect(
      (
        await db.query(
          "SELECT count(*)::int n FROM app_internal.audit_events WHERE command_id=$1 AND action='backup.restore'",
          [commands[0]],
        )
      ).rows[0].n,
    ).toBe(1);
    await tab("Hộp thời gian");
    await expect(card).toContainText("Đã hủy");
    await db.query("SELECT app_internal.m08_capsule_notices()");
    expect(await snapshot()).toEqual(before);
    expect((await partner.request.get(api + "/capsules/" + id)).status()).toBe(
      403,
    );
    expect(
      (
        await db.query(
          "SELECT count(*)::int n FROM account_platform.notifications WHERE source_id=$1",
          [id],
        )
      ).rows[0].n,
    ).toBe(0);
  } finally {
    await partner.close();
    await moveClock(db, "reset");
    await db.end();
  }
});
