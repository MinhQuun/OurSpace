import { expect, test } from "@playwright/test";
import { createHash, randomBytes, randomUUID } from "node:crypto";
import { readFileSync } from "node:fs";
import { createDecoder, readVarString, readVarUint } from "lib0/decoding";
import { Pool } from "pg";
import { getPhotobookTemplate } from "../../../src/modules/photobooks/features/books/templates/catalog";

test("PB-11 publication history reads only the owner's milestones", async ({ request, page, context }) => {
  const db = new Pool({
    host: "127.0.0.1", port: 55432, database: process.env.OURSPACE_E2E_DATABASE ?? "ourspace",
    user: "ourspace_owner", password: readFileSync(".local/db-password", "utf8").trim(),
    max: 1,
  });
  const accounts = [randomUUID(), randomUUID()];
  const sessions = [randomUUID(), randomUUID()];
  const tokens = accounts.map(() => randomBytes(32).toString("base64url"));
  const hashes = tokens.map(token => createHash("sha256").update(token).digest("hex"));
  const book = { id: "" };
  try {
    for (const [i, account] of accounts.entries()) {
      await db.query("INSERT INTO account_platform.accounts(id,state) VALUES ($1,'active')", [account]);
      await db.query("INSERT INTO account_platform.sessions(id,account_id,token_hash,expires_at) VALUES ($1,$2,$3,now()+interval '1 hour')",
        [sessions[i], account, hashes[i]]);
    }
    book.id = (await db.query("SELECT app_internal.register_photobook($1,$2,'History',NULL,'portrait') AS id",
      [hashes[0], randomUUID()])).rows[0].id;
    const firstPage = (await db.query("SELECT id FROM photobooks.pages WHERE book_id=$1", [book.id])).rows[0].id;
    await db.query("SELECT app_internal.create_photobook_page($1,$2,$3,1,NULL,NULL)", [hashes[0], randomUUID(), book.id]);
    for (let version = 1; version <= 26; version++) {
      if (version <= 2) {
        const content = { elements: [{ id: randomUUID(), type: "text", text: `Nội dung lần xuất bản ${version}` }] };
        await db.query("UPDATE photobooks.pages SET content=$1::jsonb WHERE id=$2", [JSON.stringify(content), firstPage]);
      }
      await db.query("SELECT app_internal.publish_photobook($1,$2,$3,$4,true)",
        [hashes[0], randomUUID(), book.id, version + 1]);
    }
    const currentVersion = (await db.query("SELECT version FROM photobooks.photobooks WHERE id=$1", [book.id])).rows[0].version;
    await db.query("SELECT app_internal.create_photobook_page($1,$2,$3,$4,NULL,NULL)",
      [hashes[0], randomUUID(), book.id, currentVersion]);
    const pageToDelete = (await db.query("SELECT id,version FROM photobooks.pages WHERE book_id=$1 AND page_order=2", [book.id])).rows[0];
    const deleteBookVersion = (await db.query("SELECT version FROM photobooks.photobooks WHERE id=$1", [book.id])).rows[0].version;
    await db.query("SELECT app_internal.delete_photobook_page($1,$2,$3,$4,$5,$6,true)", [
      hashes[0], randomUUID(), book.id, pageToDelete.id, deleteBookVersion, pageToDelete.version,
    ]);
    await db.query("UPDATE photobooks.photobooks SET title='Draft changed',status='draft' WHERE id=$1", [book.id]);
    const path = `/api/photobooks/${book.id}/history`;
    const headers = (i: number) => ({ cookie: `ourspace_session=${sessions[i]}:${tokens[i]}` });
    expect((await request.get(path)).status()).toBe(401);
    const response = await request.get(path, { headers: headers(0) });
    expect(response.status()).toBe(200);
    expect(response.headers()["cache-control"]).toBe("no-store");
    const { publications, nextBefore } = await response.json();
    expect(publications).toHaveLength(25);
    expect(Object.keys(publications[0]).sort()).toEqual(["id", "publication_version", "published_at", "published_by"]);
    expect(publications[0]).toMatchObject({ publication_version: "26", published_by: accounts[0] });
    expect(nextBefore).toBe("2");
    const previewUrl = `${path}/${publications[0].id}`;
    expect((await request.get(previewUrl)).status()).toBe(401);
    const deniedPreview = await request.get(previewUrl, { headers: headers(1) });
    const missingPreview = await request.get(`${path}/${randomUUID()}`, { headers: headers(0) });
    expect(deniedPreview.status()).toBe(404);
    expect(missingPreview.status()).toBe(404);
    expect(await deniedPreview.json()).toEqual(await missingPreview.json());
    expect((await request.get(`${path}/invalid`, { headers: headers(0) })).status()).toBe(400);
    const next = await request.get(`${path}?before=${nextBefore}`, { headers: headers(0) });
    const olderMilestones = await next.json();
    expect(olderMilestones).toEqual({ publications: [expect.objectContaining({ publication_version: "1" })], nextBefore: null });
    const other = await request.get(path, { headers: headers(1) });
    expect(other.status()).toBe(200);
    expect(await other.json()).toEqual({ publications: [], nextBefore: null });
    for (const query of ["before=0", "before=9223372036854775808", "before=1&before=2", "owner=me"]) {
      expect((await request.get(`${path}?${query}`, { headers: headers(0) })).status()).toBe(400);
    }
    await context.addCookies([{ name: "ourspace_session", value: `${sessions[0]}:${tokens[0]}`,
      url: "http://127.0.0.1:3103", httpOnly: true, sameSite: "Lax" }]);
    let holdClientUpdates = false;
    const heldClientUpdates: Array<{ route: import("@playwright/test").WebSocketRoute; message: string | Buffer }> = [];
    await page.routeWebSocket(() => true, socket => {
      const server = socket.connectToServer();
      socket.onMessage(message => {
        if (holdClientUpdates) {
          heldClientUpdates.push({ route: server, message });
          return;
        }
        server.send(message);
      });
      server.onMessage(message => socket.send(message));
    });
    await page.goto(`/photobooks/${book.id}`);
    const toggle = page.getByRole("button", { name: "Lịch sử xuất bản" });
    let releaseHistoryResponse: (() => void) | undefined;
    let signalHistoryRequest: (() => void) | undefined;
    const historyRequestStarted = new Promise<void>(resolve => { signalHistoryRequest = resolve; });
    const historyResponseHeld = new Promise<void>(resolve => { releaseHistoryResponse = resolve; });
    let holdHistoryResponse = true;
    const historyRoute = `**/api/photobooks/${book.id}/history`;
    await page.route(historyRoute, async route => {
      if (holdHistoryResponse) {
        holdHistoryResponse = false;
        signalHistoryRequest?.();
        await historyResponseHeld;
      }
      await route.continue();
    });
    await toggle.click();
    const panel = page.getByRole("region", { name: "Lịch sử bản nháp và xuất bản" });
    await historyRequestStarted;
    await expect(panel.getByRole("status")).toHaveText("Đang tải lịch sử…");
    releaseHistoryResponse?.();
    await expect(panel.getByText("Bản xuất bản 26", { exact: true })).toBeVisible();
    await page.unroute(historyRoute);
    await expect(panel.getByRole("listitem")).toHaveCount(25);
    await expect(panel.getByRole("listitem").first()).toContainText(accounts[0]);
    await expect(panel.locator("time").first()).toHaveAttribute("datetime", publications[0].published_at);
    await panel.getByRole("button", { name: "Các bản cũ hơn" }).click();
    await expect(panel.getByText("Bản xuất bản 1", { exact: true })).toBeVisible();
    await panel.getByRole("button", { name: "Xem trước bản 1", exact: true }).click();
    const preview = page.getByRole("region", { name: "Xem trước bản xuất bản 1", exact: true });
    await expect(preview.getByText("Nội dung lần xuất bản 1")).toBeVisible();
    await expect(preview.getByText("Nội dung lần xuất bản 2")).toHaveCount(0);
    await preview.getByRole("button", { name: "Trang sau" }).click();
    await expect(preview.getByText("Trang 2 / 2")).toBeVisible();
    await preview.getByRole("button", { name: "Trang trước" }).click();
    await expect(preview.getByText("Nội dung lần xuất bản 1")).toBeVisible();
    await preview.getByRole("button", { name: "So sánh với bản nháp" }).click();
    const comparison = page.getByRole("region", { name: "So sánh với bản nháp", exact: true });
    await expect(comparison.getByText("Trang đã thay đổi", { exact: true })).toBeVisible();
    await expect(comparison.getByText("Trang chỉ có trong bản nháp", { exact: true })).toBeVisible();
    await expect(comparison.getByText("Trang chỉ có trong bản xuất bản", { exact: true })).toBeVisible();
    await expect(comparison.getByText("Nội dung lần xuất bản 1", { exact: true })).toBeVisible();
    await expect(comparison.getByText("Nội dung lần xuất bản 2", { exact: true })).toBeVisible();
    await expect(comparison.getByText("Bản nháp — Draft changed, khổ dọc", { exact: true })).toBeVisible();
    await comparison.getByRole("button", { name: "Quay lại bản xuất bản" }).click();
    await page.route(`**/api/photobooks/${book.id}`, route => route.fulfill({ status: 403 }), { times: 1 });
    await preview.getByRole("button", { name: "So sánh với bản nháp" }).click();
    await expect(comparison.getByRole("alert")).toBeVisible();
    await expect(comparison.getByRole("article")).toHaveCount(0);
    await comparison.getByRole("button", { name: "Quay lại bản xuất bản" }).click();
    await preview.getByRole("button", { name: "Quay lại lịch sử" }).click();
    await panel.getByRole("button", { name: "Các bản mới hơn" }).click();
    await expect(panel.getByText("Bản xuất bản 26", { exact: true })).toBeVisible();
    await toggle.click();
    await expect(panel).toHaveCount(0);
    await page.route("**/history", route => route.fulfill({ status: 503 }), { times: 1 });
    await toggle.click();
    await expect(panel.getByRole("alert")).toBeVisible();
    await expect(panel.getByRole("listitem")).toHaveCount(0);
    await panel.getByRole("button", { name: "Thử tải lại" }).click();
    await expect(panel.getByRole("listitem")).toHaveCount(25);
    await panel.getByRole("button", { name: "Các bản cũ hơn" }).click();
    await panel.getByRole("button", { name: "Xem trước bản 1", exact: true }).click();
    const restorePreview = page.getByRole("region", { name: "Xem trước bản xuất bản 1", exact: true });
    const beforeRestoreRevisions = Number((await db.query("SELECT count(*)::int AS count FROM photobooks.photobook_draft_revisions WHERE book_id=$1", [book.id])).rows[0].count);
    await restorePreview.getByRole("button", { name: "Khôi phục thành bản nháp" }).click();
    const confirmation = page.getByRole("alertdialog", { name: "Khôi phục bản xuất bản 1?" });
    await expect(confirmation.locator("time")).toBeVisible();
    await expect(confirmation.locator("time")).toHaveAttribute("datetime", olderMilestones.publications[0].published_at);
    await expect(confirmation).toContainText("sẽ được giữ trong lịch sử");
    await confirmation.getByRole("button", { name: "Hủy" }).click();
    expect(Number((await db.query("SELECT count(*)::int AS count FROM photobooks.photobook_draft_revisions WHERE book_id=$1", [book.id])).rows[0].count)).toBe(beforeRestoreRevisions);

    const restoreAction = restorePreview.getByRole("button", { name: "Khôi phục thành bản nháp" });
    const draftText = page.getByLabel("Nội dung chữ");
    holdClientUpdates = true;
    await draftText.fill("Nội dung chưa đồng bộ phải được bảo vệ");
    await expect.poll(() => heldClientUpdates.length).toBeGreaterThan(0);
    await expect(restoreAction).toBeDisabled();
    await expect(restorePreview.getByRole("status").filter({ hasText: "Hãy lưu hoặc hủy chỉnh sửa" })).toBeVisible();
    for (const update of heldClientUpdates.splice(0)) update.route.send(update.message);
    holdClientUpdates = false;
    await expect.poll(async () => (await db.query("SELECT content->'elements'->0->>'text' AS text FROM photobooks.pages WHERE id=$1", [firstPage])).rows[0]?.text)
      .toBe("Nội dung chưa đồng bộ phải được bảo vệ");
    await expect(restoreAction).toBeEnabled();
    await draftText.fill("Nội dung lần xuất bản 2");
    await expect.poll(async () => (await db.query("SELECT content->'elements'->0->>'text' AS text FROM photobooks.pages WHERE id=$1", [firstPage])).rows[0]?.text)
      .toBe("Nội dung lần xuất bản 2");
    await expect(restoreAction).toBeEnabled();

    let makeVersionStale = true;
    await page.route(`**/api/photobooks/${book.id}/history/**`, async route => {
      if (route.request().method() === "POST" && makeVersionStale) {
        makeVersionStale = false;
        await db.query("UPDATE photobooks.photobooks SET version=version+1 WHERE id=$1", [book.id]);
      }
      await route.continue();
    });
    await restorePreview.getByRole("button", { name: "Khôi phục thành bản nháp" }).click();
    const staleResponse = page.waitForResponse(response =>
      response.url().includes(`/history/`) && response.request().method() === "POST");
    await confirmation.getByRole("button", { name: "Xác nhận khôi phục" }).click();
    expect((await staleResponse).status()).toBe(409);
    await expect(confirmation.getByRole("alert")).toContainText("Bản nháp đã thay đổi");
    expect(Number((await db.query("SELECT count(*)::int AS count FROM photobooks.photobook_draft_revisions WHERE book_id=$1", [book.id])).rows[0].count)).toBe(beforeRestoreRevisions);
    await page.unroute(`**/api/photobooks/${book.id}/history/**`);

    const beforeRestoreVersion = Number((await db.query("SELECT version FROM photobooks.photobooks WHERE id=$1", [book.id])).rows[0].version);
    await restorePreview.getByRole("button", { name: "Khôi phục thành bản nháp" }).click();
    const restoredResponse = page.waitForResponse(response =>
      response.url().includes(`/history/`) && response.request().method() === "POST");
    await confirmation.getByRole("button", { name: "Xác nhận khôi phục" }).click();
    expect((await restoredResponse).status()).toBe(200);
    await expect(restorePreview.getByText(/Đã khôi phục bản xuất bản 1 thành bản nháp mới/)).toBeVisible();
    await expect.poll(async () => Number((await db.query("SELECT version FROM photobooks.photobooks WHERE id=$1", [book.id])).rows[0].version)).toBe(beforeRestoreVersion + 1);
    expect(Number((await db.query("SELECT count(*)::int AS count FROM photobooks.photobook_draft_revisions WHERE book_id=$1 AND reason='before_restore'", [book.id])).rows[0].count)).toBe(1);
    expect(Number((await db.query("SELECT count(*)::int AS count FROM photobooks.photobook_draft_revisions WHERE book_id=$1 AND reason='restore'", [book.id])).rows[0].count)).toBe(1);
    expect((await db.query("SELECT snapshot->>'title' AS title FROM photobooks.photobook_draft_revisions WHERE book_id=$1 AND reason='before_restore'", [book.id])).rows[0].title).toBe("Draft changed");
    expect((await db.query("SELECT title FROM photobooks.photobooks WHERE id=$1", [book.id])).rows[0].title).toBe("History");
    expect(Number((await db.query("SELECT count(*)::int AS count FROM photobooks.photobook_publications WHERE book_id=$1", [book.id])).rows[0].count)).toBe(26);

    await restorePreview.getByRole("button", { name: "Quay lại lịch sử" }).click();
    await panel.getByRole("button", { name: "Bản nháp đã lưu" }).click();
    await expect(panel.getByRole("listitem")).toHaveCount(2);
    const beforeRestoreRevision = (
      await db.query(
        "SELECT id,revision_number::text AS revision_number FROM photobooks.photobook_draft_revisions WHERE book_id=$1 AND reason='before_restore'",
        [book.id],
      )
    ).rows[0];
    const beforeRestoreEntry = panel
      .getByRole("listitem")
      .filter({ hasText: "Được lưu trước khi khôi phục" });
    await beforeRestoreEntry
      .getByRole("button", {
        name: `Xem trước bản nháp ${beforeRestoreRevision.revision_number}`,
      })
      .click();
    const draftPreview = page.getByRole("region", {
      name: `Xem trước bản nháp số ${beforeRestoreRevision.revision_number}`,
      exact: true,
    });
    await expect(
      draftPreview.getByRole("heading", { name: "Draft changed" }),
    ).toBeVisible();
    await expect(draftPreview.getByText("Nội dung lần xuất bản 2")).toBeVisible();
    await draftPreview
      .getByRole("button", { name: "Khôi phục thành bản nháp mới" })
      .click();
    const draftConfirmation = page.getByRole("alertdialog", {
      name: `Khôi phục bản nháp số ${beforeRestoreRevision.revision_number}?`,
    });
    await expect(draftConfirmation).toContainText(
      "sẽ được giữ trong lịch sử",
    );
    const draftRestoreResponse = page.waitForResponse(
      (response) =>
        response.url().includes("/history/revisions/") &&
        response.request().method() === "POST",
    );
    await draftConfirmation
      .getByRole("button", { name: "Xác nhận khôi phục" })
      .click();
    expect((await draftRestoreResponse).status()).toBe(200);
    await expect(
      draftPreview.getByText(
        new RegExp(
          `Đã khôi phục bản nháp số ${beforeRestoreRevision.revision_number} thành phiên bản mới`,
        ),
      ),
    ).toBeVisible();
    expect(
      (
        await db.query(
          "SELECT title FROM photobooks.photobooks WHERE id=$1",
          [book.id],
        )
      ).rows[0].title,
    ).toBe("Draft changed");
    expect(
      Number(
        (
          await db.query(
            "SELECT count(*)::int AS count FROM photobooks.photobook_draft_revisions WHERE book_id=$1 AND reason='before_restore'",
            [book.id],
          )
        ).rows[0].count,
      ),
    ).toBe(2);

    const draftHistory = await request.get(`${path}/revisions`, {
      headers: headers(0),
    });
    expect(draftHistory.status()).toBe(200);
    expect((await draftHistory.json()).revisions.length).toBe(4);
    const partnerDraftHistory = await request.get(`${path}/revisions`, {
      headers: headers(1),
    });
    expect(await partnerDraftHistory.json()).toEqual({
      revisions: [],
      nextBefore: null,
    });
    const deniedDraftPreview = await request.get(
      `${path}/revisions/${beforeRestoreRevision.id}`,
      { headers: headers(1) },
    );
    expect(deniedDraftPreview.status()).toBe(404);

    await db.query(`UPDATE app_internal.pairing_request_budgets b SET
      requests=p.max_requests, window_started_at=clock_timestamp()
      FROM app_internal.pairing_request_policies p
      WHERE b.account_id=$1 AND b.action=p.action AND p.action='photobook_read'`, [accounts[0]]);
    expect((await request.get(previewUrl, { headers: headers(0) })).status()).toBe(429);
    const limited = await request.get(path, { headers: headers(0) });
    expect(limited.status()).toBe(429);
    expect(Number(limited.headers()["retry-after"])).toBeGreaterThan(0);
  } finally {
    try {
      if (book.id) await db.query("UPDATE account_platform.resources SET deleted_at=now() WHERE id=$1", [book.id]);
      await db.query("UPDATE account_platform.sessions SET revoked_at=now() WHERE id=ANY($1::uuid[])", [sessions]);
    } finally {
      await db.end();
    }
  }
});

test("PB-11 collaborators reconnect to restored generations without replaying local edits", async ({ page, context, request }) => {
  test.setTimeout(120_000);
  const db = new Pool({
    host: "127.0.0.1",
    port: 55432,
    database: process.env.OURSPACE_E2E_DATABASE ?? "ourspace",
    user: "ourspace_owner",
    password: readFileSync(".local/db-password", "utf8").trim(),
    max: 1,
  });
  const accounts = [randomUUID(), randomUUID()];
  const sessions = [randomUUID(), randomUUID()];
  const tokens = accounts.map(() => randomBytes(32).toString("base64url"));
  const hashes = tokens.map((token) => createHash("sha256").update(token).digest("hex"));
  let bookId = "";
  let pageId = "";
  let publicationId = "";
  let holdClientUpdates = false;
  const heldUpdates: Array<{ route: import("@playwright/test").WebSocketRoute; message: string | Buffer }> = [];

  try {
    for (const [index, account] of accounts.entries()) {
      await db.query("INSERT INTO account_platform.accounts(id,state) VALUES ($1,'active')", [account]);
      await db.query(
        "INSERT INTO account_platform.sessions(id,account_id,token_hash,expires_at) VALUES ($1,$2,$3,now()+interval '1 hour')",
        [sessions[index], account, hashes[index]],
      );
    }

    bookId = (await db.query(
      "SELECT app_internal.register_photobook($1,$2,'Current Draft',NULL,'portrait') AS id",
      [hashes[0], randomUUID()],
    )).rows[0].id;
    pageId = (await db.query("SELECT id FROM photobooks.pages WHERE book_id=$1", [bookId])).rows[0].id;
    const publishedContent = { elements: [{ id: randomUUID(), type: "text", text: "Published snapshot" }] };
    const draftContent = { elements: [{ id: randomUUID(), type: "text", text: "Current Draft text" }] };
    await db.query("UPDATE photobooks.pages SET content=$1::jsonb WHERE id=$2", [JSON.stringify(publishedContent), pageId]);
    let bookVersion = Number((await db.query("SELECT version FROM photobooks.photobooks WHERE id=$1", [bookId])).rows[0].version);
    await db.query("SELECT app_internal.publish_photobook($1,$2,$3,$4,true)",
      [hashes[0], randomUUID(), bookId, bookVersion]);
    await db.query("UPDATE photobooks.pages SET content=$1::jsonb WHERE id=$2", [JSON.stringify(draftContent), pageId]);
    await db.query("UPDATE photobooks.photobooks SET title='Current Draft',status='draft' WHERE id=$1", [bookId]);

    const invitation = randomUUID();
    const space = randomUUID();
    await db.query("BEGIN");
    try {
      await db.query("INSERT INTO account_platform.pairing_invitations(id,creator_id,token_hash) VALUES ($1,$2,$3)",
        [invitation, accounts[0], createHash("sha256").update(randomBytes(32)).digest("hex")]);
      await db.query("UPDATE account_platform.pairing_invitations SET state='awaiting_confirmation',accepted_by=$2,accepted_at=clock_timestamp() WHERE id=$1",
        [invitation, accounts[1]]);
      await db.query("UPDATE account_platform.pairing_invitations SET state='consumed',confirmed_at=clock_timestamp(),ended_at=clock_timestamp() WHERE id=$1", [invitation]);
      await db.query("INSERT INTO account_platform.couple_spaces(id,invitation_id) VALUES ($1,$2)", [space, invitation]);
      await db.query("INSERT INTO account_platform.couple_memberships(space_id,account_id,slot) VALUES ($1,$2,1),($1,$3,2)",
        [space, accounts[0], accounts[1]]);
      await db.query("COMMIT");
    } catch (error) {
      await db.query("ROLLBACK");
      throw error;
    }
    await db.query(
      "INSERT INTO account_platform.resource_grants(id,resource_id,granted_by,grantee_id,space_id,role) VALUES ($1,$2,$3,$4,$5,'editor')",
      [randomUUID(), bookId, accounts[0], accounts[1], space],
    );
    publicationId = (await db.query("SELECT id FROM photobooks.photobook_publications WHERE book_id=$1", [bookId])).rows[0].id;

    await context.addCookies([{
      name: "ourspace_session",
      value: `${sessions[1]}:${tokens[1]}`,
      url: "http://127.0.0.1:3103",
      httpOnly: true,
      sameSite: "Lax",
    }]);
    await page.routeWebSocket(() => true, (socket) => {
      const server = socket.connectToServer();
      socket.onMessage((message) => {
        if (holdClientUpdates) {
          heldUpdates.push({ route: server, message });
          return;
        }
        server.send(message);
      });
      server.onMessage((message) => socket.send(message));
    });
    await page.goto(`/photobooks/${bookId}`);
    const editor = page.getByRole("region", { name: "Simple Editor", exact: true });
    const editorText = editor.getByLabel("Nội dung chữ");
    await expect(editorText).toHaveValue("Current Draft text");
    await expect(editor.getByRole("status").filter({ hasText: "Đã lưu" })).toBeVisible();

    const restore = async () => {
      bookVersion = Number((await db.query("SELECT version FROM photobooks.photobooks WHERE id=$1", [bookId])).rows[0].version);
      return request.post(`/api/photobooks/${bookId}/history/${publicationId}`, {
        headers: {
          Cookie: `ourspace_session=${sessions[0]}:${tokens[0]}`,
          Origin: "http://127.0.0.1:3103",
        },
        data: { commandId: randomUUID(), expectedVersion: bookVersion, confirmed: true },
      });
    };

    const restored = await restore();
    expect(restored.status()).toBe(200);
    await expect(editorText).toHaveValue("Published snapshot", { timeout: 15_000 });
    await expect(editor.getByRole("status").filter({ hasText: "Đã lưu" })).toBeVisible();
    await editorText.fill("Editor update after reconnect");
    await expect.poll(async () => (
      await db.query("SELECT content->'elements'->0->>'text' AS text FROM photobooks.pages WHERE id=$1", [pageId])
    ).rows[0]?.text).toBe("Editor update after reconnect");
    await expect(editor.getByRole("status").filter({ hasText: "Đã lưu" })).toBeVisible();
    expect(String((await db.query("SELECT collaboration_generation FROM photobooks.pages WHERE id=$1", [pageId])).rows[0].collaboration_generation)).toBe("2");

    holdClientUpdates = true;
    await editorText.fill("Unsaved Editor text must stay local");
    await expect.poll(() => heldUpdates.length).toBeGreaterThan(0);
    const restoredAgain = await restore();
    expect(restoredAgain.status()).toBe(200);
    await expect(editorText).toHaveValue("Unsaved Editor text must stay local");
    await expect(editor.getByRole("alert")).toContainText("Hãy sao chép nội dung chưa đồng bộ");
    expect((await db.query("SELECT content->'elements'->0->>'text' AS text FROM photobooks.pages WHERE id=$1", [pageId])).rows[0].text).toBe("Published snapshot");
    expect(String((await db.query("SELECT collaboration_generation FROM photobooks.pages WHERE id=$1", [pageId])).rows[0].collaboration_generation)).toBe("3");

    holdClientUpdates = false;
    await page.reload();
    await expect(page.getByRole("region", { name: "Simple Editor", exact: true }).getByLabel("Nội dung chữ"))
      .toHaveValue("Published snapshot");
    expect(heldUpdates.length).toBeGreaterThan(0);
  } finally {
    await db.query("UPDATE account_platform.sessions SET revoked_at=clock_timestamp() WHERE account_id=ANY($1::uuid[])", [accounts]);
    if (bookId) await db.query("UPDATE account_platform.resources SET deleted_at=clock_timestamp() WHERE id=$1 AND deleted_at IS NULL", [bookId]);
    await db.end();
  }
});


test("Photobook CI failure propagation probe", async () => {
  test.skip(process.env.OURSPACE_CI_FAILURE_PROBE !== "1");
  console.info("CI_FAILURE_PROBE_ASSERTION_REACHED");
  expect("photobook-ci-failure-probe").toBe("this assertion must fail");
});

test("Photobook owner can archive, move to Trash, and restore a book", async ({ page, context }) => {
  const db = new Pool({
    host: "127.0.0.1",
    port: 55432,
    database: process.env.OURSPACE_E2E_DATABASE ?? "ourspace",
    user: "ourspace_owner",
    password: readFileSync(".local/db-password", "utf8").trim(),
    max: 1,
  });
  const owner = randomUUID();
  const session = randomUUID();
  const token = randomBytes(32).toString("base64url");
  const tokenHash = createHash("sha256").update(token).digest("hex");
  let bookId = "";
  try {
    await db.query("INSERT INTO account_platform.accounts(id,state) VALUES ($1,'active')", [owner]);
    await db.query(
      "INSERT INTO account_platform.sessions(id,account_id,token_hash,expires_at) VALUES ($1,$2,$3,now()+interval '1 hour')",
      [session, owner, tokenHash],
    );
    bookId = (await db.query(
      "SELECT app_internal.register_photobook($1,$2,'Archive from library',NULL,'portrait') AS id",
      [tokenHash, randomUUID()],
    )).rows[0].id as string;
    await context.addCookies([{
      name: "ourspace_session",
      value: `${session}:${token}`,
      url: "http://127.0.0.1:3103",
      httpOnly: true,
      sameSite: "Lax",
    }]);

    await page.goto("/photobooks");
    const library = page.getByRole("region", { name: "Thư viện" });
    await expect(library.getByText("Archive from library", { exact: true })).toBeVisible();
    page.once("dialog", (dialog) => dialog.accept());
    const archived = page.waitForResponse((response) =>
      response.url().endsWith(`/api/photobooks/${bookId}/lifecycle`) && response.request().method() === "POST",
    );
    await library.getByRole("button", { name: "Lưu trữ", exact: true }).click();
    expect((await archived).status()).toBe(200);
    await expect(page.getByRole("status").getByText("Photobook đã được lưu trữ.")).toBeVisible();
    await expect(library.getByText("Archive from library", { exact: true })).toBeVisible();
    await expect(library.getByRole("button", { name: "Lưu trữ", exact: true })).toHaveCount(0);

    await page.getByRole("button", { name: /^Đã lưu trữ/ }).click();
    await expect(library.getByText("Archive from library", { exact: true })).toBeVisible();
    page.once("dialog", (dialog) => dialog.accept());
    const restored = page.waitForResponse((response) =>
      response.url().endsWith(`/api/photobooks/${bookId}/lifecycle`) && response.request().method() === "POST",
    );
    await library.getByRole("button", { name: "Khôi phục", exact: true }).click();
    expect((await restored).status()).toBe(200);
    await expect(page.getByRole("status").getByText("Photobook đã được khôi phục khỏi mục Đã lưu trữ.")).toBeVisible();
    await expect(library.getByText("Archive from library", { exact: true })).toHaveCount(0);
    await page.getByRole("button", { name: "Sách của tôi", exact: true }).click();
    await expect(library.getByText("Archive from library", { exact: true })).toBeVisible();
    const authorization = await page.request.get("/api/photobooks");
    const listed = await authorization.json() as { books: Array<{ id: string; can_manage_lifecycle: boolean }> };
    expect(listed.books.find((book) => book.id === bookId)?.can_manage_lifecycle).toBe(true);

    page.once("dialog", async (dialog) => {
      expect(dialog.message()).toContain("30 ngày");
      await dialog.accept();
    });
    const movedToTrash = page.waitForResponse((response) =>
      response.url().endsWith(`/api/photobooks/${bookId}/lifecycle`) && response.request().method() === "POST",
    );
    await library.getByRole("button", { name: "Chuyển vào thùng rác", exact: true }).click();
    expect((await movedToTrash).status()).toBe(200);
    await expect(page.getByRole("status").getByText(/Photobook đã được chuyển vào thùng rác/)).toBeVisible();
    await expect(library.getByText("Archive from library", { exact: true })).toHaveCount(0);
    expect((await db.query(
      "SELECT state,expires_at-trashed_at=interval '30 days' AS retention FROM account_platform.trashed_items WHERE source_id=$1",
      [bookId],
    )).rows[0]).toMatchObject({ state: "trashed", retention: true });

    await page.goto("/account/trash");
    const trashItem = page.locator("li").filter({ hasText: "Archive from library" });
    await expect(trashItem.getByText("Photobook", { exact: true })).toBeVisible();
    await expect(trashItem.getByRole("button", { name: "Khôi phục" })).toBeEnabled();
    await expect(trashItem.getByRole("button", { name: "Ẩn khỏi Thùng rác" })).toBeDisabled();
    const restoredFromTrash = page.waitForResponse((response) =>
      response.url().endsWith("/api/trash/restore") && response.request().method() === "POST",
    );
    await trashItem.getByRole("button", { name: "Khôi phục" }).click();
    expect((await restoredFromTrash).status()).toBe(200);
    await expect(trashItem).toHaveCount(0);
    await page.goto("/photobooks");
    await page.getByRole("button", { name: "Sách của tôi", exact: true }).click();
    await expect(page.getByRole("region", { name: "Thư viện" }).getByText("Archive from library", { exact: true })).toBeVisible();
  } finally {
    if (bookId) await db.query("UPDATE account_platform.resources SET deleted_at=clock_timestamp() WHERE id=$1", [bookId]);
    await db.query("UPDATE account_platform.sessions SET revoked_at=clock_timestamp() WHERE id=$1", [session]);
    await db.end();
  }
});

test("Photobook library searches, sorts and duplicates an authorized Book privately", async ({ page, context, request }) => {
  test.setTimeout(90_000);
  const db = new Pool({
    host: "127.0.0.1", port: 55432, database: process.env.OURSPACE_E2E_DATABASE ?? "ourspace",
    user: "ourspace_owner", password: readFileSync(".local/db-password", "utf8").trim(), max: 1,
  });
  const owner = randomUUID();
  const stranger = randomUUID();
  const sessions = [randomUUID(), randomUUID()];
  const tokens = [randomBytes(32).toString("base64url"), randomBytes(32).toString("base64url")];
  const hashes = tokens.map((token) => createHash("sha256").update(token).digest("hex"));
  const elementId = randomUUID();
  let sourceId = "";
  let duplicateId = "";
  let sourceVersion = "";
  try {
    await db.query("INSERT INTO account_platform.accounts(id,state) VALUES ($1,'active'),($2,'active')", [owner, stranger]);
    await db.query("INSERT INTO account_platform.profiles(user_id,display_name) VALUES ($1,'Library Owner')", [owner]);
    for (const [index, account] of [owner, stranger].entries()) {
      await db.query("INSERT INTO account_platform.sessions(id,account_id,token_hash,expires_at) VALUES ($1,$2,$3,now()+interval '1 hour')",
        [sessions[index], account, hashes[index]]);
    }
    sourceId = (await db.query("SELECT app_internal.register_photobook($1,$2,'Discovery Source','searchable description','landscape') AS id",
      [hashes[0], randomUUID()])).rows[0].id as string;
    const firstPageId = (await db.query("SELECT id FROM photobooks.pages WHERE book_id=$1 ORDER BY page_order LIMIT 1", [sourceId])).rows[0].id as string;
    await db.query("SELECT app_internal.create_photobook_page($1,$2,$3,1,NULL,NULL)", [hashes[0], randomUUID(), sourceId]);
    await db.query("UPDATE photobooks.pages SET title='Opening scene',content=$1::jsonb WHERE id=$2", [JSON.stringify({
      elements: [{ id: elementId, type: "text", role: "canvas", text: "A preserved story", layout: { x: 0.1, y: 0.1, width: 0.5, height: 0.2 } }],
    }), firstPageId]);
    sourceVersion = String((await db.query("SELECT version::text AS version FROM photobooks.photobooks WHERE id=$1", [sourceId])).rows[0].version);
    await context.addCookies([{
      name: "ourspace_session", value: `${sessions[0]}:${tokens[0]}`,
      url: "http://127.0.0.1:3103", httpOnly: true, sameSite: "Lax",
    }]);
    await page.goto("/photobooks");
    const library = page.getByRole("region", { name: "Thư viện" });
    await expect(library.getByText("Discovery Source", { exact: true })).toBeVisible();
    await expect(library.getByText(/Library Owner · 2 trang có thể xem/)).toBeVisible();
    await page.getByRole("searchbox", { name: "Tìm trong thư viện" }).fill("searchable description");
    await expect(library.getByText("Discovery Source", { exact: true })).toBeVisible();
    await page.getByRole("searchbox", { name: "Tìm trong thư viện" }).fill("no matching book");
    await expect(library.getByText("Discovery Source", { exact: true })).toHaveCount(0);
    await page.getByRole("searchbox", { name: "Tìm trong thư viện" }).fill("Discovery");
    await page.getByLabel("Sắp xếp").selectOption("title");
    const duplicateResponse = page.waitForResponse((response) =>
      response.url().endsWith(`/api/photobooks/${sourceId}/duplicate`) && response.request().method() === "POST",
    );
    await library.getByRole("button", { name: "Tạo bản sao riêng tư" }).click();
    const response = await duplicateResponse;
    expect(response.status()).toBe(201);
    const requestBody = response.request().postDataJSON() as { commandId: string; expectedVersion: string };
    duplicateId = (await response.json() as { id: string }).id;
    expect(duplicateId).not.toBe(sourceId);
    await expect(page).toHaveURL(new RegExp(`/photobooks/${duplicateId}$`));

    const retry = await request.post(`/api/photobooks/${sourceId}/duplicate`, {
      headers: { cookie: `ourspace_session=${sessions[0]}:${tokens[0]}`, origin: "http://127.0.0.1:3103" },
      data: requestBody,
    });
    expect(retry.status()).toBe(201);
    expect(await retry.json()).toEqual({ id: duplicateId });
    const denied = await request.post(`/api/photobooks/${sourceId}/duplicate`, {
      headers: { cookie: `ourspace_session=${sessions[1]}:${tokens[1]}`, origin: "http://127.0.0.1:3103" },
      data: { commandId: randomUUID(), expectedVersion: sourceVersion },
    });
    expect(denied.status(), JSON.stringify(await denied.json())).toBe(403);
    const stale = await request.post(`/api/photobooks/${sourceId}/duplicate`, {
      headers: { cookie: `ourspace_session=${sessions[0]}:${tokens[0]}`, origin: "http://127.0.0.1:3103" },
      data: { commandId: randomUUID(), expectedVersion: String(Number(sourceVersion) - 1) },
    });
    expect(stale.status()).toBe(409);

    const copy = (await db.query("SELECT owner_id,status,title,orientation,description,version FROM photobooks.photobooks WHERE id=$1", [duplicateId])).rows[0];
    expect(copy).toMatchObject({ owner_id: owner, status: "draft", title: "Discovery Source — bản sao", orientation: "landscape", description: "searchable description" });
    const pages = (await db.query("SELECT id,page_order,title,access_mode,content FROM photobooks.pages WHERE book_id=$1 ORDER BY page_order", [duplicateId])).rows;
    expect(pages).toHaveLength(2);
    expect(pages.map((item) => item.id)).not.toContain(firstPageId);
    expect(pages[0]).toMatchObject({ title: "Opening scene", access_mode: "inherited" });
    expect(pages[0].content.elements[0]).toMatchObject({ type: "text", text: "A preserved story" });
    expect(pages[0].content.elements[0].id).not.toBe(elementId);
    expect((await db.query("SELECT count(*)::int AS count FROM photobooks.photobook_publications WHERE book_id=$1", [duplicateId])).rows[0].count).toBe(0);
    expect((await db.query("SELECT count(*)::int AS count FROM account_platform.resource_grants WHERE resource_id=$1", [duplicateId])).rows[0].count).toBe(0);
    expect((await db.query("SELECT count(*)::int AS count FROM app_internal.command_receipts WHERE actor_id=$1 AND action='photobook.duplicate'", [owner])).rows[0].count).toBe(1);
  } finally {
    await db.query("UPDATE account_platform.resources SET deleted_at=clock_timestamp() WHERE id=ANY($1::uuid[])", [[sourceId, duplicateId].filter(Boolean)]);
    await db.query("UPDATE account_platform.sessions SET revoked_at=clock_timestamp() WHERE id=ANY($1::uuid[])", [sessions]);
    await db.end();
  }
});

