import { expect, test } from "@playwright/test";
import { createHash, randomBytes, randomUUID } from "node:crypto";
import { readFileSync } from "node:fs";
import { Pool } from "pg";

test("image appearance preserves drafts, peer geometry, and exact history retries", async ({ page, context }) => {
  test.setTimeout(120_000);
  const db = new Pool({ host: "127.0.0.1", port: 55432,
    database: process.env.OURSPACE_E2E_DATABASE ?? "ourspace", user: "ourspace_owner",
    password: readFileSync(".local/db-password", "utf8").trim(), max: 1 });
  const owner = randomUUID();
  const session = randomUUID();
  const token = randomBytes(32).toString("base64url");
  const hash = createHash("sha256").update(token).digest("hex");
  const peerSession = randomUUID();
  const peerToken = randomBytes(32).toString("base64url");
  const peerHash = createHash("sha256").update(peerToken).digest("hex");
  const elementId = randomUUID();
  let bookId = "";
  let failImagePreview = false;
  try {
    await db.query("INSERT INTO account_platform.accounts(id,state) VALUES ($1,'active')", [owner]);
    await db.query("INSERT INTO account_platform.sessions(id,account_id,token_hash,expires_at) VALUES ($1,$2,$3,now()+interval '1 hour')", [session, owner, hash]);
    await db.query("INSERT INTO account_platform.sessions(id,account_id,token_hash,expires_at) VALUES ($1,$2,$3,now()+interval '1 hour')", [peerSession, owner, peerHash]);
    bookId = (await db.query("SELECT app_internal.register_photobook($1,$2,'Image appearance',NULL,'portrait') AS id", [hash, randomUUID()])).rows[0].id;
    const pageId = (await db.query("SELECT id FROM photobooks.pages WHERE book_id=$1 ORDER BY page_order LIMIT 1", [bookId])).rows[0].id;
    const mediaId = (await db.query("SELECT app_internal.register_media($1,$2,'Appearance image','image/png','media',$3,68,$4) AS id", [hash, randomUUID(), randomUUID(), "a".repeat(64)])).rows[0].id;
    await db.query("SELECT app_internal.place_photobook_page_media($1,$2,$3,$4,1,$5,$6,NULL,true)", [hash, randomUUID(), bookId, pageId, elementId, mediaId]);
    const origin = new URL(test.info().project.use.baseURL as string).origin;
    await context.addCookies([{ name: "ourspace_session", value: `${session}:${token}`, url: origin, httpOnly: true, sameSite: "Lax" }]);
    // Image delivery is a byte fixture; all save/lease/history calls hit the real API and database.
    await page.route(`**/api/media/preview/${mediaId}*`, (route) => failImagePreview ? route.fulfill({ status: 404 }) : route.fulfill({ status: 200,
      contentType: "image/png", body: Buffer.from("iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mP8/x8AAwMCAO+/Wl8AAAAASUVORK5CYII=", "base64") }));
    await page.goto(`/photobooks/${bookId}`);
    const editor = page.getByRole("region", { name: "Bố cục nâng cao" });
    const row = editor.getByLabel("Các lớp trên trang").locator(`[data-element-id="${elementId}"]`);
    await row.locator("button[aria-pressed]").click();
    const opacity = editor.getByLabel("Độ mờ ảnh (%)");
    const setOpacity = async (value: number) => {
      await opacity.focus();
      await opacity.press("Home");
      for (let step = 0; step < value; step++) await opacity.press("ArrowRight");
    };
    const border = editor.getByLabel("Độ dày viền ảnh (px)");
    const color = editor.getByLabel("Màu viền ảnh");
    const frame = editor.locator(`[data-element-id="${elementId}"] [data-image-frame]`);
    const path = `/api/photobooks/${bookId}/pages/${pageId}/elements/${elementId}/image-style`;
    const current = async () => (await db.query("SELECT value FROM photobooks.pages,jsonb_array_elements(content->'elements') value WHERE photobooks.pages.id=$1 AND value->>'id'=$2", [pageId, elementId])).rows[0]?.value;
    const save = async (button = "Lưu kiểu ảnh") => {
      const response = page.waitForResponse((r) => r.url().endsWith(path) && r.request().method() === "PATCH");
      await page.getByRole("button", { name: button, exact: true }).click();
      expect((await response).status()).toBe(200);
      await expect(opacity).toBeEnabled();
      await expect(page.getByRole("button", { name: "Lưu kiểu ảnh", exact: true })).toBeDisabled();
    };
    await setOpacity(0);
    await border.fill("12");
    await color.fill("#aabbcc");
    await save();
    await expect(frame).toHaveCSS("opacity", "0");
    await expect(editor.getByRole("button", { name: "Đổi kích thước phần tử đã chọn" })).toBeVisible();
    expect(await current()).toMatchObject({ opacity: 0, borderWidth: 12, borderColor: "#AABBCC", mediaId });

    // Persisted Undo must not discard a newer local appearance draft.
    await setOpacity(60);
    await editor.getByRole("button", { name: "Hoàn tác Canvas" }).click();
    await expect(editor.getByRole("status").filter({ hasText: "kiểu ảnh chưa lưu" })).toBeVisible();
    await expect(opacity).toHaveValue("60");
    expect((await current()).opacity).toBe(0);
    await editor.getByRole("button", { name: "Bỏ chỉnh sửa kiểu ảnh" }).click();
    await save("Hoàn tác Canvas");
    await expect(opacity).toHaveValue("100");
    await save("Làm lại Canvas");
    await expect(opacity).toHaveValue("0");

    // A different draft defers parent refresh; confirmed appearance must still remain visible.
    const toggle = editor.getByRole("button", { name: "Công cụ chỉnh sửa" });
    if (await toggle.isVisible()) await toggle.click();
    const unrelated = editor.getByLabel("Nội dung văn bản mới");
    await unrelated.fill("Keep this unsaved text");
    if (await editor.getByRole("button", { name: "Đóng", exact: true }).isVisible())
      await editor.getByRole("button", { name: "Đóng", exact: true }).click();
    await setOpacity(55);
    await save();
    await expect(frame).toHaveCSS("opacity", "0.55");
    await expect(opacity).toHaveValue("55");
    await save("Hoàn tác Canvas");
    await expect(frame).toHaveCSS("opacity", "0");
    await save("Làm lại Canvas");
    await expect(frame).toHaveCSS("opacity", "0.55");
    if (await toggle.isVisible()) await toggle.click();
    await expect(unrelated).toHaveValue("Keep this unsaved text");
    await unrelated.fill("Văn bản mới");
    if (await editor.getByRole("button", { name: "Đóng", exact: true }).isVisible())
      await editor.getByRole("button", { name: "Đóng", exact: true }).click();

    // Geometry changed by a second command must survive appearance preflight and Undo.
    await setOpacity(70);
    const lease = randomBytes(32).toString("base64url");
    const leaseHash = createHash("sha256").update(lease).digest("hex");
    await db.query("SELECT * FROM app_internal.acquire_photobook_element_edit_lease($1,$2,$3,$4,$5)", [peerHash, bookId, pageId, elementId, leaseHash]);
    const version = (await db.query("SELECT version FROM photobooks.pages WHERE id=$1", [pageId])).rows[0].version;
    const layout = { x: 0.15, y: 0.2, width: 0.45, height: 0.35 };
    const moved = await page.request.patch(`/api/photobooks/${bookId}/pages/${pageId}/elements/${elementId}/layout`, {
      headers: { origin, cookie: `${"ourspace_session"}=${peerSession}:${peerToken}` }, data: { commandId: randomUUID(), expectedVersion: Number(version), layout, confirmed: true, leaseToken: lease },
    });
    expect(moved.status()).toBe(200);
    await db.query("SELECT app_internal.release_photobook_element_edit_lease($1,$2,$3,$4,$5)", [peerHash, bookId, pageId, elementId, leaseHash]);
    await save();
    expect(await current()).toMatchObject({ layout, opacity: 0.7 });
    await save("Hoàn tác Canvas");
    expect(await current()).toMatchObject({ layout, opacity: 0.55 });

    // Lose the response after a real commit, then retry the identical history command.
    const commands: Array<Record<string, unknown>> = [];
    await page.route(`**${path}`, async (route) => {
      commands.push(route.request().postDataJSON());
      const response = await route.fetch();
      expect(response.status()).toBe(200);
      if (commands.length === 1) await route.fulfill({ status: 503, json: { error: "synthetic response loss" } });
      else await route.fulfill({ response });
    });
    await editor.getByRole("button", { name: "Làm lại Canvas" }).click();
    await expect(editor.getByRole("button", { name: "Thử lại lần lưu kiểu ảnh" })).toBeVisible();
    await save("Thử lại lần lưu kiểu ảnh");
    expect(commands).toHaveLength(2);
    expect({ ...commands[0], leaseToken: null }).toEqual({ ...commands[1], leaseToken: null });
    expect((await db.query("SELECT count(*)::int AS count FROM app_internal.audit_events WHERE command_id=$1", [commands[0].commandId])).rows[0].count).toBe(1);
    expect(await current()).toMatchObject({ layout, opacity: 0.7 });
    await page.unroute(`**${path}`);

    // A different session changes the same appearance while this tab has a local draft.
    await setOpacity(65);
    const peerStyleToken = randomBytes(32).toString("base64url");
    const peerStyleHash = createHash("sha256").update(peerStyleToken).digest("hex");
    await db.query("SELECT * FROM app_internal.acquire_photobook_element_edit_lease($1,$2,$3,$4,$5)", [peerHash, bookId, pageId, elementId, peerStyleHash]);
    const peerVersion = Number((await db.query("SELECT version FROM photobooks.pages WHERE id=$1", [pageId])).rows[0].version);
    const peerStyle = await page.request.patch(path, {
      headers: { origin, cookie: `ourspace_session=${peerSession}:${peerToken}` },
      data: { commandId: randomUUID(), expectedVersion: peerVersion, opacity: 0.9,
        borderColor: "#112233", borderWidth: 6, confirmed: true, leaseToken: peerStyleToken },
    });
    expect(peerStyle.status()).toBe(200);
    await db.query("SELECT app_internal.release_photobook_element_edit_lease($1,$2,$3,$4,$5)", [peerHash, bookId, pageId, elementId, peerStyleHash]);
    await editor.getByRole("button", { name: "Lưu kiểu ảnh", exact: true }).click();
    await expect(editor.getByRole("status").filter({ hasText: "Kiểu ảnh đã thay đổi ở nơi khác" })).toBeVisible();
    await expect(opacity).toBeEnabled();
    await expect(opacity).toHaveValue("65");
    expect(await current()).toMatchObject({ opacity: 0.9, borderColor: "#112233", borderWidth: 6, layout });
    await editor.getByRole("button", { name: "Bỏ chỉnh sửa kiểu ảnh" }).click();
    await expect(opacity).toHaveValue("90");
    await editor.getByRole("button", { name: "Hoàn tác Canvas" }).click();
    await expect(editor.getByRole("status").filter({ hasText: "Kiểu ảnh đã thay đổi ở nơi khác" })).toBeVisible();
    await expect(opacity).toBeEnabled();
    expect(await current()).toMatchObject({ opacity: 0.9, borderColor: "#112233", borderWidth: 6, layout });
    await setOpacity(70);
    await border.fill("12");
    await color.fill("#aabbcc");
    await save();
    await page.reload();
    await row.locator("button[aria-pressed]").click();
    await expect(opacity).toHaveValue("70");
    await expect(frame).toHaveCSS("border-top-width", "12px");
    await expect(page.getByRole("region", { name: "Ảnh trên trang" }).locator("[data-image-frame]")).toHaveCSS("opacity", "0.7");
    await page.getByRole("button", { name: "Kiểm tra và chuẩn bị PDF" }).click();
    await expect(page.getByRole("button", { name: "In / lưu PDF" })).toBeEnabled();
    const printedFrame = page.locator(`[data-pdf-element="${elementId}"] [data-image-frame]`);
    await expect(printedFrame).toHaveCSS("opacity", "0.7");
    await expect(printedFrame).toHaveCSS("border-top-width", "12px");
    await page.evaluate(() => { window.print = () => { document.body.dataset.printInvoked = "true"; }; });
    // A transient final authorization failure must never be mislabeled as a revocation
    // or open print. The user can explicitly prepare again when service recovers.
    for (const [status, message] of [
      [429, "Đã gửi quá nhiều yêu cầu. Vui lòng chờ rồi chuẩn bị PDF lại."],
      [503, "Chưa thể kiểm tra quyền và nội dung. Hãy chuẩn bị PDF lại."],
    ] as const) {
      await page.route(`**/api/photobooks/${bookId}*`, async (route) => {
        await route.fulfill({ status, json: { error: status === 429 ? "rate_limited" : "unavailable" } });
      });
      page.once("dialog", (dialog) => dialog.accept());
      await page.getByRole("button", { name: "In / lưu PDF" }).click();
      await expect(page.getByRole("status").filter({ hasText: message })).toBeVisible();
      await expect(page.getByRole("button", { name: "In / lưu PDF" })).toBeDisabled();
      await expect(page.locator("body")).not.toHaveAttribute("data-print-invoked", "true");
      await page.unroute(`**/api/photobooks/${bookId}*`);
      await page.getByRole("button", { name: "Kiểm tra và chuẩn bị PDF" }).click();
      await expect(page.getByRole("button", { name: "In / lưu PDF" })).toBeEnabled();
    }
    page.once("dialog", (dialog) => dialog.accept());
    await page.getByRole("button", { name: "In / lưu PDF" }).click();
    await expect(page.locator("body")).toHaveAttribute("data-print-invoked", "true");
    await page.emulateMedia({ media: "print" });
    await expect.poll(async () => (await printedFrame.boundingBox())?.width ?? 0).toBeGreaterThan(250);
    await expect.poll(async () => (await page.locator("[data-pdf-canvas]").locator("..").boundingBox())?.width ?? 0).toBeGreaterThan(300);
    const pdf = await page.pdf({ path: test.info().outputPath("styled-image.pdf"), printBackground: true, preferCSSPageSize: true });
    expect(pdf.subarray(0, 5).toString("ascii")).toBe("%PDF-");
    expect(pdf.toString("latin1")).toMatch(/\/ca\s+0?\.7\b/);
    await test.info().attach("styled-image.pdf", { body: pdf, contentType: "application/pdf" });
    await page.evaluate(() => window.dispatchEvent(new Event("afterprint")));
    await page.emulateMedia({ media: "screen" });

    page.once("dialog", (dialog) => dialog.accept());
    const published = page.waitForResponse((r) => r.url().endsWith(`/api/photobooks/${bookId}/publish`) && r.request().method() === "POST");
    await page.getByRole("button", { name: "Xuất bản", exact: true }).click();
    expect((await published).status()).toBe(201);
    const viewer = randomUUID(), viewerSession = randomUUID(), space = randomUUID(), invitation = randomUUID();
    const viewerToken = randomBytes(32).toString("base64url");
    await db.query("INSERT INTO account_platform.accounts(id,state) VALUES ($1,'active')", [viewer]);
    await db.query("INSERT INTO account_platform.sessions(id,account_id,token_hash,expires_at) VALUES ($1,$2,$3,now()+interval '1 hour')", [viewerSession, viewer, createHash("sha256").update(viewerToken).digest("hex")]);
    await db.query("BEGIN");
    try {
      await db.query("INSERT INTO account_platform.pairing_invitations(id,creator_id,token_hash) VALUES ($1,$2,$3)", [invitation, owner, createHash("sha256").update(randomBytes(32)).digest("hex")]);
      await db.query("UPDATE account_platform.pairing_invitations SET state='awaiting_confirmation',accepted_by=$2,accepted_at=clock_timestamp() WHERE id=$1", [invitation, viewer]);
      await db.query("UPDATE account_platform.pairing_invitations SET state='consumed',confirmed_at=clock_timestamp(),ended_at=clock_timestamp() WHERE id=$1", [invitation]);
      await db.query("INSERT INTO account_platform.couple_spaces(id,invitation_id) VALUES ($1,$2)", [space, invitation]);
      await db.query("INSERT INTO account_platform.couple_memberships(space_id,account_id,slot) VALUES ($1,$2,1),($1,$3,2)", [space, owner, viewer]);
      await db.query("COMMIT");
    } catch (error) { await db.query("ROLLBACK"); throw error; }
    for (const resource of [bookId, mediaId]) await db.query("INSERT INTO account_platform.resource_grants(id,resource_id,granted_by,grantee_id,space_id,role) VALUES ($1,$2,$3,$4,$5,'viewer')", [randomUUID(), resource, owner, viewer, space]);
    await context.addCookies([{ name: "ourspace_session", value: `${viewerSession}:${viewerToken}`, url: origin, httpOnly: true, sameSite: "Lax" }]);
    await page.reload();
    await expect(page.locator(`[data-reader-canvas] [data-element-id="${elementId}"] [data-image-frame]`)).toHaveCSS("opacity", "0.7");
    await expect(page.locator(`[data-reader-canvas] [data-element-id="${elementId}"] [data-image-frame]`)).toHaveCSS("border-top-width", "12px");

    failImagePreview = true;
    await page.reload();
    const unavailableImage = page.locator(`[data-reader-canvas] [data-element-id="${elementId}"] [data-image-frame]`);
    await expect(unavailableImage.getByRole("status")).toBeVisible();
    await expect(unavailableImage).toHaveCSS("opacity", "1");
    failImagePreview = false;
    await context.addCookies([{ name: "ourspace_session", value: `${session}:${token}`, url: origin, httpOnly: true, sameSite: "Lax" }]);
    await db.query("UPDATE account_platform.sessions SET revoked_at=clock_timestamp() WHERE id=$1", [viewerSession]);
    // Start the next Draft through its normal text command before testing unresolved removal.
    const draft = (await db.query("SELECT version,content FROM photobooks.pages WHERE id=$1", [pageId])).rows[0];
    const textElement = draft.content.elements.find((item: { type: string }) => item.type === "text") ?? { id: randomUUID(), text: "Draft note" };
    const draftResponse = await page.request.patch(`/api/photobooks/${bookId}/pages/${pageId}`, {
      headers: { origin }, data: { commandId: randomUUID(), expectedVersion: Number(draft.version),
        elementId: textElement.id, title: "Appearance draft", text: textElement.text ?? "", confirmed: true },
    });
    expect(draftResponse.status()).toBe(200);
    await page.reload();
    await row.locator("button[aria-pressed]").click();
    if (await toggle.isVisible()) await toggle.click();
    await unrelated.fill("Keep after unresolved removal");
    if (await editor.getByRole("button", { name: "Đóng", exact: true }).isVisible())
      await editor.getByRole("button", { name: "Đóng", exact: true }).click();
    await setOpacity(80);
    let unresolvedWrites = 0;
    await page.route(`**${path}`, async (route) => {
      unresolvedWrites++;
      const response = await route.fetch();
      expect(response.status()).toBe(200);
      await route.fulfill({ status: 503, json: { error: "synthetic response loss" } });
    });
    await editor.getByRole("button", { name: "Lưu kiểu ảnh", exact: true }).click();
    await expect(editor.getByRole("button", { name: "Thử lại lần lưu kiểu ảnh" })).toBeVisible();
    await expect.poll(async () => Number((await db.query("SELECT count(*) AS count FROM photobooks.photobook_element_edit_leases WHERE page_id=$1", [pageId])).rows[0].count)).toBe(0);
    const removalVersion = (await db.query("SELECT version FROM photobooks.pages WHERE id=$1", [pageId])).rows[0].version;
    const removed = await page.request.delete(`/api/photobooks/${bookId}/pages/${pageId}/media/${elementId}`, {
      headers: { origin, cookie: `ourspace_session=${peerSession}:${peerToken}` },
      data: { commandId: randomUUID(), expectedVersion: Number(removalVersion), confirmed: true },
    });
    expect(removed.status()).toBe(200);
    await editor.getByRole("button", { name: "Thử lại lần lưu kiểu ảnh" }).click();
    await expect(editor.getByRole("status").filter({ hasText: "Không thể xác nhận quyền sửa ảnh" })).toBeVisible();
    expect(unresolvedWrites).toBe(1);
    page.once("dialog", (dialog) => dialog.accept());
    await editor.getByRole("button", { name: "Bỏ yêu cầu kiểu ảnh đang chờ và đồng bộ" }).click();
    await expect(editor.getByRole("button", { name: "Thử lại lần lưu kiểu ảnh" })).toHaveCount(0);
    if (await toggle.isVisible()) await toggle.click();
    await expect(unrelated).toHaveValue("Keep after unresolved removal");
    await expect(unrelated).toBeEnabled();
    await unrelated.fill("Văn bản mới");
    await expect(row).toHaveCount(0);
    await page.unroute(`**${path}`);

  } finally {
    await db.query("UPDATE account_platform.sessions SET revoked_at=clock_timestamp() WHERE id=ANY($1::uuid[])", [[session, peerSession]]);
    if (bookId) await db.query("UPDATE account_platform.resources SET deleted_at=clock_timestamp() WHERE id=$1", [bookId]);
    await db.end();
  }
});

