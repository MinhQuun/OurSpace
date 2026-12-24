import { expect, test as base, type Page } from "@playwright/test";
import { createHash, randomBytes, randomUUID } from "node:crypto";
import { readFileSync } from "node:fs";
import { Pool } from "pg";

const origin = "http://127.0.0.1:3103";
export const test = base.extend<{
  pair: { other: Page; db: Pool; accounts: string[]; hashes: string[] };
}>({
  pair: async ({ browser, page }, provide) => {
    const db = new Pool({
      host: "127.0.0.1",
      port: 55432,
      database: process.env.OURSPACE_E2E_DATABASE ?? "ourspace",
      user: "ourspace_owner",
      password: readFileSync(".local/db-password", "utf8").trim(),
      max: 1,
    });
    const accounts = [randomUUID(), randomUUID()],
      hashes: string[] = [];
    const other = await browser.newPage({
      baseURL: origin,
      viewport: page.viewportSize()!,
    });
    try {
      await db.query(
        "INSERT INTO account_platform.accounts(id,state) VALUES ($1,'active'),($2,'active')",
        accounts,
      );
      for (const [i, client] of [page, other].entries()) {
        const session = randomUUID(),
          token = randomBytes(32).toString("base64url");
        hashes.push(createHash("sha256").update(token).digest("hex"));
        await db.query(
          "INSERT INTO account_platform.sessions(id,account_id,token_hash,expires_at) VALUES ($1,$2,$3,now()+interval '1 hour')",
          [session, accounts[i], hashes[i]],
        );
        await client.context().addCookies([
          {
            name: "ourspace_session",
            value: session + ":" + token,
            url: origin,
            httpOnly: true,
            sameSite: "Lax",
          },
        ]);
      }
      const invite = randomUUID(),
        space = randomUUID();
      await db.query("BEGIN");
      await db.query(
        "INSERT INTO account_platform.pairing_invitations(id,creator_id,token_hash) VALUES ($1,$2,$3)",
        [invite, accounts[0], randomBytes(32).toString("hex")],
      );
      await db.query(
        "UPDATE account_platform.pairing_invitations SET state='awaiting_confirmation',accepted_by=$2,accepted_at=clock_timestamp() WHERE id=$1",
        [invite, accounts[1]],
      );
      await db.query(
        "UPDATE account_platform.pairing_invitations SET state='consumed',confirmed_at=clock_timestamp(),ended_at=clock_timestamp() WHERE id=$1",
        [invite],
      );
      await db.query(
        "INSERT INTO account_platform.couple_spaces(id,invitation_id) VALUES ($1,$2)",
        [space, invite],
      );
      await db.query(
        "INSERT INTO account_platform.couple_memberships(space_id,account_id,slot) VALUES ($1,$2,1),($1,$3,2)",
        [space, ...accounts],
      );
      await db.query(
        "INSERT INTO account_platform.profiles(user_id,display_name) VALUES ($1,'Lan'),($2,'Nam')",
        accounts,
      );
      await db.query("COMMIT");
      await provide({ other, db, accounts, hashes });
    } finally {
      await other.close();
      await db.end();
    }
  },
});
export const button = (page: Page, name: string) =>
  page.getByRole("button", { name, exact: true });
export const post = (page: Page, fields: Record<string, unknown>) =>
  page.request.post(origin + "/api/places", {
    headers: { origin },
    data: { commandId: randomUUID(), ...fields },
  });
export async function write(page: Page, fields: Record<string, unknown>) {
  const response = await post(page, fields);
  expect(response.status()).toBe(200);
  return (await response.json()).id as string;
}
export const create = (page: Page, name = "Hồ sen", category = "nature") =>
  write(page, {
    op: "place",
    name,
    categories: [category],
    tags: [],
    details: {},
  });
export async function clickSave(page: Page, name: string, status = 200) {
  const result = page.waitForResponse(
    (r) => r.request().method() === "POST" && r.url().includes("/api/places"),
  );
  await button(page, name).click();
  const response = await result;
  expect(response.status()).toBe(status);
  if (status === 200) return response.json();
  return null;
}
export async function confirmSave(page: Page, name: string) {
  page.once("dialog", (d) => d.accept());
  return clickSave(page, name);
}
export { expect };