test("two Photobook browser sessions serialize canvas drags by element lease", async ({ browser }) => {
  test.setTimeout(90_000);
  const db = new Pool({
    host: "127.0.0.1",
    port: 55432,
    database: process.env.OURSPACE_E2E_DATABASE ?? "ourspace",
    user: "ourspace_owner",
    password: readFileSync(".local/db-password", "utf8").trim(),
    max: 2,
  });
  const owner = randomUUID();
  const editor = randomUUID();
  const ownerSession = randomUUID();
  const editorSession = randomUUID();
  const ownerToken = randomBytes(32).toString("base64url");
  const editorToken = randomBytes(32).toString("base64url");
  const ownerHash = createHash("sha256").update(ownerToken).digest("hex");
  const editorHash = createHash("sha256").update(editorToken).digest("hex");
  const ownerContext = await browser.newContext();
  const editorContext = await browser.newContext();
  const ownerPage = await ownerContext.newPage();
  const editorPage = await editorContext.newPage();
  let bookId = "";
  const shapeId = randomUUID();
  let releaseStyleRequest: (() => void) | undefined;
  let releaseStateRequest: (() => void) | undefined;
  try {
    await db.query("INSERT INTO account_platform.accounts(id,state) VALUES ($1,'active'),($2,'active')", [owner, editor]);
    await db.query(
      "INSERT INTO account_platform.sessions(id,account_id,token_hash,expires_at) VALUES ($1,$2,$3,now()+interval '1 hour'),($4,$5,$6,now()+interval '1 hour')",
      [ownerSession, owner, ownerHash, editorSession, editor, editorHash],
    );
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
    bookId = (await db.query("SELECT app_internal.register_photobook($1,$2,'Lease E2E',NULL,'portrait') AS id", [ownerHash, randomUUID()])).rows[0].id as string;
    const pageId = (await db.query("SELECT id FROM photobooks.pages WHERE book_id=$1 ORDER BY page_order LIMIT 1", [bookId])).rows[0].id as string;
    const elementId = randomUUID();
    await db.query(
      "UPDATE photobooks.pages SET content=jsonb_build_object('elements',jsonb_build_array(jsonb_build_object('id',$2::text,'type','text','role','canvas','text','Drag me','layout',jsonb_build_object('x',0.2,'y',0.2,'width',0.3,'height',0.3)),jsonb_build_object('id',$3::text,'type','shape','role','canvas','shape','rectangle','fillColor','#112233','borderColor','#000000','borderWidth',1,'opacity',1,'layout',jsonb_build_object('x',0.58,'y',0.2,'width',0.24,'height',0.24)))) WHERE id=$1",
      [pageId, elementId, shapeId],
    );
    await db.query(
      "INSERT INTO account_platform.resource_grants(id,resource_id,granted_by,grantee_id,space_id,role) VALUES ($1,$2,$3,$4,$5,'editor')",
      [randomUUID(), bookId, owner, editor, space],
    );
    const origin = new URL(test.info().project.use.baseURL as string).origin;
    await ownerContext.addCookies([{ name: "ourspace_session", value: `${ownerSession}:${ownerToken}`, url: origin, httpOnly: true, sameSite: "Lax" }]);
    await editorContext.addCookies([{ name: "ourspace_session", value: `${editorSession}:${editorToken}`, url: origin, httpOnly: true, sameSite: "Lax" }]);
    await Promise.all([
      ownerPage.goto(`/photobooks/${bookId}`),
      editorPage.goto(`/photobooks/${bookId}`),
    ]);
    const ownerElement = ownerPage.locator(`[data-element-id="${elementId}"][data-element-type]`);
    const editorElement = editorPage.locator(`[data-element-id="${elementId}"][data-element-type]`);
    await Promise.all([expect(ownerElement).toBeVisible(), expect(editorElement).toBeVisible()]);
    await Promise.all([ownerElement.scrollIntoViewIfNeeded(), editorElement.scrollIntoViewIfNeeded()]);
    const ownerBox = await ownerElement.boundingBox();
    const editorBox = await editorElement.boundingBox();
    expect(ownerBox).not.toBeNull();
    expect(editorBox).not.toBeNull();
    const ownerX = ownerBox!.x + ownerBox!.width / 3;
    const ownerY = ownerBox!.y + ownerBox!.height / 2;
    const editorX = editorBox!.x + editorBox!.width / 3;
    const editorY = editorBox!.y + editorBox!.height / 2;
    expect(await ownerPage.evaluate(({ x, y }) => document.elementFromPoint(x, y)?.closest<HTMLElement>("[data-element-id]")?.dataset.elementId, { x: ownerX, y: ownerY })).toBe(elementId);
    expect(await editorPage.evaluate(({ x, y }) => document.elementFromPoint(x, y)?.closest<HTMLElement>("[data-element-id]")?.dataset.elementId, { x: editorX, y: editorY })).toBe(elementId);
    const ownerLease = ownerPage.waitForResponse((response) => response.url().endsWith(`/elements/${elementId}/lease`) && response.request().method() === "POST");
    const ownerRenewal = ownerPage.waitForResponse((response) => response.url().endsWith(`/elements/${elementId}/lease`) && response.request().method() === "PATCH");
    await ownerPage.mouse.move(ownerX, ownerY);
    await ownerPage.mouse.down();
    await ownerPage.mouse.move(ownerX + 20, ownerY + 8, { steps: 3 });
    expect((await ownerLease).status()).toBe(200);

    let editorLayoutWrites = 0;
    editorPage.on("request", (request) => {
      if (request.url().endsWith(`/elements/${elementId}/layout`) && request.method() === "PATCH") editorLayoutWrites += 1;
    });
    const busyLease = editorPage.waitForResponse((response) => response.url().endsWith(`/elements/${elementId}/lease`) && response.request().method() === "POST");
    await editorPage.mouse.move(editorX, editorY);
    await editorPage.mouse.down();
    await editorPage.mouse.move(editorX + 20, editorY + 8, { steps: 3 });
    expect((await busyLease).status()).toBe(409);
    await editorPage.mouse.up();
    await expect(editorPage.getByRole("status").filter({ hasText: "đang được chỉnh sửa ở phiên khác" })).toBeVisible();
    expect(editorLayoutWrites).toBe(0);
    expect((await ownerRenewal).status()).toBe(200);

    const ownerLayout = ownerPage.waitForResponse((response) => response.url().endsWith(`/elements/${elementId}/layout`) && response.request().method() === "PATCH");
    const ownerRelease = ownerPage.waitForResponse((response) => response.url().endsWith(`/elements/${elementId}/lease`) && response.request().method() === "DELETE");
    await ownerPage.mouse.up();
    expect((await ownerLayout).status()).toBe(200);
    expect((await ownerRelease).status()).toBe(200);
    await expect.poll(async () => Number((await db.query("SELECT (value->'layout'->>'x')::numeric AS x FROM photobooks.pages, jsonb_array_elements(content->'elements') value WHERE id=$1 AND value->>'id'=$2", [pageId, elementId])).rows[0]?.x)).toBeGreaterThan(0.2);
    await expect.poll(async () => editorElement.evaluate((element) => Number.parseFloat((element as HTMLElement).style.left))).toBeGreaterThan(20);
    const retryBox = await editorElement.boundingBox();
    expect(retryBox).not.toBeNull();
    const retryX = retryBox!.x + retryBox!.width / 3;
    const retryY = retryBox!.y + retryBox!.height / 2;
    const retryLease = editorPage.waitForResponse((response) => response.url().endsWith(`/elements/${elementId}/lease`) && response.request().method() === "POST");
    const retryLayout = editorPage.waitForResponse((response) => response.url().endsWith(`/elements/${elementId}/layout`) && response.request().method() === "PATCH");
    await editorPage.mouse.move(retryX, retryY);
    await editorPage.mouse.down();
    await editorPage.mouse.move(retryX + 18, retryY + 6, { steps: 3 });
    await editorPage.mouse.up();
    expect((await retryLease).status()).toBe(200);
    expect((await retryLayout).status()).toBe(200);
    expect(editorLayoutWrites).toBe(1);

    await Promise.all([ownerPage.reload(), editorPage.reload()]);
    if (test.info().project.name.includes("mobile")) {
      await Promise.all([
        ownerPage.getByRole("button", { name: "Công cụ chỉnh sửa" }).click(),
        editorPage.getByRole("button", { name: "Công cụ chỉnh sửa" }).click(),
      ]);
    }
    const ownerShape = ownerPage.locator(`[data-element-type="shape"][data-element-id="${shapeId}"]`);
    const editorShape = editorPage.locator(`[data-element-type="shape"][data-element-id="${shapeId}"]`);
    await Promise.all([expect(ownerShape).toBeVisible(), expect(editorShape).toBeVisible()]);
    await Promise.all([ownerShape.click(), editorShape.click()]);
    await ownerPage.getByLabel("Màu nền hình đã chọn").fill("#cc3344");
    await editorPage.getByLabel("Màu nền hình đã chọn").fill("#445566");

    let signalOwnerStyleRequest!: () => void;
    const ownerStyleRequestStarted = new Promise<void>((resolve) => { signalOwnerStyleRequest = resolve; });
    const ownerStyleGate = new Promise<void>((resolve) => { releaseStyleRequest = resolve; });
    await ownerPage.route(`**/api/photobooks/${bookId}/pages/${pageId}/elements/${shapeId}/style`, async (route) => {
      signalOwnerStyleRequest();
      await ownerStyleGate;
      await route.continue();
    });
    const ownerShapeLease = ownerPage.waitForResponse((response) => response.url().endsWith(`/elements/${shapeId}/lease`) && response.request().method() === "POST");
    const ownerShapeStyle = ownerPage.waitForResponse((response) => response.url().endsWith(`/elements/${shapeId}/style`) && response.request().method() === "PATCH");
    await ownerPage.getByRole("button", { name: "Lưu kiểu hình" }).click();
    expect((await ownerShapeLease).status()).toBe(200);
    await ownerStyleRequestStarted;

    let editorStyleWrites = 0;
    editorPage.on("request", (request) => {
      if (request.url().endsWith(`/elements/${shapeId}/style`) && request.method() === "PATCH") editorStyleWrites += 1;
    });
    const editorShapeLease = editorPage.waitForResponse((response) => response.url().endsWith(`/elements/${shapeId}/lease`) && response.request().method() === "POST");
    await editorPage.getByRole("button", { name: "Lưu kiểu hình" }).click();
    expect((await editorShapeLease).status()).toBe(409);
    await expect(editorPage.getByRole("status").filter({ hasText: "đang được chỉnh sửa ở phiên khác" })).toBeVisible();
    expect(editorStyleWrites).toBe(0);

    releaseStyleRequest?.();
    expect((await ownerShapeStyle).status()).toBe(200);
    await expect(ownerPage.getByLabel("Màu nền hình đã chọn")).toBeEnabled();
    await ownerPage.unroute(`**/api/photobooks/${bookId}/pages/${pageId}/elements/${shapeId}/style`);
    await expect.poll(async () => (await db.query("SELECT value->>'fillColor' AS fill FROM photobooks.pages, jsonb_array_elements(content->'elements') value WHERE id=$1 AND value->>'id'=$2", [pageId, shapeId])).rows[0]?.fill).toBe("#CC3344");

    // AC-28: retain both compatible drafts, regardless of which property commits first.
    for (const order of ["layout-first", "style-first"] as const) {
      await Promise.all([ownerPage.reload(), editorPage.reload()]);
      if (test.info().project.name.includes("mobile")) {
        await Promise.all([
          ownerPage.getByRole("button", { name: "Công cụ chỉnh sửa" }).click(),
          editorPage.getByRole("button", { name: "Công cụ chỉnh sửa" }).click(),
        ]);
      }
      await Promise.all([ownerShape.click(), editorShape.click()]);
      const original = (await db.query(
        "SELECT value FROM photobooks.pages, jsonb_array_elements(content->'elements') value WHERE id=$1 AND value->>'id'=$2",
        [pageId, shapeId],
      )).rows[0].value;
      const color = order === "layout-first" ? "#226688" : "#775533";
      const width = order === "layout-first" ? 48 : 56;
      await ownerPage.getByLabel("Màu nền hình đã chọn").fill(color);
      await editorPage.getByLabel("Rộng (%)", { exact: true }).fill(String(width));
      const saveStyle = async () => {
        const styleRoute = `**/elements/${shapeId}/style`;
        const commands: Array<Record<string, unknown>> = [];
        if (order === "style-first") {
          await ownerPage.route(styleRoute, async (route) => {
            commands.push(route.request().postDataJSON() as Record<string, unknown>);
            if (commands.length === 1) {
              const committed = await route.fetch();
              expect(committed.status()).toBe(200);
              await route.fulfill({ status: 503, json: { error: "synthetic-response-loss" } });
            } else {
              await route.continue();
            }
          });
        }
        const response = ownerPage.waitForResponse((candidate) =>
          candidate.url().endsWith(`/elements/${shapeId}/style`) && candidate.request().method() === "PATCH");
        await ownerPage.getByRole("button", { name: "Lưu kiểu hình", exact: true }).click();
        expect((await response).status()).toBe(order === "style-first" ? 503 : 200);
        if (order === "style-first") {
          const retryResponse = ownerPage.waitForResponse((candidate) =>
            candidate.url().endsWith(`/elements/${shapeId}/style`) && candidate.request().method() === "PATCH");
          await ownerPage.getByRole("button", { name: "Thử lại lần lưu kiểu hình" }).click();
          expect((await retryResponse).status()).toBe(200);
          expect(commands).toHaveLength(2);
          const { leaseToken: firstLease, ...firstCommand } = commands[0];
          const { leaseToken: retryLease, ...retryCommand } = commands[1];
          expect(retryCommand).toEqual(firstCommand);
          expect(retryLease).not.toBe(firstLease);
          await ownerPage.unroute(styleRoute);
        }
        await expect(ownerPage.getByRole("status").filter({ hasText: "Đã lưu kiểu hình." })).toBeVisible();
        await expect(ownerPage.getByLabel("Màu nền hình đã chọn")).toBeEnabled();
      };
      const saveLayout = async () => {
        const response = editorPage.waitForResponse((candidate) =>
          candidate.url().endsWith(`/elements/${shapeId}/layout`) && candidate.request().method() === "PATCH");
        await editorPage.getByRole("button", { name: "Lưu bố cục", exact: true }).click();
        expect((await response).status()).toBe(200);
        await expect(editorPage.getByRole("status").filter({ hasText: "Đã lưu bố cục." })).toBeVisible();
        await expect(editorPage.getByRole("button", { name: "Lưu bố cục", exact: true })).toBeEnabled();
      };
      if (order === "layout-first") {
        await saveLayout();
        await expect(ownerPage.getByLabel("Màu nền hình đã chọn")).toHaveValue(color);
        await saveStyle();
      } else {
        await saveStyle();
        await expect(editorPage.getByLabel("Rộng (%)", { exact: true })).toHaveValue(String(width));
        await saveLayout();
      }
      await expect.poll(async () => (await db.query(
        "SELECT value FROM photobooks.pages, jsonb_array_elements(content->'elements') value WHERE id=$1 AND value->>'id'=$2",
        [pageId, shapeId],
      )).rows[0].value).toEqual({
        ...original, fillColor: color.toUpperCase(),
        layout: { ...original.layout, width: width / 100 },
      });
    }
    await Promise.all([ownerPage.reload(), editorPage.reload()]);
    if (test.info().project.name.includes("mobile")) {
      await Promise.all([
        ownerPage.getByRole("button", { name: "Công cụ chỉnh sửa" }).click(),
        editorPage.getByRole("button", { name: "Công cụ chỉnh sửa" }).click(),
      ]);
    }

    // A conflicting peer color must remain protected even though geometry can merge.
    await Promise.all([ownerShape.click(), editorShape.click()]);
    await ownerPage.getByLabel("Màu nền hình đã chọn").fill("#123456");
    await editorPage.getByLabel("Màu nền hình đã chọn").fill("#abcdef");
    const peerColor = editorPage.waitForResponse((response) =>
      response.url().endsWith(`/elements/${shapeId}/style`) && response.request().method() === "PATCH");
    await editorPage.getByRole("button", { name: "Lưu kiểu hình", exact: true }).click();
    expect((await peerColor).status()).toBe(200);
    await expect(editorPage.getByLabel("Màu nền hình đã chọn")).toBeEnabled();
    let conflictingStyleWrites = 0;
    const countConflictingStyle = (request: import("@playwright/test").Request) => {
      if (request.url().endsWith(`/elements/${shapeId}/style`) && request.method() === "PATCH") {
        conflictingStyleWrites += 1;
      }
    };
    ownerPage.on("request", countConflictingStyle);
    await ownerPage.getByRole("button", { name: "Lưu kiểu hình", exact: true }).click();
    await expect(ownerPage.getByRole("status").filter({ hasText: "Kiểu hình đã thay đổi ở nơi khác." })).toBeVisible();
    await expect(ownerPage.getByLabel("Màu nền hình đã chọn")).toBeEnabled();
    expect(conflictingStyleWrites).toBe(0);
    await expect(ownerPage.getByLabel("Màu nền hình đã chọn")).toHaveValue("#123456");
    expect((await db.query(
      "SELECT value->>'fillColor' AS fill FROM photobooks.pages, jsonb_array_elements(content->'elements') value WHERE id=$1 AND value->>'id'=$2",
      [pageId, shapeId],
    )).rows[0].fill).toBe("#ABCDEF");
    ownerPage.off("request", countConflictingStyle);
    await Promise.all([ownerPage.reload(), editorPage.reload()]);
    if (test.info().project.name.includes("mobile")) {
      await Promise.all([
        ownerPage.getByRole("button", { name: "Công cụ chỉnh sửa" }).click(),
        editorPage.getByRole("button", { name: "Công cụ chỉnh sửa" }).click(),
      ]);
    }

    const ownerText = ownerPage.getByLabel("Các lớp trên trang")
      .locator(`[data-element-id="${elementId}"]`).getByRole("button", { name: "Drag me", exact: true });
    const editorText = editorPage.getByLabel("Các lớp trên trang")
      .locator(`[data-element-id="${elementId}"]`).getByRole("button", { name: "Drag me", exact: true });
    {
    // AC-28 also applies to text color: preserve both drafts in both commit orders.
    for (const order of ["layout-first", "style-first"] as const) {
      await Promise.all([ownerPage.reload(), editorPage.reload()]);
      if (test.info().project.name.includes("mobile")) {
        await Promise.all([
          ownerPage.getByRole("button", { name: "Công cụ chỉnh sửa" }).click(),
          editorPage.getByRole("button", { name: "Công cụ chỉnh sửa" }).click(),
        ]);
      }
      await Promise.all([ownerText.click(), editorText.click()]);
      const original = (await db.query(
        "SELECT value FROM photobooks.pages, jsonb_array_elements(content->'elements') value WHERE id=$1 AND value->>'id'=$2",
        [pageId, elementId],
      )).rows[0].value;
      const color = order === "layout-first" ? "#226688" : "#775533";
      const width = order === "layout-first" ? 48 : 56;
      await ownerPage.getByLabel("Màu chữ").fill(color);
      await editorPage.getByLabel("Rộng (%)", { exact: true }).fill(String(width));
      const saveStyle = async () => {
        const styleRoute = `**/elements/${elementId}/typography`;
        const commands: Array<Record<string, unknown>> = [];
        if (order === "style-first") {
          await ownerPage.route(styleRoute, async (route) => {
            commands.push(route.request().postDataJSON() as Record<string, unknown>);
            if (commands.length === 1) {
              const committed = await route.fetch();
              expect(committed.status()).toBe(200);
              await route.fulfill({ status: 503, json: { error: "synthetic-response-loss" } });
            } else {
              await route.continue();
            }
          });
        }
        const response = ownerPage.waitForResponse((candidate) =>
          candidate.url().endsWith(`/elements/${elementId}/typography`) && candidate.request().method() === "PATCH");
        await ownerPage.getByRole("button", { name: "Lưu kiểu chữ", exact: true }).click();
        expect((await response).status()).toBe(order === "style-first" ? 503 : 200);
        if (order === "style-first") {
          const retryResponse = ownerPage.waitForResponse((candidate) =>
            candidate.url().endsWith(`/elements/${elementId}/typography`) && candidate.request().method() === "PATCH");
          await ownerPage.getByRole("button", { name: "Thử lại lần lưu kiểu chữ" }).click();
          expect((await retryResponse).status()).toBe(200);
          expect(commands).toHaveLength(2);
          const { leaseToken: firstLease, ...firstCommand } = commands[0];
          const { leaseToken: retryLease, ...retryCommand } = commands[1];
          expect(retryCommand).toEqual(firstCommand);
          expect(retryLease).not.toBe(firstLease);
          await ownerPage.unroute(styleRoute);
        }
        await expect(ownerPage.getByRole("status").filter({ hasText: "Đã lưu kiểu chữ." })).toBeVisible();
        await expect(ownerPage.getByLabel("Màu chữ")).toBeEnabled();
      };
      const saveLayout = async () => {
        const response = editorPage.waitForResponse((candidate) =>
          candidate.url().endsWith(`/elements/${elementId}/layout`) && candidate.request().method() === "PATCH");
        await editorPage.getByRole("button", { name: "Lưu bố cục", exact: true }).click();
        expect((await response).status()).toBe(200);
        await expect(editorPage.getByRole("status").filter({ hasText: "Đã lưu bố cục." })).toBeVisible();
        await expect(editorPage.getByRole("button", { name: "Lưu bố cục", exact: true })).toBeEnabled();
      };
      if (order === "layout-first") {
        await saveLayout();
        await expect(ownerPage.getByLabel("Màu chữ")).toHaveValue(color);
        await saveStyle();
      } else {
        await saveStyle();
        await expect(editorPage.getByLabel("Rộng (%)", { exact: true })).toHaveValue(String(width));
        await saveLayout();
      }
      await expect.poll(async () => (await db.query(
        "SELECT value FROM photobooks.pages, jsonb_array_elements(content->'elements') value WHERE id=$1 AND value->>'id'=$2",
        [pageId, elementId],
      )).rows[0].value).toEqual({
        ...original, typography: { ...(original.typography ?? { fontFamily: "Arial", fontSize: 18, textAlign: "left" }), color: color.toUpperCase() },
        layout: { ...original.layout, width: width / 100 },
      });
    }
    await Promise.all([ownerPage.reload(), editorPage.reload()]);
    if (test.info().project.name.includes("mobile")) {
      await Promise.all([
        ownerPage.getByRole("button", { name: "Công cụ chỉnh sửa" }).click(),
        editorPage.getByRole("button", { name: "Công cụ chỉnh sửa" }).click(),
      ]);
    }

    // A conflicting peer color must remain protected even though geometry can merge.
    await Promise.all([ownerText.click(), editorText.click()]);
    await ownerPage.getByLabel("Màu chữ").fill("#123456");
    await editorPage.getByLabel("Màu chữ").fill("#abcdef");
    const peerColor = editorPage.waitForResponse((response) =>
      response.url().endsWith(`/elements/${elementId}/typography`) && response.request().method() === "PATCH");
    await editorPage.getByRole("button", { name: "Lưu kiểu chữ", exact: true }).click();
    expect((await peerColor).status()).toBe(200);
    await expect(editorPage.getByLabel("Màu chữ")).toBeEnabled();
    let conflictingStyleWrites = 0;
    const countConflictingStyle = (request: import("@playwright/test").Request) => {
      if (request.url().endsWith(`/elements/${elementId}/typography`) && request.method() === "PATCH") {
        conflictingStyleWrites += 1;
      }
    };
    ownerPage.on("request", countConflictingStyle);
    await ownerPage.getByRole("button", { name: "Lưu kiểu chữ", exact: true }).click();
    await expect(ownerPage.getByRole("status").filter({ hasText: "Kiểu chữ đã thay đổi ở nơi khác." })).toBeVisible();
    await expect(ownerPage.getByLabel("Màu chữ")).toBeEnabled();
    expect(conflictingStyleWrites).toBe(0);
    await expect(ownerPage.getByLabel("Màu chữ")).toHaveValue("#123456");
    expect((await db.query(
      "SELECT value->'typography'->>'color' AS fill FROM photobooks.pages, jsonb_array_elements(content->'elements') value WHERE id=$1 AND value->>'id'=$2",
      [pageId, elementId],
    )).rows[0].fill).toBe("#ABCDEF");
    ownerPage.off("request", countConflictingStyle);
    await Promise.all([ownerPage.reload(), editorPage.reload()]);
    if (test.info().project.name.includes("mobile")) {
      await Promise.all([
        ownerPage.getByRole("button", { name: "Công cụ chỉnh sửa" }).click(),
        editorPage.getByRole("button", { name: "Công cụ chỉnh sửa" }).click(),
      ]);
    }

    }

    await Promise.all([ownerText.click(), editorText.click()]);
    let signalOwnerStateRequest!: () => void;
    const ownerStateRequestStarted = new Promise<void>((resolve) => { signalOwnerStateRequest = resolve; });
    const ownerStateGate = new Promise<void>((resolve) => { releaseStateRequest = resolve; });
    await ownerPage.route(`**/api/photobooks/${bookId}/pages/${pageId}/elements/${elementId}/state`, async (route) => {
      signalOwnerStateRequest();
      await ownerStateGate;
      await route.continue();
    });
    const ownerStateLease = ownerPage.waitForResponse((response) => response.url().endsWith(`/elements/${elementId}/lease`) && response.request().method() === "POST");
    const ownerStateWrite = ownerPage.waitForResponse((response) => response.url().endsWith(`/elements/${elementId}/state`) && response.request().method() === "PATCH");
    await ownerPage.getByRole("group", { name: "Lớp văn bản" }).getByRole("button", { name: "Ẩn lớp" }).click();
    expect((await ownerStateLease).status()).toBe(200);
    await ownerStateRequestStarted;

    let editorStateWrites = 0;
    editorPage.on("request", (request) => {
      if (request.url().endsWith(`/elements/${elementId}/state`) && request.method() === "PATCH") editorStateWrites += 1;
    });
    const editorStateLease = editorPage.waitForResponse((response) => response.url().endsWith(`/elements/${elementId}/lease`) && response.request().method() === "POST");
    await editorPage.getByRole("group", { name: "Lớp văn bản" }).getByRole("button", { name: "Ẩn lớp" }).click();
    expect((await editorStateLease).status()).toBe(409);
    await expect(editorPage.getByRole("status").filter({ hasText: "phiên khác" })).toBeVisible();
    expect(editorStateWrites).toBe(0);

    releaseStateRequest?.();
    expect((await ownerStateWrite).status()).toBe(200);
    await ownerPage.unroute(`**/api/photobooks/${bookId}/pages/${pageId}/elements/${elementId}/state`);
    await expect.poll(async () => (await db.query("SELECT value->>'hidden' AS hidden FROM photobooks.pages, jsonb_array_elements(content->'elements') value WHERE id=$1 AND value->>'id'=$2", [pageId, elementId])).rows[0]?.hidden).toBe("true");
  } finally {
    releaseStyleRequest?.();
    releaseStateRequest?.();
    if (bookId) await db.query("UPDATE account_platform.resources SET deleted_at=clock_timestamp() WHERE id=$1", [bookId]);
    await db.query("UPDATE account_platform.sessions SET revoked_at=clock_timestamp() WHERE id IN ($1,$2)", [ownerSession, editorSession]);
    await Promise.all([ownerContext.close(), editorContext.close()]);
    await db.end();
  }
});

test("concurrent image and text additions preserve both canonical elements", async ({ browser }) => {
  test.setTimeout(90_000);
  const db = new Pool({
    host: "127.0.0.1",
    port: 55432,
    database: process.env.OURSPACE_E2E_DATABASE ?? "ourspace",
    user: "ourspace_owner",
    password: readFileSync(".local/db-password", "utf8").trim(),
    max: 2,
  });
  const owner = randomUUID();
  const editor = randomUUID();
  const ownerSession = randomUUID();
  const editorSession = randomUUID();
  const ownerToken = randomBytes(32).toString("base64url");
  const editorToken = randomBytes(32).toString("base64url");
  const ownerHash = createHash("sha256").update(ownerToken).digest("hex");
  const editorHash = createHash("sha256").update(editorToken).digest("hex");
  const ownerContext = await browser.newContext();
  const editorContext = await browser.newContext();
  const ownerPage = await ownerContext.newPage();
  const editorPage = await editorContext.newPage();
  let bookId = "";
  const shapeId = randomUUID();
  let releaseImage: (() => void) | undefined;
  let releaseText: (() => void) | undefined;
  let mediaId = "";
  try {
    await db.query("INSERT INTO account_platform.accounts(id,state) VALUES ($1,'active'),($2,'active')", [owner, editor]);
    await db.query(
      "INSERT INTO account_platform.sessions(id,account_id,token_hash,expires_at) VALUES ($1,$2,$3,now()+interval '1 hour'),($4,$5,$6,now()+interval '1 hour')",
      [ownerSession, owner, ownerHash, editorSession, editor, editorHash],
    );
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
    bookId = (await db.query("SELECT app_internal.register_photobook($1,$2,'Lease E2E',NULL,'portrait') AS id", [ownerHash, randomUUID()])).rows[0].id as string;
    const pageId = (await db.query("SELECT id FROM photobooks.pages WHERE book_id=$1 ORDER BY page_order LIMIT 1", [bookId])).rows[0].id as string;
    const elementId = randomUUID();
    await db.query(
      "UPDATE photobooks.pages SET content=jsonb_build_object('elements',jsonb_build_array(jsonb_build_object('id',$2::text,'type','text','role','canvas','text','Drag me','layout',jsonb_build_object('x',0.2,'y',0.2,'width',0.3,'height',0.3)),jsonb_build_object('id',$3::text,'type','shape','role','canvas','shape','rectangle','fillColor','#112233','borderColor','#000000','borderWidth',1,'opacity',1,'layout',jsonb_build_object('x',0.58,'y',0.2,'width',0.24,'height',0.24)))) WHERE id=$1",
      [pageId, elementId, shapeId],
    );
    await db.query(
      "INSERT INTO account_platform.resource_grants(id,resource_id,granted_by,grantee_id,space_id,role) VALUES ($1,$2,$3,$4,$5,'editor')",
      [randomUUID(), bookId, owner, editor, space],
    );
    const origin = new URL(test.info().project.use.baseURL as string).origin;
    await ownerContext.addCookies([{ name: "ourspace_session", value: `${ownerSession}:${ownerToken}`, url: origin, httpOnly: true, sameSite: "Lax" }]);
    await editorContext.addCookies([{ name: "ourspace_session", value: `${editorSession}:${editorToken}`, url: origin, httpOnly: true, sameSite: "Lax" }]);
    await Promise.all([
      ownerPage.goto(`/photobooks/${bookId}`),
      editorPage.goto(`/photobooks/${bookId}`),
    ]);

    mediaId = (await db.query(
      "SELECT app_internal.register_media($1,$2,'Concurrent image','image/png','media',$3,68,$4) AS id",
      [ownerHash, randomUUID(), randomUUID(), "a".repeat(64)],
    )).rows[0].id as string;
    const sourceBinaryId = (await db.query("SELECT id FROM app_internal.binary_objects WHERE resource_id=$1 AND purpose='original'", [mediaId])).rows[0].id;
    const variantId = randomUUID();
    await db.query(
      "INSERT INTO media_library.media_variants(id,media_id,source_binary_id,created_by,begin_command_id,expected_media_version,recipe,mime_type,state,byte_size,sha256,ready_at) VALUES ($1,$2,$3,$4,$5,1,'{}','image/png','ready',68,$6,clock_timestamp())",
      [variantId, mediaId, sourceBinaryId, owner, randomUUID(), "b".repeat(64)],
    );
    await db.query(
      "INSERT INTO app_internal.binary_objects(id,resource_id,purpose,bucket,object_key,byte_size,sha256) VALUES ($1,$2,'variant','media',$3,68,$4)",
      [variantId, mediaId, randomUUID(), "b".repeat(64)],
    );
    await db.query(
      "INSERT INTO account_platform.resource_grants(id,resource_id,granted_by,grantee_id,space_id,role) VALUES ($1,$2,$3,$4,$5,'viewer')",
      [randomUUID(), mediaId, owner, editor, space],
    );
    // Only image bytes are a preview fixture; every element mutation uses the real authenticated API.
    const makePickerMedia = async (title: string) => {
      const id = (await db.query(
        "SELECT app_internal.register_media($1,$2,$3,'image/png','media',$4,68,$5) AS id",
        [ownerHash, randomUUID(), title, randomUUID(), "c".repeat(64)],
      )).rows[0].id as string;
      const sourceId = (await db.query(
        "SELECT id FROM app_internal.binary_objects WHERE resource_id=$1 AND purpose='original'",
        [id],
      )).rows[0].id as string;
      const readyVariantId = randomUUID();
      await db.query(
        "INSERT INTO media_library.media_variants(id,media_id,source_binary_id,created_by,begin_command_id,expected_media_version,recipe,mime_type,state,byte_size,sha256,ready_at) VALUES ($1,$2,$3,$4,$5,1,'{}','image/png','ready',68,$6,clock_timestamp())",
        [readyVariantId, id, sourceId, owner, randomUUID(), "d".repeat(64)],
      );
      await db.query(
        "INSERT INTO app_internal.binary_objects(id,resource_id,purpose,bucket,object_key,byte_size,sha256) VALUES ($1,$2,'variant','media',$3,68,$4)",
        [readyVariantId, id, randomUUID(), "d".repeat(64)],
      );
      return { id, variantId: readyVariantId };
    };
    const pickerShared = await makePickerMedia("Batch shared image");
    const pickerPrivate = await makePickerMedia("Batch private image");
    await db.query(
      "SELECT app_internal.update_media_tags($1,$2,$3,NULL,1,$4::text[])",
      [ownerHash, randomUUID(), pickerShared.id, ["batch-fixture"]],
    );
    await db.query(
      "INSERT INTO account_platform.resource_grants(id,resource_id,granted_by,grantee_id,space_id,role) VALUES ($1,$2,$3,$4,$5,'viewer')",
      [randomUUID(), pickerShared.id, owner, editor, space],
    );
    const albumId = (await db.query(
      "SELECT app_internal.register_album($1,$2,'Authorized picker album',NULL) AS id",
      [ownerHash, randomUUID()],
    )).rows[0].id as string;
    for (const item of [pickerShared, pickerPrivate]) {
      await db.query(
        "SELECT app_internal.add_media_to_album($1,$2,$3,$4)",
        [ownerHash, randomUUID(), albumId, item.id],
      );
    }
    for (const tab of [ownerPage, editorPage]) {
      for (const readyVariantId of [variantId, pickerShared.variantId, pickerPrivate.variantId]) {
        await tab.route(`**/api/media/variants/${readyVariantId}*`, (route) => route.fulfill({
          status: 200, contentType: "image/png",
          body: Buffer.from("iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mP8/x8AAwMCAO+/Wl8AAAAASUVORK5CYII=", "base64"),
        }));
      }
    }
    for (const order of ["image-first", "text-first"] as const) {
      await Promise.all([ownerPage.reload(), editorPage.reload()]);
      await ownerPage.getByText("Thêm ảnh từ thư viện", { exact: true }).click();
      await expect(ownerPage.getByText("Concurrent image", { exact: true })).toBeVisible();
      if (test.info().project.name.includes("mobile")) {
        await editorPage.getByRole("button", { name: "Công cụ chỉnh sửa" }).click();
      }
      const text = `Concurrent text ${order}`;
      await editorPage.getByLabel("Nội dung văn bản mới").fill(text);
      const before = (await db.query("SELECT content->'elements' AS elements FROM photobooks.pages WHERE id=$1", [pageId])).rows[0].elements;
      const imageGate = new Promise<void>((resolve) => { releaseImage = resolve; });
      const textGate = new Promise<void>((resolve) => { releaseText = resolve; });
      let signalImage!: () => void;
      let signalText!: () => void;
      const imageStarted = new Promise<void>((resolve) => { signalImage = resolve; });
      const textStarted = new Promise<void>((resolve) => { signalText = resolve; });
      const imageCommands: Array<Record<string, unknown>> = [];
      const textCommands: Array<Record<string, unknown>> = [];
      const imageRoute = `**/api/photobooks/${bookId}/pages/${pageId}/media`;
      const textRoute = `**/api/photobooks/${bookId}/pages/${pageId}/text-elements`;
      await ownerPage.route(imageRoute, async (route) => {
        imageCommands.push(route.request().postDataJSON());
        signalImage();
        await imageGate;
        await route.continue();
      });
      await editorPage.route(textRoute, async (route) => {
        textCommands.push(route.request().postDataJSON());
        signalText();
        await textGate;
        await route.continue();
      });
      const initialImageResponse = ownerPage.waitForResponse((response) =>
        response.url().endsWith(`/pages/${pageId}/media`) && response.request().method() === "POST");
      const initialTextResponse = editorPage.waitForResponse((response) =>
        response.url().endsWith(`/pages/${pageId}/text-elements`) && response.request().method() === "POST");
      void initialImageResponse.catch(() => undefined);
      void initialTextResponse.catch(() => undefined);
      const imageSaved = ownerPage.waitForResponse((response) =>
        response.url().endsWith(`/pages/${pageId}/media`) && response.status() === 201, { timeout: 15_000 });
      const textSaved = editorPage.waitForResponse((response) =>
        response.url().endsWith(`/pages/${pageId}/text-elements`) && response.status() === 201, { timeout: 15_000 });
      // Attach rejection handlers immediately while the opposite request is deliberately held.
      void imageSaved.catch(() => undefined);
      void textSaved.catch(() => undefined);
      await ownerPage
        .getByRole("listitem")
        .filter({ hasText: "Concurrent image" })
        .getByRole("button", { name: "Thêm vào trang", exact: true })
        .click();
      await editorPage.getByRole("button", { name: "Thêm văn bản", exact: true }).click();
      await Promise.all([imageStarted, textStarted]);
      expect(imageCommands[0].expectedVersion).toBe(textCommands[0].expectedVersion);
      if (order === "image-first") {
        releaseImage?.();
        expect((await initialImageResponse).status(), order).toBe(201);
        await imageSaved;
        releaseText?.();
        expect((await initialTextResponse).status(), order).toBe(409);
        await textSaved;
      } else {
        releaseText?.();
        expect((await initialTextResponse).status(), order).toBe(201);
        await textSaved;
        releaseImage?.();
        expect((await initialImageResponse).status(), order).toBe(409);
        await imageSaved;
      }
      await ownerPage.unroute(imageRoute);
      await editorPage.unroute(textRoute);
      const imageId = imageCommands[0].elementId;
      const textId = textCommands[0].elementId;
      const current = (await db.query("SELECT content->'elements' AS elements FROM photobooks.pages WHERE id=$1", [pageId])).rows[0].elements as Array<Record<string, unknown>>;
      expect(current).toHaveLength(before.length + 2);
      for (const element of before) expect(current).toContainEqual(element);
      expect(current.find((element) => element.id === imageId)).toMatchObject({ type: "image", mediaId, variantId });
      expect(current.find((element) => element.id === textId)).toMatchObject({ type: "text", text });
      expect((await db.query("SELECT count(*)::int AS count FROM media_library.media_usage_links WHERE consumer_resource_id=$1 AND placement_id=$2 AND revoked_at IS NULL", [pageId, imageId])).rows[0].count).toBe(1);
      expect(imageCommands).toHaveLength(order === "image-first" ? 1 : 2);
      expect(textCommands).toHaveLength(order === "text-first" ? 1 : 2);
      for (const commands of [imageCommands, textCommands]) {
        if (commands.length === 2) {
          const { commandId: originalId, expectedVersion: originalVersion, ...originalFields } = commands[0];
          const { commandId: retryId, expectedVersion: retryVersion, ...retryFields } = commands[1];
          expect(retryId).not.toBe(originalId);
          expect(Number(retryVersion)).toBeGreaterThan(Number(originalVersion));
          expect(retryFields).toEqual(originalFields);
        }
        expect(new Set(commands.map((command) => command.elementId)).size).toBe(1);
      }
      await Promise.all([ownerPage.reload(), editorPage.reload()]);
      for (const tab of [ownerPage, editorPage]) {
        await expect(tab.locator(`[data-element-type="image"][data-element-id="${imageId}"]`)).toBeVisible();
        await expect(tab.locator(`[data-element-type="text"][data-element-id="${textId}"]`)).toContainText(text);
      }
    }
    const deniedAlbumPage = await editorPage.evaluate(async (id) => {
      const response = await fetch(`/api/media/picker?album=${encodeURIComponent(id)}`);
      return { status: response.status, body: await response.json() };
    }, albumId);
    expect(deniedAlbumPage.status).toBe(200);
    expect(deniedAlbumPage.body.media).toEqual([]);

    await ownerPage.reload();
    const pickerSummary = ownerPage.getByText("Thêm ảnh từ thư viện", { exact: true });
    const pickerDetails = ownerPage.locator("details").filter({ has: pickerSummary });
    if (await pickerDetails.evaluate((details) => (details as HTMLDetailsElement).open)) {
      await pickerSummary.click();
    }
    const albumListResponse = ownerPage.waitForResponse((response) =>
      new URL(response.url()).pathname === "/api/media/album",
    );
    await pickerSummary.click();
    const albumList = await albumListResponse;
    expect(albumList.status()).toBe(200);
    const albumListBody = await albumList.json();
    expect(albumListBody).toMatchObject({
      albums: expect.arrayContaining([
        expect.objectContaining({ id: albumId, title: "Authorized picker album" }),
      ]),
    });
    const picker = ownerPage.locator("details").filter({
      has: ownerPage.getByText("Thêm ảnh từ thư viện", { exact: true }),
    });
    const albumFilter = picker.getByLabel("Lọc theo album", { exact: true });
    await albumFilter.selectOption(albumId);
    const tagFilter = picker.getByLabel("Lọc theo thẻ ảnh", { exact: true });
    const search = picker.getByLabel("Tìm trong thư viện ảnh", { exact: true });
    const findImages = picker.locator("form button[type=submit]");
    await tagFilter.fill("batch-fixture");
    await findImages.click();
    await expect(picker.getByText("Batch shared image", { exact: true })).toBeVisible();
    await expect(picker.getByText("Batch private image", { exact: true })).toHaveCount(0);
    await tagFilter.fill("");
    await search.fill("Batch private image");
    await findImages.click();
    await expect(picker.getByText("Batch private image", { exact: true })).toBeVisible();
    await expect(picker.getByText("Batch shared image", { exact: true })).toHaveCount(0);
    await search.fill("");
    await findImages.click();
    await expect(picker.getByText("Batch shared image", { exact: true })).toBeVisible();
    await expect(picker.getByText("Batch private image", { exact: true })).toBeVisible();

    let releaseDelayedPickerSearch = () => {};
    let signalDelayedPickerSearch = () => {};
    const delayedPickerSearchStarted = new Promise<void>((resolve) => {
      signalDelayedPickerSearch = resolve;
    });
    const delayedPickerSearchGate = new Promise<void>((resolve) => {
      releaseDelayedPickerSearch = resolve;
    });
    await ownerPage.route("**/api/media/picker?*", async (route) => {
      const requestUrl = new URL(route.request().url());
      if (requestUrl.searchParams.get("q") === "delayed-fixture") {
        signalDelayedPickerSearch();
        await delayedPickerSearchGate;
      }
      await route.continue();
    });
    await search.fill("delayed-fixture");
    const delayedPickerResponse = ownerPage.waitForResponse((response) => {
      const responseUrl = new URL(response.url());
      return (
        responseUrl.pathname === "/api/media/picker" &&
        responseUrl.searchParams.get("q") === "delayed-fixture"
      );
    });
    await findImages.click();
    await delayedPickerSearchStarted;
    await expect(findImages).toBeDisabled();
    await expect(
      picker.getByRole("button", { name: "Thêm vào trang", exact: true }).first(),
    ).toBeDisabled();
    await expect(
      picker.getByRole("checkbox", { name: "Chọn Batch shared image", exact: true }),
    ).toBeDisabled();
    releaseDelayedPickerSearch();
    expect((await delayedPickerResponse).status()).toBe(200);
    await search.fill("");
    await findImages.click();
    await expect(picker.getByText("Batch shared image", { exact: true })).toBeVisible();
    await expect(picker.getByText("Batch private image", { exact: true })).toBeVisible();
    await ownerPage.unroute("**/api/media/picker?*");

    const placementCommands: Array<Record<string, unknown>> = [];
    let lostPlacementResponse = true;
    const pickerPlacementRoute = `**/api/photobooks/${bookId}/pages/${pageId}/media`;
    await ownerPage.route(pickerPlacementRoute, async (route) => {
      const body = route.request().postDataJSON() as Record<string, unknown>;
      if (body.mediaId === pickerShared.id) {
        placementCommands.push(body);
        if (lostPlacementResponse) {
          lostPlacementResponse = false;
          const committed = await route.fetch();
          expect(committed.status()).toBe(201);
          await route.abort();
          return;
        }
      }
      await route.continue();
    });
    await picker.getByLabel("Chọn Batch shared image", { exact: true }).check();
    await picker.getByLabel("Chọn Batch private image", { exact: true }).check();
    await picker.getByRole("button", { name: "Xem lại 2 ảnh đã chọn", exact: true }).click();
    await expect(picker.getByRole("group", { name: "Xác nhận ảnh đã chọn" })).toContainText("Batch shared image");
    await expect(picker.getByRole("group", { name: "Xác nhận ảnh đã chọn" })).toContainText("Batch private image");
    await picker.getByRole("button", { name: "Xác nhận thêm 2 ảnh vào trang", exact: true }).click();
    const privacyChoice = picker.getByRole("group", { name: "Quyết định quyền riêng tư cho ảnh" });
    await expect(privacyChoice).toBeVisible();
    await expect(privacyChoice).toContainText("mọi người đọc được trang");
    await expect(picker.getByText(/Chưa thêm được: Batch shared image/)).toBeVisible();
    const shareCommands: Array<Record<string, unknown>> = [];
    let lostShareResponse = true;
    const pickerShareRoute = `**/api/photobooks/${bookId}/pages/${pageId}/media/share`;
    await ownerPage.route(pickerShareRoute, async (route) => {
      shareCommands.push(route.request().postDataJSON() as Record<string, unknown>);
      const committed = await route.fetch();
      if (lostShareResponse) {
        lostShareResponse = false;
        expect(committed.status()).toBe(201);
        await route.fulfill({
          status: 503,
          contentType: "application/json",
          body: JSON.stringify({ error: "unavailable" }),
        });
        return;
      }
      expect([200, 201]).toContain(committed.status());
      await route.fulfill({ response: committed });
    });
    await privacyChoice.getByRole("button", { name: "Tạo bản sao chia sẻ", exact: true }).click();
    const retryShare = privacyChoice.getByRole("button", {
      name: "Thử lại thao tác đã xác nhận",
      exact: true,
    });
    await expect(retryShare).toBeVisible();
    await expect(albumFilter).toBeDisabled();
    await expect(tagFilter).toBeDisabled();
    await expect(search).toBeDisabled();
    await expect(picker.getByLabel("Chọn Batch shared image", { exact: true })).toBeDisabled();
    expect(shareCommands).toHaveLength(1);
    await retryShare.click();
    await expect(picker.getByText(/Đã thêm 1 ảnh: Batch private image/)).toBeVisible();
    expect(shareCommands).toHaveLength(2);
    expect(shareCommands[1]).toEqual(shareCommands[0]);
    await ownerPage.unroute(pickerShareRoute);
    expect((await db.query(
      "SELECT count(*)::int AS count FROM media_library.media_copy_sources WHERE source_media_id=$1",
      [pickerPrivate.id],
    )).rows[0].count).toBe(1);
    const sharedCopyId = (await db.query(
      "SELECT copy_id FROM media_library.media_copy_sources WHERE source_media_id=$1",
      [pickerPrivate.id],
    )).rows[0]?.copy_id as string;
    expect(sharedCopyId).toBeTruthy();
    const deniedOriginal = await editorPage.evaluate(async (id) =>
      (await fetch(`/api/media/detail/${encodeURIComponent(id)}`)).status,
    pickerPrivate.id);
    expect(deniedOriginal).toBe(404);
    const visibleCopy = await editorPage.evaluate(async (id) =>
      (await fetch(`/api/media/detail/${encodeURIComponent(id)}`)).status,
    sharedCopyId);
    expect(visibleCopy).toBe(200);

    await picker.getByRole("button", { name: "Xem lại 1 ảnh đã chọn", exact: true }).click();
    await picker.getByRole("button", { name: "Xác nhận thêm 1 ảnh vào trang", exact: true }).click();
    await expect(picker.getByRole("status", { name: "Kết quả thêm nhiều ảnh" })).toContainText("Batch shared image");
    await expect(picker.getByText(/Đã thêm 1 ảnh: Batch shared image/)).toBeVisible();
    expect(placementCommands).toHaveLength(2);
    expect(placementCommands[1]).toEqual(placementCommands[0]);
    const placedCounts = (await db.query(
      "SELECT count(*) FILTER (WHERE element->>'mediaId'=$2)::int AS shared_count, count(*) FILTER (WHERE element->>'mediaId'=$3)::int AS copy_count, count(*) FILTER (WHERE element->>'mediaId'=$4)::int AS original_count FROM photobooks.pages p CROSS JOIN LATERAL jsonb_array_elements(p.content->'elements') element WHERE p.id=$1",
      [pageId, pickerShared.id, sharedCopyId, pickerPrivate.id],
    )).rows[0];
    expect(placedCounts).toEqual({ shared_count: 1, copy_count: 1, original_count: 0 });
    await ownerPage.unroute(pickerPlacementRoute);
  } finally {
    releaseImage?.();
    releaseText?.();
    if (bookId) await db.query("UPDATE account_platform.resources SET deleted_at=clock_timestamp() WHERE id=$1", [bookId]);
    if (mediaId) await db.query("UPDATE account_platform.resources SET deleted_at=clock_timestamp() WHERE id=$1", [mediaId]);
    await db.query("UPDATE account_platform.sessions SET revoked_at=clock_timestamp() WHERE id IN ($1,$2)", [ownerSession, editorSession]);
    await Promise.all([ownerContext.close(), editorContext.close()]);
    await db.end();
  }
});

