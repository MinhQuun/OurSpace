import { expect, test } from "@playwright/test";
import { createHash, randomBytes, randomUUID } from "node:crypto";
import { readFileSync } from "node:fs";
import { Pool } from "pg";

for (const width of [390, 1280]) {
  test(`Gallery queues selection and album ZIP exports at ${width}px`, async ({ page, context }) => {
    test.setTimeout(60_000);
    await page.setViewportSize({ width, height: 900 });
    const db = new Pool({
      host: "127.0.0.1",
      port: 55432,
      database: "ourspace",
      user: "ourspace_owner",
      password: readFileSync(".local/db-password", "utf8").trim(),
      max: 1,
    });
    const user = randomUUID();
    const sessionId = randomUUID();
    const token = randomBytes(32).toString("base64url");
    const sessionHash = createHash("sha256").update(token).digest("hex");
    const marker = randomUUID();
    const albumTitle = `Export album ${marker}`;
    const mediaTitle = `Export media ${marker}`;
    let mediaId = "";
    let albumId = "";
    const requests: Array<Record<string, unknown>> = [];
    const jobs: Array<Record<string, unknown>> = [];
    try {
      await db.query("INSERT INTO m10.accounts(id,state) VALUES ($1,'active')", [user]);
      await db.query(
        "INSERT INTO m10.sessions(id,account_id,token_hash,expires_at) VALUES ($1,$2,$3,now()+interval '1 hour')",
        [sessionId, user, sessionHash],
      );
      albumId = (await db.query(
        "SELECT app_internal.register_album($1,gen_random_uuid(),$2,NULL) id",
        [sessionHash, albumTitle],
      )).rows[0].id as string;
      mediaId = (await db.query(
        "SELECT app_internal.register_media($1,gen_random_uuid(),$2,'image/png','media',gen_random_uuid(),3,repeat('a',64)) id",
        [sessionHash, mediaTitle],
      )).rows[0].id as string;
      await db.query("SELECT app_internal.add_media_to_album($1,gen_random_uuid(),$2,$3)", [sessionHash, albumId, mediaId]);
      await context.addCookies([{
        name: "ourspace_session",
        value: `${sessionId}:${token}`,
        url: "http://127.0.0.1:3103",
        httpOnly: true,
        sameSite: "Lax",
      }]);
      await page.goto("/media");
      const liveListing = await page.evaluate(async () => {
        const response = await fetch("/api/media/export", { cache: "no-store" });
        return { status: response.status, body: await response.json() };
      });
      expect(liveListing.status).toBe(200);
      expect(liveListing.body).toMatchObject({ jobs: [] });

      await page.route("**/api/media/export", async (route) => {
        if (route.request().method() === "POST") {
          const body = route.request().postDataJSON() as Record<string, unknown>;
          requests.push(body);
          jobs.unshift({
            id: randomUUID(),
            scope: body.scope,
            status: "completed",
            item_count: 1,
            exported_count: 1,
            skipped_count: 0,
            created_at: new Date().toISOString(),
            completed_at: new Date().toISOString(),
          });
          await route.fulfill({ status: 202, json: { jobId: jobs[0]?.id, scope: body.scope, status: "queued" } });
          return;
        }
        await route.fulfill({ json: { jobs } });
      });

      await page.getByRole("button", { name: "Chọn nhiều", exact: true }).click();
      await page.getByRole("checkbox", { name: `Chọn ${mediaTitle}`, exact: true }).check();
      await page.getByRole("button", { name: "Tạo gói ZIP media đã chọn", exact: true }).click();
      await expect(page.getByRole("link", { name: "Tải gói ZIP", exact: true }).first()).toBeVisible();
      expect(requests[0]).toMatchObject({ scope: "selection", mediaIds: [mediaId] });

      await page.getByRole("button", { name: "Thoát chọn nhiều", exact: true }).click();
      await page.getByRole("button", { name: "Mở thư viện album", exact: true }).click();
      await page.getByRole("button", { name: `Mở album ${albumTitle}`, exact: true }).click();
      await page.getByRole("button", { name: "Tạo gói ZIP album", exact: true }).click();
      await expect(page.getByRole("link", { name: "Tải gói ZIP", exact: true }).first()).toBeVisible();
      expect(requests[1]).toMatchObject({ scope: "album", albumId });
    } finally {
      await db.query(
        "UPDATE m10.sessions SET revoked_at=clock_timestamp() WHERE account_id=$1 AND revoked_at IS NULL",
        [user],
      );
      await db.end();
    }
  });
}
