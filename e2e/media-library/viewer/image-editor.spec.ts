import { expect, test } from "@playwright/test";
import { createHash, randomBytes, randomUUID } from "node:crypto";
import { readFileSync } from "node:fs";
import { Pool } from "pg";
import sharp from "sharp";
import { localStorageToken } from "../../support/local-storage";

test("M02 editor previews, resets, saves an immutable version, and lets the viewer choose it", async ({ page, context, request }) => {
  test.setTimeout(60_000);
  const db = new Pool({ host: "127.0.0.1", port: 55432, database: process.env.OURSPACE_E2E_DATABASE ?? "ourspace", user: "ourspace_owner", password: readFileSync(".local/db-password", "utf8").trim(), max: 1 });
  const users = [randomUUID(), randomUUID()];
  const sessions = users.map(() => randomUUID());
  const tokens = users.map(() => randomBytes(32).toString("base64url"));
  const ownerHash = createHash("sha256").update(tokens[0]).digest("hex");
  const storageHeaders = { Authorization: `Bearer ${localStorageToken()}`, "Content-Type": "application/octet-stream" };
  let mediaId: string | undefined;
  let originalKey: string | undefined;
  try {
    for (let i = 0; i < users.length; i++) {
      await db.query("INSERT INTO account_platform.accounts(id,state) VALUES ($1,'active')", [users[i]]);
      await db.query("INSERT INTO account_platform.sessions(id,account_id,token_hash,expires_at) VALUES ($1,$2,$3,now()+interval '1 hour')", [sessions[i], users[i], createHash("sha256").update(tokens[i]).digest("hex")]);
    }
    const original = await sharp({ create: { width: 100, height: 80, channels: 3, background: "#306090" } }).png().toBuffer();
    originalKey = randomUUID();
    mediaId = (await db.query("SELECT app_internal.register_media($1,gen_random_uuid(),'Editor fixture.png','image/png','media',$2,$3,$4) AS id", [ownerHash, originalKey, original.byteLength, createHash("sha256").update(original).digest("hex")])).rows[0].id;
    await db.query("UPDATE media_library.media SET original_name='Editor fixture.png' WHERE id=$1", [mediaId]);
    expect((await request.post(`http://127.0.0.1:55435/object/media/${originalKey}`, { headers: storageHeaders, data: original })).ok()).toBe(true);
    expect((await db.query("SELECT * FROM app_internal.read_media_preview_source($1,$2)", [ownerHash, mediaId])).rows).toHaveLength(1);
    expect((await request.get(`http://127.0.0.1:55435/object/media/${originalKey}`, { headers: { Authorization: storageHeaders.Authorization } })).status()).toBe(200);
    const originalBinding = (await db.query("SELECT row_to_json(b) AS value FROM app_internal.binary_objects b WHERE b.resource_id=$1 AND b.purpose='original'", [mediaId])).rows[0].value;
    const originalDownload = await request.get(`/api/media/download/${mediaId}`, { headers: { Origin: "http://127.0.0.1:3103", Cookie: `ourspace_session=${sessions[0]}:${tokens[0]}` } });
    expect(originalDownload.status(), await originalDownload.text()).toBe(200);
    expect(Buffer.from(await originalDownload.body())).toEqual(original);
    expect(originalDownload.headers()["cache-control"]).toContain("no-store");
    expect(originalDownload.headers()["content-disposition"]).toContain("Editor%20fixture.png");
    expect(originalDownload.headers()["content-type"]).toBe("application/octet-stream");
    expect(originalDownload.headers()["location"]).toBeUndefined();
    const viewerResponse = await request.get(`http://127.0.0.1:3103/api/media/view/${mediaId}`, { headers: { Cookie: `ourspace_session=${sessions[0]}:${tokens[0]}` } });
    expect(viewerResponse.status(), await viewerResponse.text()).toBe(200);
    await context.addCookies([{ name: "ourspace_session", value: `${sessions[0]}:${tokens[0]}`, url: "http://127.0.0.1:3103", httpOnly: true, sameSite: "Lax" }]);
    await page.goto("/media");
    await page.getByRole("button", { name: "Xem Editor fixture.png", exact: true }).click();
    const viewer = page.getByRole("dialog", { name: "Xem ảnh" });
    await expect(viewer.getByRole("heading", { name: "Editor fixture.png" })).toBeVisible();
    let warning = "";
    page.once("dialog", async (dialog) => { warning = dialog.message(); await dialog.accept(); });
    const downloadWaiter = page.waitForEvent("download");
    await viewer.getByRole("link", { name: "Tải file gốc", exact: true }).click();
    const downloaded = await downloadWaiter;
    expect(warning).toContain("EXIF/GPS");
    expect(downloaded.suggestedFilename()).toBe("Editor fixture.png");
    expect(readFileSync((await downloaded.path())!, null)).toEqual(original);
    await viewer.getByText("Thông tin ảnh", { exact: true }).click();
    const panel = viewer.getByRole("region", { name: "Phiên bản ảnh" });
    await panel.getByRole("button", { name: "Chỉnh sửa ảnh", exact: true }).click();
    await expect(panel.getByText("Cắt ảnh · 100 × 80 px gốc", { exact: true })).toBeVisible();
    const preview = panel.getByLabel("Bản xem trước chỉnh sửa");
    await expect.poll(() => preview.evaluate((node) => [(node as HTMLCanvasElement).width, (node as HTMLCanvasElement).height])).toEqual([64, 51]);
    await panel.getByLabel("Tỷ lệ khung hình", { exact: true }).selectOption("1:1");
    await panel.getByRole("button", { name: "Xoay 90°", exact: true }).click();
    const brightness = panel.getByLabel(/Độ sáng/);
    await brightness.focus();
    for (let i = 0; i < 5; i++) await brightness.press("ArrowRight");
    await expect.poll(() => preview.evaluate((node) => [(node as HTMLCanvasElement).width, (node as HTMLCanvasElement).height])).toEqual([51, 51]);
    await panel.getByRole("button", { name: "Đặt lại", exact: true }).click();
    await expect(panel.getByLabel("Tỷ lệ khung hình", { exact: true })).toHaveValue("free");
    await expect.poll(() => preview.evaluate((node) => [(node as HTMLCanvasElement).width, (node as HTMLCanvasElement).height])).toEqual([64, 51]);

    await panel.getByLabel("Tỷ lệ khung hình", { exact: true }).selectOption("1:1");
    await panel.getByRole("button", { name: "Xoay 90°", exact: true }).click();
    await brightness.focus();
    for (let i = 0; i < 5; i++) await brightness.press("ArrowRight");
    const commands: string[] = [];
    let loseFirstResponse = true;
    await page.route("**/api/media/variants", async (route) => {
      const url = new URL(route.request().url());
      if (route.request().method() !== "POST" || url.pathname !== "/api/media/variants") { await route.continue(); return; }
      commands.push(route.request().postData() ?? "");
      const response = await route.fetch();
      expect(response.status()).toBe(200);
      if (loseFirstResponse) { loseFirstResponse = false; await route.abort(); }
      else await route.fulfill({ response });
    });
    await panel.getByRole("button", { name: "Save Version", exact: true }).click();
    await expect(panel.getByRole("status")).toContainText("Chưa xác minh được kết quả lưu");
    await page.unroute("**/api/media/variants");
    await page.route("**/api/media/variants", async (route) => {
      const url = new URL(route.request().url());
      if (route.request().method() !== "POST" || url.pathname !== "/api/media/variants") { await route.continue(); return; }
      commands.push(route.request().postData() ?? "");
      await route.continue();
    });
    await panel.getByRole("button", { name: "Thử lại Save Version", exact: true }).click();
    await expect(panel.getByRole("status")).toContainText("Đã lưu phiên bản mới");
    await page.unroute("**/api/media/variants");
    expect(commands).toHaveLength(2);
    expect(JSON.parse(commands[0])).toEqual(JSON.parse(commands[1]));
    await expect.poll(() => viewer.locator("img").evaluate((node) => (node as HTMLImageElement).naturalWidth)).toBe(80);
    const stored = await db.query("SELECT v.id,v.state,v.recipe,b.byte_size,b.sha256,b.object_key FROM media_library.media_variants v JOIN app_internal.binary_objects b ON b.id=v.id WHERE v.media_id=$1", [mediaId]);
    expect(stored.rows).toHaveLength(1);
    expect(stored.rows[0]).toMatchObject({ state: "ready", recipe: JSON.parse(commands[0]).recipe });
    expect((await db.query("SELECT row_to_json(b) AS value FROM app_internal.binary_objects b WHERE b.resource_id=$1 AND b.purpose='original'", [mediaId])).rows[0].value).toEqual(originalBinding);
    const listing = await (await request.get(`/api/media/variants?mediaId=${mediaId}`, { headers: { Origin: "http://127.0.0.1:3103", Cookie: `ourspace_session=${sessions[0]}:${tokens[0]}` } })).json();
    expect(listing.variants).toHaveLength(1);
    await panel.getByLabel("Chọn phiên bản ảnh", { exact: true }).selectOption(stored.rows[0].id);
    await expect.poll(() => viewer.locator("img").evaluate((node) => (node as HTMLImageElement).naturalWidth)).toBe(80);
    await panel.getByRole("button", { name: "Xem bản gốc", exact: true }).click();
    await expect.poll(() => viewer.locator("img").evaluate((node) => (node as HTMLImageElement).naturalWidth)).toBe(64);

    const invitation = randomUUID(), space = randomUUID();
    await db.query("BEGIN");
    await db.query("INSERT INTO account_platform.pairing_invitations(id,creator_id,token_hash) VALUES ($1,$2,$3)", [invitation, users[0], createHash("sha256").update(randomBytes(32)).digest("hex")]);
    await db.query("UPDATE account_platform.pairing_invitations SET state='awaiting_confirmation',accepted_by=$2,accepted_at=clock_timestamp() WHERE id=$1", [invitation, users[1]]);
    await db.query("UPDATE account_platform.pairing_invitations SET state='consumed',confirmed_at=clock_timestamp(),ended_at=clock_timestamp() WHERE id=$1", [invitation]);
    await db.query("INSERT INTO account_platform.couple_spaces(id,invitation_id) VALUES ($1,$2)", [space, invitation]);
    await db.query("INSERT INTO account_platform.couple_memberships(space_id,account_id,slot) VALUES ($1,$2,1),($1,$3,2)", [space, users[0], users[1]]);
    await db.query("INSERT INTO account_platform.resource_grants(id,resource_id,granted_by,grantee_id,space_id,role) VALUES ($1,$2,$3,$4,$5,'viewer')", [randomUUID(), mediaId, users[0], users[1], space]);
    await db.query("COMMIT");
    await context.addCookies([{ name: "ourspace_session", value: `${sessions[1]}:${tokens[1]}`, url: "http://127.0.0.1:3103", httpOnly: true, sameSite: "Lax" }]);
    await page.reload();
    await page.getByRole("button", { name: "Xem Editor fixture.png", exact: true }).click();
    const viewerOnly = page.getByRole("dialog", { name: "Xem ảnh" });
    await expect(viewerOnly.getByRole("link", { name: "Tải file gốc", exact: true })).toHaveCount(0);
    const deniedDownload = await request.get(`/api/media/download/${mediaId}`, { headers: { Origin: "http://127.0.0.1:3103", Cookie: `ourspace_session=${sessions[1]}:${tokens[1]}` } });
    expect(deniedDownload.status()).toBe(404);
    await viewerOnly.getByText("Thông tin ảnh", { exact: true }).click();
    const viewerPanel = viewerOnly.getByRole("region", { name: "Phiên bản ảnh" });
    await expect(viewerPanel.getByRole("button", { name: "Chỉnh sửa ảnh", exact: true })).toHaveCount(0);
    await expect(viewerPanel.getByLabel("Chọn phiên bản ảnh", { exact: true }).locator("option")).toHaveCount(2);
    await viewerPanel.getByLabel("Chọn phiên bản ảnh", { exact: true }).selectOption(stored.rows[0].id);
    await expect.poll(() => viewerOnly.locator("img").evaluate((node) => (node as HTMLImageElement).naturalWidth)).toBe(80);
  } finally {
    await db.query("UPDATE account_platform.sessions SET revoked_at=coalesce(revoked_at,clock_timestamp()) WHERE account_id=ANY($1::uuid[])", [users]);
    if (mediaId) {
      const keys = (await db.query("SELECT object_key FROM app_internal.binary_objects WHERE resource_id=$1 OR id IN (SELECT id FROM media_library.media_variants WHERE media_id=$1)", [mediaId])).rows.map((row) => row.object_key);
      if (keys.length) await request.delete("http://127.0.0.1:55435/object/media", { headers: storageHeaders, data: { prefixes: keys } });
    }
    await db.end();
  }
});