test("photobook library creates a private book and hides it from another account", async ({ page, context }) => {
  page.on("dialog", (dialog) => { if (dialog.type() === "beforeunload") void dialog.accept(); });
  // This scenario covers the full editor, privacy, and PDF export flow on desktop and mobile.
  test.setTimeout(180_000);
  const db = new Pool({
    host: "127.0.0.1",
    port: 55432,
    database: process.env.OURSPACE_E2E_DATABASE ?? "ourspace",
    user: "ourspace_owner",
    password: readFileSync(".local/db-password", "utf8").trim(),
    max: 1,
  });
  const owner = randomUUID();
  const other = randomUUID();
  const session = randomUUID();
  const otherSession = randomUUID();
  const token = randomBytes(32).toString("base64url");
  const otherToken = randomBytes(32).toString("base64url");
  let bookId = "";
  let sharedBookId = "";
  let stickerId = "";
  let rectangleId = "";
  let ellipseId = "";
  let textElementId = "";
  let failPdfVariantOnce = false;
  let allowOtherActorMedia = false;
  const beginFreshPhotobookEditBudgetWindow = async () => {
    await db.query(
      "UPDATE app_internal.pairing_request_budgets SET window_started_at=clock_timestamp()-interval '61 seconds' WHERE account_id=$1 AND action IN ('photobook_edit','photobook_read')",
      [owner],
    );
  };
  try {
    await db.query("INSERT INTO account_platform.accounts(id,state) VALUES ($1,'active'),($2,'active')", [owner, other]);
    await db.query(
      "INSERT INTO account_platform.sessions(id,account_id,token_hash,expires_at) VALUES ($1,$2,$3,now()+interval '1 hour'),($4,$5,$6,now()+interval '1 hour')",
      [session, owner, createHash("sha256").update(token).digest("hex"), otherSession, other, createHash("sha256").update(otherToken).digest("hex")],
    );
    const invitation = randomUUID();
    const spaceId = randomUUID();
    await db.query("BEGIN");
    try {
      await db.query("INSERT INTO account_platform.pairing_invitations(id,creator_id,token_hash) VALUES ($1,$2,$3)", [
        invitation, owner, createHash("sha256").update(randomBytes(32)).digest("hex"),
      ]);
      await db.query("UPDATE account_platform.pairing_invitations SET state='awaiting_confirmation',accepted_by=$2,accepted_at=clock_timestamp() WHERE id=$1", [invitation, other]);
      await db.query("UPDATE account_platform.pairing_invitations SET state='consumed',confirmed_at=clock_timestamp(),ended_at=clock_timestamp() WHERE id=$1", [invitation]);
      await db.query("INSERT INTO account_platform.couple_spaces(id,invitation_id) VALUES ($1,$2)", [spaceId, invitation]);
      await db.query("INSERT INTO account_platform.couple_memberships(space_id,account_id,slot) VALUES ($1,$2,1),($1,$3,2)", [spaceId, owner, other]);
      await db.query("COMMIT");
    } catch (error) {
      await db.query("ROLLBACK");
      throw error;
    }
    await context.addCookies([{ name: "ourspace_session", value: `${session}:${token}`, url: "http://127.0.0.1:3103", httpOnly: true, sameSite: "Lax" }]);
    await page.goto("/");
    await page.getByRole("link", { name: "Photobook", exact: true }).click();
    await expect(page.getByRole("heading", { name: "Photobook của chúng mình" })).toBeVisible();
    await expect(page.getByText("Mặc định riêng tư · Bạn là người sở hữu", { exact: true })).toBeVisible();
    await expect(page.getByLabel("Dọc", { exact: true })).toBeChecked();
    const title = "Kỷ niệm riêng tư" + " x".repeat(60);
    const description = "Một ngày đặc biệt " + "ghi nhớ ".repeat(260);
    await expect(page.getByLabel("Tên photobook")).toHaveJSProperty("maxLength", -1);
    await expect(page.getByLabel("Lời giới thiệu (không bắt buộc)")).toHaveJSProperty("maxLength", -1);
    let createRequests = 0;
    page.on("request", (request) => {
      if (request.url().endsWith("/api/photobooks") && request.method() === "POST") createRequests++;
    });
    await page.getByLabel("Tên photobook").fill("   ");
    await expect(page.getByRole("alert").getByText("Tên photobook không thể chỉ gồm khoảng trắng.")).toBeVisible();
    await expect(page.getByLabel("Tên photobook")).toHaveAttribute("aria-invalid", "true");
    await page.getByRole("button", { name: "Tạo photobook", exact: true }).click();
    expect(createRequests).toBe(0);
    await page.getByLabel("Tên photobook").fill(title);
    await expect(page.getByRole("alert").getByText("Tên photobook không thể chỉ gồm khoảng trắng.")).toHaveCount(0);
    await page.getByLabel("Lời giới thiệu (không bắt buộc)").fill(description);
    await page.getByLabel("Ngang", { exact: true }).check();
    await page.getByLabel("Chủ đề photobook").selectOption("warm");
    await page.getByLabel("Mẫu trang đầu").selectOption("minimal-magazine");
    const createResponse = page.waitForResponse((response) => response.url().endsWith("/api/photobooks") && response.request().method() === "POST");
    await page.getByRole("button", { name: "Tạo photobook", exact: true }).click();
    const created = await createResponse;
    expect(created.status(), "Photobook API must create a book").toBe(201);
    await expect(page).toHaveURL(/\/photobooks\/[0-9a-f-]+$/);
    bookId = page.url().split("/").at(-1) ?? "";
    await expect(page.getByRole("heading", { name: title, exact: true })).toBeVisible();
    await expect(page.getByRole("heading", { name: "Page 1", exact: true })).toBeVisible();
    const resource = await db.query("SELECT owner_id,access_mode FROM account_platform.resources WHERE id=$1", [bookId]);
    expect(resource.rows[0]).toEqual({ owner_id: owner, access_mode: "standard" });
    console.info("[photobook-e2e] checkpoint: private book created");
    const savedBook = await db.query("SELECT title,description,theme FROM photobooks.photobooks WHERE id=$1", [bookId]);
    expect(savedBook.rows[0]).toEqual({ title, description: description.trim(), theme: "warm" });
    const grants = await db.query("SELECT 1 FROM account_platform.resource_grants WHERE resource_id=$1 AND revoked_at IS NULL", [bookId]);
    expect(grants.rowCount).toBe(0);
    await expect(page.locator("html")).toHaveJSProperty("scrollWidth", await page.locator("html").evaluate((node) => node.clientWidth));
    const pageId = (await db.query("SELECT id FROM photobooks.pages WHERE book_id=$1 ORDER BY page_order LIMIT 1", [bookId])).rows[0].id;
    const openingPage = await db.query("SELECT content->>'templateId' AS template_id, jsonb_array_length(content->'elements') AS element_count, count(DISTINCT element->>'id')::int AS unique_ids FROM photobooks.pages, jsonb_array_elements(content->'elements') element WHERE photobooks.pages.id=$1 GROUP BY content", [pageId]);
    expect(openingPage.rows[0]).toEqual({ template_id: "minimal-magazine", element_count: 3, unique_ids: 3 });
    await expect(page.getByRole("heading", { name: "Quyền riêng tư từng trang" })).toBeVisible();
    await expect(page.getByRole("button", { name: "Đặt riêng tư cho trang 1" })).toBeVisible();
    const legacyElementId = randomUUID();
    await db.query("UPDATE photobooks.pages SET content=jsonb_build_object('elements',jsonb_build_array(jsonb_build_object('id',$2::text,'type','sticker','emoji','🌙'))) WHERE id=$1", [pageId, legacyElementId]);
    const mediaCommandId = randomUUID();
    const mediaId = (await db.query(
      "SELECT app_internal.register_media($1,$2,'Picker sample','image/png','media',$3,3,$4) AS id",
      [createHash("sha256").update(token).digest("hex"), mediaCommandId, randomUUID(), "a".repeat(64)],
    )).rows[0].id as string;
    const sourceBinaryId = (await db.query("SELECT id FROM app_internal.binary_objects WHERE resource_id=$1 AND purpose='original'", [mediaId])).rows[0].id as string;
    const variantId = randomUUID();
    await db.query(
      `INSERT INTO media_library.media_variants(id,media_id,source_binary_id,created_by,begin_command_id,expected_media_version,recipe,mime_type,state,byte_size,sha256,ready_at)
       VALUES ($1,$2,$3,$4,$5,1,'{}','image/png','ready',68,$6,clock_timestamp())`,
      [variantId, mediaId, sourceBinaryId, owner, randomUUID(), "b".repeat(64)],
    );
    await db.query(
      `INSERT INTO app_internal.binary_objects(id,resource_id,purpose,bucket,object_key,byte_size,sha256)
       VALUES ($1,$2,'variant','media',$3,68,$4)`,
      [variantId, mediaId, randomUUID(), "b".repeat(64)],
    );
    await page.route(`**/api/media/variants/${variantId}*`, (route) => {
      if ((route.request().headers().cookie ?? "").includes(`${otherSession}:${otherToken}`) && !allowOtherActorMedia) {
        return route.continue();
      }
      if (failPdfVariantOnce && route.request().url().includes("pdfAttempt=")) {
        failPdfVariantOnce = false;
        return route.abort("failed");
      }
      return route.fulfill({ status: 200, contentType: "image/png", body: Buffer.from("iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mP8/x8AAwMCAO+/Wl8AAAAASUVORK5CYII=", "base64") });
    });
    await page.reload();
    await page.getByText("Thêm ảnh từ thư viện", { exact: true }).click();
    await expect(page.getByText("Picker sample", { exact: true })).toBeVisible();
    const initialViewportWidth = page.viewportSize()?.width ?? 0;
    const mobileToolsToggle = page.getByRole("button", { name: /Công cụ chỉnh sửa|Đóng công cụ/ });
    if (initialViewportWidth > 640) {
      await expect(page.getByRole("button", { name: "Thêm sticker Trái tim" })).toBeVisible();
      await expect(mobileToolsToggle).toBeHidden();
    }
    await page.setViewportSize({ width: 390, height: 844 });
    await expect(page.locator("html")).toHaveJSProperty("scrollWidth", await page.locator("html").evaluate((node) => node.clientWidth));
    const placeMediaResponse = page.waitForResponse((response) =>
      response.url().endsWith(`/api/photobooks/${bookId}/pages/${pageId}/media`) && response.request().method() === "POST",
    );
    await page.getByRole("button", { name: "Thêm vào trang", exact: true }).click();
    expect((await placeMediaResponse).status()).toBe(201);
    await expect(page.getByRole("img", { name: "Ảnh trong photobook" })).toBeVisible();
    const placedContent = (await db.query("SELECT content->'elements' AS elements FROM photobooks.pages WHERE id=$1", [pageId])).rows[0].elements as Array<{id:string;mediaId?:string;layout?:{x:number}}>;
    const placedElement = placedContent.find((element) => element.mediaId === mediaId);
    expect(placedElement).toBeDefined();
    console.info("[photobook-e2e] checkpoint: media placed on mobile canvas");
    await expect(page.getByRole("heading", { name: "Bố cục nâng cao" })).toBeVisible();
    await expect(mobileToolsToggle).toBeVisible();
    await expect(page.getByRole("button", { name: "Thêm sticker Trái tim" })).toBeHidden();
    await mobileToolsToggle.click();
    await expect(mobileToolsToggle).toHaveAttribute("aria-expanded", "true");
    await expect(page.getByRole("button", { name: "Thêm sticker Trái tim" })).toBeVisible();
    await expect(page.getByRole("button", { name: "Thêm hình chữ nhật" })).toBeVisible();
    await expect(page.getByLabel("Nội dung văn bản mới")).toBeVisible();
    await expect(page.getByLabel("Chọn màu nền trang")).toBeVisible();
    await mobileToolsToggle.focus();
    await page.keyboard.press("Escape");
    await expect(mobileToolsToggle).toHaveAttribute("aria-expanded", "false");
    await expect(page.getByRole("button", { name: "Thêm sticker Trái tim" })).toBeHidden();
    await mobileToolsToggle.click();
    await page.getByRole("button", { name: "Đóng", exact: true }).click();
    await expect(mobileToolsToggle).toHaveAttribute("aria-expanded", "false");
    await expect(page.getByRole("button", { name: "Thêm sticker Trái tim" })).toBeHidden();
    const canvas = page.getByLabel("Canvas bố cục trang");
    const zoomLevel = page.getByLabel("Mức thu phóng Canvas");
    await page.getByRole("button", { name: "Phóng to Canvas" }).click();
    await expect(zoomLevel).toHaveText("110%");
    await page.getByRole("button", { name: "Thu nhỏ Canvas" }).click();
    await expect(zoomLevel).toHaveText("100%");
    const canvasBeforePan = await canvas.boundingBox();
    expect(canvasBeforePan).not.toBeNull();
    await page.mouse.move(canvasBeforePan!.x + 12, canvasBeforePan!.y + 12);
    await page.mouse.down();
    await page.mouse.move(canvasBeforePan!.x + 42, canvasBeforePan!.y + 28, { steps: 2 });
    await page.mouse.up();
    await expect.poll(async () => (await canvas.boundingBox())?.x ?? 0).toBeGreaterThan(canvasBeforePan!.x + 10);
    const unchangedAfterPan = (await db.query("SELECT content->'elements' AS elements FROM photobooks.pages WHERE id=$1", [pageId])).rows[0].elements as Array<{id:string;layout?:{x:number}}>;
    expect(unchangedAfterPan.find((element) => element.id === placedElement!.id)?.layout?.x).toBe(placedContent.find((element) => element.id === placedElement!.id)?.layout?.x);
    await page.getByRole("button", { name: "Vừa trang Canvas" }).click();
    await expect(zoomLevel).toHaveText("100%");
    const canvasBox = await canvas.boundingBox();
    expect(canvasBox).not.toBeNull();
    const touchSession = await page.context().newCDPSession(page);
    await touchSession.send("Input.dispatchTouchEvent", { type: "touchStart", touchPoints: [
      { x: canvasBox!.x + 24, y: canvasBox!.y + 20, id: 1 },
      { x: canvasBox!.x + 64, y: canvasBox!.y + 20, id: 2 },
    ] });
    await touchSession.send("Input.dispatchTouchEvent", { type: "touchMove", touchPoints: [
      { x: canvasBox!.x + 12, y: canvasBox!.y + 20, id: 1 },
      { x: canvasBox!.x + 82, y: canvasBox!.y + 20, id: 2 },
    ] });
    await expect.poll(async () => Number((await zoomLevel.textContent())?.replace("%", ""))).toBeGreaterThan(100);
    await touchSession.send("Input.dispatchTouchEvent", { type: "touchEnd", touchPoints: [] });
    await touchSession.detach();
    await page.getByRole("button", { name: "Vừa trang Canvas" }).click();
    await page.locator(`[data-element-type][data-element-id="${placedElement!.id}"]`).click();
    await page.getByLabel("X (%)").fill("15");
    const layoutResponse = page.waitForResponse((response) =>
      response.url().endsWith(`/api/photobooks/${bookId}/pages/${pageId}/elements/${placedElement!.id}/layout`) && response.request().method() === "PATCH",
    );
    const bookRefresh = page.waitForResponse((response) => new URL(response.url()).pathname === `/api/photobooks/${bookId}` && response.request().method() === "GET");
    await page.getByRole("button", { name: "Lưu bố cục" }).click();
    expect((await layoutResponse).status()).toBe(200);
    await bookRefresh;
    const savedLayout = (await db.query("SELECT content->'elements' AS elements FROM photobooks.pages WHERE id=$1", [pageId])).rows[0].elements as Array<{id:string;layout?:{x:number}}>;
    expect(savedLayout.find((element) => element.id === placedElement!.id)?.layout?.x).toBe(0.15);
    const layoutElement = page.locator(`[data-element-type][data-element-id="${placedElement!.id}"]`);
    await layoutElement.click();
    await expect(page.getByLabel("X (%)")).toBeVisible();
    await layoutElement.evaluate((element) => element.scrollIntoView({ block: "center", inline: "center" }));
    const elementBox = await layoutElement.boundingBox();
    expect(elementBox).not.toBeNull();
    const movedResponse = page.waitForResponse((response) =>
      response.url().endsWith(`/api/photobooks/${bookId}/pages/${pageId}/elements/${placedElement!.id}/layout`) && response.request().method() === "PATCH",
    );
    const movedRefresh = page.waitForResponse((response) => new URL(response.url()).pathname === `/api/photobooks/${bookId}` && response.request().method() === "GET");
    const dragStartX = elementBox!.x + elementBox!.width * 0.15;
    const dragStartY = elementBox!.y + elementBox!.height / 2;
    const pointerTarget = await page.evaluate(({ x, y }) =>
      document.elementFromPoint(x, y)?.closest<HTMLElement>("[data-element-id]")?.dataset.elementId,
    { x: dragStartX, y: dragStartY });
    expect(pointerTarget).toBe(placedElement!.id);
    await page.mouse.move(dragStartX, dragStartY);
    await page.mouse.down();
    await page.mouse.move(dragStartX + 20, dragStartY + 8, { steps: 3 });
    await page.mouse.up();
    expect((await movedResponse).status()).toBe(200);
    await movedRefresh;
    await expect.poll(async () => {
      const rows = await db.query("SELECT content->'elements' AS elements FROM photobooks.pages WHERE id=$1", [pageId]);
      return (rows.rows[0].elements as Array<{id:string;layout?:{x:number}}>).find((element) => element.id === placedElement!.id)?.layout?.x ?? 0;
    }).toBeGreaterThan(0.15);
    await layoutElement.click();
    // The first detail GET can be the layout preflight. Wait for the complete save/refresh
    // before measuring the handle; otherwise its position can change after measurement.
    await expect(page.getByRole("button", { name: "Lưu bố cục", exact: true })).toBeEnabled();
    const durableMovedLayout = (await db.query(
      "SELECT value->'layout' AS layout FROM photobooks.pages, jsonb_array_elements(content->'elements') value WHERE id=$1 AND value->>'id'=$2",
      [pageId, placedElement!.id],
    )).rows[0].layout as { x: number; y: number; width: number; height: number };
    // Dirty-state deferral may start the canonical GET only after saving becomes false.
    await expect.poll(() => layoutElement.evaluate((node, expected) => {
      const style = (node as HTMLElement).style;
      return Math.abs(parseFloat(style.left) / 100 - expected.x) < 0.00001 &&
        Math.abs(parseFloat(style.top) / 100 - expected.y) < 0.00001 &&
        Math.abs(parseFloat(style.width) / 100 - expected.width) < 0.00001 &&
        Math.abs(parseFloat(style.height) / 100 - expected.height) < 0.00001;
    }, durableMovedLayout)).toBe(true);
    const resizeHandle = page.getByRole("button", { name: "Đổi kích thước phần tử đã chọn" });
    await resizeHandle.scrollIntoViewIfNeeded();
    const handleBox = await resizeHandle.boundingBox();
    expect(handleBox).not.toBeNull();
    expect(handleBox).toMatchObject({ width: 44, height: 44 });
    const resizedResponse = page.waitForResponse((response) =>
      response.url().endsWith(`/api/photobooks/${bookId}/pages/${pageId}/elements/${placedElement!.id}/layout`) && response.request().method() === "PATCH",
    );
    const resizedRefresh = page.waitForResponse((response) => new URL(response.url()).pathname === `/api/photobooks/${bookId}` && response.request().method() === "GET");
    expect(await page.evaluate(({ x, y }) =>
      document.elementFromPoint(x, y)?.closest("button")?.getAttribute("aria-label"),
      { x: handleBox!.x + handleBox!.width / 2, y: handleBox!.y + handleBox!.height / 2 },
    )).toBe("Đổi kích thước phần tử đã chọn");
    await page.mouse.move(handleBox!.x + handleBox!.width / 2, handleBox!.y + handleBox!.height / 2);
    await page.mouse.down();
    await page.mouse.move(handleBox!.x + handleBox!.width / 2 + 16, handleBox!.y + handleBox!.height / 2 + 12, { steps: 3 });
    await page.mouse.up();
    expect((await resizedResponse).status()).toBe(200);
    await resizedRefresh;
    await expect(page.getByRole("button", { name: "Lưu bố cục" })).toBeEnabled();
    const hasTouchInput = await page.evaluate(() => navigator.maxTouchPoints > 0);
    if (hasTouchInput) {
      const layoutBeforeTouchResize = (await db.query("SELECT value->'layout' AS layout FROM photobooks.pages, jsonb_array_elements(content->'elements') AS value WHERE photobooks.pages.id=$1 AND value->>'id'=$2", [pageId, placedElement!.id])).rows[0].layout as { width: number; height: number };
      const touchResizeHandle = await page.getByRole("button", { name: "Đổi kích thước phần tử đã chọn" }).boundingBox();
      expect(touchResizeHandle).not.toBeNull();
      const touchPoint = { x: touchResizeHandle!.x + touchResizeHandle!.width / 2, y: touchResizeHandle!.y + touchResizeHandle!.height / 2 };
      const touchHitLabel = await page.evaluate(({ x, y }) => {
        const hit = document.elementFromPoint(x, y);
        return hit?.closest("button")?.getAttribute("aria-label");
      }, touchPoint);
      expect(touchHitLabel).toBe("Đổi kích thước phần tử đã chọn");

      const touchResizeResponse = page.waitForResponse((response) =>
        response.url().endsWith(`/api/photobooks/${bookId}/pages/${pageId}/elements/${placedElement!.id}/layout`) &&
        response.request().method() === "PATCH",
      );
      const touchResizeRefresh = page.waitForResponse((response) => new URL(response.url()).pathname === `/api/photobooks/${bookId}` && response.request().method() === "GET");
      const resizeTouchSession = await page.context().newCDPSession(page);
      await resizeTouchSession.send("Input.dispatchTouchEvent", {
        type: "touchStart",
        touchPoints: [{ ...touchPoint, id: 9, force: 1 }],
      });
      await page.waitForTimeout(50);
      await resizeTouchSession.send("Input.dispatchTouchEvent", {
        type: "touchMove",
        touchPoints: [{ x: touchPoint.x + 60, y: touchPoint.y, id: 9, force: 1 }],
      });
      await page.waitForTimeout(50);
      await resizeTouchSession.send("Input.dispatchTouchEvent", { type: "touchEnd", touchPoints: [] });

      expect((await touchResizeResponse).status()).toBe(200);
      await touchResizeRefresh;
      await resizeTouchSession.detach();
      const layoutAfterTouchResize = (await db.query("SELECT value->'layout' AS layout FROM photobooks.pages, jsonb_array_elements(content->'elements') AS value WHERE photobooks.pages.id=$1 AND value->>'id'=$2", [pageId, placedElement!.id])).rows[0].layout as { width: number; height: number };
      expect(layoutAfterTouchResize.width).toBeGreaterThan(layoutBeforeTouchResize.width);
      await expect(page.getByLabel("Rộng (%)")).toHaveValue(String(Math.round(layoutAfterTouchResize.width * 100)));
    }
    await layoutElement.click();
    await page.getByLabel("Góc xoay (°)").fill("90");
    const rotatedResponse = page.waitForResponse((response) =>
      response.url().endsWith(`/api/photobooks/${bookId}/pages/${pageId}/elements/${placedElement!.id}/transform`) && response.request().method() === "PATCH",
    );
    const rotatedRefresh = page.waitForResponse((response) => new URL(response.url()).pathname === `/api/photobooks/${bookId}` && response.request().method() === "GET");
    await page.getByRole("button", { name: "Lưu xoay" }).click();
    expect((await rotatedResponse).status()).toBe(200);
    await rotatedRefresh;
    const rotatedElements = (await db.query("SELECT content->'elements' AS elements FROM photobooks.pages WHERE id=$1", [pageId])).rows[0].elements as Array<{id:string;rotation?:number}>;
    expect(rotatedElements.find((element) => element.id === placedElement!.id)?.rotation).toBe(90);
    await layoutElement.click();
    const layeredResponse = page.waitForResponse((response) =>
      response.url().endsWith(`/api/photobooks/${bookId}/pages/${pageId}/elements/${placedElement!.id}/transform`) && response.request().method() === "PATCH",
    );
    const layeredRefresh = page.waitForResponse((response) => new URL(response.url()).pathname === `/api/photobooks/${bookId}` && response.request().method() === "GET");
    await page.getByRole("button", { name: "Đưa ra sau cùng" }).click();
    expect((await layeredResponse).status()).toBe(200);
    await layeredRefresh;
    const orderedElements = (await db.query("SELECT content->'elements' AS elements FROM photobooks.pages WHERE id=$1", [pageId])).rows[0].elements as Array<{id:string;rotation?:number}>;
    expect(orderedElements.map((element) => element.id)).toEqual([placedElement!.id, legacyElementId]);
    expect(orderedElements[0].rotation).toBe(90);
    const layerList = page.getByRole("group", { name: "Các lớp trên trang" });
    const imageLayer = layerList.getByRole("group", { name: "Lớp Ảnh" });
    const hiddenResponse = page.waitForResponse((response) =>
      response.url().endsWith(`/api/photobooks/${bookId}/pages/${pageId}/elements/${placedElement!.id}/state`) && response.request().method() === "PATCH",
    );
    const hiddenRefresh = page.waitForResponse((response) => new URL(response.url()).pathname === `/api/photobooks/${bookId}` && response.request().method() === "GET");
    await imageLayer.getByRole("button", { name: "Ẩn lớp" }).click();
    expect((await hiddenResponse).status()).toBe(200);
    await hiddenRefresh;
    await expect(page.locator(`[data-element-type][data-element-id="${placedElement!.id}"]`)).toHaveCount(0);
    let layerState = (await db.query("SELECT content->'elements' AS elements FROM photobooks.pages WHERE id=$1", [pageId])).rows[0].elements as Array<{id:string;hidden?:boolean;locked?:boolean}>;
    expect(layerState.find((element) => element.id === placedElement!.id)?.hidden).toBe(true);
    const hiddenLayer = layerList.getByRole("button", { name: /Ảnh · Đang ẩn/ });
    await hiddenLayer.click();
    const lockedResponse = page.waitForResponse((response) =>
      response.url().endsWith(`/api/photobooks/${bookId}/pages/${pageId}/elements/${placedElement!.id}/state`) && response.request().method() === "PATCH",
    );
    const lockedRefresh = page.waitForResponse((response) => new URL(response.url()).pathname === `/api/photobooks/${bookId}` && response.request().method() === "GET");
    await imageLayer.getByRole("button", { name: "Khóa lớp" }).click();
    expect((await lockedResponse).status()).toBe(200);
    await lockedRefresh;
    await page.reload();
    const lockedLayer = layerList.getByRole("button", { name: /Ảnh · Đang ẩn · Đã khóa/ });
    await expect(lockedLayer).toBeVisible();
    await lockedLayer.click();
    await expect(page.getByLabel("X (%)")).toBeDisabled();
    layerState = (await db.query("SELECT content->'elements' AS elements FROM photobooks.pages WHERE id=$1", [pageId])).rows[0].elements as Array<{id:string;hidden?:boolean;locked?:boolean}>;
    expect(layerState.find((element) => element.id === placedElement!.id)).toMatchObject({ hidden: true, locked: true });
    const shownResponse = page.waitForResponse((response) =>
      response.url().endsWith(`/api/photobooks/${bookId}/pages/${pageId}/elements/${placedElement!.id}/state`) && response.request().method() === "PATCH",
    );
    const shownRefresh = page.waitForResponse((response) => new URL(response.url()).pathname === `/api/photobooks/${bookId}` && response.request().method() === "GET");
    await imageLayer.getByRole("button", { name: "Hiện lớp" }).click();
    expect((await shownResponse).status()).toBe(200);
    await shownRefresh;
    await page.reload();
    const refreshedImageLayer = page.getByRole("group", { name: "Các lớp trên trang" }).getByRole("group", { name: "Lớp Ảnh" });
    await refreshedImageLayer.getByRole("button", { name: /Ảnh · Đã khóa/ }).click();
    const unlockedResponse = page.waitForResponse((response) =>
      response.url().endsWith(`/api/photobooks/${bookId}/pages/${pageId}/elements/${placedElement!.id}/state`) && response.request().method() === "PATCH",
    );
    const unlockedRefresh = page.waitForResponse((response) => new URL(response.url()).pathname === `/api/photobooks/${bookId}` && response.request().method() === "GET");
    await imageLayer.getByRole("button", { name: "Mở khóa lớp" }).click();
    expect((await unlockedResponse).status()).toBe(200);
    await unlockedRefresh;
    layerState = (await db.query("SELECT content->'elements' AS elements FROM photobooks.pages WHERE id=$1", [pageId])).rows[0].elements as Array<{id:string;hidden?:boolean;locked?:boolean}>;
    expect(layerState.find((element) => element.id === placedElement!.id)).toMatchObject({ hidden: false, locked: false });
    console.info("[photobook-e2e] checkpoint: canvas layer tools completed");
    await page.locator(`[data-element-type="image"][data-element-id="${placedElement!.id}"]`).click();
    const sourceBinaryBeforeCrop = (await db.query("SELECT sha256,byte_size FROM app_internal.binary_objects WHERE id=$1 AND resource_id=$2 AND purpose='original'", [sourceBinaryId, mediaId])).rows[0];
    const mediaUsageBeforeCrop = (await db.query("SELECT count(*)::int AS count FROM media_library.media_usage_links WHERE consumer_resource_id=$1 AND placement_id=$2 AND media_id=$3 AND revoked_at IS NULL", [pageId, placedElement!.id, mediaId])).rows[0].count as number;
    expect(mediaUsageBeforeCrop).toBe(1);
    await page.getByLabel("Thu phóng (%)").fill("180");
    await page.getByLabel("Căn ngang").fill("-25");
    await page.getByLabel("Căn dọc").fill("40");
    const imageCropResponse = page.waitForResponse((response) =>
      response.url().endsWith(`/api/photobooks/${bookId}/pages/${pageId}/elements/${placedElement!.id}/crop`) && response.request().method() === "PATCH",
    );
    const imageCropRefresh = page.waitForResponse((response) => new URL(response.url()).pathname === `/api/photobooks/${bookId}` && response.request().method() === "GET");
    await page.getByRole("button", { name: "Lưu khung cắt" }).click();
    expect((await imageCropResponse).status()).toBe(200);
    await imageCropRefresh;
    await expect(page.getByLabel("Thu phóng (%)")).toHaveValue("180");
    let croppedMedia = (await db.query("SELECT value FROM photobooks.pages, jsonb_array_elements(content->'elements') AS value WHERE photobooks.pages.id=$1 AND value->>'id'=$2", [pageId, placedElement!.id])).rows[0].value as Record<string, unknown>;
    expect(croppedMedia).toMatchObject({ mediaId, variantId, crop: { zoom: 1.8, x: -0.25, y: 0.4 } });
    let firstCropWrite = true;
    await page.route("**/elements/*/crop", async route => {
      if (firstCropWrite) {
        firstCropWrite = false;
        const response = await route.fetch();
        expect(response.status()).toBe(200);
        await route.abort("failed");
      } else {
        await route.continue();
      }
    });
    await page.getByLabel("Thu phóng (%)").fill("200");
    await page.getByRole("button", { name: "Lưu khung cắt" }).click();
    await expect(page.getByRole("button", { name: "Thử lại đúng lệnh lưu" })).toBeEnabled();
    const cropPeer = await context.newPage();
    await cropPeer.goto(`/photobooks/${bookId}`);
    await expect(cropPeer.getByRole("heading", { name: "Bố cục nâng cao" })).toBeVisible();
    const cropPeerTools = cropPeer.getByRole("button", { name: "Công cụ chỉnh sửa" });
    if (await cropPeerTools.isVisible()) await cropPeerTools.click();
    const peerStickerWrite = cropPeer.waitForResponse(response =>
      response.url().endsWith(`/pages/${pageId}/stickers`) && response.request().method() === "POST");
    await cropPeer.getByRole("button", { name: "Thêm sticker Lấp lánh" }).click();
    const peerStickerResponse = await peerStickerWrite;
    expect(peerStickerResponse.status()).toBe(201);
    const peerStickerId = (peerStickerResponse.request().postDataJSON() as { elementId: string }).elementId;
    const peerSticker = (await db.query(
      "SELECT e FROM photobooks.pages,jsonb_array_elements(content->'elements') e WHERE id=$1 AND e->>'id'=$2",
      [pageId, peerStickerId],
    )).rows[0].e as { id: string };
    await expect(cropPeer.getByLabel("Các lớp trên trang").locator(`[data-element-id="${peerSticker.id}"]`)).toBeVisible();
    await expect(page.getByRole("status").filter({ hasText: "Các chỉnh sửa đang nhập của bạn được giữ" })).toBeVisible();
    await expect(page.getByLabel("Các lớp trên trang").locator(`[data-element-id="${peerSticker.id}"]`)).toHaveCount(0);
    await expect(page.getByLabel("Thu phóng (%)")).toHaveValue("200");
    await page.getByRole("button", { name: "Thử lại đúng lệnh lưu" }).click();
    await expect(page.getByRole("status").filter({ hasText: "Đã lưu khung cắt ảnh" })).toBeVisible();
    await page.unroute("**/elements/*/crop");
    await expect(page.getByLabel("Các lớp trên trang").locator(`[data-element-id="${peerSticker.id}"]`)).toBeVisible();
    const savedCropZoom = async () => (await db.query(
      "SELECT element->'crop'->>'zoom' AS zoom FROM photobooks.pages, jsonb_array_elements(content->'elements') element WHERE id=$1 AND element->>'id'=$2",
      [pageId, placedElement!.id],
    )).rows[0]?.zoom;
    await expect.poll(savedCropZoom).toBe("2");
    await page.getByRole("button", { name: "Hoàn tác Canvas" }).click();
    await expect.poll(savedCropZoom).toBe("1.8");
    await page.getByRole("button", { name: "Làm lại Canvas" }).click();
    await expect.poll(savedCropZoom).toBe("2");
    const finalCropUndoRefresh = page.waitForResponse(response =>
      new URL(response.url()).pathname === `/api/photobooks/${bookId}` && response.request().method() === "GET");
    await page.getByRole("button", { name: "Hoàn tác Canvas" }).click();
    await expect.poll(savedCropZoom).toBe("1.8");
    await finalCropUndoRefresh;
    expect((await db.query(
      "SELECT e FROM photobooks.pages,jsonb_array_elements(content->'elements') e WHERE id=$1 AND e->>'id'=$2",
      [pageId, peerSticker.id],
    )).rows[0].e).toEqual(peerSticker);
    await cropPeer.reload();
    await cropPeer.getByLabel("Các lớp trên trang").locator(`[data-element-id="${peerSticker.id}"]`)
      .getByRole("button", { name: "Xóa lớp Canvas" }).click();
    await expect.poll(async () => Number((await db.query(
      "SELECT count(*) FROM photobooks.pages,jsonb_array_elements(content->'elements') e WHERE id=$1 AND e->>'id'=$2",
      [pageId, peerSticker.id],
    )).rows[0].count)).toBe(0);
    const getPendingEditorState = async () => {
      const participants = await page
        .getByRole("list", { name: "Người đang chỉnh sửa" })
        .getByRole("listitem")
        .allInnerTexts();
      return {
        connected: participants.filter((text) => !text.includes("Mất kết nối")).length,
        disconnected: participants.filter((text) => text.includes("Mất kết nối")).length,
        hasPendingEditor: participants.some((text) => /có thay đổi chưa lưu/iu.test(text)),
      };
    };
    // Persistence alone does not mean the deleting tab has finished refreshing
    // its Canvas or that the other tab has received the saved presence update.
    await expect(cropPeer.getByLabel("Các lớp trên trang").locator(`[data-element-id="${peerSticker.id}"]`)).toHaveCount(0);
    await expect(cropPeer.locator('[data-collaboration-status="saved"]')).toBeVisible();
    for (const tab of [page, cropPeer]) {
      await expect.poll(() => tab.evaluate(() =>
        window.dispatchEvent(new Event("beforeunload", { cancelable: true })),
      ), { message: "Undo and deletion must leave no local changes awaiting save." }).toBe(true);
      await expect(tab.getByRole("button", { name: "Xuất bản", exact: true })).toBeEnabled();
    }
    await expect.poll(getPendingEditorState, {
      message: "Both live tabs must have acknowledged the saved state before the peer closes.",
    }).toMatchObject({ connected: 2, hasPendingEditor: false });
    const beforeClose = await getPendingEditorState();
    await cropPeer.close();
    await expect.poll(getPendingEditorState, {
      message: "Wait for the disconnect broadcast and ensure the saved peer did not become pending.",
    }).toEqual({ connected: 1, disconnected: beforeClose.disconnected + 1, hasPendingEditor: false });
    await page.reload();
    await page.locator(`[data-element-type="image"][data-element-id="${placedElement!.id}"]`).click();
    let rejectNextCropRefresh = false;
    let cropRefreshRejected = false;
    await page.route(`**/api/photobooks/${bookId}*`, async route => {
      if (rejectNextCropRefresh && route.request().method() === "GET") {

        cropRefreshRejected = true;
        await route.abort("failed");
      } else {
        await route.continue();
      }
    });
    await page.route("**/elements/*/crop", async route => {
      const response = await route.fetch();
      expect(response.status()).toBe(200);
      rejectNextCropRefresh = true;
      await route.fulfill({ response });
    });
    await page.getByLabel("Thu phóng (%)").fill("190");
    await page.getByRole("button", { name: "Lưu khung cắt" }).click();
    await expect.poll(() => cropRefreshRejected).toBe(true);
    await expect.poll(savedCropZoom).toBe("1.9");
    await expect(page.getByText("Chưa tải được trạng thái photobook mới nhất.", { exact: false })).toBeVisible();
    await expect(page.getByRole("button", { name: "Thử lại đúng lệnh lưu" })).toHaveCount(0);
    await page.unroute("**/elements/*/crop");
    await page.unroute(`**/api/photobooks/${bookId}*`);
    await page.getByRole("button", { name: "Thử đồng bộ lại photobook" }).click();
    await expect(page.getByRole("button", { name: "Thử đồng bộ lại photobook" })).toHaveCount(0);
    await page.getByRole("button", { name: "Hoàn tác Canvas" }).click();
    await expect.poll(savedCropZoom).toBe("1.8");
    await page.reload();
    await page.locator(`[data-element-type="image"][data-element-id="${placedElement!.id}"]`).click();
    await expect(page.getByLabel("Thu phóng (%)")).toHaveValue("180");
    await expect(page.locator(`[data-element-type="image"][data-element-id="${placedElement!.id}"] img`)).toHaveCSS("object-fit", "cover");
    croppedMedia = (await db.query("SELECT value FROM photobooks.pages, jsonb_array_elements(content->'elements') AS value WHERE photobooks.pages.id=$1 AND value->>'id'=$2", [pageId, placedElement!.id])).rows[0].value as Record<string, unknown>;
    expect(croppedMedia).toMatchObject({ mediaId, variantId, crop: { zoom: 1.8, x: -0.25, y: 0.4 } });
    expect((await db.query("SELECT id FROM media_library.media WHERE id=$1", [mediaId])).rowCount).toBe(1);
    expect((await db.query("SELECT sha256,byte_size FROM app_internal.binary_objects WHERE id=$1 AND resource_id=$2 AND purpose='original'", [sourceBinaryId, mediaId])).rows[0]).toEqual(sourceBinaryBeforeCrop);
    expect((await db.query("SELECT count(*)::int AS count FROM media_library.media_usage_links WHERE consumer_resource_id=$1 AND placement_id=$2 AND media_id=$3 AND revoked_at IS NULL", [pageId, placedElement!.id, mediaId])).rows[0].count).toBe(mediaUsageBeforeCrop);
    await mobileToolsToggle.click();
    const stickerResponse = page.waitForResponse((response) =>
      response.url().endsWith(`/api/photobooks/${bookId}/pages/${pageId}/stickers`) && response.request().method() === "POST",
    );
    const stickerRefresh = page.waitForResponse((response) => new URL(response.url()).pathname === `/api/photobooks/${bookId}` && response.request().method() === "GET");
    await page.getByRole("button", { name: "Thêm sticker Trái tim" }).click();
    expect((await stickerResponse).status()).toBe(201);
    await stickerRefresh;
    stickerId = (await db.query(
      "SELECT value->>'id' AS id FROM photobooks.pages, jsonb_array_elements(content->'elements') AS value WHERE photobooks.pages.id=$1 AND value->>'type'='sticker' AND value->>'emoji'='❤️' ORDER BY value->>'id' LIMIT 1",
      [pageId],
    )).rows[0].id as string;
    const addedSticker = (await db.query(
      "SELECT value FROM photobooks.pages, jsonb_array_elements(content->'elements') AS value WHERE photobooks.pages.id=$1 AND value->>'id'=$2",
      [pageId, stickerId],
    )).rows[0].value as Record<string, unknown>;
    expect(addedSticker).toMatchObject({
      id: stickerId,
      type: "sticker",
      emoji: "❤️",
      rotation: 0,
      layout: { x: 0.43, y: 0.38, width: 0.14, height: 0.14 },
    });
    await expect(page.locator(`[data-element-type][data-element-id="${stickerId}"]`)).toBeVisible();
    await page.locator(`[data-element-type="sticker"][data-element-id="${stickerId}"]`).click();
    const replaceStickerResponse = page.waitForResponse((response) =>
      response.url().endsWith(`/api/photobooks/${bookId}/pages/${pageId}/stickers`) && response.request().method() === "PATCH",
    );
    const replaceStickerRefresh = page.waitForResponse((response) => new URL(response.url()).pathname === `/api/photobooks/${bookId}` && response.request().method() === "GET");
    await page.getByRole("button", { name: "Thay sticker đang chọn bằng Lấp lánh" }).click();
    expect((await replaceStickerResponse).status()).toBe(200);
    await replaceStickerRefresh;
    const replacedSticker = (await db.query(
      "SELECT value FROM photobooks.pages, jsonb_array_elements(content->'elements') AS value WHERE photobooks.pages.id=$1 AND value->>'id'=$2",
      [pageId, stickerId],
    )).rows[0].value as Record<string, unknown>;
    expect(replacedSticker).toMatchObject({ ...addedSticker, emoji: "✨" });
    await page.locator(`[data-element-type="sticker"][data-element-id="${stickerId}"]`).click();
    const restoreStickerResponse = page.waitForResponse((response) =>
      response.url().endsWith(`/api/photobooks/${bookId}/pages/${pageId}/stickers`) && response.request().method() === "PATCH",
    );
    const restoreStickerRefresh = page.waitForResponse((response) => new URL(response.url()).pathname === `/api/photobooks/${bookId}` && response.request().method() === "GET");
    await page.getByRole("button", { name: "Thay sticker đang chọn bằng Trái tim" }).click();
    expect((await restoreStickerResponse).status()).toBe(200);
    await restoreStickerRefresh;
    const rectangleResponse = page.waitForResponse((response) => response.url().endsWith(`/api/photobooks/${bookId}/pages/${pageId}/shapes`) && response.request().method() === "POST");
    const rectangleRefresh = page.waitForResponse((response) => new URL(response.url()).pathname === `/api/photobooks/${bookId}` && response.request().method() === "GET");
    await page.getByRole("button", { name: "Thêm hình chữ nhật" }).click();
    expect((await rectangleResponse).status()).toBe(201);
    await rectangleRefresh;
    rectangleId = (await db.query("SELECT value->>'id' AS id FROM photobooks.pages, jsonb_array_elements(content->'elements') AS value WHERE photobooks.pages.id=$1 AND value->>'type'='shape' AND value->>'shape'='rectangle'", [pageId])).rows[0].id as string;
    const selectedRectangle = page.locator(`[data-element-type="shape"][data-element-id="${rectangleId}"]`);
    await expect(selectedRectangle).toBeVisible();
    await page.getByLabel("Màu nền hình mới").fill("#cc3344");
    await page.getByLabel("Màu viền hình mới").fill("#112233");
    await page.getByLabel("Độ dày viền hình mới").fill("4");
    await page.getByLabel("Độ mờ hình mới").fill("70");
    const ellipseResponse = page.waitForResponse((response) => response.url().endsWith(`/api/photobooks/${bookId}/pages/${pageId}/shapes`) && response.request().method() === "POST");
    const ellipseRefresh = page.waitForResponse((response) => new URL(response.url()).pathname === `/api/photobooks/${bookId}` && response.request().method() === "GET");
    await page.getByRole("button", { name: "Thêm hình elip" }).click();
    expect((await ellipseResponse).status()).toBe(201);
    await ellipseRefresh;
    ellipseId = (await db.query("SELECT value->>'id' AS id FROM photobooks.pages, jsonb_array_elements(content->'elements') AS value WHERE photobooks.pages.id=$1 AND value->>'type'='shape' AND value->>'shape'='ellipse'", [pageId])).rows[0].id as string;
    await page.getByRole("button", { name: "Đóng", exact: true }).click();
    const rectangleLayer = page.getByLabel("Các lớp trên trang").locator(`[data-element-id="${rectangleId}"]`);
    await rectangleLayer.getByRole("button", { name: /Hình · chữ nhật/ }).click();
    await page.getByLabel("Màu nền hình đã chọn").fill("#cc3344");
    await page.getByLabel("Màu viền hình đã chọn").fill("#112233");
    await page.getByLabel("Độ dày viền hình đã chọn").fill("4");
    await page.getByLabel("Độ mờ hình đã chọn").fill("70");
    const shapeStyleResponse = page.waitForResponse((response) => response.url().endsWith(`/api/photobooks/${bookId}/pages/${pageId}/elements/${rectangleId}/style`) && response.request().method() === "PATCH");
    const shapeStyleRefresh = page.waitForResponse((response) => new URL(response.url()).pathname === `/api/photobooks/${bookId}` && response.request().method() === "GET");
    await page.getByRole("button", { name: "Lưu kiểu hình" }).click();
    expect((await shapeStyleResponse).status()).toBe(200);
    await shapeStyleRefresh;
    // A preflight GET can satisfy the waiter; reload only after lease release finishes.
    await expect(page.getByLabel("Màu nền hình đã chọn")).toBeEnabled();
    expect((await db.query("SELECT value FROM photobooks.pages, jsonb_array_elements(content->'elements') AS value WHERE photobooks.pages.id=$1 AND value->>'id'=$2", [pageId, rectangleId])).rows[0].value).toMatchObject({ fillColor: "#CC3344", borderColor: "#112233", borderWidth: 4, opacity: 0.7 });
    await page.reload();
    await expect(page.locator(`[data-element-type="shape"][data-element-id="${rectangleId}"] span`)).toHaveCSS("background-color", "rgb(204, 51, 68)");
    const rectangleLayerAfterReload = page.getByLabel("Các lớp trên trang").locator(`[data-element-id="${rectangleId}"]`);
    await rectangleLayerAfterReload.getByRole("button", { name: /Hình · chữ nhật/ }).click();
    await page.getByLabel("X (%)").fill("40");
    const shapeLayoutResponse = page.waitForResponse((response) => response.url().endsWith(`/api/photobooks/${bookId}/pages/${pageId}/elements/${rectangleId}/layout`) && response.request().method() === "PATCH");
    const shapeLayoutRefresh = page.waitForResponse((response) => new URL(response.url()).pathname === `/api/photobooks/${bookId}` && response.request().method() === "GET");
    await page.getByRole("button", { name: "Lưu bố cục" }).click();
    expect((await shapeLayoutResponse).status()).toBe(200);
    await shapeLayoutRefresh;
    await page.getByLabel("Góc xoay (°)").fill("15");
    const shapeTransformResponse = page.waitForResponse((response) => response.url().endsWith(`/api/photobooks/${bookId}/pages/${pageId}/elements/${rectangleId}/transform`) && response.request().method() === "PATCH");
    const shapeTransformRefresh = page.waitForResponse((response) => new URL(response.url()).pathname === `/api/photobooks/${bookId}` && response.request().method() === "GET");
    await page.getByRole("button", { name: "Lưu xoay" }).click();
    expect((await shapeTransformResponse).status()).toBe(200);
    await shapeTransformRefresh;
    expect((await db.query("SELECT value FROM photobooks.pages, jsonb_array_elements(content->'elements') AS value WHERE photobooks.pages.id=$1 AND value->>'id'=$2", [pageId, rectangleId])).rows[0].value).toMatchObject({ rotation: 15, layout: { x: 0.4, y: 0.34, width: 0.36, height: 0.24 } });
    await page.reload();
    await page.getByLabel("Các lớp trên trang").locator(`[data-element-id="${rectangleId}"]`).getByRole("button", { name: /Hình · chữ nhật/ }).click();
    const shapeLayerResponse = page.waitForResponse((response) => response.url().endsWith(`/api/photobooks/${bookId}/pages/${pageId}/elements/${rectangleId}/transform`) && response.request().method() === "PATCH");
    const shapeLayerRefresh = page.waitForResponse((response) => new URL(response.url()).pathname === `/api/photobooks/${bookId}` && response.request().method() === "GET");
    await page.getByRole("button", { name: "Đưa lên đầu lớp" }).click();
    expect((await shapeLayerResponse).status()).toBe(200);
    await shapeLayerRefresh;
    expect((await db.query("SELECT count(*)::int AS count FROM media_library.media_usage_links WHERE consumer_resource_id=$1 AND placement_id=$2 AND media_id=$3 AND revoked_at IS NULL", [pageId, placedElement!.id, mediaId])).rows[0].count).toBe(1);
    await mobileToolsToggle.click();
    await page.getByLabel("Nội dung văn bản mới").fill("Ngày đầu tiên cùng nhau");
    const textElementResponse = page.waitForResponse((response) =>
      response.url().endsWith(`/api/photobooks/${bookId}/pages/${pageId}/text-elements`) && response.request().method() === "POST" && response.status() === 201,
    );
    const textElementRefresh = page.waitForResponse((response) => new URL(response.url()).pathname === `/api/photobooks/${bookId}` && response.request().method() === "GET");
    await page.getByRole("button", { name: "Thêm văn bản" }).click();
    expect((await textElementResponse).status()).toBe(201);
    await textElementRefresh;
    textElementId = (await db.query(
      "SELECT value->>'id' AS id FROM photobooks.pages, jsonb_array_elements(content->'elements') AS value WHERE photobooks.pages.id=$1 AND value->>'type'='text' AND value->>'text'='Ngày đầu tiên cùng nhau'",
      [pageId],
    )).rows[0].id as string;
    await expect(page.locator(`[data-element-type][data-element-id="${textElementId}"]`)).toBeVisible();
    await page.getByRole("button", { name: "Đóng", exact: true }).click();
    const originalTextElement = (await db.query("SELECT value FROM photobooks.pages, jsonb_array_elements(content->'elements') AS value WHERE photobooks.pages.id=$1 AND value->>'id'=$2", [pageId, textElementId])).rows[0].value;
    expect(originalTextElement).toMatchObject({
      id: textElementId,
      type: "text",
      text: "Ngày đầu tiên cùng nhau",
      rotation: 0,
      layout: { x: 0.12, y: 0.18, width: 0.76, height: 0.2 },
    });
    const textInput = page.getByLabel("Nội dung lớp văn bản");
    await expect(textInput).toBeEditable();
    const editTextRefresh = page.waitForResponse((response) => new URL(response.url()).pathname === `/api/photobooks/${bookId}` && response.request().method() === "GET");
    await textInput.fill("Ngày đầu tiên cùng nhau ở Đà Lạt");
    await expect(page.locator('[data-canvas-text-status="saved"]')).toBeVisible();
    await editTextRefresh;
    const editedTextElement = (await db.query("SELECT value FROM photobooks.pages, jsonb_array_elements(content->'elements') AS value WHERE photobooks.pages.id=$1 AND value->>'id'=$2", [pageId, textElementId])).rows[0].value;
    expect(editedTextElement).toMatchObject({ ...originalTextElement, text: "Ngày đầu tiên cùng nhau ở Đà Lạt" });
    const textLayer = page.getByLabel("Các lớp trên trang").locator(`[data-element-id="${textElementId}"]`);
    await textLayer.getByRole("button", { name: "Ngày đầu tiên cùng nhau ở Đà Lạt" }).click();
    await page.getByLabel("Phông chữ").selectOption("Georgia");
    await page.getByLabel("Cỡ chữ (px)").fill("26");
    await page.getByLabel("Màu chữ").fill("#336699");
    await page.getByLabel("Căn lề").selectOption("center");
    const typographyResponse = page.waitForResponse((response) =>
      response.url().endsWith(`/api/photobooks/${bookId}/pages/${pageId}/elements/${textElementId}/typography`) && response.request().method() === "PATCH",
    );
    const typographyRefresh = page.waitForResponse((response) => new URL(response.url()).pathname === `/api/photobooks/${bookId}` && response.request().method() === "GET");
    await page.getByRole("button", { name: "Lưu kiểu chữ" }).click();
    expect((await typographyResponse).status()).toBe(200);
    await typographyRefresh;
    await expect(page.getByLabel("Màu chữ")).toBeEnabled();
    await expect(page.getByLabel("Màu chữ")).toHaveValue("#336699");
    await expect(page.getByLabel("Phông chữ")).toHaveValue("Georgia");
    await expect(page.getByLabel("Cỡ chữ (px)")).toHaveValue("26");
    await expect(page.getByLabel("Căn lề")).toHaveValue("center");
    const styledElement = (await db.query("SELECT value FROM photobooks.pages, jsonb_array_elements(content->'elements') AS value WHERE photobooks.pages.id=$1 AND value->>'id'=$2", [pageId, textElementId])).rows[0].value;
    expect(styledElement).toMatchObject({ ...editedTextElement, typography: { fontFamily: "Georgia", fontSize: 26, color: "#336699", textAlign: "center" } });
    await mobileToolsToggle.click();
    // This scenario has already exercised two editors, leases, Undo and retries.
    // Run the background sequence in its own synthetic request window.
    await beginFreshPhotobookEditBudgetWindow();
    const backgroundInput = page.getByLabel("Chọn màu nền trang");
    await backgroundInput.fill("#e6f0ff");
    const backgroundResponse = page.waitForResponse((response) => response.url().endsWith(`/api/photobooks/${bookId}/pages/${pageId}/background`) && response.request().method() === "PATCH");
    const backgroundRefresh = page.waitForResponse((response) => new URL(response.url()).pathname === `/api/photobooks/${bookId}` && response.request().method() === "GET");
    await page.getByRole("button", { name: "Lưu nền trang" }).click();
    expect((await backgroundResponse).status()).toBe(200);
    await backgroundRefresh;
    expect((await db.query("SELECT content->'background' AS background FROM photobooks.pages WHERE id=$1", [pageId])).rows[0].background).toEqual({ type: "background", color: "#E6F0FF" });
    const resetBackgroundResponse = page.waitForResponse((response) => response.url().endsWith(`/api/photobooks/${bookId}/pages/${pageId}/background`) && response.request().method() === "PATCH");
    const resetBackgroundRefresh = page.waitForResponse((response) => new URL(response.url()).pathname === `/api/photobooks/${bookId}` && response.request().method() === "GET");
    await page.getByRole("button", { name: "Xóa nền tùy chỉnh" }).click();
    expect((await resetBackgroundResponse).status()).toBe(200);
    await resetBackgroundRefresh;
    expect((await db.query("SELECT content ? 'background' AS has_background FROM photobooks.pages WHERE id=$1", [pageId])).rows[0].has_background).toBe(false);
    await page.getByRole("button", { name: "Nền chấm" }).click();
    const patternBackgroundResponse = page.waitForResponse((response) => response.url().endsWith(`/api/photobooks/${bookId}/pages/${pageId}/background`) && response.request().method() === "PATCH");
    const patternBackgroundRefresh = page.waitForResponse((response) => new URL(response.url()).pathname === `/api/photobooks/${bookId}` && response.request().method() === "GET");
    await page.getByRole("button", { name: "Lưu nền trang" }).click();
    expect((await patternBackgroundResponse).status()).toBe(200);
    await patternBackgroundRefresh;
    expect((await db.query("SELECT content->'background' AS background FROM photobooks.pages WHERE id=$1", [pageId])).rows[0].background).toMatchObject({ type: "pattern", pattern: "dots" });
    await page.locator(`[data-element-type="image"][data-element-id="${placedElement!.id}"]`).click();
    await page.getByRole("button", { name: "Dùng ảnh đang chọn làm nền" }).click();
    const imageBackgroundResponse = page.waitForResponse((response) => response.url().endsWith(`/api/photobooks/${bookId}/pages/${pageId}/background`) && response.request().method() === "PATCH");
    const imageBackgroundRefresh = page.waitForResponse((response) => new URL(response.url()).pathname === `/api/photobooks/${bookId}` && response.request().method() === "GET");
    await page.getByRole("button", { name: "Lưu nền trang" }).click();
    expect((await imageBackgroundResponse).status()).toBe(200);
    await imageBackgroundRefresh;
    expect((await db.query("SELECT content->'background' AS background FROM photobooks.pages WHERE id=$1", [pageId])).rows[0].background).toEqual({ type: "image", mediaId });
    await expect(page.getByLabel("Canvas bố cục trang")).toHaveCSS("background-image", new RegExp(`/api/media/preview/${mediaId}`));
    await expect(page.locator("[data-pdf-page]").first().locator("[data-pdf-canvas]")).toHaveCSS("background-image", new RegExp(`/api/media/preview/${mediaId}`));
    const finalResetResponse = page.waitForResponse((response) => response.url().endsWith(`/api/photobooks/${bookId}/pages/${pageId}/background`) && response.request().method() === "PATCH");
    const finalResetRefresh = page.waitForResponse((response) => new URL(response.url()).pathname === `/api/photobooks/${bookId}` && response.request().method() === "GET");
    await page.getByRole("button", { name: "Xóa nền tùy chỉnh" }).click();
    expect((await finalResetResponse).status()).toBe(200);
    await finalResetRefresh;
    await backgroundInput.fill("#e6f0ff");
    const finalBackgroundResponse = page.waitForResponse((response) => response.url().endsWith(`/api/photobooks/${bookId}/pages/${pageId}/background`) && response.request().method() === "PATCH");
    const finalBackgroundRefresh = page.waitForResponse((response) => new URL(response.url()).pathname === `/api/photobooks/${bookId}` && response.request().method() === "GET");
    await page.getByRole("button", { name: "Lưu nền trang" }).click();
    expect((await finalBackgroundResponse).status()).toBe(200);
    await finalBackgroundRefresh;
    await page.setViewportSize({ width: 390, height: 844 });
    await page.getByRole("button", { name: "Đóng", exact: true }).click();
    await beginFreshPhotobookEditBudgetWindow();
    for (const elementId of [textElementId, stickerId, rectangleId]) {
      const before = (await db.query(
        "SELECT value FROM photobooks.pages, jsonb_array_elements(content->'elements') AS value WHERE photobooks.pages.id=$1 AND value->>'id'=$2",
        [pageId, elementId],
      )).rows[0].value;
      const row = page.getByLabel("Các lớp trên trang").locator(`[data-element-id="${elementId}"]`);
      await row.locator("button[aria-pressed]").click();
      let deleteResponse = page.waitForResponse((response) => response.url().endsWith(`/api/photobooks/${bookId}/pages/${pageId}/elements/${elementId}`) && response.request().method() === "DELETE");
      let deleteRefresh = page.waitForResponse((response) => new URL(response.url()).pathname === `/api/photobooks/${bookId}` && response.request().method() === "GET");
      await row.getByRole("button", { name: "Xóa lớp Canvas" }).click();
      let deleteStatus = (await deleteResponse).status();
      if (deleteStatus === 409) {
        await deleteRefresh;
        expect((await db.query("SELECT count(*)::int AS count FROM photobooks.pages, jsonb_array_elements(content->'elements') AS value WHERE photobooks.pages.id=$1 AND value->>'id'=$2", [pageId, elementId])).rows[0].count).toBe(1);
        deleteResponse = page.waitForResponse((response) => response.url().endsWith(`/api/photobooks/${bookId}/pages/${pageId}/elements/${elementId}`) && response.request().method() === "DELETE");
        deleteRefresh = page.waitForResponse((response) => new URL(response.url()).pathname === `/api/photobooks/${bookId}` && response.request().method() === "GET");
        await row.getByRole("button", { name: "Xóa lớp Canvas" }).click();
        deleteStatus = (await deleteResponse).status();
      }
      if (deleteStatus !== 200) {
        const requested = (await deleteResponse).request().postDataJSON().expectedVersion;
        const current = (await db.query("SELECT version FROM photobooks.pages WHERE id=$1", [pageId])).rows[0].version;
        throw new Error(`Canvas delete returned ${deleteStatus}, requested version ${requested}, current version ${current}`);
      }
      await deleteRefresh;
      await expect(row).toHaveCount(0);
      expect((await db.query("SELECT count(*)::int AS count FROM photobooks.pages, jsonb_array_elements(content->'elements') AS value WHERE photobooks.pages.id=$1 AND value->>'id'=$2", [pageId, elementId])).rows[0].count).toBe(0);
      const undoResponse = page.waitForResponse((response) => response.url().endsWith(`/api/photobooks/${bookId}/pages/${pageId}/elements/restore`) && response.request().method() === "POST");
      await page.getByRole("button", { name: "Hoàn tác Canvas" }).click();
      expect((await undoResponse).status()).toBe(200);
      await expect(row).toBeVisible();
      expect((await db.query("SELECT value FROM photobooks.pages, jsonb_array_elements(content->'elements') AS value WHERE photobooks.pages.id=$1 AND value->>'id'=$2", [pageId, elementId])).rows[0].value).toEqual(before);
      const redoResponse = page.waitForResponse((response) => response.url().endsWith(`/api/photobooks/${bookId}/pages/${pageId}/elements/${elementId}`) && response.request().method() === "DELETE");
      await page.getByRole("button", { name: "Làm lại Canvas" }).click();
      expect((await redoResponse).status()).toBe(200);
      await expect(row).toHaveCount(0);
      expect((await db.query("SELECT count(*)::int AS count FROM photobooks.pages, jsonb_array_elements(content->'elements') AS value WHERE photobooks.pages.id=$1 AND value->>'id'=$2", [pageId, elementId])).rows[0].count).toBe(0);
      const finalUndo = page.waitForResponse((response) => response.url().endsWith(`/api/photobooks/${bookId}/pages/${pageId}/elements/restore`) && response.request().method() === "POST");
      await page.getByRole("button", { name: "Hoàn tác Canvas" }).click();
      expect((await finalUndo).status()).toBe(200);
      await expect(row).toBeVisible();
      expect((await db.query("SELECT value FROM photobooks.pages, jsonb_array_elements(content->'elements') AS value WHERE photobooks.pages.id=$1 AND value->>'id'=$2", [pageId, elementId])).rows[0].value).toEqual(before);
    }
    await page.setViewportSize({ width: 1280, height: 900 });
    await page.reload();
    await expect(page.getByText("Ngày đầu tiên cùng nhau ở Đà Lạt", { exact: true }).first()).toBeVisible();
    const canvasText = page.locator(`[data-element-type="text"][data-element-id="${textElementId}"] span`);
    await expect(canvasText).toHaveCSS("font-size", "26px");
    await expect(canvasText).toHaveCSS("color", "rgb(51, 102, 153)");
    await expect(canvasText).toHaveCSS("text-align", "center");
    await expect(page.locator("[aria-label='Canvas bố cục trang']")).toHaveCSS("background-color", "rgb(230, 240, 255)");
    await page.setViewportSize({ width: 1280, height: 900 });
    await beginFreshPhotobookEditBudgetWindow();
    const blankPageRefresh = page.waitForResponse((response) => new URL(response.url()).pathname === `/api/photobooks/${bookId}` && response.request().method() === "GET");
    const blankPageResponse = page.waitForResponse((response) =>
      response.url().endsWith(`/api/photobooks/${bookId}/pages`) && response.request().method() === "POST",
    );
    await page.getByRole("button", { name: "Thêm trang trống" }).click();
    const blankPageResult = await blankPageResponse;
    expect(blankPageResult.status()).toBe(201);
    await blankPageRefresh;
    const blankPageId = (await db.query("SELECT id FROM photobooks.pages WHERE book_id=$1 AND page_order=2", [bookId])).rows[0].id as string;
    await page.locator(`[data-element-type="text"][data-element-id="${textElementId}"]`).click();
    await page.getByLabel("X (%)").fill("21");
    await page.getByRole("button", { name: "Mở trang 2 trong trình sửa" }).click();
    await expect(page.getByRole("heading", { name: "Page 1", exact: true })).toBeVisible();
    await expect(page.getByLabel("X (%)")).toHaveValue("21");
    await expect(page.getByText("Có chỉnh sửa Canvas chưa lưu. Hãy lưu hoặc hoàn tác trước khi chuyển trang.", { exact: true })).toBeVisible();
    const draftLayoutResponse = page.waitForResponse((response) =>
      response.url().endsWith(`/api/photobooks/${bookId}/pages/${pageId}/elements/${textElementId}/layout`) && response.request().method() === "PATCH",
    );
    const draftLayoutRefresh = page.waitForResponse((response) =>
      new URL(response.url()).pathname === `/api/photobooks/${bookId}` && response.request().method() === "GET",
    );
    await page.getByRole("button", { name: "Lưu bố cục" }).click();
    expect((await draftLayoutResponse).status()).toBe(200);
    await draftLayoutRefresh;
    expect(Number((await db.query("SELECT count(*)::int AS count FROM photobooks.photobook_element_edit_leases WHERE element_id=$1 AND expires_at>clock_timestamp()", [textElementId])).rows[0].count)).toBe(0);
    await page.reload();
    await page.locator(`[data-element-type="text"][data-element-id="${textElementId}"]`).click();
    await page.getByLabel("X (%)").fill("22");
    await page.setViewportSize({ width: 390, height: 844 });
    await page.getByRole("button", { name: "Mở trang 2 trong trình sửa" }).click();
    await expect(page.getByRole("heading", { name: "Page 1", exact: true })).toBeVisible();
    await expect(page.getByText("Có chỉnh sửa Canvas chưa lưu. Hãy lưu hoặc hoàn tác trước khi chuyển trang.", { exact: true })).toBeVisible();
    await page.setViewportSize({ width: 1280, height: 900 });
    await expect(page.getByLabel("X (%)")).toHaveValue("22");
    const mobileDraftResponse = page.waitForResponse((response) =>
      response.url().endsWith(`/api/photobooks/${bookId}/pages/${pageId}/elements/${textElementId}/layout`) && response.request().method() === "PATCH",
    );
    const mobileDraftRefresh = page.waitForResponse((response) =>
      new URL(response.url()).pathname === `/api/photobooks/${bookId}` && response.request().method() === "GET",
    );
    await page.getByRole("button", { name: "Lưu bố cục" }).click();
    expect((await mobileDraftResponse).status()).toBe(200);
    await mobileDraftRefresh;
    await expect(page.getByRole("button", { name: "Lưu bố cục", exact: true })).toBeEnabled();
    await expect(page.locator('[data-collaboration-status="saved"]')).toBeVisible();
    await page.getByRole("button", { name: "Mở trang 2 trong trình sửa" }).click();
    await expect(page.getByRole("region", { name: "Simple Editor" }).getByLabel("Tên trang")).toHaveValue("Page mới");
    await expect(page.getByRole("heading", { name: "Quản lý trang" }).locator("xpath=../..").getByText("Trang 2: Page mới", { exact: true })).toBeVisible();
    await page.setViewportSize({ width: 390, height: 844 });
    await page.getByRole("button", { name: "Mở trang 2 trong trình sửa" }).click();
    await expect(page.getByRole("region", { name: "Simple Editor" }).getByLabel("Tên trang")).toHaveValue("Page mới");
    const selectedEditor = page.getByRole("region", { name: "Simple Editor" });
    await expect(selectedEditor).toHaveCount(1);
    await expect(selectedEditor.getByLabel("Tên trang")).toHaveValue("Page mới");
    const activeEditors = selectedEditor.getByRole("list", { name: "Người đang chỉnh sửa" });
    await expect(activeEditors).toContainText("Page mới");
    await expect(activeEditors).not.toContainText(blankPageId.slice(0, 8));
    await expect(page.getByRole("button", { name: "Mở trang 2 trong trình sửa" })).toHaveAttribute("aria-pressed", "true");
    await expect(page.locator('[data-collaboration-status="saved"]')).toBeVisible();
    await selectedEditor.getByLabel("Nội dung chữ").fill("Nội dung của trang thứ hai");
    await expect.poll(async () => {
      const elements = (await db.query("SELECT content->'elements' AS elements FROM photobooks.pages WHERE id=$1", [blankPageId])).rows[0].elements as Array<{ type: string; text?: string }>;
      return elements.some((element) => element.type === "text" && element.text === "Nội dung của trang thứ hai");
    }).toBe(true);
    await page.setViewportSize({ width: 1280, height: 900 });
    await page.getByRole("button", { name: "Mở trang 1 trong trình sửa" }).click();
    await expect(page.getByRole("region", { name: "Simple Editor" }).getByLabel("Tên trang")).toHaveValue("Page 1");
    const duplicateResponse = page.waitForResponse((response) =>
      response.url().endsWith(`/api/photobooks/${bookId}/pages`) && response.request().method() === "POST",
    );
    await page.getByRole("button", { name: "Sao chép trang 1" }).click();
    const duplicateResult = await duplicateResponse;
    expect(duplicateResult.status()).toBe(201);
    const duplicatePageId = (await db.query("SELECT id FROM photobooks.pages WHERE book_id=$1 AND page_order=3", [bookId])).rows[0].id as string;
    await expect(page.getByRole("heading", { name: "Quản lý trang" }).locator("xpath=../..").getByText("Trang 3: Page 1", { exact: true })).toBeVisible();
    expect(new Set([pageId, blankPageId, duplicatePageId]).size).toBe(3);
    const duplicateElements = await db.query("SELECT content->'elements'->0->>'id' AS element_id,access_mode FROM photobooks.pages WHERE id=$1", [duplicatePageId]);
    expect(duplicateElements.rows[0]).toEqual({ element_id: expect.not.stringMatching(new RegExp(`^${legacyElementId}$`)), access_mode: "inherited" });
    expect((await db.query("SELECT count(*)::int AS count FROM account_platform.resource_grants WHERE resource_id=$1 AND revoked_at IS NULL", [duplicatePageId])).rows[0].count).toBe(0);
    page.once("dialog", (dialog) => dialog.accept());
    const deletePageResponse = page.waitForResponse((response) =>
      response.url().endsWith(`/api/photobooks/${bookId}/pages/${duplicatePageId}`) && response.request().method() === "DELETE",
    );
    await page.getByRole("button", { name: "Đưa trang 3 vào khu vực khôi phục" }).click();
    expect((await deletePageResponse).status()).toBe(200);
    await expect(page.getByRole("heading", { name: "Trang có thể khôi phục" })).toBeVisible();
    await expect(page.getByRole("button", { name: "Khôi phục Page 1" })).toBeVisible();
    expect((await db.query("SELECT deleted_at IS NOT NULL AS deleted FROM account_platform.resources WHERE id=$1", [duplicatePageId])).rows[0].deleted).toBe(true);
    expect((await db.query("SELECT count(*)::int AS count FROM photobooks.pages WHERE id=$1", [duplicatePageId])).rows[0].count).toBe(1);
    page.once("dialog", (dialog) => dialog.accept());
    const restorePageResponse = page.waitForResponse((response) =>
      response.url().endsWith(`/api/photobooks/${bookId}/pages/${duplicatePageId}/restore`) && response.request().method() === "POST",
    );
    await page.getByRole("button", { name: "Khôi phục Page 1" }).click();
    expect((await restorePageResponse).status()).toBe(200);
    await expect(page.getByRole("button", { name: "Khôi phục Page 1" })).toHaveCount(0);
    expect((await db.query("SELECT id FROM photobooks.pages WHERE id=$1", [duplicatePageId])).rows[0].id).toBe(duplicatePageId);
    expect((await db.query("SELECT deleted_at IS NULL AS active FROM account_platform.resources WHERE id=$1", [duplicatePageId])).rows[0].active).toBe(true);
    const pagesBeforeReorder = await db.query(
      "SELECT id,title,content,access_mode FROM photobooks.pages WHERE book_id=$1 ORDER BY page_order",
      [bookId],
    );
    const moveDownResponse = page.waitForResponse((response) =>
      response.url().endsWith(`/api/photobooks/${bookId}/pages/reorder`) && response.request().method() === "POST",
    );
    await page.getByRole("button", { name: "Di chuyển trang 1 xuống" }).click();
    expect((await moveDownResponse).status()).toBe(200);
    expect((await db.query("SELECT id FROM photobooks.pages WHERE book_id=$1 ORDER BY page_order", [bookId])).rows.map((row) => row.id)).toEqual([blankPageId, pageId, duplicatePageId]);
    await expect(page.getByRole("status").getByText("Đã cập nhật thứ tự trang.")).toBeVisible();
    await expect(page.getByRole("button", { name: "Di chuyển trang 2 lên" })).toBeEnabled();
    const moveUpResponse = page.waitForResponse((response) =>
      response.url().endsWith(`/api/photobooks/${bookId}/pages/reorder`) && response.request().method() === "POST",
    );
    await page.getByRole("button", { name: "Di chuyển trang 2 lên" }).click();
    expect((await moveUpResponse).status()).toBe(200);
    expect((await db.query("SELECT id FROM photobooks.pages WHERE book_id=$1 ORDER BY page_order", [bookId])).rows.map((row) => row.id)).toEqual([pageId, blankPageId, duplicatePageId]);
    const pageManager = page.getByRole("heading", { name: "Quản lý trang" }).locator("xpath=../..");
    await expect(pageManager.getByRole("listitem").nth(0)).toContainText("Trang 1: Page 1");
    await expect(pageManager.getByRole("listitem").nth(1)).toContainText("Trang 2: Page mới");
    const pagesAfterReorder = await db.query(
      "SELECT id,title,content,access_mode FROM photobooks.pages WHERE book_id=$1 ORDER BY id",
      [bookId],
    );
    expect(pagesAfterReorder.rows).toEqual(pagesBeforeReorder.rows.toSorted((left, right) => left.id.localeCompare(right.id)));
    await page.route(`**/api/photobooks/${bookId}/pages/${pageId}/access`, (route) =>
      route.fulfill({ status: 409, contentType: "application/json", body: JSON.stringify({ error: "conflict" }) }),
    );
    page.once("dialog", (dialog) => dialog.accept());
    const staleAccessResponse = page.waitForResponse((response) =>
      response.url().endsWith(`/api/photobooks/${bookId}/pages/${pageId}/access`) && response.request().method() === "PATCH",
    );
    await page.getByRole("button", { name: "Đặt riêng tư cho trang 1" }).click();
    expect((await staleAccessResponse).status()).toBe(409);
    await expect(page.getByRole("status").getByText("Trang đã thay đổi ở nơi khác. Tải lại để cập nhật trạng thái.")).toBeVisible();
    await expect(page.getByRole("heading", { name: "Quyền riêng tư từng trang" }).locator("xpath=../..").getByRole("listitem").filter({ hasText: "Trang 1: Page 1" }).getByText("Kế thừa quyền photobook", { exact: true })).toBeVisible();
    await page.unroute(`**/api/photobooks/${bookId}/pages/${pageId}/access`);
    await page.route(`**/api/photobooks/${bookId}/pages/${pageId}/access`, (route) =>
      route.fulfill({ status: 403, contentType: "application/json", body: JSON.stringify({ error: "forbidden" }) }),
    );
    page.once("dialog", (dialog) => dialog.accept());
    await page.getByRole("button", { name: "Đặt riêng tư cho trang 1" }).click();
    await expect(page.getByRole("status").getByText("Tài khoản này không có quyền thay đổi quyền của trang.")).toBeVisible();
    await expect(page.getByRole("heading", { name: "Quyền riêng tư từng trang" }).locator("xpath=../..").getByRole("listitem").filter({ hasText: "Trang 1: Page 1" }).getByText("Kế thừa quyền photobook", { exact: true })).toBeVisible();
    await page.unroute(`**/api/photobooks/${bookId}/pages/${pageId}/access`);
    await page.route(`**/api/photobooks/${bookId}/pages/${pageId}/access`, (route) => route.abort());
    page.once("dialog", (dialog) => dialog.accept());
    await page.getByRole("button", { name: "Đặt riêng tư cho trang 1" }).click();
    await expect(page.getByRole("status").getByText("Kết nối bị gián đoạn. Tải lại trạng thái trước khi thử lại.")).toBeVisible();
    await expect(page.getByRole("heading", { name: "Quyền riêng tư từng trang" }).locator("xpath=../..").getByRole("listitem").filter({ hasText: "Trang 1: Page 1" }).getByText("Kế thừa quyền photobook", { exact: true })).toBeVisible();
    await page.unroute(`**/api/photobooks/${bookId}/pages/${pageId}/access`);
    page.once("dialog", (dialog) => dialog.accept());
    const privatePageResponse = page.waitForResponse((response) =>
      response.url().endsWith(`/api/photobooks/${bookId}/pages/${pageId}/access`) && response.request().method() === "PATCH",
    );
    await page.getByRole("button", { name: "Đặt riêng tư cho trang 1" }).click();
    expect((await privatePageResponse).status()).toBe(200);
    await expect(page.getByRole("heading", { name: "Quyền riêng tư từng trang" }).locator("xpath=../..").getByText("Riêng tư", { exact: true })).toBeVisible();
    const editorBookGrant = randomUUID();
    const privateMediaElementId = randomUUID();
    await db.query(
      `UPDATE photobooks.pages SET content=jsonb_set(content,'{elements}',content->'elements'||jsonb_build_array(
        jsonb_build_object('id',$2::text,'type','image','mediaId',$3::text,'variantId',$4::text)
      )),version=version+1 WHERE id=$1`,
      [blankPageId, privateMediaElementId, mediaId, variantId],
    );
    await db.query(
      "INSERT INTO account_platform.resource_grants(id,resource_id,granted_by,grantee_id,space_id,role) VALUES ($1,$2,$3,$4,$5,'editor')",
      [editorBookGrant, bookId, owner, other, spaceId],
    );
    await context.addCookies([{ name: "ourspace_session", value: `${otherSession}:${otherToken}`, url: "http://127.0.0.1:3103", httpOnly: true, sameSite: "Lax" }]);
    await page.reload();
    await expect(page.getByRole("heading", { name: "Quản lý trang" })).toBeVisible();
    await expect(page.getByRole("heading", { name: "Quyền riêng tư từng trang" })).toHaveCount(0);
    await expect(page.getByRole("heading", { name: "Page 1", exact: true })).toHaveCount(0);
    const editorPdfPages = page.locator("[data-pdf-page]");
    await expect(editorPdfPages).toHaveCount(2);
    await expect(editorPdfPages.nth(0)).toHaveAttribute("aria-label", "Trang 1: Page mới");
    await expect(editorPdfPages.nth(1)).toHaveAttribute("aria-label", "Trang 2: Page 1");
    await page.getByRole("button", { name: "Kiểm tra và chuẩn bị PDF" }).click();
    await expect(page.getByRole("alert").getByText(/Không tải được .* ảnh/)).toHaveCount(0);
    await expect(page.locator('[data-export-status="ready"]').first()).toBeVisible();
    await expect(page.getByRole("button", { name: "In / lưu PDF" })).toBeEnabled();
    await expect(page.getByRole("button", { name: "Sao chép trang 1" })).toHaveCount(0);
    await expect(page.getByRole("button", { name: "Sao chép trang 2" })).toBeVisible();
    console.info("[photobook-e2e] checkpoint: editor permission filtering completed");
    await db.query("UPDATE account_platform.resource_grants SET revoked_at=clock_timestamp() WHERE id=$1", [editorBookGrant]);
    await context.addCookies([{ name: "ourspace_session", value: `${session}:${token}`, url: "http://127.0.0.1:3103", httpOnly: true, sameSite: "Lax" }]);
    await page.reload();
    page.once("dialog", (dialog) => dialog.accept());
    await beginFreshPhotobookEditBudgetWindow();
    const inheritedPageResponse = page.waitForResponse((response) =>
      response.url().endsWith(`/api/photobooks/${bookId}/pages/${pageId}/access`) && response.request().method() === "PATCH",
    );
    await page.getByRole("button", { name: "Khôi phục quyền photobook cho trang 1" }).click();
    expect((await inheritedPageResponse).status()).toBe(200);
    await expect(page.getByRole("heading", { name: "Quyền riêng tư từng trang" }).locator("xpath=../..").getByRole("listitem").filter({ hasText: "Trang 1: Page 1" }).getByText("Kế thừa quyền photobook", { exact: true })).toBeVisible();
    await page.reload();
    await expect(page.getByRole("heading", { name: "Page 1", exact: true })).toBeVisible();
    await expect(page.locator('[data-collaboration-status="saved"]')).toBeVisible();
    await page.getByLabel("Tên trang").fill("Edited cover");
    await page.getByLabel("Nội dung chữ").fill("Published text");
    await expect(page.locator('[data-collaboration-status="saved"]')).toBeVisible();
    await expect.poll(async () => (await db.query("SELECT title FROM photobooks.pages WHERE id=$1", [pageId])).rows[0]?.title).toBe("Edited cover");
    await expect(page.getByRole("heading", { name: "Edited cover", exact: true })).toBeVisible();
    const editedPage = await db.query("SELECT title,content FROM photobooks.pages WHERE id=$1", [pageId]);
    expect(editedPage.rows[0].title).toBe("Edited cover");
    expect(editedPage.rows[0].content.elements).toEqual([
      { id: placedElement!.id, type: "image", mediaId, variantId, rotation: 90, hidden: false, locked: false, crop: { zoom: 1.8, x: -0.25, y: 0.4 }, layout: expect.objectContaining({ x: expect.any(Number), y: expect.any(Number), width: expect.any(Number), height: expect.any(Number) }) },
      { id: legacyElementId, type: "sticker", emoji: "🌙" },
      { id: stickerId, type: "sticker", emoji: "❤️", rotation: 0, layout: { x: 0.43, y: 0.38, width: 0.14, height: 0.14 } },
      { id: ellipseId, type: "shape", role: "canvas", shape: "ellipse", fillColor: "#CC3344", borderColor: "#112233", borderWidth: 4, opacity: 0.7, layout: { x: 0.32, y: 0.34, width: 0.36, height: 0.24 }, rotation: 0 },
      { id: rectangleId, type: "shape", role: "canvas", shape: "rectangle", fillColor: "#CC3344", borderColor: "#112233", borderWidth: 4, opacity: 0.7, layout: { x: 0.4, y: 0.34, width: 0.36, height: 0.24 }, rotation: 15 },
      { id: textElementId, type: "text", text: "Ngày đầu tiên cùng nhau ở Đà Lạt", role: "canvas", rotation: 0, layout: { x: 0.22, y: 0.18, width: 0.76, height: 0.2 }, typography: { fontFamily: "Georgia", fontSize: 26, color: "#336699", textAlign: "center" } },
      { id: expect.any(String), type: "text", text: "Published text", role: "body" },
    ]);

    await db.query("UPDATE photobooks.photobooks SET title='PDF Test Book',description=NULL WHERE id=$1", [bookId]);
    const pdfFixturePages = await db.query(
      "SELECT id,page_order,title,content FROM photobooks.pages WHERE book_id=$1 ORDER BY page_order",
      [bookId],
    );
    for (const fixturePage of pdfFixturePages.rows) {
      const pageContent = fixturePage.content as { elements: Array<Record<string, unknown>>; background?: { type: "background"; color: string } };
      const elements = pageContent.elements;
      const printableElements = fixturePage.id === blankPageId
        ? [{ id: randomUUID(), type: "text", text: `PDF page ${fixturePage.page_order} marker ${"long content ".repeat(2_000)}` }]
        : elements;
      await db.query(
        "UPDATE photobooks.pages SET content=$2::jsonb,version=version+1 WHERE id=$1",
        [fixturePage.id, JSON.stringify({ ...pageContent, elements: printableElements })],
      );
    }
    await page.reload();
    const pdfPages = page.locator("[data-pdf-page]");
    await expect(pdfPages).toHaveCount(3);
    await expect(pdfPages.nth(0)).toHaveAttribute("aria-label", "Trang 1: Edited cover");
    await expect(pdfPages.nth(1)).toHaveAttribute("aria-label", "Trang 2: Page mới");
    await expect(pdfPages.nth(2)).toHaveAttribute("aria-label", "Trang 3: Page 1");
    await expect(pdfPages.nth(0).locator(`[data-pdf-image="${pageId}:${placedElement!.id}"]`)).toHaveCSS("object-fit", "cover");
    expect((await pdfPages.nth(1).innerText()).length).toBeGreaterThan(20_000);
    await expect(pdfPages.nth(0).getByRole("img", { name: "Sticker 🌙" })).toBeVisible();
    await expect(pdfPages.nth(0).getByRole("img", { name: "Sticker ❤️" })).toBeVisible();
    await expect(pdfPages.nth(0).locator(`[data-pdf-shape="${rectangleId}"]`)).toHaveCSS("background-color", "rgb(204, 51, 68)");
    await expect(pdfPages.nth(0).locator(`[data-pdf-element="${rectangleId}"]`)).toHaveAttribute("style", /left: 40%;.*rotate\(15deg\)/);
    const pdfCanvas = pdfPages.nth(0).locator("[data-pdf-canvas]");
    const pdfCanvasBox = await pdfCanvas.boundingBox();
    expect(pdfCanvasBox!.width / pdfCanvasBox!.height).toBeCloseTo(1 / 0.707, 2);
    await expect(pdfPages.nth(0).locator(`[data-pdf-shape="${ellipseId}"]`)).toHaveCSS("border-radius", "50%");
    await expect(pdfPages.nth(2).getByRole("img", { name: "Sticker 🌙" })).toBeVisible();
    await page.getByRole("button", { name: "Kiểm tra và chuẩn bị PDF" }).click();
    await expect(page.locator("[data-pdf-export]")).toHaveAttribute("data-layout-measured", "true");
    await expect(page.getByRole("alert").getByText(/Nội dung tràn khỏi vùng in/)).toBeVisible();
    await expect(page.locator('[data-export-status="failed"]')).toBeVisible();
    await expect(page.getByRole("button", { name: "In / lưu PDF" })).toBeDisabled();
    await expect(page.getByText(/Đo được .* ảnh có kích thước nguồn dưới 1200/)).toBeVisible();
    await db.query(
      "UPDATE photobooks.pages SET content=jsonb_build_object('elements',jsonb_build_array(jsonb_build_object('id',$2::text,'type','text','text',$3::text))),version=version+1 WHERE id=$1",
      [blankPageId, randomUUID(), "PDF page 2 marker"],
    );
    await page.reload();
    await page.getByRole("button", { name: "Kiểm tra và chuẩn bị PDF" }).click();
    await expect(page.locator("[data-pdf-export]")).toHaveAttribute("data-layout-measured", "true");
    await expect(page.locator("[data-pdf-export]")).toHaveAttribute("data-overflow-pages", "1,3");
    await expect(page.getByRole("button", { name: "In / lưu PDF" })).toBeDisabled();
    // Earlier drag/resize coverage intentionally leaves the rotated image outside
    // the page. Bring it inside before exercising successful export.
    for (const fixturePage of pdfFixturePages.rows.filter((item) => item.id !== blankPageId)) {
      const printable = fixturePage.content as { elements: Array<Record<string, unknown>> };
      await db.query(
        "UPDATE photobooks.pages SET content=jsonb_set(content,'{elements}',$2::jsonb),version=version+1 WHERE id=$1",
        [fixturePage.id, JSON.stringify(printable.elements.map((element) => element.type === "image"
          ? { ...element, layout: { x: 0.35, y: 0.35, width: 0.3, height: 0.3 } } : element))],
      );
    }
    await page.reload();
    failPdfVariantOnce = true;
    await page.getByRole("button", { name: "Kiểm tra và chuẩn bị PDF" }).click();
    await expect(page.getByRole("alert").getByText(/Không tải được .* ảnh/)).toBeVisible();
    await expect(page.locator('[data-export-status="failed"]')).toBeVisible();
    await expect(page.getByRole("button", { name: "In / lưu PDF" })).toBeDisabled();
    await page.getByRole("button", { name: "Kiểm tra và chuẩn bị PDF" }).click();
    await expect(page.locator("[data-pdf-export]")).toHaveAttribute("data-layout-measured", "true");
    await expect(page.getByRole("button", { name: "In / lưu PDF" })).toBeEnabled({ timeout: 15_000 });
    await page.evaluate(() => {
      window.print = () => { document.body.dataset.printInvoked = "true"; };
    });
    const printResponses: Array<{ status: number; body: string }> = [];
    const capturePrintResponse = async (response: import("@playwright/test").Response) => {
      if (response.url().endsWith("/api/photobooks/" + bookId) &&
        response.request().method() === "GET") {
        printResponses.push({ status: response.status(), body: await response.text().catch(() => "<unavailable>") });
      }
    };
    page.on("response", capturePrintResponse);
    const printConfirmation = page.waitForEvent("dialog").then(async (dialog) => {
      expect(dialog.type()).toBe("confirm");
      expect(dialog.message()).toContain("PDF");
      await dialog.accept();
    });
    try {
      await page.getByRole("button", { name: "In / lưu PDF" }).click();
      await printConfirmation;
      await expect(page.locator("body")).toHaveAttribute("data-print-invoked", "true");
    } catch (error) {
      const feedback = await page.locator("[data-pdf-export]").getByRole("status").allTextContents();
      await test.info().attach("pdf-print-diagnostics", {
        body: JSON.stringify({ responses: printResponses, feedback }, null, 2),
        contentType: "application/json",
      });
      console.info("[photobook-pdf-print-failure]", JSON.stringify({ responses: printResponses, feedback }));
      throw error;
    } finally {
      page.off("response", capturePrintResponse);
    }
    const pdf = await page.pdf({ printBackground: true, preferCSSPageSize: true });
    expect(pdf.subarray(0, 5).toString("ascii")).toBe("%PDF-");
    const pdfSource = pdf.toString("latin1");
    expect(pdfSource.match(/\/Type\s*\/Page\b/g)).toHaveLength(3);
    const mediaBox = pdfSource.match(/\/MediaBox\s*\[\s*([\d.]+)\s+([\d.]+)\s+([\d.]+)\s+([\d.]+)\s*\]/);
    expect(mediaBox).not.toBeNull();
    expect(Number(mediaBox![3])).toBeGreaterThan(Number(mediaBox![4]));
    console.info("[photobook-e2e] checkpoint: PDF export completed");
    await page.evaluate(() => window.dispatchEvent(new Event("afterprint")));
    await db.query("UPDATE photobooks.photobooks SET title=$2,description=$3 WHERE id=$1", [bookId, title, description.trim()]);
    await page.reload();
    page.once("dialog", (dialog) => dialog.accept());
    await beginFreshPhotobookEditBudgetWindow();
    await db.query(
      "UPDATE app_internal.pairing_request_budgets SET window_started_at=clock_timestamp()-interval '61 seconds' WHERE account_id=$1 AND action='photobook_read'",
      [owner],
    );
    const activeImageLeases = async () => Number((await db.query(
      "SELECT count(*) FROM photobooks.photobook_element_edit_leases WHERE page_id=$1 AND element_id=$2 AND expires_at>clock_timestamp()",
      [pageId, placedElement!.id],
    )).rows[0].count);
    const remaining = await activeImageLeases();
    console.info("[photobook-e2e] live image leases before unlink", remaining);
    await expect.poll(activeImageLeases, { timeout: 25_000 }).toBe(0);
    const [leaseForRemoval, unlinkResponse] = await Promise.all([
      page.waitForResponse((response) =>
        response.url().endsWith(`/elements/${placedElement!.id}/lease`) && response.request().method() === "POST",
        { timeout: 15_000 },
      ).then((response) => {
        expect(response.status(), "image unlink lease").toBe(200);
        return response;
      }),
      page.waitForResponse((response) =>
        response.url().endsWith(`/api/photobooks/${bookId}/pages/${pageId}/media/${placedElement!.id}`) && response.request().method() === "DELETE",
        { timeout: 15_000 },
      ),
      page.getByRole("button", { name: "Gỡ ảnh khỏi trang 1" }).click(),
    ]);
    expect(leaseForRemoval.ok()).toBe(true);
    expect(unlinkResponse.status()).toBe(200);
    await expect(page.getByRole("img", { name: "Ảnh trong photobook" })).toHaveCount(0);
    expect((await db.query("SELECT count(*)::int AS count FROM media_library.media_usage_links WHERE id IN (SELECT id FROM media_library.media_usage_links WHERE consumer_resource_id=$1 AND placement_id=$2) AND revoked_at IS NOT NULL", [pageId, placedElement!.id])).rows[0].count).toBe(1);
    expect((await db.query("SELECT count(*)::int AS count FROM app_internal.binary_objects WHERE resource_id=$1 AND purpose='original'", [mediaId])).rows[0].count).toBe(1);
    await page.reload();
    await expect(page.getByRole("img", { name: "Ảnh trong photobook" })).toHaveCount(0);
    expect((await db.query("SELECT id FROM photobooks.pages WHERE book_id=$1 ORDER BY page_order LIMIT 1", [bookId])).rows[0].id).toBe(pageId);
    await db.query(
      "UPDATE app_internal.pairing_request_budgets SET window_started_at=clock_timestamp()-interval '61 seconds' WHERE account_id=$1 AND action='photobook_read'",
      [owner],
    );
    await page.getByRole("link", { name: "← Thư viện" }).click();
    await expect(page.getByRole("region", { name: "Thư viện" }).getByText(title, { exact: true })).toBeVisible();
    await page.locator("html").evaluate((node) => { if (node.scrollWidth > node.clientWidth) throw new Error("Horizontal overflow in photobook library"); });

    await context.addCookies([{ name: "ourspace_session", value: `${otherSession}:${otherToken}`, url: "http://127.0.0.1:3103", httpOnly: true, sameSite: "Lax" }]);
    await page.goto(`/photobooks/${encodeURIComponent(bookId)}`);
    await expect(page.getByRole("heading", { name: "Không tìm thấy photobook" })).toBeVisible();
    await expect(page.getByText(title, { exact: true })).toHaveCount(0);
    await page.goto("/photobooks");
    await expect(page.getByText(title, { exact: true })).toHaveCount(0);
    await db.query(
      "INSERT INTO account_platform.resource_grants(id,resource_id,granted_by,grantee_id,space_id,role) VALUES ($1,$2,$3,$4,$5,'viewer')",
      [randomUUID(), bookId, owner, other, spaceId],
    );
    await page.reload();
    await expect(page.getByText(title, { exact: true })).toHaveCount(0);
    await context.addCookies([{ name: "ourspace_session", value: `${session}:${token}`, url: "http://127.0.0.1:3103", httpOnly: true, sameSite: "Lax" }]);
    // The extended crop recovery scenario spans more than one normal read window.
    await db.query(
      "UPDATE app_internal.pairing_request_budgets SET window_started_at=clock_timestamp()-interval '61 seconds' WHERE account_id=$1 AND action='photobook_read'",
      [owner],
    );
    await page.goto(`/photobooks/${encodeURIComponent(bookId)}`);
    page.once("dialog", (dialog) => dialog.accept());
    const privateReaderPageResponse = page.waitForResponse((response) =>
      response.url().endsWith(`/api/photobooks/${bookId}/pages/${duplicatePageId}/access`) && response.request().method() === "PATCH",
    );
    const privateReaderRefresh = page.waitForResponse((response) =>
      new URL(response.url()).pathname === `/api/photobooks/${bookId}` && response.request().method() === "GET",
    );
    await page.getByRole("button", { name: "Đặt riêng tư cho trang 3" }).click();
    expect((await privateReaderPageResponse).status()).toBe(200);
    await privateReaderRefresh;
    await page.reload();
    const publishButton = page.getByRole("button", { name: "Xuất bản", exact: true });
    const readPublishState = async () => ({
      enabled: await publishButton.isEnabled(),
      collaborationStatus: await page
        .locator("[data-collaboration-status]")
        .getAttribute("data-collaboration-status")
        .catch(() => null),
      collaborationMessage: await page
        .locator("[data-collaboration-status]")
        .innerText()
        .catch(() => null),
      presenceParticipants: await page
        .getByRole("list", { name: "Người đang chỉnh sửa" })
        .getByRole("listitem")
        .allInnerTexts(),
      statusMessages: await page.getByRole("status").allInnerTexts(),
    });
    let finalPublishState: Awaited<ReturnType<typeof readPublishState>> | null = null;
    try {
      await expect
        .poll(
          async () => {
            finalPublishState = await readPublishState();
            return finalPublishState;
          },
          { message: "Publish remains blocked; final presence/save state is included below." },
        )
        .toMatchObject({ enabled: true });
      console.info(`[photobook-e2e] Publish gate state: ${JSON.stringify(finalPublishState)}`);
    } catch (error) {
      console.info(`[photobook-e2e] Publish blocked diagnostic: ${JSON.stringify(finalPublishState)}`);
      throw error;
    }
    page.once("dialog", (dialog) => dialog.accept());
    const publishResponse = page.waitForResponse((response) =>
      response.url().endsWith(`/api/photobooks/${bookId}/publish`) && response.request().method() === "POST",
    );
    await page.getByRole("button", { name: "Xuất bản", exact: true }).click();
    expect((await publishResponse).status()).toBe(201);
    await expect(page.getByText("PUBLISHED READER", { exact: false })).toBeVisible();
    await expect(page.getByRole("heading", { name: "Bố cục nâng cao" })).toHaveCount(0);
    await page.getByLabel("Tên trang").fill("Draft-only change");
    await page.getByLabel("Nội dung chữ").fill("Draft text only");
    const secondEdit = page.waitForResponse((response) =>
      response.url().endsWith(`/api/photobooks/${bookId}/pages/${pageId}`) && response.request().method() === "PATCH",
    );
    await page.getByRole("button", { name: "Tạo bản nháp để lưu", exact: true }).click();
    expect((await secondEdit).status()).toBe(200);
    await expect(page.locator('[data-collaboration-status="saved"]')).toBeVisible();
    await expect(page.getByRole("heading", { name: "Draft-only change", exact: true })).toBeVisible();
    expect((await db.query("SELECT status FROM photobooks.photobooks WHERE id=$1", [bookId])).rows[0].status).toBe("draft");
    await context.addCookies([{ name: "ourspace_session", value: `${otherSession}:${otherToken}`, url: "http://127.0.0.1:3103", httpOnly: true, sameSite: "Lax" }]);
    await db.query("UPDATE account_platform.resource_grants SET revoked_at=clock_timestamp() WHERE resource_id=$1 AND grantee_id=$2 AND role='viewer' AND revoked_at IS NULL", [bookId, other]);
    await db.query("INSERT INTO account_platform.resource_grants(id,resource_id,granted_by,grantee_id,space_id,role) VALUES ($1,$2,$3,$4,$5,'editor')", [randomUUID(), bookId, owner, other, spaceId]);
    await page.goto(`/photobooks/${encodeURIComponent(bookId)}`);
    await expect(page.getByRole("heading", { name: "Draft-only change", exact: true })).toBeVisible();
    await expect(page.getByRole("heading", { name: "Quyền riêng tư từng trang" })).toHaveCount(0);
    await expect(page.getByRole("button", { name: /privat.*trang/i })).toHaveCount(0);
    await db.query("UPDATE account_platform.resource_grants SET revoked_at=clock_timestamp() WHERE resource_id=$1 AND grantee_id=$2 AND role='editor' AND revoked_at IS NULL", [bookId, other]);
    await db.query("INSERT INTO account_platform.resource_grants(id,resource_id,granted_by,grantee_id,space_id,role) VALUES ($1,$2,$3,$4,$5,'viewer')", [randomUUID(), bookId, owner, other, spaceId]);
    await page.goto(`/photobooks/${encodeURIComponent(bookId)}`);
    await expect(page.getByRole("heading", { name: "Edited cover", exact: true })).toBeVisible();
    await expect(page.getByRole("region", { name: "Edited cover" }).getByText("Published text", { exact: true })).toBeVisible();
    const readerLibraryLink = page.getByRole("link", { name: "← Thư viện" });
    await expect(readerLibraryLink).toHaveAttribute("href", "/photobooks");
    await readerLibraryLink.click();
    await expect(page).toHaveURL(/\/photobooks$/);
    await expect(page.getByRole("heading", { name: "Thư viện" })).toBeVisible();
    await page.goto(`/photobooks/${encodeURIComponent(bookId)}`);
    await expect(page.getByRole("region", { name: "Edited cover", exact: true }).getByText("Published text", { exact: true })).toBeVisible();
    await expect(page.getByLabel("Nội dung chữ")).toHaveCount(0);
    await expect(page.getByRole("region", { name: "Edited cover" }).getByText("Ngày đầu tiên cùng nhau ở Đà Lạt", { exact: true })).toBeVisible();
    const readerCaption = page.getByRole("region", { name: "Edited cover" }).getByText("Ngày đầu tiên cùng nhau ở Đà Lạt", { exact: true });
    await expect(readerCaption).toHaveCSS("font-family", /Georgia/i);
    await expect(readerCaption).toHaveCSS("font-size", "26px");
    await expect(readerCaption).toHaveCSS("text-align", "center");
    await expect(page.getByRole("region", { name: "Edited cover" }).getByRole("img", { name: "Sticker ❤️" })).toBeVisible();
    await expect(page.getByRole("region", { name: "Edited cover" }).locator(`[data-element-type="shape"][data-element-id="${rectangleId}"] > span`)).toHaveCSS("background-color", "rgb(204, 51, 68)");
    await expect(page.getByRole("region", { name: "Edited cover" }).locator(`[data-element-type="shape"][data-element-id="${rectangleId}"]`)).toHaveAttribute("style", /left: 40%;.*rotate\(15deg\)/);
    const publishedCanvas = page.getByRole("region", { name: "Edited cover" }).locator("[data-reader-canvas]");
    await expect(publishedCanvas).toHaveAttribute("data-orientation", "landscape");
    const readerLayout = page.getByLabel("Hiển thị trang");
    await expect(readerLayout).toHaveValue("auto");
    await expect(page.locator("[data-reader-layout]")).toHaveAttribute("data-reader-layout", "spread");
    const companionReader = page.getByRole("region", { name: "Trang kề: Page mới", exact: true });
    await expect(companionReader.locator("[data-reader-companion-canvas]")).toBeVisible();
    await expect(companionReader.getByText("PDF page 2 marker", { exact: false })).toBeVisible();
    await expect(page.getByRole("region", { name: "Trang kề: Page 1", exact: true })).toHaveCount(0);
    const readerProjection = await (await page.request.get("/api/photobooks/" + bookId)).json();
    const publishedElements = readerProjection.book.pages[0].content.elements as {
      id: string; layout?: { x: number; y: number }; rotation?: number; hidden?: boolean;
    }[];
    for (const [index, element] of publishedElements.entries()) {
      const rendered = publishedCanvas.locator(`[data-element-id="${element.id}"]`);
      if (element.hidden) {
        await expect(rendered).toHaveCount(0);
      } else {
        await expect(rendered).toHaveCount(1);
        await expect(rendered).toHaveCSS("z-index", String(index + 1));
        if (element.layout) {
          await expect(rendered).toHaveAttribute("style", new RegExp(`left: ${element.layout.x * 100}%; top: ${element.layout.y * 100}%`));
        }
      }
    }
    await publishedCanvas.evaluate(async (node) => {
      await Promise.all(node.parentElement?.parentElement?.getAnimations().map((animation) => animation.finished) ?? []);
    });
    const readerCanvasBox = await publishedCanvas.boundingBox();
    expect(readerCanvasBox).not.toBeNull();
    expect(readerCanvasBox!.width / readerCanvasBox!.height).toBeCloseTo(1 / 0.707, 2);
    expect(readerCanvasBox!.width).toBeLessThanOrEqual(page.viewportSize()!.width);
    const companionBox = await companionReader.locator("[data-reader-companion-canvas]").boundingBox();
    expect(companionBox!.x).toBeGreaterThan(readerCanvasBox!.x + readerCanvasBox!.width * 0.75);
    const readerControls = page.getByRole("region", { name: "Edited cover" })
      .getByRole("group", { name: "Thu phóng và toàn màn hình Reader" });
    await expect(readerControls.locator('output[aria-label="Mức phóng Reader"]')).toHaveText("100%");
    await readerControls.getByRole("button", { name: "Phóng to trang" }).click();
    await expect(readerControls.locator('output[aria-label="Mức phóng Reader"]')).toHaveText("125%");
    const zoomedBox = await publishedCanvas.boundingBox();
    expect(zoomedBox!.width).toBeCloseTo(readerCanvasBox!.width * 1.25, 0);
    expect(zoomedBox!.width / zoomedBox!.height).toBeCloseTo(1 / 0.707, 2);
    await readerControls.getByRole("button", { name: "Vừa khung" }).click();
    await expect(readerControls.locator('output[aria-label="Mức phóng Reader"]')).toHaveText("100%");
    await readerControls.getByRole("button", { name: "Toàn màn hình" }).click();
    await expect(readerControls.getByRole("button", { name: "Thoát toàn màn hình" })).toBeVisible();
    expect(await publishedCanvas.evaluate((node) => node.parentElement?.parentElement === document.fullscreenElement)).toBe(true);
    await readerControls.getByRole("button", { name: "Thoát toàn màn hình" }).click();
    await expect(readerControls.getByRole("button", { name: "Toàn màn hình" })).toBeVisible();
    await companionReader.getByRole("button", { name: "Đọc trang này" }).click();
    await expect(page.getByRole("region", { name: "Page mới", exact: true })).toBeVisible();
    const previousCompanion = page.getByRole("region", { name: "Trang kề: Edited cover", exact: true });
    await expect(previousCompanion.locator("[data-reader-companion-canvas]")).toBeVisible();
    await previousCompanion.getByRole("button", { name: "Đọc trang này" }).click();
    await expect(page.getByRole("region", { name: "Edited cover", exact: true })).toBeVisible();
    await readerLayout.selectOption("single");
    await expect(page.locator("[data-reader-layout]")).toHaveAttribute("data-reader-layout", "single");
    await expect(page.locator("[data-reader-companion-canvas]")).toHaveCount(0);
    console.info("[photobook-e2e] checkpoint: published canvas zoom, fullscreen and spread rendered");
    const readerNavigation = page.getByRole("navigation", { name: "Điều hướng trang đã xuất bản" });
    await expect(readerNavigation).toBeVisible();
    await expect(readerNavigation.locator("ol").getByRole("button")).toHaveCount(2);
    const firstThumbnail = readerNavigation.getByRole("button", { name: "Trang 1: Edited cover" })
      .locator("[data-reader-thumbnail]");
    const secondThumbnail = readerNavigation.getByRole("button", { name: "Trang 2: Page mới" })
      .locator("[data-reader-thumbnail]");
    await expect(readerNavigation.locator("[data-reader-thumbnail]")).toHaveCount(2);
    await expect(firstThumbnail).toHaveAttribute("aria-hidden", "true");
    await expect(firstThumbnail.getByText("Published text", { exact: true })).toBeVisible();
    await expect(secondThumbnail.getByText("PDF page 2 marker", { exact: false })).toBeVisible();
    await expect(firstThumbnail.locator("button, [tabindex='0']")).toHaveCount(0);
    const previousReaderPage = readerNavigation.getByRole("button", { name: "Trang trước", exact: true });
    const nextReaderPage = readerNavigation.getByRole("button", { name: "Trang tiếp", exact: true });
    await expect(previousReaderPage).toBeDisabled();
    const motionPicker = readerNavigation.getByLabel("Hiệu ứng chuyển trang");
    await expect(motionPicker).toHaveValue("auto");
    await expect(readerNavigation.getByRole("status")).toHaveText("Đang dùng lật trang");
    await expect(page.getByRole("region", { name: "Edited cover" }).locator("[data-reader-transition]"))
      .not.toHaveCSS("animation-name", "none");
    await motionPicker.selectOption("simple");
    await nextReaderPage.click();
    await expect(page.getByRole("region", { name: "Page mới" }).locator("[data-reader-transition]")).toHaveAttribute("data-reader-transition", "simple");
    await motionPicker.selectOption("flip");
    await previousReaderPage.click();
    await expect(page.getByRole("region", { name: "Edited cover" }).locator("[data-reader-transition]")).toHaveAttribute("data-reader-transition", "flip-backward");
    await page.emulateMedia({ reducedMotion: "reduce" });
    await expect(readerNavigation.getByRole("status")).toHaveText("Đang dùng chuyển đơn giản");
    await nextReaderPage.click();
    await expect(page.getByRole("region", { name: "Page mới" }).locator("[data-reader-transition]")).toHaveAttribute("data-reader-transition", "simple");
    await expect(page.getByRole("region", { name: "Page mới" }).locator("[data-reader-transition]"))
      .toHaveCSS("animation-name", "none");
    await page.emulateMedia({ reducedMotion: "no-preference" });
    await previousReaderPage.click();
    await motionPicker.selectOption("auto");
    await nextReaderPage.click();
    await expect(nextReaderPage).toBeDisabled();
    console.info("[photobook-e2e] checkpoint: reader page buttons completed");
    const secondReaderPage = page.getByRole("region", { name: "Page mới", exact: true });
    await secondReaderPage.focus();
    await secondReaderPage.press("ArrowRight");
    await expect(secondReaderPage).toBeVisible();
    await secondReaderPage.press("ArrowLeft");
    const firstReaderPage = page.getByRole("region", { name: "Edited cover", exact: true });
    await expect(firstReaderPage).toBeVisible();
    await firstReaderPage.press("Control+ArrowRight");
    await expect(firstReaderPage).toBeVisible();
    // Vertical movement and a multi-touch gesture must preserve the selected Page.
    await firstReaderPage.dispatchEvent("touchstart", { touches: [{ identifier: 1, clientX: 200, clientY: 200 }] });
    await firstReaderPage.dispatchEvent("touchend", { touches: [], changedTouches: [{ identifier: 1, clientX: 190, clientY: 350 }] });
    await expect(firstReaderPage).toBeVisible();
    await firstReaderPage.dispatchEvent("touchstart", { touches: [{ identifier: 1, clientX: 200, clientY: 200 }, { identifier: 2, clientX: 250, clientY: 200 }] });
    await firstReaderPage.dispatchEvent("touchend", { touches: [], changedTouches: [{ identifier: 1, clientX: 80, clientY: 200 }] });
    await expect(firstReaderPage).toBeVisible();
    await firstReaderPage.dispatchEvent("touchstart", { touches: [{ identifier: 1, clientX: 200, clientY: 200 }] });
    await firstReaderPage.dispatchEvent("touchcancel");
    await firstReaderPage.dispatchEvent("touchend", { touches: [], changedTouches: [{ identifier: 1, clientX: 80, clientY: 200 }] });
    await expect(firstReaderPage).toBeVisible();
    await firstReaderPage.dispatchEvent("touchstart", { touches: [{ identifier: 1, clientX: 200, clientY: 200 }] });
    await firstReaderPage.dispatchEvent("touchend", { touches: [], changedTouches: [{ identifier: 1, clientX: 80, clientY: 205 }] });
    await expect(secondReaderPage).toBeVisible();
    await expect(nextReaderPage).toBeDisabled();
    await secondReaderPage.dispatchEvent("touchstart", { touches: [{ identifier: 1, clientX: 80, clientY: 200 }] });
    await secondReaderPage.dispatchEvent("touchend", { touches: [], changedTouches: [{ identifier: 1, clientX: 200, clientY: 205 }] });
    await expect(firstReaderPage).toBeVisible();
    console.info("[photobook-e2e] checkpoint: reader swipe gestures completed");
    await expect(readerNavigation.getByRole("button", { name: "Trang 3: Page 1", exact: true })).toHaveCount(0);
    await expect(readerNavigation.locator("[data-reader-thumbnail]")).toHaveCount(2);
    await readerLayout.selectOption("auto");
    await page.setViewportSize({ width: 390, height: 844 });
    await expect(readerNavigation.getByRole("status")).toHaveText("Đang dùng chuyển đơn giản");
    await expect(page.locator("[data-reader-layout]")).toHaveAttribute("data-reader-layout", "single");
    await expect(page.locator("[data-reader-companion-canvas]")).toHaveCount(0);
    await readerNavigation.getByRole("button", { name: "Trang 2: Page mới", exact: true }).click();
    await expect(page.getByRole("region", { name: "Page mới" }).locator("[data-reader-transition]")).toHaveAttribute("data-reader-transition", "simple");
    await expect(readerNavigation.getByText("Trang 2 / 2", { exact: true })).toBeVisible();
    await expect(readerNavigation.getByRole("button", { name: "Trang 2: Page mới", exact: true })).toHaveAttribute("aria-current", "page");
    await expect(page.getByRole("heading", { name: "Page mới", exact: true })).toBeVisible();
    await expect(page.getByRole("region", { name: "Page mới" }).getByText("PDF page 2 marker", { exact: false })).toBeVisible();
    const mobileReader = page.getByRole("region", { name: "Page mới" });
    const mobileControls = mobileReader.getByRole("group", { name: "Thu phóng và toàn màn hình Reader" });
    const mobileCanvas = mobileReader.locator("[data-reader-canvas]");
    const mobileBox = await mobileCanvas.evaluate((node) => ({
      width: node.getBoundingClientRect().width,
      viewport: node.parentElement!.parentElement!.clientWidth,
    }));
    expect(mobileBox.viewport).toBeGreaterThan(0);
    expect(mobileBox.viewport).toBeLessThanOrEqual(page.viewportSize()!.width);
    expect(mobileBox.width).toBeCloseTo(mobileBox.viewport, 0);
    for (let step = 0; step < 4; step++) {
      await mobileControls.getByRole("button", { name: "Phóng to trang" }).click();
    }
    await expect(mobileControls.locator('output[aria-label="Mức phóng Reader"]')).toHaveText("200%");
    const mobileZoomedBox = await mobileCanvas.boundingBox();
    expect(mobileZoomedBox!.width).toBeCloseTo(mobileBox.width * 2, 0);
    expect(mobileZoomedBox!.width / mobileZoomedBox!.height).toBeCloseTo(1 / 0.707, 2);
    const mobilePan = await mobileCanvas.evaluate((node) => {
      const viewport = node.parentElement?.parentElement;
      if (!viewport) return null;
      viewport.scrollLeft = 100;
      return { offset: viewport.scrollLeft, overflow: viewport.scrollWidth > viewport.clientWidth };
    });
    expect(mobilePan?.overflow).toBe(true);
    expect(mobilePan?.offset).toBeGreaterThan(0);
    await mobileControls.getByRole("button", { name: "Vừa khung" }).click();
    await expect(mobileControls.locator('output[aria-label="Mức phóng Reader"]')).toHaveText("100%");
    await expect(page.getByText("Draft-only change", { exact: true })).toHaveCount(0);
    await page.setViewportSize({ width: 1280, height: 900 });
    await readerNavigation.getByRole("button", { name: "Trang 1: Edited cover", exact: true }).click();
    await expect(page.getByRole("region", { name: "Edited cover" }).getByText("Published text", { exact: true })).toBeVisible();
    await expect(page.getByRole("region", { name: "Edited cover" })).toHaveCSS("background-color", "rgb(230, 240, 255)");
    console.info("[photobook-e2e] checkpoint: reader page selectors completed");
    await expect(page.getByRole("heading", { name: "Quyền riêng tư từng trang" })).toHaveCount(0);
    await expect(page.getByRole("button", { name: /privat.*trang/i })).toHaveCount(0);
    await page.getByRole("button", { name: "Kiểm tra và chuẩn bị PDF" }).click();
    await expect(page.getByRole("button", { name: "In / lưu PDF" })).toBeEnabled({ timeout: 15_000 });
    await expect(page.locator("[data-pdf-page]").first()).toHaveCSS("background-color", "rgb(230, 240, 255)");
    const pdfCaption = page.locator("[data-pdf-page]").first().getByText("Ngày đầu tiên cùng nhau ở Đà Lạt", { exact: true });
    await expect(pdfCaption).toHaveCSS("font-size", "26px");
    await expect(pdfCaption).toHaveCSS("text-align", "center");
    console.info("[photobook-e2e] checkpoint: reader PDF preflight completed");
    await db.query(
      "INSERT INTO account_platform.resource_grants(id,resource_id,granted_by,grantee_id,space_id,role) VALUES ($1,$2,$3,$4,$5,'viewer')",
      [randomUUID(), mediaId, owner, other, spaceId],
    );
    allowOtherActorMedia = true;
    await page.reload();
    await page.getByRole("button", { name: "Kiểm tra và chuẩn bị PDF" }).click();
    await expect(page.getByRole("button", { name: "In / lưu PDF" })).toBeEnabled({ timeout: 15_000 });
    const viewerGrantId = (await db.query(
      "SELECT id FROM account_platform.resource_grants WHERE resource_id=$1 AND grantee_id=$2 AND role='viewer' AND revoked_at IS NULL",
      [bookId, other],
    )).rows[0].id as string;
    await db.query("UPDATE account_platform.resource_grants SET revoked_at=clock_timestamp() WHERE id=$1", [viewerGrantId]);
    page.once("dialog", (dialog) => dialog.accept());
    await page.getByRole("button", { name: "In / lưu PDF" }).click();
    await expect(page.getByRole("status").getByText("Quyền đọc sách đã thay đổi. Không thể tạo PDF từ nội dung này.")).toBeVisible();
    console.info("[photobook-e2e] checkpoint: revoked reader export blocked");
    await expect(page.getByRole("button", { name: "In / lưu PDF" })).toBeDisabled();
    await db.query(
      "INSERT INTO account_platform.resource_grants(id,resource_id,granted_by,grantee_id,space_id,role) VALUES ($1,$2,$3,$4,$5,'viewer')",
      [randomUUID(), bookId, owner, other, spaceId],
    );
    await expect(page.getByText("Draft-only change", { exact: true })).toHaveCount(0);
    await expect(page.getByLabel("Nội dung chữ")).toHaveCount(0);
    await context.addCookies([{ name: "ourspace_session", value: `${session}:${token}`, url: "http://127.0.0.1:3103", httpOnly: true, sameSite: "Lax" }]);
    await page.goto("/photobooks");
    await expect(page.getByRole("region", { name: "Thư viện" }).getByText(title, { exact: true })).toBeVisible();

    await page.getByLabel("Tên photobook").fill("Sách chia sẻ có chủ đích");
    await page.getByRole("radio", { name: "Chia sẻ quyền chỉnh sửa" }).check();
    await expect(page.getByRole("radio", { name: "Chia sẻ quyền chỉnh sửa" })).toBeChecked();
    const sharedCreateResponse = page.waitForResponse((response) => response.url().endsWith("/api/photobooks") && response.request().method() === "POST");
    await page.getByRole("button", { name: "Tạo photobook", exact: true }).click();
    const sharedCreated = await sharedCreateResponse;
    expect(sharedCreated.status(), "Explicitly shared Photobook API must create a Book").toBe(201);
    expect(sharedCreated.request().postDataJSON()).toMatchObject({ shareRole: "editor" });
    await expect(page).toHaveURL(/\/photobooks\/[0-9a-f-]+$/);
    sharedBookId = page.url().split("/").at(-1) ?? "";
    expect(sharedBookId).toMatch(/^[0-9a-f-]+$/);
    const sharedGrant = await db.query("SELECT role,grantee_id FROM account_platform.resource_grants WHERE resource_id=$1 AND granted_by=$2 AND revoked_at IS NULL", [sharedBookId, owner]);
    expect(sharedGrant.rows[0]).toEqual({ role: "editor", grantee_id: other });
    const sharedContext = await context.browser()!.newContext();
    try {
      await sharedContext.addCookies([{ name: "ourspace_session", value: `${otherSession}:${otherToken}`, url: "http://127.0.0.1:3103", httpOnly: true, sameSite: "Lax" }]);
      const sharedPage = await sharedContext.newPage();
      await sharedPage.goto(`/photobooks/${encodeURIComponent(sharedBookId)}`);
      await expect(sharedPage.getByRole("heading", { name: "Sách chia sẻ có chủ đích", exact: true })).toBeVisible();
      await sharedPage.close();
    } finally {
      await sharedContext.close();
    }

    await db.query("UPDATE account_platform.resource_grants SET revoked_at=clock_timestamp() WHERE resource_id=$1 AND grantee_id=$2 AND role='viewer' AND revoked_at IS NULL", [bookId, other]);
    await context.addCookies([{ name: "ourspace_session", value: `${otherSession}:${otherToken}`, url: "http://127.0.0.1:3103", httpOnly: true, sameSite: "Lax" }]);
    await page.goto(`/photobooks/${encodeURIComponent(bookId)}`);
    await expect(page.getByRole("heading", { name: "Không tìm thấy photobook" })).toBeVisible();
  } finally {
    if (bookId) await db.query("UPDATE account_platform.resources SET deleted_at=clock_timestamp() WHERE id=$1", [bookId]);
    if (sharedBookId) await db.query("UPDATE account_platform.resources SET deleted_at=clock_timestamp() WHERE id=$1", [sharedBookId]);
    await db.query("UPDATE account_platform.sessions SET revoked_at=clock_timestamp() WHERE id IN ($1,$2)", [session, otherSession]);
    await db.end();
  }
});

