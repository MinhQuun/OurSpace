import { test, expect } from "@playwright/test";
import { createHash, randomBytes, randomUUID } from "node:crypto";
import { readFileSync } from "node:fs";
import { Pool } from "pg";

test("album metadata export is reachable and downloads on this viewport", async ({ page, context }) => {
  test.setTimeout(60_000);
  const db = new Pool({ host: "127.0.0.1", port: 55432, database: process.env.OURSPACE_E2E_DATABASE ?? "ourspace", user: "ourspace_owner", password: readFileSync(".local/db-password", "utf8").trim(), max: 1 });
  const user = randomUUID(), session = randomUUID(), token = randomBytes(32).toString("base64url");
  try {
    await db.query("INSERT INTO account_platform.accounts(id,state) VALUES ($1,'active')", [user]);
    await db.query("INSERT INTO account_platform.sessions(id,account_id,token_hash,expires_at) VALUES ($1,$2,$3,now()+interval '1 hour')", [session, user, createHash("sha256").update(token).digest("hex")]);
    const album = (await db.query("SELECT app_internal.register_album($1,gen_random_uuid(),'Metadata export UI synthetic',NULL) AS id", [createHash("sha256").update(token).digest("hex")])).rows[0].id as string;
    await context.addCookies([{ name: "ourspace_session", value: `${session}:${token}`, url: "http://127.0.0.1:3103", httpOnly: true, sameSite: "Lax" }]);

    await page.goto("/media");
    await page.getByLabel("Album", { exact: true }).selectOption(album);
    const link = page.getByRole("link", { name: "Tải metadata album (JSON)", exact: true });
    await expect(link).toBeVisible();
    await expect(page.getByText("Gói metadata không chứa ảnh gốc, GPS hoặc đường dẫn lưu trữ.", { exact: true })).toBeVisible();
    const downloadPromise = page.waitForEvent("download");
    await link.click();
    const download = await downloadPromise;
    expect(download.suggestedFilename()).toBe(`our-space-album-metadata-${album}.json`);
    const stream = await download.createReadStream();
    if (!stream) throw new Error("Metadata attachment did not create a readable download.");
    const chunks: Buffer[] = [];
    for await (const chunk of stream) chunks.push(Buffer.from(chunk));
    expect(JSON.parse(Buffer.concat(chunks).toString("utf8"))).toMatchObject({
      format: "our-space.media-album-metadata",
      version: 1,
      album: { id: album, title: "Metadata export UI synthetic" },
      media: [],
    });
  } finally {
    await db.query("UPDATE account_platform.sessions SET revoked_at=coalesce(revoked_at,clock_timestamp()) WHERE id=$1", [session]);
    await db.end();
  }
});