test("personal Canvas Undo preserves peer edits, retries exact commands and respects revocation", async ({ page, context, browser }) => {
  test.setTimeout(120_000);
  const db = new Pool({ host: "127.0.0.1", port: 55432,
    database: process.env.OURSPACE_E2E_DATABASE ?? "ourspace", user: "ourspace_owner",
    password: readFileSync(".local/db-password", "utf8").trim(), max: 1 });
  const [owner, editor, grant] = [randomUUID(), randomUUID(), randomUUID()];
  const session = randomUUID();
  const token = randomBytes(32).toString("base64url");
  const hash = createHash("sha256").update(token).digest("hex");
  const peerSession = randomUUID();
  const peerToken = randomBytes(32).toString("base64url");
  const peerHash = createHash("sha256").update(peerToken).digest("hex");
  const [shape, sticker, text] = [randomUUID(), randomUUID(), randomUUID()];
  let bookId = "";
  const peerContext = await browser.newContext({ viewport: page.viewportSize() });
  try {
    await db.query("INSERT INTO account_platform.accounts(id,state) VALUES ($1,'active'),($2,'active')", [owner, editor]);
    await db.query("INSERT INTO account_platform.sessions(id,account_id,token_hash,expires_at) VALUES ($1,$2,$3,now()+interval '1 hour')", [session, owner, hash]);
    await db.query("INSERT INTO account_platform.sessions(id,account_id,token_hash,expires_at) VALUES ($1,$2,$3,now()+interval '1 hour')", [peerSession, editor, peerHash]);
    const invitation = randomUUID();
    const space = randomUUID();
    const pairing = await db.connect();
    try {
      await pairing.query("BEGIN");
      await pairing.query("INSERT INTO account_platform.pairing_invitations(id,creator_id,token_hash) VALUES ($1,$2,$3)", [invitation, owner, createHash("sha256").update(randomBytes(32)).digest("hex")]);
      await pairing.query("UPDATE account_platform.pairing_invitations SET state='awaiting_confirmation',accepted_by=$2,accepted_at=clock_timestamp() WHERE id=$1", [invitation, editor]);
      await pairing.query("UPDATE account_platform.pairing_invitations SET state='consumed',confirmed_at=clock_timestamp(),ended_at=clock_timestamp() WHERE id=$1", [invitation]);
      await pairing.query("INSERT INTO account_platform.couple_spaces(id,invitation_id) VALUES ($1,$2)", [space, invitation]);
      await pairing.query("INSERT INTO account_platform.couple_memberships(space_id,account_id,slot) VALUES ($1,$2,1),($1,$3,2)", [space, owner, editor]);
      await pairing.query("COMMIT");
    } catch (error) {
      await pairing.query("ROLLBACK");
      throw error;
    } finally {
      pairing.release();
    }
    bookId = (await db.query("SELECT app_internal.register_photobook($1,$2,'Appearance Undo',NULL,'portrait') AS id", [hash, randomUUID()])).rows[0].id;
    const pageId = (await db.query("SELECT id FROM photobooks.pages WHERE book_id=$1", [bookId])).rows[0].id;
    await db.query(
      "INSERT INTO account_platform.resource_grants(id,resource_id,granted_by,grantee_id,space_id,role) VALUES ($1,$2,$3,$4,$5,'editor')",
      [grant, bookId, owner, editor, space],
    );
    const initial = [
      { id: shape, type: "shape", role: "canvas", shape: "rectangle", fillColor: "#112233", borderColor: "#334455", borderWidth: 2, opacity: 1 },
      { id: sticker, type: "sticker", role: "canvas", emoji: "❤️" },
      { id: text, type: "text", role: "canvas", text: "My text" },
    ];
    await db.query("UPDATE photobooks.pages SET content=$1::jsonb WHERE id=$2", [JSON.stringify({ elements: initial }), pageId]);
    const origin = new URL(test.info().project.use.baseURL as string).origin;
    for (const [ctx, value] of [[context, session + ":" + token], [peerContext, peerSession + ":" + peerToken]] as const) {
      await ctx.addCookies([{ name: "ourspace_session", value, url: origin, httpOnly: true, sameSite: "Lax" }]);
    }
    const peer = await peerContext.newPage();
    const url = origin + "/photobooks/" + bookId;
    const undo = "Hoàn tác Canvas";
    const redo = "Làm lại Canvas";
    const button = (name: string) => page.getByRole("button", { name, exact: true });
    const tools = page.getByRole("button", { name: /Công cụ chỉnh sửa|Đóng công cụ/ });
    const toggle = async () => { if (await tools.isVisible()) await tools.click(); };
    const row = (id: string) => page.getByLabel("Các lớp trên trang").locator(`[data-element-id="${id}"]`);
    const select = async (id: string) => row(id).locator("button[aria-pressed]").click();
    const read = async () => (await db.query("SELECT version::int,content FROM photobooks.pages WHERE id=$1", [pageId])).rows[0];
    const submit = async (name: string, suffix: string) => {
      const [result] = await Promise.all([
        page.waitForResponse((r) => r.request().method() === "PATCH" && r.url().endsWith("/" + suffix), { timeout: 15_000 }),
        button(name).click(),
      ]);
      expect(result.status(), name + " / " + suffix).toBe(200);
      await expect(page.getByRole("button", { name: "Xuất bản", exact: true })).toBeEnabled();
    };
    await Promise.all([page.goto(url), peer.goto(url)]);
    for (const tab of [page, peer]) await expect(tab.locator('[data-collaboration-status="saved"]')).toBeVisible();
    await select(shape);
    const fill = page.getByLabel("Màu nền hình đã chọn");
    await fill.fill("#cc3344");
    await submit("Lưu kiểu hình", "style");
    const peerRow = peer.getByLabel("Các lớp trên trang").locator(`[data-element-id="${shape}"]`);
    await peerRow.locator("button[aria-pressed]").click();
    const peerFill = peer.getByLabel("Màu nền hình đã chọn");
    await expect(peerFill).toHaveValue("#cc3344");
    await expect(peer.getByRole("button", { name: undo })).toBeDisabled();

    // A committed Undo with a lost response must not execute a second mutation.
    const beforeUndo = await read();
    let commandId = "";
    await page.route("**/elements/" + shape + "/style", async (route) => {
      commandId = route.request().postDataJSON().commandId;
      const result = await route.fetch();
      expect(result.status()).toBe(200);
      await route.abort("failed");
    }, { times: 1 });
    await button(undo).click();
    const retryLabel = "Thử lại đúng lệnh lịch sử kiểu và nền";
    await expect(button(retryLabel)).toBeVisible();
    await expect(peerFill).toHaveValue("#112233");
    const retry = page.waitForRequest((r) => r.url().endsWith("/style") && r.method() === "PATCH");
    await submit(retryLabel, "style");
    expect((await retry).postDataJSON().commandId).toBe(commandId);
    expect((await read()).version).toBe(beforeUndo.version + 1);
    await expect(fill).toHaveValue("#112233");
    await submit(redo, "style");
    await expect(peerFill).toHaveValue("#cc3344");
    await peerFill.fill("#123456");
    await peer.getByRole("button", { name: "Lưu kiểu hình" }).click();
    await expect(fill).toHaveValue("#123456");
    await button(undo).click();
    await expect(page.getByText(/Đã bỏ thao tác không còn an toàn/)).toBeVisible();
    expect((await read()).content.elements[0].fillColor).toBe("#123456");

    await select(text);
    const size = page.getByLabel("Cỡ chữ (px)");
    const oldSize = await size.inputValue();
    await size.fill("32");
    await submit("Lưu kiểu chữ", "typography");
    await submit(undo, "typography");
    await expect(size).toHaveValue(oldSize);
    await submit(redo, "typography");
    await expect(size).toHaveValue("32");

    await select(sticker);
    await toggle();
    await submit("Thay sticker đang chọn bằng Lấp lánh", "stickers");
    await toggle();
    await submit(undo, "stickers");
    await expect(row(sticker)).toContainText("Trái tim");
    await submit(redo, "stickers");
    await expect(row(sticker)).toContainText("Lấp lánh");

    await toggle();
    await button("Nền chấm").click();
    await submit("Lưu nền trang", "background");
    await toggle();
    await submit(undo, "background");
    expect((await read()).content).not.toHaveProperty("background");
    await submit(redo, "background");
    expect((await read()).content.background).toMatchObject({ type: "pattern", pattern: "dots" });
    // Confirm that Undo removes only our addition and Redo restores the
    // canonical server payload in its original position.
    const changeLayer = async (name: string, method: "DELETE" | "POST", suffix: string) => {
      const [result] = await Promise.all([
        page.waitForResponse((r) => r.request().method() === method && r.url().endsWith("/" + suffix), { timeout: 15_000 }),
        button(name).click(),
      ]);
      expect(result.status(), name + " / " + suffix).toBe(method === "POST" && suffix !== "restore" ? 201 : 200);
      await expect(button("Xuất bản")).toBeEnabled();
      return result.request().postDataJSON();
    };
    await select(shape);
    for (const [name, endpoint] of [
      ["Thêm sticker Trái tim", "stickers"],
      ["Thêm hình chữ nhật", "shapes"],
      ["Thêm văn bản", "text-elements"],
    ]) {
      const previous = await read();
      await toggle();
      if (endpoint === "text-elements") await page.getByLabel("Nội dung văn bản mới").fill("New layer");
      const { elementId } = await changeLayer(name, "POST", endpoint);
      await toggle();
      await expect(row(elementId)).toBeVisible();
      const created = await read();
      expect(created.content.elements).toHaveLength(previous.content.elements.length + 1);
      const deletion = await changeLayer(undo, "DELETE", elementId);
      await expect(row(elementId)).toHaveCount(0);
      expect((await read()).content).toEqual(previous.content);
      const restore = await changeLayer(redo, "POST", "restore");
      expect(restore.deleteCommandId).toBe(deletion.commandId);
      await expect(row(elementId)).toBeVisible();
      expect((await read()).content).toEqual(created.content);
    }

    const beforeDelete = await read();
    let deletedId = "";
    await page.route("**/elements/" + shape, async (route) => {
      expect(route.request().method()).toBe("DELETE");
      deletedId = route.request().postDataJSON().commandId;
      expect((await route.fetch()).status()).toBe(200);
      await route.abort("failed");
    }, { times: 1 });
    await row(shape).getByRole("button", { name: "Xóa lớp Canvas" }).click();
    const retryDelete = "Thử lại đúng lệnh thay đổi lớp";
    await expect(button(retryDelete)).toBeVisible();
    await expect(peerRow).toHaveCount(0);
    const replay = await changeLayer(retryDelete, "DELETE", shape);
    expect(replay.commandId).toBe(deletedId);
    expect((await read()).version).toBe(beforeDelete.version + 1);
    await changeLayer(undo, "POST", "restore");
    await expect(peerRow).toBeVisible();
    expect((await read()).content).toEqual(beforeDelete.content);


    // A peer has changed our new layer. Undo must not delete their edit.
    await toggle();
    const added = await changeLayer("Thêm hình elip", "POST", "shapes");
    await toggle();
    const peerAdded = peer.getByLabel("Các lớp trên trang").locator(`[data-element-id="${added.elementId}"]`);
    await peerAdded.locator("button[aria-pressed]").click();
    await peerFill.fill("#4a5566");
    const styleUrl = "/elements/" + added.elementId + "/style";
    const [edited] = await Promise.all([
      peer.waitForResponse((r) => r.url().endsWith(styleUrl) && r.request().method() === "PATCH", { timeout: 15_000 }),
      peer.getByRole("button", { name: "Lưu kiểu hình" }).click(),
    ]);
    expect(edited.status()).toBe(200);
    await expect(fill).toHaveValue("#4a5566");
    const afterEdit = await read();
    await button(undo).click();
    await expect(page.getByText(/Không thể áp dụng lịch sử cũ một cách an toàn/)).toBeVisible();
    expect(await read()).toEqual(afterEdit);

    // Revoke Editor after the lease was obtained but before Undo reaches the server.
    await peer.route("**" + styleUrl, async (route) => {
      const revoked = await db.query(
        "UPDATE account_platform.resource_grants SET revoked_at=clock_timestamp() WHERE id=$1 AND revoked_at IS NULL",
        [grant],
      );
      expect(revoked.rowCount).toBe(1);
      await route.continue();
    }, { times: 1 });
    const [denied] = await Promise.all([
      peer.waitForResponse((r) => r.url().endsWith(styleUrl) && r.request().method() === "PATCH", { timeout: 15_000 }),
      peer.getByRole("button", { name: undo, exact: true }).click(),
    ]);
    expect([403, 404]).toContain(denied.status());
    expect(await read()).toEqual(afterEdit);

    await page.reload();
    await expect(button(undo)).toBeDisabled();
    await expect(button(redo)).toBeDisabled();
  } finally {
    await peerContext.close();
    await db.query("UPDATE account_platform.sessions SET revoked_at=clock_timestamp() WHERE id=ANY($1::uuid[])", [[session, peerSession]]);
    if (bookId) await db.query("UPDATE account_platform.resources SET deleted_at=clock_timestamp() WHERE id=$1", [bookId]);
    await db.end();
  }
});