test("Photobook creation defaults private and grants only the selected active partner", async ({ page, context, request }) => {
  const { default: sharp } = await import("sharp");
  const { localStorageToken } = await import("../../support/local-storage");
  const coverKey = randomUUID();
  const storage = `http://127.0.0.1:55435/object/media/${coverKey}`;
  const storageHeaders = { Authorization: `Bearer ${localStorageToken()}`, "Content-Type": "application/octet-stream" };
  const db = new Pool({
    host: "127.0.0.1",
    port: 55432,
    database: process.env.OURSPACE_E2E_DATABASE ?? "ourspace",
    user: "ourspace_owner",
    password: readFileSync(".local/db-password", "utf8").trim(),
    max: 1,
  });
  const owner = randomUUID();
  const partner = randomUUID();
  const ownerSession = randomUUID();
  const partnerSession = randomUUID();
  const ownerToken = randomBytes(32).toString("base64url");
  const partnerToken = randomBytes(32).toString("base64url");
  const books: string[] = [];
  let partnerContext: import("@playwright/test").BrowserContext | undefined;
  try {
    await db.query("INSERT INTO account_platform.accounts(id,state) VALUES ($1,'active'),($2,'active')", [owner, partner]);
    await db.query(
      "INSERT INTO account_platform.sessions(id,account_id,token_hash,expires_at) VALUES ($1,$2,$3,now()+interval '1 hour'),($4,$5,$6,now()+interval '1 hour')",
      [ownerSession, owner, createHash("sha256").update(ownerToken).digest("hex"), partnerSession, partner, createHash("sha256").update(partnerToken).digest("hex")],
    );
    const invitation = randomUUID();
    const space = randomUUID();
    await db.query("BEGIN");
    try {
      await db.query("INSERT INTO account_platform.pairing_invitations(id,creator_id,token_hash) VALUES ($1,$2,$3)", [invitation, owner, createHash("sha256").update(randomBytes(32)).digest("hex")]);
      await db.query("UPDATE account_platform.pairing_invitations SET state='awaiting_confirmation',accepted_by=$2,accepted_at=clock_timestamp() WHERE id=$1", [invitation, partner]);
      await db.query("UPDATE account_platform.pairing_invitations SET state='consumed',confirmed_at=clock_timestamp(),ended_at=clock_timestamp() WHERE id=$1", [invitation]);
      await db.query("INSERT INTO account_platform.couple_spaces(id,invitation_id) VALUES ($1,$2)", [space, invitation]);
      await db.query("INSERT INTO account_platform.couple_memberships(space_id,account_id,slot) VALUES ($1,$2,1),($1,$3,2)", [space, owner, partner]);
      await db.query("COMMIT");
    } catch (error) {
      await db.query("ROLLBACK");
      throw error;
    }
    await context.addCookies([{ name: "ourspace_session", value: `${ownerSession}:${ownerToken}`, url: "http://127.0.0.1:3103", httpOnly: true, sameSite: "Lax" }]);
    partnerContext = await context.browser()!.newContext();
    await partnerContext.addCookies([{ name: "ourspace_session", value: `${partnerSession}:${partnerToken}`, url: "http://127.0.0.1:3103", httpOnly: true, sameSite: "Lax" }]);
    const partnerPage = await partnerContext.newPage();

    await page.goto("/photobooks");
    await expect(page.getByRole("radio", { name: "Chỉ mình tôi" })).toBeChecked();
    await page.getByLabel("Tên photobook").fill("Mặc định riêng tư");
    const privateResponse = page.waitForResponse((response) => response.url().endsWith("/api/photobooks") && response.request().method() === "POST");
    await page.getByRole("button", { name: "Tạo photobook", exact: true }).click();
    expect((await privateResponse).status()).toBe(201);
    await expect(page).toHaveURL(/\/photobooks\/[0-9a-f-]+$/);
    const privateBook = page.url().split("/").at(-1)!;
    books.push(privateBook);
    expect((await db.query("SELECT count(*)::int AS count FROM account_platform.resource_grants WHERE resource_id=$1 AND revoked_at IS NULL", [privateBook])).rows[0].count).toBe(0);
    await partnerPage.goto(`/photobooks/${encodeURIComponent(privateBook)}`);
    await expect(partnerPage.getByRole("heading", { name: "Không tìm thấy photobook", exact: true })).toBeVisible();

    await page.goto("/photobooks");
    const image = await sharp({ create: { width: 30, height: 40, channels: 3, background: "#234567" } }).png().toBuffer();
    const cover = (await db.query(
      "SELECT app_internal.register_media($1,$2,'Bìa kỷ niệm','image/png','media',$3,$4,$5) AS id",
      [createHash("sha256").update(ownerToken).digest("hex"), randomUUID(), coverKey, image.length, createHash("sha256").update(image).digest("hex")],
    )).rows[0].id;
    expect((await request.post(storage, { headers: storageHeaders, data: image })).ok()).toBe(true);
    await page.getByLabel("Tên photobook").fill("Chia sẻ với partner đang hoạt động");
    await page.getByLabel("Chủ đề photobook").selectOption("warm");
    await page.getByRole("button", { name: "Chọn ảnh bìa" }).click();
    const choice = page.getByRole("button", { name: "Chọn làm bìa: Bìa kỷ niệm" });
    await expect(choice).toBeVisible();
    await choice.click();
    await page.getByRole("radio", { name: "Chia sẻ quyền chỉnh sửa" }).check();
    const waitForCreation = () => page.waitForResponse((response) =>
      response.url().endsWith("/api/photobooks") && response.request().method() === "POST");
    const denied = waitForCreation();
    await page.getByRole("button", { name: "Tạo photobook", exact: true }).click();
    expect((await denied).status()).toBe(403);
    await expect(page.getByText(/Không thể dùng ảnh bìa này/)).toBeVisible();
    await expect(page.getByLabel("Tên photobook")).toHaveValue("Chia sẻ với partner đang hoạt động");
    await db.query(
      "INSERT INTO account_platform.resource_grants(id,resource_id,granted_by,grantee_id,space_id,role) VALUES ($1,$2,$3,$4,$5,'viewer')",
      [randomUUID(), cover, owner, partner, space],
    );
    const sharedResponse = waitForCreation();
    await page.getByRole("button", { name: "Tạo photobook", exact: true }).click();
    expect((await sharedResponse).status()).toBe(201);
    await expect(page).toHaveURL(/\/photobooks\/[0-9a-f-]+$/);
    const sharedBook = page.url().split("/").at(-1)!;
    books.push(sharedBook);
    expect((await db.query("SELECT role,grantee_id FROM account_platform.resource_grants WHERE resource_id=$1 AND granted_by=$2 AND revoked_at IS NULL", [sharedBook, owner])).rows[0]).toEqual({ role: "editor", grantee_id: partner });
    const history = page.getByRole("region", { name: "Lịch sử quyền truy cập" });
    await expect(history.getByRole("listitem")).toHaveCount(1);
    await expect(history).toContainText("Đã cấp editor cho");
    const historyPath = `/api/photobooks/${encodeURIComponent(sharedBook)}/permission-history`;
    const ownerHistory = await page.request.get(historyPath);
    expect(ownerHistory.status()).toBe(200);
    expect(await ownerHistory.json()).toMatchObject({
      totalCount: 1,
      entries: [{
        action: "permission.grant",
        actorId: owner,
        bookId: sharedBook,
        granteeId: partner,
        granteeRole: "editor",
        pageId: null,
      }],
    });
    await partnerPage.goto(`/photobooks/${encodeURIComponent(sharedBook)}`);
    await expect(partnerPage.getByRole("region", { name: "Lịch sử quyền truy cập" })).toHaveCount(0);
    expect((await partnerPage.request.get(historyPath)).status()).toBe(403);
    await expect(partnerPage.getByRole("heading", { name: "Chia sẻ với partner đang hoạt động", exact: true })).toBeVisible();
    const overview = partnerPage.getByRole("region", { name: "Tổng quan photobook" });
    await expect(overview).toContainText("Ấm áp");
    await expect(overview).toContainText("Chủ sách");
    await expect(overview).toContainText("1 trang có thể xem");
    await expect(overview).toContainText("· Chỉnh sửa");
    await expect(overview.locator("p time")).toHaveCount(2);
    await expect(overview).not.toContainText("Phiên bản xuất bản");
    await overview.getByText("Hoạt động gần đây").click();
    await expect(overview.getByText(/Tạo sách ·/)).toBeVisible();
    const coverImage = partnerPage.getByRole("img", { name: "Bìa sách Chia sẻ với partner đang hoạt động" });
    await expect.poll(() => coverImage.evaluate((img: HTMLImageElement) => img.naturalWidth)).toBeGreaterThan(0);
    await partnerPage.goto("/photobooks");
    const editorCard = partnerPage.getByRole("listitem").filter({
      has: partnerPage.getByRole("heading", { name: "Chia sẻ với partner đang hoạt động", exact: true }),
    });
    await expect(editorCard).toContainText("Bản nháp");
    await expect(editorCard).toContainText("· Chỉnh sửa");
    await expect(editorCard).toContainText("1 trang có thể xem");
    await expect(editorCard.locator("p time")).toHaveCount(2);
    await expect(coverImage).toHaveJSProperty("src", new URL(`/api/media/preview/${cover}`, partnerPage.url()).href);
    await db.query("UPDATE account_platform.resource_grants SET revoked_at=clock_timestamp() WHERE resource_id=$1", [cover]);
    await partnerPage.reload();
    await expect(partnerPage.getByRole("heading", { name: "Chia sẻ với partner đang hoạt động", exact: true })).toBeVisible();
    await expect(coverImage).toHaveCount(0);
    await partnerPage.goto(`/photobooks/${sharedBook}`);
    await expect(overview.getByRole("img", { name: "Bìa mặc định" })).toBeVisible();
    for (const path of ["/api/photobooks", `/api/photobooks/${sharedBook}`]) {
      const response = await partnerPage.request.get(path);
      expect(response.status()).toBe(200);
      expect(await response.text()).not.toContain(cover);
    }
  } finally {
    await fetch(storage, { method: "DELETE", headers: storageHeaders });
    if (books.length) await db.query("UPDATE account_platform.resources SET deleted_at=clock_timestamp() WHERE id=ANY($1::uuid[])", [books]);
    await db.query("UPDATE account_platform.sessions SET revoked_at=clock_timestamp() WHERE id=ANY($1::uuid[])", [[ownerSession, partnerSession]]);
    await partnerContext?.close();
    await db.end();
  }
});

