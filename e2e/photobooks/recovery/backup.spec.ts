import { expect, test } from "@playwright/test";
import { createHash, randomUUID } from "node:crypto";
import { readFileSync } from "node:fs";
import { Pool } from "pg";

type Fixture = {
  database: string;
  actors: Array<{ id: string; session: string; token: string }>;
  expired: { session: string; token: string };
  samples: Array<{ project: string; actorIndex: number; bookId: string; pageId: string; title: string; body: string; stickerId: string; imageId: string; variantId: string; imageSha256: string }>;
};

test("restored backup preserves content, real image bytes and revoked permissions", async ({ page, context, request }, testInfo) => {
  test.setTimeout(90_000);
  const fixture = JSON.parse(readFileSync(process.env.OURSPACE_RECOVERY_FIXTURE!, "utf8")) as Fixture;
  expect(fixture.database).toBe(process.env.OURSPACE_E2E_DATABASE);
  const db = new Pool({ host: "127.0.0.1", port: 55432, database: fixture.database,
    user: "ourspace_owner", password: readFileSync(".local/db-password", "utf8").trim(), max: 1 });
  const cookie = (actor: { session: string; token: string }) => `ourspace_session=${actor.session}:${actor.token}`;
  try {
    for (const sample of fixture.samples.filter(value => value.project === testInfo.project.name)) {
      const actor = fixture.actors[sample.actorIndex];
      const other = fixture.actors[1 - sample.actorIndex];
      const path = `/api/photobooks/${sample.bookId}`;
      expect((await request.get(path, { headers: { Cookie: cookie(fixture.expired) } })).status()).toBe(401);
      const denied = await request.get(path, { headers: { Cookie: cookie(other) } });
      expect([403, 404]).toContain(denied.status());
      expect(await denied.text()).not.toContain(sample.body);
      const pageVersion = (await db.query("SELECT version FROM photobooks.pages WHERE id=$1", [sample.pageId])).rows[0].version;
      const deniedEdit = await request.patch(`${path}/pages/${sample.pageId}`, {
        headers: { Cookie: cookie(other), Origin: "http://127.0.0.1:3103" },
        data: { commandId: randomUUID(), expectedVersion: Number(pageVersion), elementId: randomUUID(), title: "Denied", text: "Must not save", confirmed: true },
      });
      expect(deniedEdit.status()).toBe(403);
      const imagePath = `/api/media/variants/${sample.variantId}`;
      expect([403, 404]).toContain((await request.get(imagePath, { headers: { Cookie: cookie(other) } })).status());
      const image = await request.get(imagePath, { headers: { Cookie: cookie(actor) } });
      expect(image.status()).toBe(200);
      expect(createHash("sha256").update(await image.body()).digest("hex")).toBe(sample.imageSha256);
      await context.addCookies([{ name: "ourspace_session", value: `${actor.session}:${actor.token}`,
        url: "http://127.0.0.1:3103", httpOnly: true, sameSite: "Lax" }]);
      await page.goto(`/photobooks/${sample.bookId}`);
      await expect(page.getByRole("heading", { name: sample.title, exact: true })).toBeVisible();
      await expect(page.getByRole("textbox", { name: "Nội dung chữ", exact: true })).toHaveValue(sample.body);
      const restoredElements = (await db.query("SELECT content->'elements' AS elements FROM photobooks.pages WHERE id=$1", [sample.pageId])).rows[0].elements as Array<{ id: string; type: string }>;
      expect(restoredElements).toEqual(expect.arrayContaining([
        expect.objectContaining({ id: sample.stickerId, type: "sticker" }),
        expect.objectContaining({ id: sample.imageId, type: "image" }),
      ]));
      await expect(page.getByRole("img", { name: "Ảnh trong photobook", exact: true })).toBeVisible();
      await expect.poll(() => page.getByRole("img", { name: "Ảnh trong photobook", exact: true })
        .evaluate(image => (image as HTMLImageElement).naturalWidth)).toBeGreaterThan(0);
      const afterEdit = `${sample.body} — edited after system restore`;
      await page.getByRole("textbox", { name: "Nội dung chữ", exact: true }).fill(afterEdit);
      await page.getByRole("button", { name: "Tạo bản nháp để lưu", exact: true }).click();
      await expect.poll(async () => (await db.query("SELECT e->>'text' AS text FROM photobooks.pages,jsonb_array_elements(content->'elements') e WHERE id=$1 AND e->>'type'='text'", [sample.pageId])).rows[0]?.text).toBe(afterEdit);
      await page.reload();
      await expect(page.getByRole("textbox", { name: "Nội dung chữ", exact: true })).toHaveValue(afterEdit);
      await expect(page.locator(`[data-element-id="${sample.stickerId}"]`).first()).toBeVisible();
      expect((await db.query("SELECT count(*)::integer AS count FROM account_platform.resource_grants WHERE resource_id=$1 AND revoked_at IS NULL", [sample.bookId])).rows[0].count).toBe(0);
      expect((await request.get(path, { headers: { Cookie: cookie(other) } })).ok()).toBe(false);
    }
  } finally {
    await db.end();
  }
});
