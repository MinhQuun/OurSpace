import { expect, test } from "@playwright/test";
import { createHash, randomBytes, randomUUID } from "node:crypto";
import { readFileSync } from "node:fs";
import { Pool } from "pg";

test("canvas copy duplicates every type, pastes across Pages, and retries one committed command", async ({ page, context }) => {
  test.setTimeout(120_000);
  const db = new Pool({ host: "127.0.0.1", port: 55432,
    database: process.env.OURSPACE_E2E_DATABASE ?? "ourspace", user: "ourspace_owner",
    password: readFileSync(".local/db-password", "utf8").trim(), max: 1 });
  const owner = randomUUID();
  const session = randomUUID();
  const token = randomBytes(32).toString("base64url");
  const hash = createHash("sha256").update(token).digest("hex");
  let bookId = "";
  try {
    await db.query("INSERT INTO account_platform.accounts(id,state) VALUES ($1,'active')", [owner]);
    await db.query("INSERT INTO account_platform.sessions(id,account_id,token_hash,expires_at) VALUES ($1,$2,$3,now()+interval '1 hour')", [session, owner, hash]);
    bookId = (await db.query("SELECT app_internal.register_photobook($1,$2,'Canvas copy',NULL,'portrait') AS id", [hash, randomUUID()])).rows[0].id;
    await db.query("SELECT app_internal.create_photobook_page($1,$2,$3,1,NULL,NULL)", [hash, randomUUID(), bookId]);
    const pages = (await db.query("SELECT id FROM photobooks.pages WHERE book_id=$1 ORDER BY page_order", [bookId])).rows;
    const sourcePage = pages[0].id;
    const targetPage = pages[1].id;
    const mediaId = (await db.query("SELECT app_internal.register_media($1,$2,'Copy image','image/png','media',$3,68,$4) AS id", [hash, randomUUID(), randomUUID(), "a".repeat(64)])).rows[0].id;
    const imageId = randomUUID();
    await db.query("SELECT app_internal.place_photobook_page_media($1,$2,$3,$4,1,$5,$6,NULL,true)", [hash, randomUUID(), bookId, sourcePage, imageId, mediaId]);
    const layout = { x: .12, y: .2, width: .3, height: .25 };
    const sourceElements: Array<Record<string, unknown>> = [
      { id: randomUUID(), type: "text", role: "canvas", text: "Independent copied text", typography: { fontFamily: "serif", fontSize: 24, color: "#123456", textAlign: "center" } },
      { id: randomUUID(), type: "sticker", role: "canvas", emoji: "🌸" },
      { id: randomUUID(), type: "shape", role: "canvas", shape: "ellipse", fillColor: "#123456", borderColor: "#ABCDEF", borderWidth: 3, opacity: .5 },
      { id: imageId, type: "image", mediaId, variantId: null, crop: { zoom: 1.4, x: .1, y: -.1 }, borderColor: "#ABCDEF", borderWidth: 4, opacity: .7 },
    ].map((element) => ({ ...element, layout, rotation: 20, hidden: false, locked: false }));
    await db.query("UPDATE photobooks.pages SET content=$1::jsonb,version=version+1 WHERE id=$2", [JSON.stringify({ elements: sourceElements }), sourcePage]);
    const origin = new URL(test.info().project.use.baseURL as string).origin;
    await context.addCookies([{ name: "ourspace_session", value: `${session}:${token}`, url: origin, httpOnly: true, sameSite: "Lax" }]);
    // Only preview bytes are a fixture. All copy and read commands use the real API/DB.
    await page.route(`**/api/media/preview/${mediaId}*`, (route) => route.fulfill({ status: 200,
      contentType: "image/png", body: Buffer.from("iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mP8/x8AAwMCAO+/Wl8AAAAASUVORK5CYII=", "base64") }));
    await page.goto(`/photobooks/${bookId}`);
    const editor = page.getByRole("region", { name: "Bố cục nâng cao" });
    const controls = editor.getByRole("group", { name: "Sao chép phần tử Canvas" });
    const select = async (id: unknown) => {
      await editor.getByLabel("Các lớp trên trang").locator(`[data-element-id="${id}"] button[aria-pressed]`).click();
    };
    const elements = async (id: string): Promise<Array<Record<string, unknown>>> =>
      (await db.query("SELECT content->'elements' AS elements FROM photobooks.pages WHERE id=$1", [id])).rows[0].elements;
    for (const original of sourceElements) {
      await select(original.id);
      const response = page.waitForResponse((r) => r.url().endsWith(`/pages/${sourcePage}/elements/copy`) && r.request().method() === "POST");
      await controls.getByRole("button", { name: "Nhân đôi phần tử", exact: true }).click();
      const result = await response;
      expect(result.status()).toBe(200);
      const receipt = await result.json();
      expect(receipt.elementId).not.toBe(original.id);
      const copied = (await elements(sourcePage)).find((element) => element.id === receipt.elementId);
      expect(copied).toEqual({ ...original, id: receipt.elementId, role: "canvas" });
      await expect(editor.getByLabel("Các lớp trên trang").locator(`[data-element-id="${receipt.elementId}"]`)).toBeVisible();
      await expect(controls.getByRole("button", { name: "Nhân đôi phần tử", exact: true })).toBeEnabled();
      const beforeUndo = await elements(sourcePage);
      const historyPath = `/api/photobooks/${bookId}/pages/${sourcePage}/elements/copy-presence`;
      const undo = page.waitForResponse((r) => r.url().endsWith(historyPath) && r.request().method() === "PATCH");
      await editor.getByRole("button", { name: "Hoàn tác Canvas", exact: true }).click();
      expect((await undo).status()).toBe(200);
      await expect(editor.getByRole("button", { name: "Làm lại Canvas", exact: true })).toBeEnabled();
      expect(await elements(sourcePage)).toEqual(beforeUndo.filter((item) => item.id !== receipt.elementId));
      const redo = page.waitForResponse((r) => r.url().endsWith(historyPath) && r.request().method() === "PATCH");
      await editor.getByRole("button", { name: "Làm lại Canvas", exact: true }).click();
      expect((await redo).status()).toBe(200);
      await expect(editor.getByRole("button", { name: "Hoàn tác Canvas", exact: true })).toBeEnabled();
      expect(await elements(sourcePage)).toEqual(beforeUndo);
    }
    expect((await elements(sourcePage)).slice(0, 4)).toEqual(sourceElements);
    // The clipboard survives Page navigation. Response loss after commit must not
    // create another target or regenerate either command ID or element ID.
    await select(imageId);
    await controls.getByRole("button", { name: "Sao chép phần tử", exact: true }).click();
    await page.getByRole("button", { name: "Mở trang 2 trong trình sửa", exact: true }).click();
    await expect(controls.getByRole("button", { name: "Dán phần tử", exact: true })).toBeEnabled();
    const path = `/api/photobooks/${bookId}/pages/${targetPage}/elements/copy`;
    const commands: Array<Record<string, unknown>> = [];
    await page.route(`**${path}`, async (route) => {
      commands.push(route.request().postDataJSON());
      const response = await route.fetch();
      expect(response.status()).toBe(200);
      if (commands.length === 1) await route.fulfill({ status: 503, json: { error: "synthetic response loss" } });
      else await route.fulfill({ response });
    });
    await controls.getByRole("button", { name: "Dán phần tử", exact: true }).click();
    await expect(controls.getByRole("button", { name: "Thử lại đúng lệnh sao chép" })).toBeVisible();
    await expect(controls.getByRole("button", { name: "Dán phần tử", exact: true })).toBeDisabled();
    await controls.getByRole("button", { name: "Thử lại đúng lệnh sao chép" }).click();
    await expect(controls.getByRole("button", { name: "Thử lại đúng lệnh sao chép" })).toHaveCount(0);
    expect(commands).toHaveLength(2);
    expect(commands[1]).toEqual(commands[0]);
    expect((await elements(targetPage)).filter((element) => element.id === commands[0].elementId)).toEqual([
      { ...sourceElements[3], id: commands[0].elementId, role: "canvas" },
    ]);
    expect((await db.query("SELECT count(*)::int AS count FROM app_internal.audit_events WHERE command_id=$1", [commands[0].commandId])).rows[0].count).toBe(1);
    expect((await db.query("SELECT count(*)::int AS count FROM media_library.media_usage_links WHERE consumer_resource_id=$1 AND placement_id=$2 AND revoked_at IS NULL", [targetPage, commands[0].elementId])).rows[0].count).toBe(1);
    await page.unroute(`**${path}`);
    const historyPath = `/api/photobooks/${bookId}/pages/${targetPage}/elements/copy-presence`;
    const historyCommands: Array<Record<string, unknown>> = [];
    const beforeHistory = await elements(targetPage);
    await page.route(`**${historyPath}`, async (route) => {
      historyCommands.push(route.request().postDataJSON());
      const response = await route.fetch();
      expect(response.status()).toBe(200);
      if (historyCommands.length === 1) await route.fulfill({ status: 503, json: { error: "synthetic history response loss" } });
      else await route.fulfill({ response });
    });
    await editor.getByRole("button", { name: "Hoàn tác Canvas", exact: true }).click();
    await expect(editor.getByRole("button", { name: "Thử lại đúng lệnh lịch sử bản sao" })).toBeVisible();
    await editor.getByRole("button", { name: "Thử lại đúng lệnh lịch sử bản sao" }).click();
    await expect(editor.getByRole("button", { name: "Thử lại đúng lệnh lịch sử bản sao" })).toHaveCount(0);
    expect(historyCommands).toHaveLength(2);
    expect({ ...historyCommands[0], leaseToken: null }).toEqual({ ...historyCommands[1], leaseToken: null });
    expect((await elements(targetPage)).some((item) => item.id === commands[0].elementId)).toBe(false);
    expect((await db.query("SELECT count(*)::int AS count FROM app_internal.audit_events WHERE command_id=$1", [historyCommands[0].commandId])).rows[0].count).toBe(1);
    await page.unroute(`**${historyPath}`);
    const redo = page.waitForResponse((r) => r.url().endsWith(historyPath) && r.request().method() === "PATCH");
    await editor.getByRole("button", { name: "Làm lại Canvas", exact: true }).click();
    expect((await redo).status()).toBe(200);
    await expect(editor.getByRole("button", { name: "Hoàn tác Canvas", exact: true })).toBeEnabled();
    expect(await elements(targetPage)).toEqual(beforeHistory);
    // Repeated paste is a deliberate new target after fresh source/destination read.
    const second = page.waitForResponse((r) => r.url().endsWith(path) && r.request().method() === "POST");
    await controls.getByRole("button", { name: "Dán phần tử", exact: true }).click();
    expect((await second).status()).toBe(200);
    await expect(controls.getByRole("button", { name: "Dán phần tử", exact: true })).toBeEnabled();
    const targetBefore = await elements(targetPage);
    // A stale clipboard must not silently copy changed source content.
    await db.query("UPDATE photobooks.pages SET content=jsonb_set(content,'{elements,3,opacity}','0.2'::jsonb),version=version+1 WHERE id=$1", [sourcePage]);
    await controls.getByRole("button", { name: "Dán phần tử", exact: true }).click();
    await expect(controls.getByRole("status").filter({ hasText: "Phần tử nguồn đã thay đổi" })).toBeVisible();
    expect(await elements(targetPage)).toEqual(targetBefore);
    expect(await page.evaluate(() => document.documentElement.scrollWidth <= window.innerWidth)).toBe(true);
    await controls.scrollIntoViewIfNeeded();
    await page.screenshot({ path: `.local/stage05-copy-${test.info().project.name}.png` });
  } finally {
    await db.query("UPDATE account_platform.sessions SET revoked_at=clock_timestamp() WHERE id=$1", [session]);
    if (bookId) await db.query("UPDATE account_platform.resources SET deleted_at=clock_timestamp() WHERE id=$1", [bookId]);
    await db.end();
  }
});