async function fixturePair(db: Pool, owner: string, partner: string) {
  const invitation = randomUUID();
  const spaceId = randomUUID();
  await db.query("BEGIN");
  try {
    await db.query("INSERT INTO account_platform.pairing_invitations(id,creator_id,token_hash) VALUES ($1,$2,$3)", [
      invitation,
      owner,
      createHash("sha256").update(randomBytes(32)).digest("hex"),
    ]);
    await db.query(
      "UPDATE account_platform.pairing_invitations SET state='awaiting_confirmation',accepted_by=$2,accepted_at=clock_timestamp() WHERE id=$1",
      [invitation, partner],
    );
    await db.query(
      "UPDATE account_platform.pairing_invitations SET state='consumed',confirmed_at=clock_timestamp(),ended_at=clock_timestamp() WHERE id=$1",
      [invitation],
    );
    await db.query("INSERT INTO account_platform.couple_spaces(id,invitation_id) VALUES ($1,$2)", [spaceId, invitation]);
    await db.query("INSERT INTO account_platform.couple_memberships(space_id,account_id,slot) VALUES ($1,$2,1),($1,$3,2)", [
      spaceId,
      owner,
      partner,
    ]);
    await db.query("COMMIT");
  } catch (error) {
    await db.query("ROLLBACK");
    throw error;
  }
  return spaceId;
}

