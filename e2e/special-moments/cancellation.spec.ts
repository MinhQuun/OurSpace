import { expect, test } from "@playwright/test";
import { createHash, randomBytes, randomUUID } from "node:crypto";
import { readFileSync } from "node:fs";
import { Pool } from "pg";
import { moveClock } from "./clock";

test("Joint cancellation needs a current proposal and both signatures", async ({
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
    space = randomUUID(),
    id = randomUUID();
  const builder = origin + "/api/special-moments/capsule-builder";
  const url = origin + "/api/special-moments/capsules/" + id;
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
    const write = async (
      who: typeof context,
      action: string,
      extra: Record<string, unknown>,
    ) => {
      const res = await who.request.post(builder, {
        headers: { origin },
        data: { action, id, commandId: randomUUID(), ...extra },
      });
      expect(res.ok(), await res.text()).toBe(true);
    };
    const title = "Joint " + id.slice(0, 6);
    await write(context, "create", {
      title,
      unlockAt: new Date(Date.now() + 3600000).toISOString(),
      timezone: "UTC",
    });
    await write(context, "item", {
      position: 0,
      kind: "text",
      text: "Hidden until due",
      expectedVersion: 1,
    });
    await write(context, "recipients", {
      recipientIds: [accounts[1]],
      expectedVersion: 2,
    });
    await write(context, "collaborator", {
      collaboratorId: accounts[1],
      expectedVersion: 3,
    });
    for (const actor of [context, partner])
      await write(actor, "confirm", { revision: 4 });
    await write(context, "seal", { revision: 4, confirmed: true });
    for (const actor of [context, partner]) {
      const bypass = await actor.request.post(url, {
        headers: { origin },
        data: { action: "cancel", confirmed: true },
      });
      expect(bypass.status()).toBe(403);
    }
    const manage = async (p: typeof page) => {
      await p.goto("/special-moments");
      await p
        .getByRole("button", { name: "Hộp thời gian", exact: true })
        .click();
      await p.getByRole("button", { name: "Quản lý hủy hộp" }).click();
    };
    const refresh = (p: typeof page) =>
      p.getByRole("button", { name: "Kiểm tra lại", exact: true }).click();
    const propose = async () => {
      await page.getByText("Đề nghị hủy", { exact: true }).press("Enter");
      await page.getByRole("button", { name: "Gửi đề nghị hủy" }).click();
      await expect(
        page.getByRole("button", { name: "Rút đề nghị" }),
      ).toBeVisible();
    };
    await manage(partnerPage);
    await expect(
      partnerPage.getByText("Chưa có hộp nào trong mục này."),
    ).toBeVisible();
    await manage(page);
    await propose();
    await refresh(partnerPage);
    await expect(
      partnerPage.getByRole("heading", { name: title }),
    ).toBeVisible();
    await expect(partnerPage.getByText("Hidden until due")).toHaveCount(0);
    await partnerPage
      .getByRole("button", { name: "Không đồng ý, giữ hộp" })
      .click();
    await expect(partnerPage.getByText("Đã giữ nguyên hộp.")).toBeVisible();
    // A personal claim after declining a joint cancellation cannot break the seal.
    const claims = origin + "/api/special-moments/deletion-requests";
    await partnerPage
      .getByRole("button", { name: "Yêu cầu xóa", exact: true })
      .click();
    const submit = partnerPage.getByRole("button", {
      name: "Gửi yêu cầu xem xét",
    });
    await expect(submit).toBeDisabled();
    await partnerPage.getByLabel(/Tôi hiểu đây là yêu cầu/).check();
    await submit.press("Enter");
    await expect(partnerPage.getByRole("status")).toContainText(
      "Dữ liệu chưa được xóa.",
    );
    await expect(partnerPage.getByRole("article")).toContainText(
      "Đã tiếp nhận",
    );
    expect((await (await context.request.get(claims)).json()).requests).toEqual(
      [],
    );
    const response = await partner.request.get(claims);
    expect(response.headers()["cache-control"]).toContain("no-store");
    expect(await response.text()).not.toContain(title);
    expect(await response.text()).not.toContain(id);
    const fakeApproval = await partner.request.post(claims, {
      headers: { origin },
      data: {
        action: "request",
        scope: "personal",
        mediaId: null,
        commandId: randomUUID(),
        confirmed: true,
        state: "approved",
      },
    });
    expect(fakeApproval.status()).toBe(400);
    await manage(partnerPage);
    expect(
      (
        await db.query(
          "SELECT cancelled_at FROM special_moments.time_capsules WHERE id=$1",
          [id],
        )
      ).rows[0].cancelled_at,
    ).toBeNull();
    await refresh(page);
    await propose();
    await refresh(partnerPage);
    await partnerPage.getByText("Xem yêu cầu hủy", { exact: true }).click();
    await partnerPage.route(builder, async (route) => {
      const result = await route.fetch();
      expect(await result.json()).toMatchObject({
        cancelled: true,
        recorded: true,
      });
      await route.abort("connectionreset");
    });
    await partnerPage.getByRole("button", { name: "Xác nhận hủy hộp" }).click();
    await expect(
      partnerPage.getByText(/Chưa xác nhận được kết quả/),
    ).toBeVisible();
    await partnerPage.unroute(builder);
    await refresh(partnerPage);
    await expect(
      partnerPage.getByText("Chưa có hộp nào trong mục này."),
    ).toBeVisible();
    await page
      .getByRole("button", { name: "Hộp của bạn", exact: true })
      .click();
    await expect(page.locator("article", { hasText: title })).toContainText(
      "Đã hủy",
    );
    await moveClock(db, "after");
    await db.query("SELECT app_internal.m08_capsule_notices()");
    expect((await partner.request.get(url)).status()).toBe(403);
    expect(
      (
        await db.query(
          "SELECT count(*)::int n FROM account_platform.notifications WHERE source_id=$1",
          [id],
        )
      ).rows[0].n,
    ).toBe(0);
    expect(
      (
        await db.query(
          "SELECT count(*)::int n FROM app_internal.audit_events WHERE action='capsule.cancel' AND resource_id=$1",
          [id],
        )
      ).rows[0].n,
    ).toBe(1);
  } finally {
    await moveClock(db, "reset");
    await partner.close();
    await db.end();
  }
});