function fixturePhotos(db: Pool, owner: string, sessionHash: string, mediaIds: string[]) {
  return async (title: string, digest: string) => {
    const mediaId = (
      await db.query(
        "SELECT app_internal.register_media($1,$2,$3,'image/png','media',$4,3,$5) AS id",
        [sessionHash, randomUUID(), title, randomUUID(), digest.repeat(64)],
      )
    ).rows[0].id as string;
    mediaIds.push(mediaId);
    const sourceBinary = (
      await db.query(
        "SELECT id FROM app_internal.binary_objects WHERE resource_id=$1 AND purpose='original'",
        [mediaId],
      )
    ).rows[0].id as string;
    const variantId = randomUUID();
    await db.query(
      `INSERT INTO media_library.media_variants(id,media_id,source_binary_id,created_by,begin_command_id,expected_media_version,recipe,mime_type,state,byte_size,sha256,ready_at)
       VALUES ($1,$2,$3,$4,$5,1,'{}','image/png','ready',68,$6,clock_timestamp())`,
      [variantId, mediaId, sourceBinary, owner, randomUUID(), digest.repeat(64)],
    );
    await db.query(
      `INSERT INTO app_internal.binary_objects(id,resource_id,purpose,bucket,object_key,byte_size,sha256)
       VALUES ($1,$2,'variant','media',$3,68,$4)`,
      [variantId, mediaId, randomUUID(), digest.repeat(64)],
    );
    return { id: mediaId, variantId, title };
  };
}

test("PB-06 Simple template preserves Advanced layers, shared text and photo history", async ({ page, context, browser }) => {
  const db = new Pool({
    host: "127.0.0.1", port: 55432, database: process.env.OURSPACE_E2E_DATABASE ?? "ourspace",
    user: "ourspace_owner", password: readFileSync(".local/db-password", "utf8").trim(), max: 1,
  });
  const owner = randomUUID();
  const session = randomUUID();
  const token = randomBytes(32).toString("base64url");
  const hash = createHash("sha256").update(token).digest("hex");
  const mediaIds: string[] = [];
  const partner = randomUUID();
  const peerSession = randomUUID();
  const peerToken = randomBytes(32).toString("base64url");
  const peerContext = await browser.newContext();
  const peer = await peerContext.newPage();
  let bookId = "";
  try {
    await db.query("INSERT INTO account_platform.accounts(id,state) VALUES ($1,'active')", [owner]);
    await db.query("INSERT INTO account_platform.sessions(id,account_id,token_hash,expires_at) VALUES ($1,$2,$3,now()+interval '1 hour')",
      [session, owner, hash]);
    await db.query("INSERT INTO account_platform.accounts(id,state) VALUES ($1,'active')", [partner]);
    await db.query("INSERT INTO account_platform.sessions(id,account_id,token_hash,expires_at) VALUES ($1,$2,$3,now()+interval '1 hour')",
      [peerSession, partner, createHash("sha256").update(peerToken).digest("hex")]);
    const space = await fixturePair(db, owner, partner);
    const template = getPhotobookTemplate("one-hero-photo")!;
    bookId = (await db.query(
      "SELECT app_internal.register_photobook_with_presentation($1,$2,'Simple',NULL,'portrait','classic',$3,'private',$4::jsonb,NULL::uuid) AS id",
      [hash, randomUUID(), template.id, JSON.stringify(template.elements)],
    )).rows[0].id;
    const grant = async (resource: string, role: "editor" | "viewer") => db.query(
      "INSERT INTO account_platform.resource_grants(id,resource_id,granted_by,grantee_id,space_id,role) VALUES ($1,$2,$3,$4,$5,$6)",
      [randomUUID(), resource, owner, partner, space, role],
    );
    await grant(bookId, "editor");
    const extra = { ...template.elements[0], id: randomUUID(), layout: { x: 0.2, y: 0.1, width: 0.25, height: 0.2 } };
    const pageId = (await db.query(
      "UPDATE photobooks.pages SET content=jsonb_set(content,'{elements}',(content->'elements')||$2::jsonb) WHERE book_id=$1 RETURNING id",
      [bookId, JSON.stringify([extra])],
    )).rows[0].id;
    const readPage = async () => (await db.query("SELECT content,version FROM photobooks.pages WHERE id=$1", [pageId])).rows[0];
    const before = await readPage();
    const [photo, title, caption] = before.content.elements;
    expect(before.content.templateSlotIds).toEqual([photo.id, title.id, caption.id]);
    const makeMedia = fixturePhotos(db, owner, hash, mediaIds);
    const first = await makeMedia("Bờ biển", "b");
    const second = await makeMedia("Hoàng hôn", "d");
    await context.addCookies([
      { name: "ourspace_session", value: `${session}:${token}`, url: "http://127.0.0.1:3103", httpOnly: true, sameSite: "Lax" },
    ]);
    await page.route("**/api/media/variants/*", (route) =>
      route.fulfill({ status: 200, contentType: "image/png", body: Buffer.from("iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mP8/x8AAwMCAO+/Wl8AAAAASUVORK5CYII=", "base64") }),
    );
    await page.goto(`/photobooks/${bookId}`);
    const enter = page.getByRole("button", { name: "Chỉnh sửa theo mẫu" });
    await enter.click();
    const simple = page.getByRole("region", { name: "Chỉnh sửa theo mẫu" });
    const slots = simple.getByRole("group", { name: "Các ô trong mẫu" });
    const advanced = simple.getByRole("button", { name: "Mở bố cục nâng cao" });
    await expect(slots.getByRole("button")).toHaveCount(3);
    await expect(simple.locator(`[data-reader-canvas] [data-element-id="${extra.id}"]`)).toBeVisible();
    await advanced.click();
    await enter.click();
    expect(await readPage()).toEqual(before);
    await slots.getByRole("button", { name: /Chữ 1/ }).click();
    const box = simple.getByLabel("Nội dung lớp văn bản");
    await expect(box).toBeEditable();
    await peerContext.addCookies([
      { name: "ourspace_session", value: `${peerSession}:${peerToken}`, url: "http://127.0.0.1:3103", httpOnly: true, sameSite: "Lax" },
    ]);
    await peer.goto(`/photobooks/${bookId}`);
    await peer.getByRole("button", { name: "Chỉnh sửa theo mẫu" }).click();
    await peer.getByRole("button", { name: /Chữ 1 Sửa chữ/ }).click();
    const peerBox = peer.getByLabel("Nội dung lớp văn bản");
    await expect(peerBox).toBeEditable();
    const editedTitle = "Mùa hè bên biển";
    const savedText = async (value: string) => {
      await expect(peerBox).toHaveValue(value);
      await expect.poll(async () => (await readPage()).content.elements[1].text).toBe(value);
      await expect(simple.locator('[data-canvas-text-status="saved"]')).toBeVisible();
    };
    await box.fill(editedTitle);
    await savedText(editedTitle);
    await simple.getByRole("button", { name: "Hoàn tác chữ của tôi" }).click();
    await savedText(title.text);
    await simple.getByRole("button", { name: "Làm lại chữ của tôi" }).click();
    await savedText(editedTitle);
    await simple.getByLabel("Cỡ chữ (px)").fill("27");
    await expect(advanced).toBeDisabled();
    const fontSize = async () => (await readPage()).content.elements[1].typography.fontSize;
    await peer.getByLabel("Cỡ chữ (px)").fill("29");
    await peer.getByRole("button", { name: "Lưu kiểu chữ" }).click();
    await expect.poll(fontSize).toBe(29);
    await expect(peer.getByLabel("Cỡ chữ (px)")).toBeEnabled();
    await simple.getByRole("button", { name: "Lưu kiểu chữ" }).click();
    await expect(simple.getByText(/Kiểu chữ đã thay đổi ở nơi khác/)).toBeVisible();
    expect(await fontSize()).toBe(29);
    await expect(simple.getByLabel("Cỡ chữ (px)")).toHaveValue("27");
    page.once("dialog", (dialog) => dialog.accept());
    await simple.getByRole("button", { name: "Bỏ thay đổi kiểu chữ" }).click();
    await expect(simple.getByLabel("Cỡ chữ (px)")).toHaveValue("29");
    await simple.getByLabel("Cỡ chữ (px)").fill("27");
    await simple.getByRole("button", { name: "Lưu kiểu chữ" }).click();
    await expect.poll(async () => (await readPage()).content.elements[1].typography.fontSize).toBe(27);
    await expect(advanced).toBeEnabled();
    const styled = await readPage();
    expect(styled.content.elements).toEqual([
      photo, { ...title, text: editedTitle, typography: { ...title.typography, fontSize: 27 } }, caption, extra,
    ]);
    await slots.getByRole("button", { name: /Ảnh 1/ }).click();
    const picker = simple.getByText("Chọn ảnh thư viện cho ô Ảnh 1", { exact: true });
    const choosePhoto = async (name: string, confirm: boolean) => {
      const button = simple.getByRole("listitem").filter({ hasText: name }).getByRole("button", { name: "Dùng ảnh cho ô này" });
      if (!(await picker.locator("..").evaluate((node) => node.hasAttribute("open")))) await picker.click();
      page.once("dialog", (dialog) => confirm ? dialog.accept() : dialog.dismiss());
      await button.click();
    };
    await choosePhoto(first.title, false);
    expect(await readPage()).toEqual(styled);
    const endpoint = `**/api/photobooks/${bookId}/pages/${pageId}/template/photo`;
    const denied = page.waitForResponse(endpoint);
    await choosePhoto(first.title, true);
    expect((await denied).status()).toBe(403);
    await expect(simple.getByText(/Không thể dùng ảnh này/)).toBeVisible();
    expect(await readPage()).toEqual(styled);
    await grant(first.id, "viewer");
    await grant(second.id, "viewer");
    const commands: string[] = [];
    await page.route(endpoint, async (route) => {
      commands.push(route.request().postDataJSON().commandId);
      if (commands.length !== 1) return route.continue();
      const saved = await route.fetch();
      expect(saved.status()).toBe(200);
      await route.abort("failed");
    });
    await choosePhoto(first.title, true);
    await simple.getByRole("button", { name: "Thử lại đúng lệnh đổi ảnh" }).click();
    const assertImage = async (media: typeof first, delta: number) => {
      await expect(advanced).toBeEnabled();
      await expect(simple.locator(`[data-reader-canvas] [data-element-id="${photo.id}"] img`)).toHaveAttribute("src", new RegExp(media.variantId));
      const current = await readPage();
      expect(Number(current.version)).toBe(Number(styled.version) + delta);
      const expected = { ...photo, type: "image", mediaId: media.id, variantId: media.variantId };
      delete expected.shape;
      delete expected.fillColor;
      expect(current.content).toEqual({ ...styled.content, elements: [expected, ...styled.content.elements.slice(1)] });
      expect((await db.query(
        "SELECT media_id,variant_id FROM media_library.media_usage_links WHERE consumer_resource_id=$1 AND placement_id=$2 AND revoked_at IS NULL",
        [pageId, photo.id],
      )).rows).toEqual([{ media_id: media.id, variant_id: media.variantId }]);
    };
    await assertImage(first, 1);
    expect(commands).toEqual([expect.any(String), commands[0]]);
    await choosePhoto(second.title, true);
    await assertImage(second, 2);
    await simple.getByRole("button", { name: "Hoàn tác Canvas" }).click();
    await assertImage(first, 3);
    await simple.getByRole("button", { name: "Làm lại Canvas" }).click();
    await assertImage(second, 4);
    await advanced.click();
    await expect(enter).toBeVisible();
    await page.reload();
    await enter.click();
    await assertImage(second, 4);
    await expect(page.locator(`[data-pdf-image="${pageId}:${photo.id}"]`)).toHaveAttribute("src", new RegExp(second.variantId));
    await expect(page.locator(`[data-pdf-element="${title.id}"]`)).toHaveText(editedTitle);
  } finally {
    await peerContext.close();
    await page.goto("about:blank");
    if (bookId) await db.query("UPDATE account_platform.resources SET deleted_at=clock_timestamp() WHERE id=ANY($1::uuid[])", [[bookId, ...mediaIds]]);
    await db.query("UPDATE account_platform.sessions SET revoked_at=clock_timestamp() WHERE id IN ($1,$2)", [session, peerSession]);
    await db.end();
  }
});

test("Photobook PB-08 template library previews and creates a persisted Page", async ({ page, context }) => {
  const db = new Pool({
    host: "127.0.0.1",
    port: 55432,
    database: process.env.OURSPACE_E2E_DATABASE ?? "ourspace",
    user: "ourspace_owner",
    password: readFileSync(".local/db-password", "utf8").trim(),
    max: 1,
  });
  const owner = randomUUID();
  const partner = randomUUID();
  const session = randomUUID();
  const sessionToken = randomBytes(32).toString("base64url");
  const sessionHash = createHash("sha256").update(sessionToken).digest("hex");
  let bookId = "";
  try {
    await db.query("INSERT INTO account_platform.accounts(id,state) VALUES ($1,'active'),($2,'active')", [owner, partner]);
    await db.query(
      "INSERT INTO account_platform.sessions(id,account_id,token_hash,expires_at) VALUES ($1,$2,$3,now()+interval '1 hour')",
      [session, owner, sessionHash],
    );
    await fixturePair(db, owner, partner);
    await context.addCookies([
      {
        name: "ourspace_session",
        value: `${session}:${sessionToken}`,
        url: "http://127.0.0.1:3103",
        httpOnly: true,
        sameSite: "Lax",
      },
    ]);
    bookId = (
      await db.query(
        "SELECT app_internal.register_photobook($1,$2,'PB-08 template test',NULL,'portrait') AS id",
        [sessionHash, randomUUID()],
      )
    ).rows[0].id as string;
    const openingPageId = (await db.query("SELECT id FROM photobooks.pages WHERE book_id=$1", [bookId])).rows[0].id as string;
    const preservedElementId = randomUUID();
    await db.query(
      "UPDATE photobooks.pages SET content=jsonb_build_object('elements',jsonb_build_array(jsonb_build_object('id',$2::text,'type','text','role','canvas','text',$3::text,'layout',jsonb_build_object('x',0.1,'y',0.1,'width',0.8,'height',0.2)))) WHERE id=$1",
      [openingPageId, preservedElementId, "Nội dung cần giữ nguyên"],
    );
    const openingBefore = (
      await db.query("SELECT content,version FROM photobooks.pages WHERE id=$1", [openingPageId])
    ).rows[0] as { content: unknown; version: number };
    let templatePageCreateRequests = 0;
    page.on("request", (request) => {
      if (request.url().endsWith(`/api/photobooks/${bookId}/pages`) && request.method() === "POST") {
        templatePageCreateRequests += 1;
      }
    });

    await page.goto(`/photobooks/${encodeURIComponent(bookId)}`);
    await expect(page.getByRole("heading", { name: "PB-08 template test" })).toBeVisible();
    await page.getByRole("button", { name: "Thư viện mẫu" }).click();
    const dialog = page.getByRole("dialog", { name: "Thư viện mẫu trang" });
    await expect(dialog).toBeVisible();
    await expect(dialog.getByRole("button")).toHaveCount(13);
    await dialog.getByRole("button", { name: /Four-Photo Grid/ }).click();
    await expect(dialog.getByRole("button", { name: "Thêm trang mới từ mẫu" })).toBeDisabled();
    await expect(dialog.getByText("Mẫu này dành cho khổ ngang", { exact: false })).toBeVisible();
    await dialog.getByRole("button", { name: /One Hero Photo/ }).click();
    await expect(dialog.getByTestId("template-preview-one-hero-photo")).toHaveCount(2);
    await dialog.getByRole("button", { name: "Xem trước thay đổi trên trang hiện tại" }).click();
    const comparison = dialog.getByRole("region", { name: "So sánh mẫu với trang hiện tại" });
    await expect(comparison.getByText("Nội dung cần giữ nguyên", { exact: true })).toBeVisible();
    await expect(comparison.getByText("One Hero Photo", { exact: true })).toBeVisible();
    await expect(comparison.getByText(/Thay template sẽ gỡ các lớp hiện tại/)).toBeVisible();
    await expect(comparison.getByRole("button", { name: "Thay template trên trang hiện tại" })).toBeDisabled();
    await comparison.getByRole("button", { name: "Hủy xem trước" }).click();
    expect(templatePageCreateRequests).toBe(0);
    const afterPreview = (
      await db.query("SELECT content,version FROM photobooks.pages WHERE id=$1", [openingPageId])
    ).rows[0];
    expect(afterPreview).toEqual(openingBefore);
    await dialog.getByRole("button", { name: "Xem trước thay đổi trên trang hiện tại" }).click();
    const confirmedComparison = dialog.getByRole("region", { name: "So sánh mẫu với trang hiện tại" });
    await confirmedComparison.getByRole("checkbox").check();
    const replacement = page.waitForResponse(
      (response) => response.url().endsWith(`/api/photobooks/${bookId}/pages/${openingPageId}/template`) && response.request().method() === "POST",
    );
    await confirmedComparison.getByRole("button", { name: "Thay template trên trang hiện tại" }).click();
    expect((await replacement).status()).toBe(200);
    const replacedPage = (await db.query("SELECT content,version FROM photobooks.pages WHERE id=$1", [openingPageId])).rows[0] as { content: { templateId: string; elements: Array<Record<string, unknown>> }; version: number };
    expect(replacedPage.content.templateId).toBe("one-hero-photo");
    expect(replacedPage.content.elements).toHaveLength(3);
    expect(Number(replacedPage.version)).toBe(Number(openingBefore.version) + 1);
    await page.getByRole("button", { name: "Khôi phục nội dung trước khi thay template" }).click();
    await expect.poll(async () => Number((await db.query("SELECT content,version FROM photobooks.pages WHERE id=$1", [openingPageId])).rows[0].version)).toBe(Number(openingBefore.version) + 2);
    const restoredPage = (await db.query("SELECT content,version FROM photobooks.pages WHERE id=$1", [openingPageId])).rows[0] as { content: unknown; version: number };
    expect(restoredPage.content).toEqual(openingBefore.content);
    expect(Number(restoredPage.version)).toBe(Number(openingBefore.version) + 2);
    await page.getByRole("button", { name: "Thư viện mẫu" }).click();
    await expect(dialog).toBeVisible();
    const created = page.waitForResponse(
      (response) =>
        response.url().endsWith(`/api/photobooks/${bookId}/pages`) && response.request().method() === "POST",
    );
    await dialog.getByRole("button", { name: "Thêm trang mới từ mẫu" }).click();
    expect((await created).status()).toBe(201);

    const savedPage = (
      await db.query(
        "SELECT id,content FROM photobooks.pages WHERE book_id=$1 AND page_order=2",
        [bookId],
      )
    ).rows[0] as { id: string; content: { templateId: string; elements: Array<Record<string, unknown>> } };
    expect(savedPage.content.templateId).toBe("one-hero-photo");
    expect(savedPage.content.elements).toHaveLength(3);
    expect(savedPage.content.elements.every((element) => typeof element.id === "string")).toBe(true);
    expect(savedPage.content.elements.every((element) => !("mediaId" in element) && !("variantId" in element))).toBe(true);
    expect(templatePageCreateRequests).toBe(1);
    const openingAfter = (await db.query("SELECT content,version FROM photobooks.pages WHERE id=$1", [openingPageId])).rows[0];
    expect(openingAfter.content).toEqual(openingBefore.content);
    expect(Number(openingAfter.version)).toBe(Number(openingBefore.version) + 2);

    await page.reload();
    await expect(page.getByRole("heading", { name: "Quản lý trang" }).locator("xpath=../..").getByText("Trang 2: Page mới", { exact: true })).toBeVisible();
    await page.getByRole("button", { name: "Mở trang 2 trong trình sửa" }).click();
    await expect(page.getByRole("heading", { name: "Page mới", exact: true })).toBeVisible();
    await expect(page.locator(`[data-element-type="shape"]`)).toHaveCount(1);
    await expect(page.getByRole("article", { name: "Trang 2: Page mới" }).getByText("Một khoảnh khắc đáng nhớ", { exact: true })).toBeVisible();
    page.once("dialog", (dialog) => dialog.accept());
    const published = page.waitForResponse(
      (response) => response.url().endsWith(`/api/photobooks/${bookId}/publish`) && response.request().method() === "POST",
    );
    await page.getByRole("button", { name: "Xuất bản", exact: true }).click();
    expect((await published).status()).toBe(201);
    await expect(page.getByText("PUBLISHED READER", { exact: false })).toBeVisible();
    await expect(page.getByRole("heading", { name: "Page mới", exact: true })).toBeVisible();
    const pdfPages = page.locator("[data-pdf-page]");
    await expect(pdfPages).toHaveCount(2);
    await expect(page.getByRole("article", { name: "Trang 2: Page mới" }).getByText("Một khoảnh khắc đáng nhớ", { exact: true })).toBeVisible();
  } finally {
    if (bookId) await db.query("UPDATE account_platform.resources SET deleted_at=clock_timestamp() WHERE id=$1", [bookId]);
    await db.query("UPDATE account_platform.sessions SET revoked_at=clock_timestamp() WHERE id=$1", [session]);
    await db.end();
  }
});
test("Photobook media picker requires explicit privacy choices and honors revocation", async ({ page, context, browser }) => {
  const db = new Pool({
    host: "127.0.0.1",
    port: 55432,
    database: process.env.OURSPACE_E2E_DATABASE ?? "ourspace",
    user: "ourspace_owner",
    password: readFileSync(".local/db-password", "utf8").trim(),
    max: 1,
  });
  const owner = randomUUID();
  const partner = randomUUID();
  const sessions = [randomUUID(), randomUUID()];
  const tokens = [randomBytes(32).toString("base64url"), randomBytes(32).toString("base64url")];
  const hashes = tokens.map((value) => createHash("sha256").update(value).digest("hex"));
  const invitation = randomUUID();
  const spaceId = randomUUID();
  const partnerContext = await browser.newContext();
  const partnerPage = await partnerContext.newPage();
  let bookId = "";
  const mediaIds: string[] = [];
  try {
    await db.query("INSERT INTO account_platform.accounts(id,state) VALUES ($1,'active'),($2,'active')", [owner, partner]);
    await db.query(
      "INSERT INTO account_platform.sessions(id,account_id,token_hash,expires_at) VALUES ($1,$2,$3,now()+interval '1 hour'),($4,$5,$6,now()+interval '1 hour')",
      [sessions[0], owner, hashes[0], sessions[1], partner, hashes[1]],
    );
    await db.query("BEGIN");
    try {
      await db.query(
        "INSERT INTO account_platform.pairing_invitations(id,creator_id,token_hash) VALUES ($1,$2,$3)",
        [invitation, owner, createHash("sha256").update(randomBytes(32)).digest("hex")],
      );
      await db.query(
        "UPDATE account_platform.pairing_invitations SET state='awaiting_confirmation',accepted_by=$2,accepted_at=clock_timestamp() WHERE id=$1",
        [invitation, partner],
      );
      await db.query(
        "UPDATE account_platform.pairing_invitations SET state='consumed',confirmed_at=clock_timestamp(),ended_at=clock_timestamp() WHERE id=$1",
        [invitation],
      );
      await db.query("INSERT INTO account_platform.couple_spaces(id,invitation_id) VALUES ($1,$2)", [spaceId, invitation]);
      await db.query(
        "INSERT INTO account_platform.couple_memberships(space_id,account_id,slot) VALUES ($1,$2,1),($1,$3,2)",
        [spaceId, owner, partner],
      );
      await db.query("COMMIT");
    } catch (error) {
      await db.query("ROLLBACK");
      throw error;
    }
    bookId = (
      await db.query(
        "SELECT app_internal.register_photobook($1,$2,'Explicit media choices',NULL,'portrait') AS id",
        [hashes[0], randomUUID()],
      )
    ).rows[0].id as string;
    const pageId = (
      await db.query("SELECT id FROM photobooks.pages WHERE book_id=$1 ORDER BY page_order LIMIT 1", [bookId])
    ).rows[0].id as string;
    await db.query(
      "INSERT INTO account_platform.resource_grants(id,resource_id,granted_by,grantee_id,space_id,role) VALUES ($1,$2,$3,$4,$5,'viewer')",
      [randomUUID(), bookId, owner, partner, spaceId],
    );

    const makeMedia = fixturePhotos(db, owner, hashes[0], mediaIds);
    const existing = await makeMedia("Explicit share existing", "a");
    const copySource = await makeMedia("Explicit shared copy", "c");
    await context.addCookies([
      { name: "ourspace_session", value: `${sessions[0]}:${tokens[0]}`, url: "http://127.0.0.1:3103", httpOnly: true, sameSite: "Lax" },
    ]);
    await partnerContext.addCookies([
      { name: "ourspace_session", value: `${sessions[1]}:${tokens[1]}`, url: "http://127.0.0.1:3103", httpOnly: true, sameSite: "Lax" },
    ]);
    await page.route("**/api/media/variants/*", (route) =>
      route.fulfill({ status: 200, contentType: "image/png", body: Buffer.from("iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mP8/x8AAwMCAO+/Wl8AAAAASUVORK5CYII=", "base64") }),
    );
    await page.goto(`/photobooks/${bookId}`);
    await page.getByText("Thêm ảnh từ thư viện", { exact: true }).click();
    const existingCard = page.getByRole("listitem").filter({ hasText: existing.title });
    await expect(existingCard).toBeVisible();
    const directPlace = page.waitForResponse((response) =>
      response.url().endsWith(`/api/photobooks/${bookId}/pages/${pageId}/media`) && response.request().method() === "POST",
    );
    await existingCard.getByRole("button", { name: "Thêm vào trang" }).click();
    expect((await directPlace).status()).toBe(403);
    const choice = page.getByRole("group", { name: "Quyết định quyền riêng tư cho ảnh" });
    await expect(choice).toBeVisible();
    await page.setViewportSize({ width: 1280, height: 900 });
    await choice.getByRole("button", { name: "Giữ riêng tư", exact: true }).click();
    await expect(page.getByText("Ảnh vẫn riêng tư; chưa chia sẻ hoặc thêm ảnh này vào trang.", { exact: true })).toBeVisible();
    expect((await db.query("SELECT app_internal.can_read_resource($1,$2) AS can_read", [hashes[1], existing.id])).rows[0].can_read).toBe(false);
    expect((await db.query("SELECT count(*)::int AS count FROM media_library.media_usage_links WHERE media_id=$1 AND revoked_at IS NULL", [existing.id])).rows[0].count).toBe(0);

    const retryChoice = page.waitForResponse((response) =>
      response.url().endsWith(`/api/photobooks/${bookId}/pages/${pageId}/media`) && response.request().method() === "POST",
    );
    await existingCard.getByRole("button", { name: "Thêm vào trang" }).click();
    expect((await retryChoice).status()).toBe(403);
    const shareExisting = page.waitForResponse((response) =>
      response.url().endsWith(`/api/photobooks/${bookId}/pages/${pageId}/media/share`) && response.request().method() === "POST",
    );
    await page.getByRole("group", { name: "Quyết định quyền riêng tư cho ảnh" })
      .getByRole("button", { name: "Chia sẻ ảnh gốc với người đọc trang", exact: true }).click();
    expect((await shareExisting).status()).toBe(201);
    expect((await db.query("SELECT app_internal.can_read_resource($1,$2) AS can_read", [hashes[1], existing.id])).rows[0].can_read).toBe(true);

    await page.reload();
    await page.getByText("Thêm ảnh từ thư viện", { exact: true }).click();
    const copyCard = page.getByRole("listitem").filter({ hasText: copySource.title });
    await expect(copyCard).toBeVisible();
    const copyPrompt = page.waitForResponse((response) =>
      response.url().endsWith(`/api/photobooks/${bookId}/pages/${pageId}/media`) && response.request().method() === "POST",
    );
    await copyCard.getByRole("button", { name: "Thêm vào trang" }).click();
    expect((await copyPrompt).status()).toBe(403);
    await page.setViewportSize({ width: 390, height: 844 });
    await page.getByRole("group", { name: "Quyết định quyền riêng tư cho ảnh" })
      .getByRole("button", { name: "Tạo bản sao chia sẻ", exact: true }).click();
    await expect(page.getByText("Đã tạo bản sao chia sẻ và thêm vào trang; ảnh gốc vẫn riêng tư.", { exact: true })).toBeVisible();
    await expect(page.locator("html")).toHaveJSProperty("scrollWidth", await page.locator("html").evaluate((node) => node.clientWidth));
    const elements = (await db.query("SELECT content->'elements' AS elements FROM photobooks.pages WHERE id=$1", [pageId])).rows[0].elements as Array<{ id: string; mediaId: string; variantId: string | null }>;
    const copyElement = elements.find((element) => element.mediaId !== existing.id && element.mediaId !== copySource.id);
    expect(copyElement).toBeDefined();
    expect(copyElement?.variantId).toBeNull();
    await expect(
      page.getByRole("button", { name: "Xuất bản", exact: true }),
    ).toBeEnabled();
    const copyId = copyElement!.mediaId;
    const existingElement = elements.find((element) => element.mediaId === existing.id);
    expect(existingElement).toBeDefined();
    const existingElementId = existingElement!.id;
    expect((await db.query("SELECT source_media_id FROM media_library.media_copy_sources WHERE copy_id=$1", [copyId])).rows[0].source_media_id).toBe(copySource.id);
    expect((await db.query("SELECT app_internal.can_read_resource($1,$2) AS can_read", [hashes[1], copySource.id])).rows[0].can_read).toBe(false);
    expect((await db.query("SELECT app_internal.can_read_resource($1,$2) AS can_read", [hashes[1], copyId])).rows[0].can_read).toBe(true);

    const imageHistory = async (name: string, method: "DELETE" | "POST", path: string) => {
      const [result] = await Promise.all([
        page.waitForResponse((r) => r.url().endsWith(path) && r.request().method() === method, { timeout: 15_000 }),
        page.getByRole("button", { name, exact: true }).click(),
      ]);
      expect(result.status(), name).toBe(200);
      await expect(page.getByRole("button", { name: "Xuất bản", exact: true })).toBeEnabled();
      return result.request().postDataJSON();
    };
    const readImages = async () => (await db.query("SELECT content->'elements' AS elements FROM photobooks.pages WHERE id=$1", [pageId])).rows[0].elements;
    const activeImages = async (id: string) => (await db.query(
      "SELECT count(*)::int AS count FROM media_library.media_usage_links WHERE consumer_resource_id=$1 AND placement_id=$2 AND revoked_at IS NULL",
      [pageId, id],
    )).rows[0].count;
    const removedCopy = await imageHistory("Hoàn tác Canvas", "DELETE", "/media/" + copyElement!.id);
    expect(await activeImages(copyElement!.id)).toBe(0);
    expect(await readImages()).toEqual([existingElement]);
    const restoredCopy = await imageHistory("Làm lại Canvas", "POST", "/elements/restore");
    expect(restoredCopy.deleteCommandId).toBe(removedCopy.commandId);
    expect(await activeImages(copyElement!.id)).toBe(1);
    expect(await readImages()).toEqual(elements);
    expect((await db.query("SELECT source_media_id FROM media_library.media_copy_sources WHERE copy_id=$1", [copyId])).rows[0].source_media_id).toBe(copySource.id);
    expect((await db.query("SELECT app_internal.can_read_resource($1,$2) AS can_read", [hashes[1], copySource.id])).rows[0].can_read).toBe(false);

    // Lose the successful response while removing the first of two images.
    let lostUnlink = "";
    await page.route("**/media/" + existingElementId, async (route) => {
      lostUnlink = route.request().postDataJSON().commandId;
      expect((await route.fetch()).status()).toBe(200);
      await route.abort("failed");
    }, { times: 1 });
    page.once("dialog", (dialog) => dialog.accept());
    await page.getByRole("button", { name: "Gỡ ảnh khỏi trang 1" }).click();
    const replayUnlink = await imageHistory("Thử lại đúng lệnh thay đổi lớp", "DELETE", "/media/" + existingElementId);
    expect(replayUnlink.commandId).toBe(lostUnlink);
    expect(await activeImages(existingElementId)).toBe(0);
    expect(await readImages()).toEqual([copyElement]);
    await imageHistory("Hoàn tác Canvas", "POST", "/elements/restore");
    expect(await readImages()).toEqual(elements);
    expect(await activeImages(existingElementId)).toBe(1);
    expect(await activeImages(copyElement!.id)).toBe(1);


    page.once("dialog", (dialog) => dialog.accept());
    const publishResponse = page.waitForResponse((response) =>
      response.url().endsWith(`/api/photobooks/${bookId}/publish`) && response.request().method() === "POST",
    );
    await page.getByRole("button", { name: "Xuất bản", exact: true }).click();
    expect((await publishResponse).status()).toBe(201);

    await partnerPage.route("**/api/media/variants/*", (route) =>
      route.fulfill({ status: 200, contentType: "image/png", body: Buffer.from("iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mP8/x8AAwMCAO+/Wl8AAAAASUVORK5CYII=", "base64") }),
    );
    await partnerPage.route(`**/api/media/preview/${copyId}`, (route) =>
      route.fulfill({ status: 200, contentType: "image/png", body: Buffer.from("iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mP8/x8AAwMCAO+/Wl8AAAAASUVORK5CYII=", "base64") }),
    );
    await partnerPage.goto(`/photobooks/${bookId}`);
    await expect(partnerPage.getByRole("heading", { name: "Explicit media choices" })).toBeVisible();
    await expect(partnerPage.getByRole("img", { name: "Ảnh trong photobook" })).toHaveCount(2);
    const imageReader = partnerPage.locator("[data-reader-canvas]");
    await expect(imageReader).toHaveAttribute("data-orientation", "portrait");
    await expect(imageReader.locator('[data-element-type="image"]')).toHaveCount(2);
    await expect(imageReader.getByRole("img").first()).toHaveCSS("object-fit", "cover");
    await imageReader.evaluate(async (node) => {
      await Promise.all(node.parentElement?.parentElement?.getAnimations().map((animation) => animation.finished) ?? []);
    });
    const portraitReaderBox = await imageReader.boundingBox();
    expect(portraitReaderBox!.width / portraitReaderBox!.height).toBeCloseTo(0.707, 2);
    const partnerMedia = await partnerPage.evaluate(async () => {
      const response = await fetch("/api/media/picker", { cache: "no-store" });
      return response.ok ? (await response.json() as { media: Array<{ id: string }> }).media.map((item) => item.id) : [];
    });
    expect(partnerMedia).toContain(existing.id);
    expect(partnerMedia).toContain(copyId);
    expect(partnerMedia).not.toContain(copySource.id);

    const partnerPageVersion = Number((await db.query("SELECT version FROM photobooks.pages WHERE id=$1", [pageId])).rows[0].version);
    const unauthorizedShareStatus = await partnerPage.evaluate(async (input) => {
      const response = await fetch(`/api/photobooks/${input.bookId}/pages/${input.pageId}/media/share`, {
        method: "POST",
        credentials: "same-origin",
        headers: { "Content-Type": "application/json" },
        body: JSON.stringify({
          commandId: crypto.randomUUID(),
          expectedVersion: input.expectedVersion,
          elementId: input.elementId,
          mediaId: input.mediaId,
          variantId: input.variantId,
          shareMode: "share_existing",
          confirmed: true,
        }),
      });
      return response.status;
    }, { bookId, pageId, expectedVersion: partnerPageVersion, elementId: randomUUID(), mediaId: existing.id, variantId: existing.variantId });
    expect(unauthorizedShareStatus).toBe(403);
    await partnerPage.unroute("**/api/media/variants/*");
    await db.query(
      "UPDATE account_platform.resource_grants SET revoked_at=clock_timestamp() WHERE resource_id=$1 AND grantee_id=$2 AND revoked_at IS NULL",
      [existing.id, partner],
    );
    await partnerPage.reload();
    await expect(partnerPage.locator(`[data-reader-canvas] [data-element-id="${existingElementId}"]`)).toHaveCount(0);
    await expect(partnerPage.locator(`[data-reader-canvas] [data-element-id="${copyElement!.id}"]`)).toHaveCount(1);
    await expect(partnerPage.locator('[data-reader-canvas] [data-element-type="image"]')).toHaveCount(1);
    expect((await db.query("SELECT app_internal.can_read_resource($1,$2) AS can_read", [hashes[1], existing.id])).rows[0].can_read).toBe(false);
  } finally {
    await db.query("UPDATE account_platform.sessions SET revoked_at=clock_timestamp() WHERE id=ANY($1::uuid[])", [sessions]);
    if (bookId) await db.query("UPDATE account_platform.resources SET deleted_at=clock_timestamp() WHERE id=$1", [bookId]);
    if (mediaIds.length) await db.query("UPDATE account_platform.resources SET deleted_at=clock_timestamp() WHERE id=ANY($1::uuid[])", [mediaIds]);
    await partnerContext.close();
    await db.end();
  }
});

test("two authorized Photobook sessions sync durable edits and stop after revoke", async ({ browser }) => {
  test.setTimeout(300_000);
  const db = new Pool({
    host: "127.0.0.1",
    port: 55432,
    database: process.env.OURSPACE_E2E_DATABASE ?? "ourspace",
    user: "ourspace_owner",
    password: readFileSync(".local/db-password", "utf8").trim(),
    max: 2,
  });
  const owner = randomUUID();
  const editor = randomUUID();
  const ownerSession = randomUUID();
  const editorSession = randomUUID();
  const ownerToken = randomBytes(32).toString("base64url");
  const editorToken = randomBytes(32).toString("base64url");
  const ownerSessionHash = createHash("sha256").update(ownerToken).digest("hex");
  const editorSessionHash = createHash("sha256").update(editorToken).digest("hex");
  const ownerContext = await browser.newContext();
  const editorContext = await browser.newContext();
  const ownerPage = await ownerContext.newPage();
  const editorPage = await editorContext.newPage();
  let ownerCollaborationWebSocket: import("@playwright/test").WebSocketRoute | undefined;
  const editorBookReadResponses: number[] = [];
  let holdDurableAcks = false;
  let holdEditorDurableAcks = false;
  let holdClientUpdates = false;
  const heldDurableAcks: Array<{ route: import("@playwright/test").WebSocketRoute; message: string | Buffer }> = [];
  const heldEditorDurableAcks: Array<{ route: import("@playwright/test").WebSocketRoute; message: string | Buffer }> = [];
  const heldClientUpdates: Array<{ route: import("@playwright/test").WebSocketRoute; message: string | Buffer }> = [];
  await ownerPage.routeWebSocket(() => true, (socket) => {
    const server = socket.connectToServer();
    socket.onMessage((message) => {
      if (Buffer.isBuffer(message)) {
        try {
          const decoder = createDecoder(new Uint8Array(message));
          const documentName = readVarString(decoder);
          if (documentName.startsWith(`photobook:${bookId}:page:`))
            ownerCollaborationWebSocket = socket;
        } catch {
          // Other Hocuspocus frames do not identify a collaboration document.
        }
      }
      if (holdClientUpdates) {
        heldClientUpdates.push({ route: server, message });
        return;
      }
      server.send(message);
    });
    server.onMessage((message) => {
      let durableAck = false;
      if (Buffer.isBuffer(message)) {
        try {
          const decoder = createDecoder(new Uint8Array(message));
          readVarString(decoder);
          if (readVarUint(decoder) === 5) {
            const payload = JSON.parse(readVarString(decoder)) as { type?: string };
            durableAck = payload.type === "durable-update";
          }
        } catch {
          // Other Hocuspocus frames pass through unchanged.
        }
      }
      if (holdDurableAcks && durableAck) {
        heldDurableAcks.push({ route: socket, message });
        return;
      }
      socket.send(message);
    });
  });
  await editorPage.routeWebSocket(() => true, (socket) => {
    const server = socket.connectToServer();
    socket.onMessage((message) => {
      if (holdClientUpdates) {
        heldClientUpdates.push({ route: server, message });
        return;
      }
      server.send(message);
    });
    server.onMessage((message) => {
      let durableAck = false;
      if (Buffer.isBuffer(message)) {
        try {
          const decoder = createDecoder(new Uint8Array(message));
          readVarString(decoder);
          if (readVarUint(decoder) === 5) {
            const payload = JSON.parse(readVarString(decoder)) as { type?: string };
            durableAck = payload.type === "durable-update";
          }
        } catch {
          // Other Hocuspocus frames pass through unchanged.
        }
      }
      if (holdEditorDurableAcks && durableAck) {
        heldEditorDurableAcks.push({ route: socket, message });
        return;
      }
      socket.send(message);
    });
  });
  let bookId = "";

  try {
    await db.query("INSERT INTO account_platform.accounts(id,state) VALUES ($1,'active'),($2,'active')", [owner, editor]);
    await db.query(
      "INSERT INTO account_platform.sessions(id,account_id,token_hash,expires_at) VALUES ($1,$2,$3,now()+interval '1 hour'),($4,$5,$6,now()+interval '1 hour')",
      [ownerSession, owner, ownerSessionHash, editorSession, editor, editorSessionHash],
    );
    const invitation = randomUUID();
    const spaceId = randomUUID();
    await db.query("BEGIN");
    try {
      await db.query("INSERT INTO account_platform.pairing_invitations(id,creator_id,token_hash) VALUES ($1,$2,$3)", [invitation, owner, createHash("sha256").update(randomBytes(32)).digest("hex")]);
      await db.query("UPDATE account_platform.pairing_invitations SET state='awaiting_confirmation',accepted_by=$2,accepted_at=clock_timestamp() WHERE id=$1", [invitation, editor]);
      await db.query("UPDATE account_platform.pairing_invitations SET state='consumed',confirmed_at=clock_timestamp(),ended_at=clock_timestamp() WHERE id=$1", [invitation]);
      await db.query("INSERT INTO account_platform.couple_spaces(id,invitation_id) VALUES ($1,$2)", [spaceId, invitation]);
      await db.query("INSERT INTO account_platform.couple_memberships(space_id,account_id,slot) VALUES ($1,$2,1),($1,$3,2)", [spaceId, owner, editor]);
      await db.query("COMMIT");
    } catch (error) {
      await db.query("ROLLBACK");
      throw error;
    }
    bookId = (await db.query(
      "SELECT app_internal.register_photobook($1,$2,'Realtime E2E',NULL,'portrait') AS id",
      [ownerSessionHash, randomUUID()],
    )).rows[0].id as string;
    editorPage.on("response", (response) => {
      if (response.request().method() === "GET" && response.url().includes(`/api/photobooks/${bookId}`))
        editorBookReadResponses.push(response.status());
    });
    const pageId = (await db.query("SELECT id FROM photobooks.pages WHERE book_id=$1 ORDER BY page_order LIMIT 1", [bookId])).rows[0].id as string;
    const textElement = randomUUID();
    const independentElement = randomUUID();
    await db.query("UPDATE photobooks.pages SET content=jsonb_build_object('elements',jsonb_build_array(jsonb_build_object('id',$2::text,'type','text','text','Initial body'),jsonb_build_object('id',$3::text,'type','text','role','canvas','text','Independent body'))) WHERE id=$1", [pageId, textElement, independentElement]);
    await db.query(
      "INSERT INTO account_platform.resource_grants(id,resource_id,granted_by,grantee_id,space_id,role) VALUES ($1,$2,$3,$4,$5,'editor')",
      [randomUUID(), bookId, owner, editor, spaceId],
    );

    await ownerContext.addCookies([{ name: "ourspace_session", value: `${ownerSession}:${ownerToken}`, url: "http://127.0.0.1:3103", httpOnly: true, sameSite: "Lax" }]);
    await editorContext.addCookies([{ name: "ourspace_session", value: `${editorSession}:${editorToken}`, url: "http://127.0.0.1:3103", httpOnly: true, sameSite: "Lax" }]);
    await Promise.all([
      ownerPage.goto(`/photobooks/${encodeURIComponent(bookId)}`),
      editorPage.goto(`/photobooks/${encodeURIComponent(bookId)}`),
    ]);
    await Promise.all([
      expect(ownerPage.locator('[data-collaboration-status="saved"]')).toBeVisible(),
      expect(editorPage.locator('[data-collaboration-status="saved"]')).toBeVisible(),
    ]);
    await expect(ownerPage.getByLabel("Nội dung chữ")).toHaveValue("Initial body");
    await expect(editorPage.getByLabel("Nội dung chữ")).toHaveValue("Initial body");
    const initialTitle = await ownerPage.getByLabel("Tên trang").inputValue();
    for (const tab of [ownerPage, editorPage]) {
      await tab.getByLabel("Các lớp trên trang").getByRole("button", { name: "Independent body", exact: true }).click();
      await expect(tab.getByLabel("Nội dung lớp văn bản")).toBeEditable();
    }
    const ownerBox = ownerPage.getByLabel("Nội dung lớp văn bản");
    const editorBox = editorPage.getByLabel("Nội dung lớp văn bản");
    holdClientUpdates = true;
    await Promise.all([ownerBox.fill("A🌙Independent body"), editorBox.fill("Independent bodyB")]);
    for (const tab of [ownerPage, editorPage]) {
      await expect(tab.locator('[data-canvas-text-status="saving"]')).toBeVisible();
      if (tab === ownerPage) await expect(tab.getByRole("button", { name: "Xuất bản", exact: true })).toBeDisabled();
    }
    holdClientUpdates = false;
    for (const held of heldClientUpdates.splice(0)) held.route.send(held.message);
    const expectBox = async (expected: string) => {
      await expect(ownerBox).toHaveValue(expected);
      await expect(editorBox).toHaveValue(expected);
      await expect.poll(async () => (await db.query(
        "SELECT content->'elements'->1->>'text' AS text FROM photobooks.pages WHERE id=$1", [pageId],
      )).rows[0].text).toBe(expected);
    };
    await expectBox("A🌙Independent bodyB");
    const undoBox = ownerPage.getByRole("button", { name: "Hoàn tác chữ của tôi" });
    await undoBox.click();
    await expectBox("Independent bodyB");
    await ownerPage.getByRole("button", { name: "Làm lại chữ của tôi" }).click();
    await expectBox("A🌙Independent bodyB");
    await undoBox.click();
    await expectBox("Independent bodyB");
    await editorPage.getByRole("button", { name: "Hoàn tác chữ của tôi" }).click();
    await expectBox("Independent body");
    const expectedViewport = test.info().project.use.viewport;
    expect(ownerPage.viewportSize()).toEqual(expectedViewport);
    expect(editorPage.viewportSize()).toEqual(expectedViewport);
    const selectedLayer = ownerPage.getByRole("group", { name: "Các lớp trên trang" })
      .getByRole("button", { name: "Initial body", exact: true });
    await selectedLayer.click();
    await expect(selectedLayer).toHaveAttribute("aria-pressed", "true");
    const editorRoster = editorPage.getByRole("list", { name: "Người đang chỉnh sửa" });
    await expect.poll(async () => JSON.stringify({
      layerPressed: await selectedLayer.getAttribute("aria-pressed"),
      roster: await editorRoster.getByRole("listitem").allTextContents(),
    }), { message: "Selected canvas element was not projected to the authorized collaborator roster" })
      .toContain("Đang chọn chữ 1");
    const synchronizationSamples: Array<{ actor: string; field: string; milliseconds: number }> = [];
    for (let index = 0; index < 40; index++) {
      const ownerActs = index % 4 < 2;
      const field = index % 2 === 0 ? "title" : "body";
      const label = field === "title" ? "Tên trang" : "Nội dung chữ";
      const actorPage = ownerActs ? ownerPage : editorPage;
      const peerPage = ownerActs ? editorPage : ownerPage;
      const value = `AC-40 ${field} sample ${index}`;
      const started = performance.now();
      await actorPage.getByLabel(label).fill(value);
      await expect(peerPage.getByLabel(label)).toHaveValue(value);
      synchronizationSamples.push({
        actor: ownerActs ? "owner" : "editor",
        field,
        milliseconds: Number((performance.now() - started).toFixed(2)),
      });
      await Promise.all([
        expect(ownerPage.locator('[data-collaboration-status="saved"]')).toBeVisible(),
        expect(editorPage.locator('[data-collaboration-status="saved"]')).toBeVisible(),
      ]);
      await expect.poll(async () => {
        const row = (await db.query("SELECT title,content->'elements'->0->>'text' AS body FROM photobooks.pages WHERE id=$1", [pageId])).rows[0];
        return row?.[field];
      }).toBe(value);
    }
    const orderedLatencies = synchronizationSamples.map((sample) => sample.milliseconds).sort((left, right) => left - right);
    const p95Milliseconds = orderedLatencies[Math.ceil(orderedLatencies.length * 0.95) - 1];
    const withinTwoSeconds = synchronizationSamples.filter((sample) => sample.milliseconds <= 2_000).length;
    console.info("[photobook-ac40] " + JSON.stringify({
      project: test.info().project.name,
      browser: browser.version(),
      viewport: ownerPage.viewportSize(),
      environment: "local loopback, one worker, no network throttling; peer-visible input latency includes Playwright driver overhead",
      samples: synchronizationSamples,
      p95Milliseconds,
      withinTwoSeconds,
      total: synchronizationSamples.length,
    }));
    expect(withinTwoSeconds).toBeGreaterThanOrEqual(Math.ceil(synchronizationSamples.length * 0.95));
    expect(p95Milliseconds).toBeLessThanOrEqual(2_000);
    await ownerPage.getByLabel("Tên trang").fill(initialTitle);
    await ownerPage.getByLabel("Nội dung chữ").fill("Initial body");
    await expect(editorPage.getByLabel("Tên trang")).toHaveValue(initialTitle);
    await expect(editorPage.getByLabel("Nội dung chữ")).toHaveValue("Initial body");
    await Promise.all([
      expect(ownerPage.locator('[data-collaboration-status="saved"]')).toBeVisible(),
      expect(editorPage.locator('[data-collaboration-status="saved"]')).toBeVisible(),
    ]);
    let readAttempts = 0;
    await ownerPage.route("**/api/photobooks/" + bookId + "*", async (route) => {
      if (route.request().method() !== "GET") return route.continue();
      readAttempts++;
      if (readAttempts === 1) return route.fulfill({ status: 429, headers: { "Retry-After": "1" }, json: { error: "rate_limited" } });
      return route.continue();
    });
    await db.query("UPDATE photobooks.pages SET version=version+1 WHERE id = " + String.fromCharCode(36) + "1", [pageId]);
    await expect(ownerPage.getByRole("status").filter({ hasText: "Đang chờ để đồng bộ lại trang" })).toBeVisible();
    await expect(ownerPage.getByLabel("Nội dung chữ")).toHaveValue("Initial body");
    await expect.poll(() => readAttempts).toBeGreaterThanOrEqual(2);
    await expect(ownerPage.getByRole("status").filter({ hasText: "Đang chờ để đồng bộ lại trang" })).toHaveCount(0);
    await ownerPage.unroute("**/api/photobooks/" + bookId + "*");
    expect(ownerCollaborationWebSocket).toBeDefined();
    await ownerContext.setOffline(true);
    await ownerCollaborationWebSocket!.close({ code: 1001, reason: "test network interruption" });
    await expect(ownerPage.locator('[data-collaboration-status="offline"]')).toBeVisible();
    await expect(ownerPage.getByRole("button", { name: "Xuất bản", exact: true })).toBeDisabled();
    expect(await ownerPage.evaluate(() => window.dispatchEvent(new Event("beforeunload", { cancelable: true })))).toBe(true);
    await ownerContext.setOffline(false);
    await expect(ownerPage.locator('[data-collaboration-status="saved"]')).toBeVisible({ timeout: 15_000 });


    holdClientUpdates = true;
    await Promise.all([
      ownerPage.getByLabel("Nội dung chữ").fill("Initial bodyO"),
      editorPage.getByLabel("Nội dung chữ").fill("Initial bodyE"),
    ]);
    await expect(ownerPage.getByLabel("Nội dung chữ")).toHaveValue("Initial bodyO");
    await expect(editorPage.getByLabel("Nội dung chữ")).toHaveValue("Initial bodyE");
    await expect.poll(() => heldClientUpdates.length).toBeGreaterThanOrEqual(2);
    await expect(ownerPage.getByRole("button", { name: "Xuất bản", exact: true })).toBeDisabled();
    await expect(ownerPage.getByRole("status").filter({ hasText: "Chờ đồng bộ và lưu mọi thay đổi" })).toBeVisible();
    expect(await ownerPage.evaluate(() => window.dispatchEvent(new Event("beforeunload", { cancelable: true })))).toBe(false);
    const unloadDialog = ownerPage.waitForEvent("dialog");
    const attemptedReload = ownerPage.reload({ timeout: 5_000 }).catch(() => null);
    const dialog = await unloadDialog;
    expect(dialog.type()).toBe("beforeunload");
    await dialog.dismiss();
    await attemptedReload;
    await expect(ownerPage.getByLabel("Nội dung chữ")).toHaveValue("Initial bodyO");
    holdClientUpdates = false;
    for (const update of heldClientUpdates.splice(0)) update.route.send(update.message);
    await expect.poll(() => ownerPage.getByLabel("Nội dung chữ").inputValue()).toMatch(/^Initial body[EO]{2}$/);
    const concurrentText = await ownerPage.getByLabel("Nội dung chữ").inputValue();
    expect(concurrentText).toContain("O");
    expect(concurrentText).toContain("E");
    await expect(editorPage.getByLabel("Nội dung chữ")).toHaveValue(concurrentText);
    await expect.poll(async () => (await db.query("SELECT content->'elements'->0->>'text' AS text FROM photobooks.pages WHERE id=$1", [pageId])).rows[0]?.text).toBe(concurrentText);
    await Promise.all([
      expect(ownerPage.locator('[data-collaboration-status="saved"]')).toBeVisible(),
      expect(editorPage.locator('[data-collaboration-status="saved"]')).toBeVisible(),
    ]);
    await expect(ownerPage.getByRole("button", { name: "Xuất bản", exact: true })).toBeEnabled();
    expect(await ownerPage.evaluate(() => window.dispatchEvent(new Event("beforeunload", { cancelable: true })))).toBe(true);


    const editorCanvasLayer = editorPage.getByLabel("Các lớp trên trang").locator(`[data-element-id="${textElement}"]`);
    await editorCanvasLayer.locator("button[aria-pressed]").click();
    await expect(ownerPage.getByLabel("Người đang chỉnh sửa").getByText("Đang chọn chữ 1", { exact: false })).toBeVisible();
    const editorSavedX = await editorPage.getByLabel("X (%)").inputValue();
    await editorPage.getByLabel("X (%)").fill(editorSavedX === "19" ? "20" : "19");
    await expect(ownerPage.getByLabel("Người đang chỉnh sửa").getByText("Có thay đổi chưa lưu", { exact: false })).toBeVisible();
    await expect(ownerPage.getByRole("button", { name: "Xuất bản", exact: true })).toBeDisabled();
    await expect(ownerPage.getByRole("status").filter({ hasText: "Người cộng tác còn thay đổi chưa lưu" })).toBeVisible();

    await editorPage.getByLabel("X (%)").fill(editorSavedX);
    await expect(editorPage.getByLabel("X (%)")).toHaveValue(editorSavedX);
    await expect(ownerPage.getByRole("button", { name: "Xuất bản", exact: true })).toBeEnabled();

    holdEditorDurableAcks = true;
    await editorPage.getByLabel("Nội dung chữ").fill("Remote change awaiting acknowledgement");
    await expect.poll(() => heldEditorDurableAcks.length).toBeGreaterThan(0);
    await expect(editorPage.locator('[data-collaboration-status="saving"]')).toBeVisible();
    await expect(ownerPage.getByLabel("Người đang chỉnh sửa").getByText("Có thay đổi chưa lưu", { exact: false })).toBeVisible();
    await expect(ownerPage.getByRole("button", { name: "Xuất bản", exact: true })).toBeDisabled();
    await expect(ownerPage.getByRole("status").filter({ hasText: "Người cộng tác còn thay đổi chưa lưu" })).toBeVisible();
    for (const acknowledgement of heldEditorDurableAcks.splice(0))
      acknowledgement.route.send(acknowledgement.message);
    holdEditorDurableAcks = false;
    await expect(editorPage.locator('[data-collaboration-status="saved"]')).toBeVisible();
    await expect(ownerPage.getByRole("button", { name: "Xuất bản", exact: true })).toBeEnabled();

    holdClientUpdates = true;
    await Promise.all([
      ownerPage.getByLabel("Tên trang").fill("Concurrent title"),
      editorPage.getByLabel("Nội dung chữ").fill("Concurrent disjoint text"),
    ]);
    await expect(ownerPage.getByLabel("Tên trang")).toHaveValue("Concurrent title");
    await expect(editorPage.getByLabel("Nội dung chữ")).toHaveValue("Concurrent disjoint text");
    await expect.poll(() => heldClientUpdates.length).toBeGreaterThanOrEqual(2);
    holdClientUpdates = false;
    for (const update of heldClientUpdates.splice(0)) update.route.send(update.message);
    await expect(ownerPage.getByLabel("Tên trang")).toHaveValue("Concurrent title");
    await expect(ownerPage.getByLabel("Nội dung chữ")).toHaveValue("Concurrent disjoint text");
    await expect(editorPage.getByLabel("Tên trang")).toHaveValue("Concurrent title");
    await expect(editorPage.getByLabel("Nội dung chữ")).toHaveValue("Concurrent disjoint text");
    await expect.poll(async () => (await db.query("SELECT title,content->'elements'->0->>'text' AS text FROM photobooks.pages WHERE id=$1", [pageId])).rows[0]).toMatchObject({ title: "Concurrent title", text: "Concurrent disjoint text" });
    await Promise.all([
      expect(ownerPage.locator('[data-collaboration-status="saved"]')).toBeVisible(),
      expect(editorPage.locator('[data-collaboration-status="saved"]')).toBeVisible(),
    ]);

    holdDurableAcks = true;
    await ownerPage.getByLabel("Tên trang").fill("Earlier pending title");
    await expect.poll(async () => (await db.query("SELECT title FROM photobooks.pages WHERE id=$1", [pageId])).rows[0]?.title).toBe("Earlier pending title");
    await expect.poll(() => heldDurableAcks.length).toBeGreaterThanOrEqual(1);

    await ownerPage.getByLabel("Tên trang").fill("Latest pending title");
    await expect.poll(async () => (await db.query("SELECT title FROM photobooks.pages WHERE id=$1", [pageId])).rows[0]?.title).toBe("Latest pending title");
    await expect.poll(() => heldDurableAcks.length).toBeGreaterThanOrEqual(2);

    const [earlierAck] = heldDurableAcks.splice(0, 1);
    earlierAck.route.send(earlierAck.message);
    await expect(ownerPage.locator('[data-collaboration-status="saving"]')).toBeVisible();
    await expect(ownerPage.locator('[data-collaboration-status="saved"]')).toHaveCount(0);

    for (const acknowledgement of heldDurableAcks.splice(0)) acknowledgement.route.send(acknowledgement.message);
    holdDurableAcks = false;
    await expect(ownerPage.locator('[data-collaboration-status="saved"]')).toBeVisible();

    await editorPage.getByLabel("Nội dung chữ").fill("Concurrent body");
    await Promise.all([
      expect(editorPage.locator('[data-collaboration-status="saved"]')).toBeVisible(),
      expect(ownerPage.getByLabel("Nội dung chữ")).toHaveValue("Concurrent body"),
      expect(editorPage.getByLabel("Tên trang")).toHaveValue("Latest pending title"),
    ]);
    await expect(ownerPage.getByLabel("Người đang chỉnh sửa").getByRole("listitem").filter({ hasText: "Người đang chỉnh sửa" })).toBeVisible();
    const canonical = (await db.query("SELECT title,content,version FROM photobooks.pages WHERE id=$1", [pageId])).rows[0];
    expect(canonical.title).toBe("Latest pending title");
    expect(canonical.content.elements).toEqual([
      { id: textElement, type: "text", text: "Concurrent body" },
      { id: independentElement, type: "text", role: "canvas", text: "Independent body" },
    ]);
    expect(Number(canonical.version)).toBeGreaterThan(1);


    await ownerPage.getByLabel("Nội dung chữ").fill("Concurrent body A");
    await expect.poll(async () => (await db.query("SELECT content->'elements'->0->>'text' AS text FROM photobooks.pages WHERE id=$1", [pageId])).rows[0]?.text).toBe("Concurrent body A");
    await editorPage.getByLabel("Nội dung chữ").fill("Concurrent body A B");
    await Promise.all([
      expect(ownerPage.getByLabel("Nội dung chữ")).toHaveValue("Concurrent body A B"),
      expect(ownerPage.locator('[data-collaboration-status="saved"]')).toBeVisible(),
      expect(editorPage.locator('[data-collaboration-status="saved"]')).toBeVisible(),
    ]);

    await ownerPage.getByRole("button", { name: "Hoàn tác", exact: true }).click();
    await Promise.all([
      expect(ownerPage.getByLabel("Nội dung chữ")).toHaveValue("Concurrent body B"),
      expect(editorPage.getByLabel("Nội dung chữ")).toHaveValue("Concurrent body B"),
    ]);
    await expect.poll(async () => (await db.query("SELECT content->'elements'->0->>'text' AS text FROM photobooks.pages WHERE id=$1", [pageId])).rows[0]?.text).toBe("Concurrent body B");
    await Promise.all([
      expect(ownerPage.locator('[data-collaboration-status="saved"]')).toBeVisible(),
      expect(editorPage.locator('[data-collaboration-status="saved"]')).toBeVisible(),
    ]);

    await ownerPage.getByRole("button", { name: "Làm lại", exact: true }).click();
    await Promise.all([
      expect(ownerPage.getByLabel("Nội dung chữ")).toHaveValue("Concurrent body A B"),
      expect(editorPage.getByLabel("Nội dung chữ")).toHaveValue("Concurrent body A B"),
    ]);
    await expect.poll(async () => (await db.query(
      "SELECT element->>'text' AS text FROM photobooks.pages, jsonb_array_elements(content->'elements') element WHERE id=$1 AND element->>'id'=$2",
      [pageId, textElement],
    )).rows[0]?.text).toBe("Concurrent body A B");
    await Promise.all([
      expect(ownerPage.locator('[data-collaboration-status="saved"]')).toBeVisible(),
      expect(editorPage.locator('[data-collaboration-status="saved"]')).toBeVisible(),
    ]);

    const ownerCanvasLayer = ownerPage.getByLabel("Các lớp trên trang").locator('[data-element-id="' + textElement + '"]');
    await ownerCanvasLayer.locator("button[aria-pressed]").click();
    await ownerPage.getByLabel("X (%)").fill("18");
    const layoutResponsePromise = ownerPage.waitForResponse((response) => response.url().endsWith("/layout") && response.request().method() === "PATCH");
    const editorReadsBeforeLayoutSave = editorBookReadResponses.length;
    await ownerPage.getByRole("button", { name: "Lưu bố cục" }).click();
    const layoutResponse = await layoutResponsePromise;
    expect(layoutResponse.status()).toBe(200);
    await expect.poll(async () => (await db.query("SELECT element->'layout'->>'x' AS x FROM photobooks.pages, jsonb_array_elements(content->'elements') element WHERE id=$1 AND element->>'id'=$2", [pageId, textElement])).rows[0]?.x).toBe("0.18");
    await expect(ownerPage.getByRole("button", { name: "Hoàn tác Canvas" })).toBeEnabled();
    await expect.poll(() => editorBookReadResponses.length).toBeGreaterThan(editorReadsBeforeLayoutSave);
    await expect.poll(async () => editorPage.getByLabel("Canvas bố cục trang").locator('[data-element-id="' + textElement + '"]').evaluate((node) => (node as HTMLElement).style.left)).toBe("18%");


    await ownerPage.getByLabel("Y (%)").fill("33");
    const editorIndependentLayer = editorPage.getByLabel("Các lớp trên trang").locator('[data-element-id="' + independentElement + '"]');
    await editorIndependentLayer.locator("button[aria-pressed]").click();
    await editorPage.getByLabel("X (%)").fill("25");
    await editorPage.getByRole("button", { name: "Lưu bố cục" }).click();
    await expect.poll(async () => (await db.query("SELECT element->'layout'->>'x' AS x FROM photobooks.pages, jsonb_array_elements(content->'elements') element WHERE id=$1 AND element->>'id'=$2", [pageId, independentElement])).rows[0]?.x).toBe("0.25");

    await expect(ownerPage.getByRole("status").filter({ hasText: "Các chỉnh sửa đang nhập của bạn được giữ" })).toBeVisible();
    await expect(ownerPage.getByLabel("Y (%)")).toHaveValue("33");
    await ownerPage.getByLabel("Y (%)").fill("8");

    await ownerPage.getByRole("button", { name: "Hoàn tác Canvas" }).click();
    await expect.poll(async () => (await db.query("SELECT element->'layout'->>'x' AS x FROM photobooks.pages, jsonb_array_elements(content->'elements') element WHERE id=$1 AND element->>'id'=$2", [pageId, textElement])).rows[0]?.x).toBe("0.08");
    await expect.poll(async () => (await db.query("SELECT element->'layout'->>'x' AS x FROM photobooks.pages, jsonb_array_elements(content->'elements') element WHERE id=$1 AND element->>'id'=$2", [pageId, independentElement])).rows[0]?.x).toBe("0.25");
    await ownerPage.getByRole("button", { name: "Làm lại Canvas" }).click();
    await expect.poll(async () => (await db.query("SELECT element->'layout'->>'x' AS x FROM photobooks.pages, jsonb_array_elements(content->'elements') element WHERE id=$1 AND element->>'id'=$2", [pageId, textElement])).rows[0]?.x).toBe("0.18");

    await ownerCanvasLayer.locator("button[aria-pressed]").click();
    await ownerPage.getByLabel("Y (%)").fill("30");
    await ownerPage.getByRole("button", { name: "Lưu bố cục" }).click();
    await expect.poll(async () => (await db.query("SELECT element->'layout'->>'y' AS y FROM photobooks.pages, jsonb_array_elements(content->'elements') element WHERE id=$1 AND element->>'id'=$2", [pageId, textElement])).rows[0]?.y).toBe("0.3");
    await ownerPage.getByLabel("Y (%)").fill("40");
    await editorPage.getByLabel("Các lớp trên trang").locator('[data-element-id="' + textElement + '"]').locator("button[aria-pressed]").click();
    await expect(editorPage.getByLabel("Y (%)")).toHaveValue("30");
    await editorPage.getByLabel("Y (%)").fill("50");
    await editorPage.getByRole("button", { name: "Lưu bố cục" }).click();
    await expect.poll(async () => (await db.query("SELECT element->'layout'->>'y' AS y FROM photobooks.pages, jsonb_array_elements(content->'elements') element WHERE id=$1 AND element->>'id'=$2", [pageId, textElement])).rows[0]?.y).toBe("0.5");
    await ownerPage.getByRole("button", { name: "Lưu bố cục" }).click();
    await expect(ownerPage.getByRole("status").filter({ hasText: "Bản chỉnh sửa của bạn được giữ" })).toBeVisible();
    await expect(ownerPage.getByLabel("Y (%)")).toHaveValue("40");
    await ownerPage.getByLabel("Y (%)").fill("30");
    await ownerPage.getByRole("button", { name: "Hoàn tác Canvas" }).click();
    await expect(ownerPage.getByRole("status").filter({ hasText: "Lớp đã được thay đổi ở nơi khác" })).toBeVisible();
    await expect.poll(async () => (await db.query("SELECT element->'layout'->>'y' AS y FROM photobooks.pages, jsonb_array_elements(content->'elements') element WHERE id=$1 AND element->>'id'=$2", [pageId, textElement])).rows[0]?.y).toBe("0.5");

    await ownerPage.getByLabel("Góc xoay (°)").fill("20");
    await editorPage.getByLabel("Góc xoay (°)").fill("30");
    await editorPage.getByRole("button", { name: "Lưu xoay" }).click();
    await expect.poll(async () => (await db.query("SELECT value->>'rotation' AS rotation FROM photobooks.pages, jsonb_array_elements(content->'elements') value WHERE photobooks.pages.id = "+String.fromCharCode(36)+"1 AND value->>'id' = "+String.fromCharCode(36)+"2", [pageId, textElement])).rows[0]?.rotation).toBe("30");
    await ownerPage.getByRole("button", { name: "Lưu xoay" }).click();
    await expect(ownerPage.getByRole("status").filter({ hasText: "Bản chỉnh sửa xoay được giữ" })).toBeVisible();

    await expect(ownerPage.getByLabel("Góc xoay (°)")).toHaveValue("20");
    await ownerPage.getByLabel("Góc xoay (°)").fill("0");
    await expect(ownerPage.getByLabel("Góc xoay (°)")).toHaveValue("30");

    await ownerPage.getByLabel("Góc xoay (°)").fill("40");
    const editorSameLayer = editorPage.getByLabel("Các lớp trên trang").locator('[data-element-id="' + textElement + '"]');
    await editorSameLayer.getByRole("button", { name: "Ẩn lớp" }).click();
    await expect.poll(async () => (await db.query("SELECT value->>'hidden' AS hidden FROM photobooks.pages, jsonb_array_elements(content->'elements') value WHERE photobooks.pages.id = "+String.fromCharCode(36)+"1 AND value->>'id' = "+String.fromCharCode(36)+"2", [pageId, textElement])).rows[0]?.hidden).toBe("true");
    await ownerCanvasLayer.getByRole("button", { name: "Ẩn lớp" }).click();
    await expect(ownerPage.getByRole("status").filter({ hasText: "Trạng thái lớp đã thay đổi ở nơi khác" })).toBeVisible();

    await expect(ownerPage.getByLabel("Góc xoay (°)")).toHaveValue("40");

    await ownerPage.reload();
    await editorPage.reload();
    await Promise.all([
      expect(ownerPage.locator('[data-collaboration-status="saved"]')).toBeVisible(),
      expect(editorPage.locator('[data-collaboration-status="saved"]')).toBeVisible(),
    ]);
    await expect(ownerPage.getByLabel("Tên trang")).toHaveValue("Latest pending title");
    await expect(ownerPage.getByLabel("Nội dung chữ")).toHaveValue("Concurrent body A B");
    await expect(editorPage.getByLabel("Tên trang")).toHaveValue("Latest pending title");
    await expect(editorPage.getByLabel("Nội dung chữ")).toHaveValue("Concurrent body A B");


    const retryLayer = ownerPage.getByLabel("Các lớp trên trang").locator('[data-element-id="' + independentElement + '"]');
    await ownerCanvasLayer.locator("button[aria-pressed]").click();
    const otherRotationBeforeDraft = await ownerPage.getByLabel("Góc xoay (°)").inputValue();
    await ownerPage.getByLabel("Góc xoay (°)").fill("17");
    await retryLayer.locator("button[aria-pressed]").click();
    const transformCommands: unknown[] = [];
    await ownerPage.route("**/elements/*/transform", async (route) => {
      transformCommands.push(route.request().postDataJSON());
      if (transformCommands.length === 1) {
        const response = await route.fetch();
        expect(response.status()).toBe(200);
        await route.abort("failed");
      } else {
        await route.continue();
      }
    });
    const versionBeforeRetry = Number((await db.query("SELECT version FROM photobooks.pages WHERE id = " + String.fromCharCode(36) + "1", [pageId])).rows[0].version);
    await ownerPage.getByLabel("Góc xoay (°)").fill("45");
    await ownerPage.getByRole("button", { name: "Lưu xoay" }).click();
    await expect(ownerPage.getByRole("button", { name: "Thử lại lần lưu xoay/lớp" })).toBeVisible();
    await ownerCanvasLayer.locator("button[aria-pressed]").click();
    await ownerPage.getByRole("button", { name: "Thử lại lần lưu xoay/lớp" }).click();
    await expect(ownerPage.getByLabel("Góc xoay (°)")).toHaveValue("17");
    await ownerPage.getByLabel("Góc xoay (°)").fill(otherRotationBeforeDraft);
    await retryLayer.locator("button[aria-pressed]").click();
    await expect(ownerPage.getByRole("status").filter({ hasText: "Đã lưu xoay và thứ tự lớp" })).toBeVisible();
    expect(transformCommands).toHaveLength(2);
    const firstTransformCommand = transformCommands[0] as Record<string, unknown>;
    const retryTransformCommand = transformCommands[1] as Record<string, unknown>;
    const { leaseToken: firstTransformLease, ...firstTransformPayload } = firstTransformCommand;
    const { leaseToken: retryTransformLease, ...retryTransformPayload } = retryTransformCommand;
    expect(retryTransformPayload).toEqual(firstTransformPayload);
    expect(retryTransformLease).not.toBe(firstTransformLease);
    expect(Number((await db.query("SELECT version FROM photobooks.pages WHERE id = " + String.fromCharCode(36) + "1", [pageId])).rows[0].version)).toBe(versionBeforeRetry + 1);
    await ownerPage.unroute("**/elements/*/transform");

    const layoutCommands: unknown[] = [];
    const layoutRequestUrls: string[] = [];
    await ownerPage.route("**/elements/*/layout", async (route) => {
      layoutCommands.push(route.request().postDataJSON());
      layoutRequestUrls.push(route.request().url());
      if (layoutCommands.length === 1) {
        const response = await route.fetch();
        expect(response.status()).toBe(200);
        await route.abort("failed");
      } else {
        await route.continue();
      }
    });
    const versionBeforeLayoutRetry = Number((await db.query("SELECT version FROM photobooks.pages WHERE id = " + String.fromCharCode(36) + "1", [pageId])).rows[0].version);
    await ownerPage.getByLabel("X (%)").fill("32");
    await ownerPage.getByRole("button", { name: "Lưu bố cục" }).click();
    await expect(ownerPage.getByRole("button", { name: "Thử lại lần lưu bố cục" })).toBeVisible();
    await ownerCanvasLayer.locator("button[aria-pressed]").click();
    await ownerPage.getByRole("button", { name: "Thử lại lần lưu bố cục" }).click();
    await expect(ownerPage.getByRole("status").filter({ hasText: "Đã lưu bố cục" })).toBeVisible();
    expect(layoutCommands).toHaveLength(2);
    expect(layoutRequestUrls[1]).toBe(layoutRequestUrls[0]);
    const firstLayoutCommand = layoutCommands[0] as Record<string, unknown>;
    const retryLayoutCommand = layoutCommands[1] as Record<string, unknown>;
    const { leaseToken: firstLayoutLease, ...firstLayoutPayload } = firstLayoutCommand;
    const { leaseToken: retryLayoutLease, ...retryLayoutPayload } = retryLayoutCommand;
    expect(retryLayoutPayload).toEqual(firstLayoutPayload);
    expect(retryLayoutLease).not.toBe(firstLayoutLease);
    expect(Number((await db.query("SELECT version FROM photobooks.pages WHERE id = " + String.fromCharCode(36) + "1", [pageId])).rows[0].version)).toBe(versionBeforeLayoutRetry + 1);
    await ownerPage.unroute("**/elements/*/layout");
    await retryLayer.locator("button[aria-pressed]").click();

    const unsentLayoutUrls: string[] = [];
    const otherLayoutBeforeRetry = (await db.query(
      "SELECT element->'layout' AS layout FROM photobooks.pages, jsonb_array_elements(content->'elements') element WHERE id=$1 AND element->>'id'=$2",
      [pageId, textElement],
    )).rows[0].layout;
    await ownerPage.route("**/elements/*/layout", async (route) => {
      unsentLayoutUrls.push(route.request().url());
      if (unsentLayoutUrls.length === 1) await route.abort("failed");
      else await route.continue();
    });
    await ownerPage.getByLabel("X (%)").fill("36");
    await ownerPage.getByRole("button", { name: "Lưu bố cục" }).click();
    await expect(ownerPage.getByRole("button", { name: "Thử lại lần lưu bố cục" })).toBeVisible();
    await ownerCanvasLayer.locator("button[aria-pressed]").click();
    await ownerPage.getByRole("button", { name: "Thử lại lần lưu bố cục" }).click();
    await expect(ownerPage.getByRole("status").filter({ hasText: "Đã lưu bố cục" })).toBeVisible();
    expect(unsentLayoutUrls).toHaveLength(2);
    expect(unsentLayoutUrls[1]).toBe(unsentLayoutUrls[0]);
    expect((await db.query(
      "SELECT element->'layout' AS layout FROM photobooks.pages, jsonb_array_elements(content->'elements') element WHERE id=$1 AND element->>'id'=$2",
      [pageId, textElement],
    )).rows[0].layout).toEqual(otherLayoutBeforeRetry);
    await expect.poll(async () => (await db.query(
      "SELECT element->'layout'->>'x' AS x FROM photobooks.pages, jsonb_array_elements(content->'elements') element WHERE id=$1 AND element->>'id'=$2",
      [pageId, independentElement],
    )).rows[0]?.x).toBe("0.36");
    await ownerPage.unroute("**/elements/*/layout");
    await retryLayer.locator("button[aria-pressed]").click();

    const stateCommands: unknown[] = [];
    await ownerPage.route("**/elements/*/state", async (route) => {
      stateCommands.push(route.request().postDataJSON());
      if (stateCommands.length === 1) {
        const response = await route.fetch();
        expect(response.status()).toBe(200);
        await route.abort("failed");
      } else {
        await route.continue();
      }
    });
    const versionBeforeStateRetry = Number((await db.query("SELECT version FROM photobooks.pages WHERE id = " + String.fromCharCode(36) + "1", [pageId])).rows[0].version);
    await retryLayer.getByRole("button", { name: "Ẩn lớp" }).click();
    await ownerPage.getByRole("button", { name: "Thử lại lần lưu khóa/hiển thị" }).click();
    await expect(ownerPage.getByRole("status").filter({ hasText: "Đã lưu trạng thái khóa và hiển thị của lớp" })).toBeVisible();
    expect(stateCommands).toHaveLength(2);
    const firstStateCommand = stateCommands[0] as Record<string, unknown>;
    const retryStateCommand = stateCommands[1] as Record<string, unknown>;
    const { leaseToken: firstStateLease, ...firstStatePayload } = firstStateCommand;
    const { leaseToken: retryStateLease, ...retryStatePayload } = retryStateCommand;
    expect(retryStatePayload).toEqual(firstStatePayload);
    expect(retryStateLease).not.toBe(firstStateLease);
    expect(Number((await db.query("SELECT version FROM photobooks.pages WHERE id = " + String.fromCharCode(36) + "1", [pageId])).rows[0].version)).toBe(versionBeforeStateRetry + 1);
    await ownerPage.unroute("**/elements/*/state");

    for (const kind of ["layout", "transform"] as const) {
      await ownerCanvasLayer.locator("button[aria-pressed]").click();
      let rejectRefresh = false;
      let refreshRejected = false;
      const detailRoute = `**/api/photobooks/${bookId}*`;
      const writeRoute = `**/elements/*/${kind}`;
      await ownerPage.route(detailRoute, async route => {
        if (rejectRefresh && route.request().method() === "GET") {

          refreshRejected = true;
          await route.abort("failed");
        } else {
          await route.continue();
        }
      });
      await ownerPage.route(writeRoute, async route => {
        const response = await route.fetch();
        expect(response.status()).toBe(200);
        rejectRefresh = true;
        await route.fulfill({ response });
      });
      if (kind === "layout") {
        await ownerPage.getByLabel("X (%)").fill("22");
        await ownerPage.getByRole("button", { name: "Lưu bố cục" }).click();
      } else {
        await ownerPage.getByLabel("Góc xoay (°)").fill("35");
        await ownerPage.getByRole("button", { name: "Lưu xoay" }).click();
      }
      await expect.poll(() => refreshRejected).toBe(true);
      await expect(ownerPage.getByText("Chưa tải được trạng thái photobook mới nhất.", { exact: false })).toBeVisible();
      await expect(ownerPage.getByRole("button", { name: kind === "layout"
        ? "Thử lại lần lưu bố cục" : "Thử lại lần lưu xoay/lớp" })).toHaveCount(0);
      await ownerPage.unroute(writeRoute);
      await ownerPage.unroute(detailRoute);
      await ownerPage.getByRole("button", { name: "Thử đồng bộ lại photobook" }).click();
      await expect(ownerPage.getByRole("button", { name: "Thử đồng bộ lại photobook" })).toHaveCount(0);
      await ownerPage.reload();
      await expect(ownerPage.locator('[data-collaboration-status="saved"]')).toBeVisible();
    }

    // Add an independent layer without refreshing the owner's local layer list.
    // The transform's preflight must rebase onto this newer canonical Page.
    await ownerCanvasLayer.locator("button[aria-pressed]").click();
    const addedDuringRebase = randomUUID();
    await db.query(
      "UPDATE photobooks.pages SET content=jsonb_set(content,'{elements}',content->'elements'||$2::jsonb),version=version+1 WHERE id=$1",
      [pageId, JSON.stringify([{ id: addedDuringRebase, type: "text", role: "canvas", text: "Concurrent layer" }])],
    );
    let firstRebasedTransform = true;
    await ownerPage.route("**/elements/*/transform", async route => {
      if (firstRebasedTransform) {
        firstRebasedTransform = false;
        const response = await route.fetch();
        expect(response.status()).toBe(200);
        await route.abort("failed");
      } else {
        await route.continue();
      }
    });
    await ownerPage.getByRole("button", { name: "Đưa lên đầu lớp" }).click();
    await ownerPage.getByRole("button", { name: "Thử lại lần lưu xoay/lớp" }).click();
    await expect(ownerPage.getByRole("status").filter({ hasText: "Đã lưu xoay và thứ tự lớp" })).toBeVisible();
    await ownerPage.unroute("**/elements/*/transform");
    const orderOfTarget = async () => Number((await db.query(
      "SELECT ordinality-1 AS position FROM photobooks.pages, jsonb_array_elements(content->'elements') WITH ORDINALITY AS e(value,ordinality) WHERE id=$1 AND value->>'id'=$2",
      [pageId, textElement],
    )).rows[0].position);
    await expect.poll(orderOfTarget).toBe(2);
    await ownerPage.getByRole("button", { name: "Hoàn tác Canvas" }).click();
    await expect.poll(orderOfTarget).toBe(0);
    await ownerPage.getByRole("button", { name: "Làm lại Canvas" }).click();
    await expect.poll(orderOfTarget).toBe(2);

    await ownerPage.reload();
    await editorPage.reload();
    await ownerCanvasLayer.locator("button[aria-pressed]").click();
    const priorRotation = await ownerPage.getByLabel("Góc xoay (°)").inputValue();
    await ownerPage.getByLabel("Góc xoay (°)").fill("47");
    const removedPendingLayer = ownerPage.getByLabel("Các lớp trên trang").locator(`[data-element-id="${addedDuringRebase}"]`);
    await removedPendingLayer.locator("button[aria-pressed]").click();
    await ownerPage.route("**/elements/*/layout", async route => {
      const response = await route.fetch();
      expect(response.status()).toBe(200);
      await route.abort("failed");
    });
    await ownerPage.getByLabel("X (%)").fill("33");
    await ownerPage.getByRole("button", { name: "Lưu bố cục" }).click();
    await expect(ownerPage.getByRole("button", { name: "Thử lại lần lưu bố cục" })).toBeEnabled();
    await ownerPage.unroute("**/elements/*/layout");
    await editorPage.reload();
    await editorPage.getByLabel("Các lớp trên trang").locator(`[data-element-id="${addedDuringRebase}"]`)
      .getByRole("button", { name: "Xóa lớp Canvas" }).click();
    const removedLayerCount = async () => Number((await db.query(
      "SELECT count(*) FROM photobooks.pages,jsonb_array_elements(content->'elements') e WHERE id=$1 AND e->>'id'=$2",
      [pageId, addedDuringRebase],
    )).rows[0].count);
    await expect.poll(removedLayerCount).toBe(0);
    await ownerPage.getByRole("button", { name: "Thử lại lần lưu bố cục" }).click();
    await expect(ownerPage.getByRole("status").filter({ hasText: "Không thể lấy quyền sửa bố cục" })).toBeVisible();
    await ownerCanvasLayer.locator("button[aria-pressed]").click();
    await expect(ownerPage.getByLabel("Góc xoay (°)")).toHaveValue("47");
    ownerPage.once("dialog", dialog => void dialog.dismiss());
    await ownerPage.getByRole("button", { name: "Bỏ bản nháp bố cục chờ xác nhận" }).click();
    await expect(ownerPage.getByRole("button", { name: "Thử lại lần lưu bố cục" })).toBeVisible();
    ownerPage.once("dialog", dialog => void dialog.accept());
    await ownerPage.getByRole("button", { name: "Bỏ bản nháp bố cục chờ xác nhận" }).click();
    await expect(ownerPage.getByRole("button", { name: "Thử lại lần lưu bố cục" })).toHaveCount(0);
    await expect(ownerPage.getByLabel("Góc xoay (°)")).toHaveValue("47");
    await ownerPage.getByLabel("Góc xoay (°)").fill(priorRotation);
    await expect(removedPendingLayer).toHaveCount(0);
    await expect.poll(removedLayerCount).toBe(0);

    await ownerPage.getByRole("button", { name: "Thêm trang trống" }).click();
    await expect(editorPage.getByRole("button", { name: "Mở trang 2 trong trình sửa" })).toBeVisible();
    await editorPage.getByRole("button", { name: "Mở trang 2 trong trình sửa" }).click();
    await expect(editorPage.locator('[data-collaboration-status="saved"]')).toBeVisible();
    await ownerPage.getByRole("button", { name: "Thêm trang trống" }).click();
    await expect(editorPage.getByRole("button", { name: "Mở trang 3 trong trình sửa" })).toBeVisible();
    const thirdPageId = (await db.query("SELECT id FROM photobooks.pages WHERE book_id = " + String.fromCharCode(36) + "1 AND page_order = 3", [bookId])).rows[0].id as string;
    await ownerPage.getByRole("button", { name: "Di chuyển trang 3 lên" }).click();
    await expect.poll(async () => (await db.query("SELECT page_order FROM photobooks.pages WHERE id = " + String.fromCharCode(36) + "1", [thirdPageId])).rows[0]?.page_order).toBe("2");
    await expect(editorPage.getByRole("button", { name: "Mở trang 2 trong trình sửa" })).toBeVisible();
    await expect(editorPage.getByRole("button", { name: "Mở trang 3 trong trình sửa" })).toHaveAttribute("aria-pressed", "true");
    const editorToolsToggle = editorPage.getByRole("button", { name: "Công cụ chỉnh sửa" });
    if (await editorToolsToggle.isVisible()) await editorToolsToggle.click();
    await editorPage.getByLabel("Nội dung văn bản mới").fill("Bản nháp đang nhập");
    ownerPage.once("dialog", (dialog) => void dialog.accept());
    await ownerPage.getByRole("button", { name: "Đặt riêng tư cho trang 2" }).click();
    await expect(ownerPage.getByRole("button", { name: "Khôi phục quyền photobook cho trang 2" })).toBeVisible();
    await ownerPage.getByRole("button", { name: "Thêm trang trống" }).click();
    await expect(editorPage.getByRole("status").filter({ hasText: "Các chỉnh sửa đang nhập của bạn được giữ" })).toBeVisible();
    await expect(editorPage.getByLabel("Nội dung văn bản mới")).toHaveValue("Bản nháp đang nhập");
    await editorPage.getByLabel("Nội dung văn bản mới").fill("Văn bản mới");
    await expect(editorPage.getByRole("button", { name: "Mở trang 4 trong trình sửa" })).toBeVisible();
    const readablePageIds = await editorPage.evaluate(async (id) => {
      const response = await fetch("/api/photobooks/" + encodeURIComponent(id), { cache: "no-store" });
      const result = await response.json() as { book: { pages: Array<{ id: string }> } };
      return result.book.pages.map((page) => page.id);
    }, bookId);
    expect(readablePageIds).not.toContain(thirdPageId);

    await editorPage.getByRole("button", { name: "Mở trang 4 trong trình sửa" }).click();
    await expect(editorPage.locator('[data-collaboration-status="saved"]')).toBeVisible();
    ownerPage.once("dialog", (dialog) => void dialog.accept());
    await ownerPage.getByRole("button", { name: "Đưa trang 4 vào khu vực khôi phục" }).click();
    await expect(editorPage.getByRole("button", { name: "Mở trang 4 trong trình sửa" })).toHaveCount(0);
    await expect(editorPage.getByLabel("Tên trang")).toHaveValue("Latest pending title");
    await ownerPage.getByRole("button", { name: "Thêm trang trống" }).click();
    await expect(editorPage.getByRole("button", { name: "Mở trang 4 trong trình sửa" })).toBeVisible();
    await editorPage.getByRole("button", { name: "Mở trang 4 trong trình sửa" }).click();
    await expect(editorPage.locator('[data-collaboration-status="saved"]')).toBeVisible();
    const removedPageId = (await db.query("SELECT id FROM photobooks.pages WHERE book_id = " + String.fromCharCode(36) + "1 AND page_order = 4", [bookId])).rows[0].id as string;
    holdClientUpdates = true;
    await editorPage.getByLabel("Nội dung chữ").fill("Bản nháp chưa gửi khi trang bị xóa");
    await expect.poll(() => heldClientUpdates.length).toBeGreaterThan(0);
    ownerPage.once("dialog", (dialog) => void dialog.accept());
    await ownerPage.getByRole("button", { name: "Đưa trang 4 vào khu vực khôi phục" }).click();
    await expect(editorPage.locator('[data-collaboration-status="offline"], [data-collaboration-status="error"]')).toBeVisible();
    await expect(editorPage.getByLabel("Nội dung chữ")).toHaveValue("Bản nháp chưa gửi khi trang bị xóa");
    await expect(editorPage.getByLabel("Nội dung chữ")).toHaveAttribute("readonly", "");
    await expect(editorPage.getByLabel("Nội dung chữ")).toBeEnabled();
    await editorPage.getByRole("button", { name: "Mở trang 1 trong trình sửa" }).click();
    await expect(editorPage.getByRole("status").filter({ hasText: "Nội dung chưa được xác nhận" })).toBeVisible();
    await expect(editorPage.getByLabel("Nội dung chữ")).toHaveValue("Bản nháp chưa gửi khi trang bị xóa");
    expect((await db.query("SELECT content::text AS content FROM photobooks.pages WHERE id = " + String.fromCharCode(36) + "1", [removedPageId])).rows[0].content).not.toContain("Bản nháp chưa gửi");
    for (const held of heldClientUpdates.splice(0)) held.route.send(held.message);
    holdClientUpdates = false;
    expect((await db.query("SELECT content::text AS content FROM photobooks.pages WHERE id = " + String.fromCharCode(36) + "1", [removedPageId])).rows[0].content).not.toContain("Bản nháp chưa gửi");
    await editorPage.reload();
    await expect(editorPage.locator('[data-collaboration-status="saved"]')).toBeVisible();
    await editorPage.getByRole("button", { name: "Mở trang 1 trong trình sửa" }).click();
    await expect(editorPage.locator('[data-collaboration-status="saved"]')).toBeVisible();

    await db.query("UPDATE account_platform.resource_grants SET revoked_at=clock_timestamp() WHERE resource_id=$1 AND grantee_id=$2 AND role='editor' AND revoked_at IS NULL", [bookId, editor]);
    await editorPage.getByLabel("Nội dung chữ").fill("Must not persist after revoke");
    await expect(editorPage.locator('[data-collaboration-status="error"], [data-collaboration-status="offline"]')).toBeVisible();
    await expect.poll(async () => (await db.query(
      "SELECT element->>'text' AS text FROM photobooks.pages, jsonb_array_elements(content->'elements') element WHERE id=$1 AND element->>'id'=$2",
      [pageId, textElement],
    )).rows[0]?.text).toBe("Concurrent body A B");
  } finally {
    if (bookId) await db.query("UPDATE account_platform.resources SET deleted_at=clock_timestamp() WHERE id=$1", [bookId]);
    await db.query("UPDATE account_platform.sessions SET revoked_at=clock_timestamp() WHERE id IN ($1,$2)", [ownerSession, editorSession]);
    await Promise.all([ownerContext.close(), editorContext.close()]);
    await db.end();
  }
});
