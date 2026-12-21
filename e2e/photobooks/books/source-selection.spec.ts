import { expect, test, type Locator } from "@playwright/test";
import { createHash, randomBytes, randomUUID } from "node:crypto";
import { readFileSync } from "node:fs";
import { Pool } from "pg";

test("M01 selects authorized Draft and Published sources without leaking private pages or revoked media", async ({ page, context }) => {
  test.setTimeout(120_000);
  const db = new Pool({
    host: "127.0.0.1",
    port: 55432,
    database: process.env.OURSPACE_E2E_DATABASE ?? "ourspace",
    user: "ourspace_owner",
    password: readFileSync(".local/db-password", "utf8").trim(),
    max: 1,
  });
  const owner = randomUUID();
  const reader = randomUUID();
  const sessions = [randomUUID(), randomUUID()];
  const tokens = [0, 1].map(() => randomBytes(32).toString("base64url"));
  const hashes = tokens.map((token) => createHash("sha256").update(token).digest("hex"));
  const invitation = randomUUID();
  const invitationHash = createHash("sha256").update(randomUUID()).digest("hex");
  const space = randomUUID();
  let bookId = "";
  let mediaId = "";
  try {
    const setup = await db.connect();
    try {
      await setup.query("BEGIN");
      await setup.query("UPDATE account_platform.accounts SET state='active'");
      await setup.query("INSERT INTO account_platform.accounts(id,state) VALUES ($1,'active'),($2,'active')", [owner, reader]);
      await setup.query("INSERT INTO account_platform.profiles(user_id,display_name) VALUES ($1,'Linh'),($2,'An')", [owner, reader]);
      await setup.query(
        `INSERT INTO account_platform.pairing_invitations(id,creator_id,token_hash)
         VALUES ($1,$2,$3)`,
        [invitation, owner, invitationHash],
      );
      await setup.query(
        `UPDATE account_platform.pairing_invitations
         SET state='awaiting_confirmation',accepted_by=$2,accepted_at=now() WHERE id=$1`,
        [invitation, reader],
      );
      await setup.query(
        `UPDATE account_platform.pairing_invitations
         SET state='consumed',confirmed_at=now(),ended_at=now() WHERE id=$1`,
        [invitation],
      );
      await setup.query("INSERT INTO account_platform.couple_spaces(id,invitation_id) VALUES ($1,$2)", [space, invitation]);
      await setup.query(
        `INSERT INTO account_platform.couple_memberships(space_id,account_id,slot)
         VALUES ($1,$2,1),($1,$3,2)`,
        [space, owner, reader],
      );
      await setup.query("COMMIT");
    } catch (error) {
      await setup.query("ROLLBACK");
      throw error;
    } finally {
      setup.release();
    }
    for (const [index, accountId] of [owner, reader].entries()) {
      await db.query(
        `INSERT INTO account_platform.sessions(id,account_id,token_hash,expires_at)
         VALUES ($1,$2,$3,now()+interval '1 hour')`,
        [sessions[index], accountId, hashes[index]],
      );
    }
    bookId = (await db.query(
      "SELECT app_internal.register_photobook($1,$2,'Published book title',NULL,'portrait') AS id",
      [hashes[0], randomUUID()],
    )).rows[0].id as string;
    const pages = (await db.query("SELECT id FROM photobooks.pages WHERE book_id=$1 ORDER BY page_order", [bookId])).rows;
    const firstPage = pages[0].id as string;
    const privatePage = (await db.query(
      "SELECT app_internal.create_photobook_page($1,$2,$3,1,NULL,NULL) AS id",
      [hashes[0], randomUUID(), bookId],
    )).rows[0].id as string;
    mediaId = (await db.query(
      `SELECT app_internal.register_media($1,$2,'Source selection image','image/png','media',$3,3,repeat('a',64)) AS id`,
      [hashes[0], randomUUID(), randomUUID()],
    )).rows[0].id as string;
    const sourceBinary = (await db.query(
      "SELECT id FROM app_internal.binary_objects WHERE resource_id=$1 AND purpose='original'",
      [mediaId],
    )).rows[0].id as string;
    const variantId = randomUUID();
    await db.query(
      `INSERT INTO media_library.media_variants(id,media_id,source_binary_id,created_by,begin_command_id,expected_media_version,recipe,mime_type,state,byte_size,sha256,ready_at)
       VALUES ($1,$2,$3,$4,$5,1,'{}','image/png','ready',3,repeat('b',64),clock_timestamp())`,
      [variantId, mediaId, sourceBinary, owner, randomUUID()],
    );
    await db.query(
      `INSERT INTO app_internal.binary_objects(id,resource_id,purpose,bucket,object_key,byte_size,sha256)
       VALUES ($1,$2,'variant','media',$3,3,repeat('b',64))`,
      [variantId, mediaId, randomUUID()],
    );
    const publishedTextId = randomUUID();
    const draftTextId = randomUUID();
    const imageElementId = randomUUID();
    const hiddenDraftTextId = randomUUID();
    await db.query(
      "UPDATE photobooks.pages SET content=$1::jsonb WHERE id=$2",
      [JSON.stringify({ elements: [
        { id: publishedTextId, type: "text", text: "Published source marker" },
        { id: imageElementId, type: "image", mediaId, variantId },
      ] }), firstPage],
    );
    await db.query(
      "UPDATE photobooks.pages SET title='Private page title',content=$1::jsonb WHERE id=$2 AND book_id=$3",
      [JSON.stringify({ elements: [{ id: randomUUID(), type: "text", text: "Private page marker" }] }), privatePage, bookId],
    );
    await db.query("UPDATE photobooks.pages SET access_mode='private' WHERE id=$1", [privatePage]);
    const publicationId = (await db.query(
      "SELECT app_internal.publish_photobook($1,$2,$3,2,true) AS id",
      [hashes[0], randomUUID(), bookId],
    )).rows[0].id as string;
    await db.query(
      "UPDATE photobooks.photobooks SET title='Current draft title',status='draft',version=version+1 WHERE id=$1",
      [bookId],
    );
    await db.query(
      "UPDATE photobooks.pages SET content=$1::jsonb WHERE id=$2",
      [JSON.stringify({ elements: [
        { id: draftTextId, type: "text", text: "Draft source marker" },
        { id: imageElementId, type: "image", mediaId, variantId },
        { id: hiddenDraftTextId, type: "text", text: "Hidden draft layer", role: "canvas", hidden: true },
      ] }), firstPage],
    );
    const draftOnlyPrivatePage = (await db.query(
      `SELECT app_internal.create_photobook_page($1,$2,$3,
         (SELECT version FROM photobooks.photobooks WHERE id=$3),NULL,NULL) AS id`,
      [hashes[0], randomUUID(), bookId],
    )).rows[0].id as string;
    await db.query(
      "UPDATE photobooks.pages SET title='Unpublished private page title',access_mode='private' WHERE id=$1",
      [draftOnlyPrivatePage],
    );
    await db.query(
      `INSERT INTO account_platform.resource_grants(id,resource_id,granted_by,grantee_id,space_id,role)
       VALUES ($1,$2,$3,$4,$5,'viewer'),($6,$7,$3,$4,$5,'viewer')`,
      [randomUUID(), bookId, owner, reader, space, randomUUID(), mediaId],
    );
    let publicationBefore = (await db.query(
      "SELECT id,pages FROM photobooks.photobook_publications WHERE id=$1",
      [publicationId],
    )).rows[0];
    let bookBefore = (await db.query(
      "SELECT title,status,version,published_publication_id FROM photobooks.photobooks WHERE id=$1",
      [bookId],
    )).rows[0];
    let pagesBefore = (await db.query(
      "SELECT COALESCE(jsonb_agg(to_jsonb(page) ORDER BY page.id),'[]'::jsonb) AS pages FROM photobooks.pages page WHERE book_id=$1",
      [bookId],
    )).rows[0].pages;

    await page.route(`**/api/media/variants/${variantId}**`, (route) => route.fulfill({
      status: 200,
      contentType: "image/png",
      body: Buffer.from("iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mP8/x8AAwMCAO+/m7cAAAAASUVORK5CYII=", "base64"),
    }));
    await context.addCookies([{
      name: "ourspace_session",
      value: `${sessions[0]}:${tokens[0]}`,
      url: "http://127.0.0.1:3103",
      httpOnly: true,
      sameSite: "Lax",
    }]);
    const publication = (await db.query(
      "SELECT publication_version::text AS version,published_at FROM photobooks.photobook_publications WHERE id=$1",
      [publicationId],
    )).rows[0];
    const assertMetadata = async (region: Locator, count: number, role: string) => {
      await expect(region).toContainText(`Chủ sách Linh · ${count} trang có thể xem`);
      await expect(region).toContainText(`An · ${role}`);
      await expect(region).toContainText(`Phiên bản xuất bản ${publication.version}`);
      await expect(region.getByRole("img", { name: "Bìa mặc định" })).toBeVisible();
      await expect(region.locator("p time")).toHaveCount(2);
      await expect(region).not.toContainText("Invalid Date");
    };
    const checkLibrary = async (isOwner: boolean, role: string) => {
      const libraryResponse = page.waitForResponse((r) => new URL(r.url()).pathname === "/api/photobooks" && r.request().method() === "GET");
      await page.goto("/photobooks");
      const listing = await libraryResponse;
      expect(listing.status()).toBe(200);
      const title = isOwner ? "Current draft title" : "Published book title";
      const card = page.getByRole("listitem").filter({ has: page.getByRole("heading", { name: title, exact: true }) });
      await assertMetadata(card, isOwner ? 3 : 1, role);
      await expect(card.getByText(isOwner ? "Bản nháp" : "Đã xuất bản", { exact: true })).toBeVisible();
      if (!isOwner) {
        expect(await listing.text()).not.toMatch(/Current draft title|Private page|Unpublished private|Draft source marker/);
        await checkPublicationActivity(card);
      }
    };
    const checkPublicationActivity = async (region: Locator) => {
      for (const time of await region.locator("p time").all()) {
        expect(Date.parse((await time.getAttribute("datetime"))!)).toBe(publication.published_at.getTime());
      }
      await region.getByText("Hoạt động gần đây").click();
      await expect(region.locator("details li")).toHaveCount(1);
      await expect(region.locator("details li")).toContainText("Xuất bản");
      expect(Date.parse((await region.locator("details time").getAttribute("datetime"))!)).toBe(publication.published_at.getTime());
    };
    await checkLibrary(true, "Xem");
    const initialBookResponse = page.waitForResponse((response) =>
      response.url().includes(`/api/photobooks/${bookId}`) && response.request().method() === "GET",
    );
    await page.goto(`/photobooks/${encodeURIComponent(bookId)}`);
    const initialBookResult = await initialBookResponse;
    expect(initialBookResult.status(), initialBookResult.url()).toBe(200);
    const readerChoice = page.getByLabel("Chọn ấn bản để đọc");
    await expect(readerChoice).toHaveValue("draft");
    await assertMetadata(page.getByRole("region", { name: "Tổng quan photobook" }), 3, "Xem");
    await expect(page.getByRole("heading", { name: "Current draft title", exact: true })).toBeVisible();
    await readerChoice.selectOption("published");
    const readerPage = page.getByRole("region", { name: "Page 1", exact: true });
    await expect(readerPage.getByText("Published source marker", { exact: true })).toBeVisible();
    await expect(page.getByRole("main").getByText(/Ấn bản đã xuất bản · Khổ dọc/)).toBeVisible();
    await expect(page.getByLabel("Tên trang")).toHaveCount(0);
    const draftSourceLoaded = page.waitForResponse((response) =>
      response.url().endsWith(`/api/photobooks/${bookId}?source=draft`) && response.request().method() === "GET",
    );
    await readerChoice.selectOption("draft");
    const draftResponse = await draftSourceLoaded;
    const draftProjection = (await draftResponse.json()).book;
    expect(draftProjection.pages[0].content.elements.map((element: { id: string }) => element.id)).toContain(hiddenDraftTextId);
    await expect(readerPage.getByText("Draft source marker", { exact: true })).toBeVisible();
    const editDraft = page.getByRole("button", { name: "Mở bản nháp để chỉnh sửa" });
    await expect(editDraft).toBeVisible();
    await editDraft.click();
    await expect(page.getByLabel("Tên trang")).toHaveValue("Page 1");
    const hiddenDraftRow = page.locator(`[data-element-id="${hiddenDraftTextId}"]`);
    await expect(hiddenDraftRow).toBeVisible();
    await expect(hiddenDraftRow.getByRole("button", { name: "Hidden draft layer · Đang ẩn" })).toBeVisible();
    const showHiddenResponse = page.waitForResponse((response) =>
      response.url().endsWith(`/api/photobooks/${bookId}/pages/${firstPage}/elements/${hiddenDraftTextId}/state`) && response.request().method() === "PATCH",
    );
    const showHiddenRefresh = page.waitForResponse((response) =>
      response.url().endsWith(`/api/photobooks/${bookId}?source=draft`) && response.request().method() === "GET",
    );
    await hiddenDraftRow.getByRole("button", { name: "Hiện lớp" }).click();
    expect((await showHiddenResponse).status()).toBe(200);
    await showHiddenRefresh;
    await expect(hiddenDraftRow.getByRole("button", { name: "Hidden draft layer" })).toBeVisible();
    publicationBefore = (await db.query(
      "SELECT id,pages FROM photobooks.photobook_publications WHERE id=$1",
      [publicationId],
    )).rows[0];
    bookBefore = (await db.query(
      "SELECT title,status,version,published_publication_id FROM photobooks.photobooks WHERE id=$1",
      [bookId],
    )).rows[0];
    pagesBefore = (await db.query(
      "SELECT COALESCE(jsonb_agg(to_jsonb(page) ORDER BY page.id),'[]'::jsonb) AS pages FROM photobooks.pages page WHERE book_id=$1",
      [bookId],
    )).rows[0].pages;

    const pdfChoice = page.getByLabel("Chọn nguồn nội dung PDF");
    await pdfChoice.selectOption("draft");
    const pdfPreparation = page.waitForResponse((response) =>
      response.url().includes(`/api/photobooks/${bookId}?source=draft`) && response.request().method() === "GET",
    );
    await page.getByRole("button", { name: "Kiểm tra và chuẩn bị PDF" }).click();
    expect((await pdfPreparation).status()).toBe(200);
    const printButton = page.getByRole("button", { name: "In / lưu PDF" });
    await expect(printButton).toBeEnabled();

    await page.evaluate(() => {
      const state = { calls: [] as string[], heldFrame: null as FrameRequestCallback | null, holdNextFrame: false };
      (window as unknown as { __pdfPrintTest?: typeof state }).__pdfPrintTest = state;
      window.print = () => {
        document.body.setAttribute("data-print-invoked", "true");
        state.calls.push(document.querySelector<HTMLElement>("[data-pdf-export]")?.dataset.source ?? "missing");
      };
    });
    page.on("dialog", (dialog) => dialog.accept());
    let releaseDraftPrint!: () => void;
    let markDraftPrintStarted!: () => void;
    const draftPrintGate = new Promise<void>((resolve) => { releaseDraftPrint = resolve; });
    const draftPrintStarted = new Promise<void>((resolve) => { markDraftPrintStarted = resolve; });
    let holdDraftPrint = true;
    let failPublishedPrintOnce = false;
    await page.route("**/api/photobooks/**", async (route) => {
      const url = new URL(route.request().url());
      if (failPublishedPrintOnce && route.request().method() === "GET" &&
          url.pathname.endsWith(`/${bookId}`) && url.searchParams.get("source") === "published") {
        failPublishedPrintOnce = false;
        await route.fulfill({ status: 429, contentType: "application/json", body: JSON.stringify({ error: "rate_limited" }) });
        return;
      }
      if (holdDraftPrint && route.request().method() === "GET" &&
          url.pathname.endsWith(`/${bookId}`) && url.searchParams.get("source") === "draft") {
        holdDraftPrint = false;
        markDraftPrintStarted();
        await draftPrintGate;
      }
      await route.continue();
    });
    const delayedDraftCheck = page.waitForResponse((response) =>
      response.url().includes(`/api/photobooks/${bookId}?source=draft`) && response.request().method() === "GET",
    );
    await printButton.click();
    await draftPrintStarted;
    await expect(page.locator('[data-export-status="processing"]')).toBeVisible();
    await expect(printButton).toBeDisabled();
    await readerChoice.selectOption("published");
    await expect(page.getByRole("main").getByText(/Ấn bản đã xuất bản · Khổ dọc/)).toBeVisible();
    releaseDraftPrint();
    await delayedDraftCheck;
    await expect(page.locator("body")).not.toHaveAttribute("data-print-invoked", "true");
    await readerChoice.selectOption("draft");
    await expect(page.getByRole("button", { name: "Mở bản nháp để chỉnh sửa" })).toBeVisible();
    await page.getByRole("button", { name: "Mở bản nháp để chỉnh sửa" }).click();
    await expect(page.getByLabel("Tên trang")).toHaveValue("Page 1");

    const validDraftPdfPreparation = page.waitForResponse((response) =>
      response.url().includes(`/api/photobooks/${bookId}?source=draft`) && response.request().method() === "GET",
    );
    await page.getByRole("button", { name: "Kiểm tra và chuẩn bị PDF" }).click();
    expect((await validDraftPdfPreparation).status()).toBe(200);
    await expect(printButton).toBeEnabled();
    await expect(page.locator('[data-export-status="ready"]').first()).toBeVisible();
    await expect(page.getByText(/PDF đã tải xuống là bản sao bên ngoài Our Space và không thể thu hồi/)).toBeVisible();
    await expect(page.getByText(/ảnh có kích thước nguồn dưới 1200 × 900 px/)).toBeVisible();
    await printButton.click();
    await expect(page.locator("body")).toHaveAttribute("data-print-invoked", "true");
    await expect(page.locator('[data-export-status="completed"]')).toBeVisible();
    expect(await page.evaluate(() => (window as unknown as { __pdfPrintTest: { calls: string[] } }).__pdfPrintTest.calls)).toEqual(["draft"]);
    const draftPdfBytes = await page.pdf({ format: "A4", printBackground: true, preferCSSPageSize: true });
    expect(draftPdfBytes.subarray(0, 5).toString("ascii")).toBe("%PDF-");
    expect(draftPdfBytes.toString("latin1").match(/\/Type \/Page\b/g)).toHaveLength(3);
    await page.evaluate(() => {
      window.dispatchEvent(new Event("afterprint"));
      document.body.removeAttribute("data-print-invoked");
    });

    await pdfChoice.selectOption("published");
    const pdfPage = page.locator('[data-pdf-page="1"]');
    await expect(pdfPage.getByText("Published source marker", { exact: true })).toBeVisible();
    await expect(pdfPage.getByText("Draft source marker", { exact: true })).toHaveCount(0);
    const publishedPdfPreparation = page.waitForResponse((response) =>
      response.url().includes(`/api/photobooks/${bookId}?source=published`) && response.request().method() === "GET",
    );
    await page.getByRole("button", { name: "Kiểm tra và chuẩn bị PDF" }).click();
    expect((await publishedPdfPreparation).status()).toBe(200);
    await expect(printButton).toBeEnabled();
    await expect(page.locator('[data-export-status="ready"]').first()).toBeVisible();
    failPublishedPrintOnce = true;
    const failedPublishedCheck = page.waitForResponse((response) =>
      response.url().includes(`/api/photobooks/${bookId}?source=published`) && response.request().method() === "GET",
    );
    await printButton.click();
    expect((await failedPublishedCheck).status()).toBe(429);
    await expect(page.locator('[data-export-status="failed"]')).toBeVisible();
    expect(await page.evaluate(() => (window as unknown as { __pdfPrintTest: { calls: string[] } }).__pdfPrintTest.calls)).toEqual(["draft"]);

    const retryPublishedPreparation = page.waitForResponse((response) =>
      response.url().includes(`/api/photobooks/${bookId}?source=published`) && response.request().method() === "GET",
    );
    await page.getByRole("button", { name: "Kiểm tra và chuẩn bị PDF" }).click();
    expect((await retryPublishedPreparation).status()).toBe(200);
    await expect(printButton).toBeEnabled();
    await expect(page.locator('[data-export-status="ready"]').first()).toBeVisible();
    await printButton.click();
    await expect(page.locator("body")).toHaveAttribute("data-print-invoked", "true");
    await expect(page.locator('[data-export-status="completed"]')).toBeVisible();
    expect(await page.evaluate(() => (window as unknown as { __pdfPrintTest: { calls: string[] } }).__pdfPrintTest.calls)).toEqual(["draft", "published"]);
    const publishedPdfBytes = await page.pdf({ format: "A4", printBackground: true, preferCSSPageSize: true });
    expect(publishedPdfBytes.subarray(0, 5).toString("ascii")).toBe("%PDF-");
    expect(publishedPdfBytes.byteLength).toBeGreaterThan(1_000);
    expect(publishedPdfBytes.toString("latin1").match(/\/Type \/Page\b/g)).toHaveLength(2);
    await page.evaluate(() => {
      window.dispatchEvent(new Event("afterprint"));
      document.body.removeAttribute("data-print-invoked");
    });

    await page.evaluate(() => {
      document.body.removeAttribute("data-print-invoked");
      const testState = (window as unknown as { __pdfPrintTest: { calls: string[]; heldFrame: FrameRequestCallback | null; holdNextFrame: boolean } }).__pdfPrintTest;
      testState.holdNextFrame = true;
      const requestFrame = window.requestAnimationFrame.bind(window);
      window.requestAnimationFrame = (callback) => {
        if (testState.holdNextFrame) {
          testState.holdNextFrame = false;
          testState.heldFrame = callback;
          return 1;
        }
        return requestFrame(callback);
      };
    });
    await printButton.click();
    await expect.poll(() => page.evaluate(() =>
      (window as unknown as { __pdfPrintTest: { heldFrame: FrameRequestCallback | null } }).__pdfPrintTest.heldFrame !== null,
    )).toBe(true);
    await readerChoice.selectOption("published");
    await expect(page.getByRole("main").getByText(/Ấn bản đã xuất bản · Khổ dọc/)).toBeVisible();
    await page.evaluate(async () => {
      const testState = (window as unknown as { __pdfPrintTest: { heldFrame: FrameRequestCallback | null } }).__pdfPrintTest;
      testState.heldFrame?.(performance.now());
      testState.heldFrame = null;
      await new Promise((resolve) => window.setTimeout(resolve, 0));
    });
    await expect(page.locator("body")).not.toHaveAttribute("data-print-invoked", "true");
    expect(await page.evaluate(() => (window as unknown as { __pdfPrintTest: { calls: string[] } }).__pdfPrintTest.calls)).toEqual(["draft", "published"]);

    await context.clearCookies();
    await context.addCookies([{
      name: "ourspace_session",
      value: `${sessions[1]}:${tokens[1]}`,
      url: "http://127.0.0.1:3103",
      httpOnly: true,
      sameSite: "Lax",
    }]);
    await page.goto(`/photobooks/${encodeURIComponent(bookId)}`);
    await expect(page.getByRole("region", { name: "Page 1", exact: true }).getByText("Published source marker", { exact: true })).toBeVisible();
    await expect(page.getByText("Chỉ các trang và ảnh được phép truy cập mới xuất hiện ở đây.", { exact: true })).toBeVisible();
    await expect(page.getByText("PDF chỉ bao gồm các trang và ảnh bạn có quyền truy cập.", { exact: true })).toBeVisible();
    await expect(page.getByLabel("Chọn ấn bản để đọc")).toHaveCount(0);
    const headers = { cookie: `ourspace_session=${sessions[1]}:${tokens[1]}` };
    const deniedDraft = await page.request.get(`/api/photobooks/${bookId}?source=draft`, { headers });
    expect(deniedDraft.status()).toBe(404);
    const publishedResponse = await page.request.get(`/api/photobooks/${bookId}?source=published`, { headers });
    expect(publishedResponse.status()).toBe(200);
    const publishedProjection = (await publishedResponse.json()).book;
    const defaultProjection = (await (await page.request.get(`/api/photobooks/${bookId}`, { headers })).json()).book;
    expect(defaultProjection.source).toBe("published");
    expect(defaultProjection).not.toHaveProperty("omittedPrivatePageCount");
    expect(publishedProjection).not.toHaveProperty("omittedPrivatePageCount");
    expect(JSON.stringify(defaultProjection)).not.toContain("Unpublished private page title");
    expect(publishedProjection.pages).toHaveLength(1);
    expect(JSON.stringify(publishedProjection)).toContain(imageElementId);
    expect(JSON.stringify(publishedProjection)).not.toContain("Private page marker");
    const overview = page.getByRole("region", { name: "Tổng quan photobook" });
    await expect(page.getByRole("heading", { name: "Published book title", exact: true })).toBeVisible();
    await assertMetadata(overview, 1, "Xem");
    await checkPublicationActivity(overview);
    await checkLibrary(false, "Xem");
    await db.query(
      `WITH retired AS (
         UPDATE account_platform.resource_grants SET revoked_at=clock_timestamp()
         WHERE resource_id=$1 AND grantee_id=$2 AND revoked_at IS NULL
         RETURNING resource_id,granted_by,grantee_id,space_id
       )
       INSERT INTO account_platform.resource_grants(id,resource_id,granted_by,grantee_id,space_id,role)
       SELECT $3,resource_id,granted_by,grantee_id,space_id,'commenter' FROM retired`,
      [bookId, reader, randomUUID()],
    );
    await checkLibrary(false, "Bình luận");
    await page.goto(`/photobooks/${bookId}#page=${draftOnlyPrivatePage}`);
    await expect(page.getByRole("heading", { name: "Published book title", exact: true })).toBeVisible();
    await assertMetadata(overview, 1, "Bình luận");
    await checkPublicationActivity(overview);
    await expect(page.getByRole("main")).not.toContainText(/Current draft title|Private page marker|Unpublished private/);
    await expect(page.getByLabel("Chọn ấn bản để đọc")).toHaveCount(0);
    expect((await page.request.get(`/api/photobooks/${bookId}?source=draft`, { headers })).status()).toBe(404);

    await db.query(
      "UPDATE account_platform.resource_grants SET revoked_at=clock_timestamp() WHERE resource_id=$1 AND grantee_id=$2 AND revoked_at IS NULL",
      [mediaId, reader],
    );
    const revokedResponse = await page.request.get(`/api/photobooks/${bookId}?source=published`, { headers });
    const revokedProjection = (await revokedResponse.json()).book;
    expect(JSON.stringify(revokedProjection)).not.toContain(imageElementId);
    expect((await db.query(
      "SELECT id,pages FROM photobooks.photobook_publications WHERE id=$1",
      [publicationId],
    )).rows[0]).toEqual(publicationBefore);
    expect((await db.query(
      "SELECT title,status,version,published_publication_id FROM photobooks.photobooks WHERE id=$1",
      [bookId],
    )).rows[0]).toEqual(bookBefore);
    expect((await db.query(
      "SELECT COALESCE(jsonb_agg(to_jsonb(page) ORDER BY page.id),'[]'::jsonb) AS pages FROM photobooks.pages page WHERE book_id=$1",
      [bookId],
    )).rows[0].pages).toEqual(pagesBefore);

    await context.clearCookies();
    await context.addCookies([{
      name: "ourspace_session",
      value: `${sessions[0]}:${tokens[0]}`,
      url: "http://127.0.0.1:3103",
      httpOnly: true,
      sameSite: "Lax",
    }]);
    const orientationPreview = page.waitForResponse((response) =>
      response.url().endsWith(`/api/photobooks/${bookId}/orientation`) &&
      response.request().method() === "GET",
    );
    await page.goto(`/photobooks/${encodeURIComponent(bookId)}`);
    const orientationButton = page.getByRole("button", { name: "Xem trước đổi khổ" });
    await expect(orientationButton).toBeVisible();
    await orientationPreview;
    await orientationButton.click();
    const orientationDialog = page.getByRole("dialog", { name: "Xem trước đổi khổ sách" });
    await expect(orientationDialog.getByText(/Book có 3 trang/)).toBeVisible();
    await expect(orientationDialog.getByText(/không tự cắt ảnh hoặc xóa chữ/)).toBeVisible();
    await expect(orientationDialog.getByText("Hiện tại: khổ Dọc")).toBeVisible();
    await expect(orientationDialog.getByText("Sau khi đổi: khổ Ngang")).toBeVisible();
    const pagesBeforeOrientation = (await db.query(
      "SELECT COALESCE(jsonb_agg(to_jsonb(page) ORDER BY page.id),'[]'::jsonb) AS pages FROM photobooks.pages page WHERE book_id=$1",
      [bookId],
    )).rows[0].pages;
    const publicationBeforeOrientation = (await db.query(
      "SELECT id,pages FROM photobooks.photobook_publications WHERE id=$1",
      [publicationId],
    )).rows[0];
    const orientationChangeResponse = page.waitForResponse((response) =>
      response.url().endsWith(`/api/photobooks/${bookId}/orientation`) &&
      response.request().method() === "PATCH",
    );
    await orientationDialog.getByRole("button", { name: "Xác nhận đổi khổ" }).click();
    expect((await orientationChangeResponse).status()).toBe(200);
    await expect(page.getByRole("main").getByText(/Bản nháp hiện tại · Khổ ngang/)).toBeVisible();
    expect((await db.query("SELECT orientation FROM photobooks.photobooks WHERE id=$1", [bookId])).rows[0].orientation).toBe("landscape");
    expect((await db.query(
      "SELECT COALESCE(jsonb_agg(to_jsonb(page) ORDER BY page.id),'[]'::jsonb) AS pages FROM photobooks.pages page WHERE book_id=$1",
      [bookId],
    )).rows[0].pages).toEqual(pagesBeforeOrientation);
    expect((await db.query(
      "SELECT id,pages FROM photobooks.photobook_publications WHERE id=$1",
      [publicationId],
    )).rows[0]).toEqual(publicationBeforeOrientation);

    await page.getByLabel("Chọn ấn bản để đọc").selectOption("published");
    await expect(page.getByRole("main").getByText(/Ấn bản đã xuất bản · Khổ dọc/)).toBeVisible();
    await expect(page.locator("[data-reader-canvas]")).toHaveAttribute("data-orientation", "portrait");
    const pdfChoiceAfterOrientation = page.getByLabel("Chọn nguồn nội dung PDF");
    await pdfChoiceAfterOrientation.selectOption("draft");
    await expect(page.locator('[data-pdf-export] [data-orientation="landscape"]')).toBeVisible();
    const pdfOrientationPreparation = page.waitForResponse((response) =>
      response.url().includes(`/api/photobooks/${bookId}?source=draft`) &&
      response.request().method() === "GET",
    );
    await page.getByRole("button", { name: "Kiểm tra và chuẩn bị PDF" }).click();
    expect((await pdfOrientationPreparation).status()).toBe(200);
    const orientationPrintButton = page.getByRole("button", { name: "In / lưu PDF" });
    await expect(orientationPrintButton).toBeEnabled();
    await page.evaluate(() => {
      window.print = () => document.body.setAttribute("data-orientation-print", "true");
    });
    await orientationPrintButton.click();
    await expect(page.locator("body")).toHaveAttribute("data-orientation-print", "true");
    const orientationPdf = await page.pdf({ format: "A4", printBackground: true, preferCSSPageSize: true });
    const mediaBox = orientationPdf.toString("latin1").match(/\/MediaBox\s+\[([^\]]+)\]/);
    expect(mediaBox).not.toBeNull();
    const dimensions = mediaBox?.[1].trim().split(/\s+/).map(Number);
    expect(dimensions?.[2]).toBeGreaterThan(dimensions?.[3] ?? 0);
    await page.evaluate(() => window.dispatchEvent(new Event("afterprint")));

    await page.getByLabel("Chọn ấn bản để đọc").selectOption("draft");
    await page.getByRole("button", { name: "Mở bản nháp để chỉnh sửa" }).click();
    await expect(page.getByRole("button", { name: "Khôi phục khổ trước" })).toBeVisible();
    const orientationRestoreResponse = page.waitForResponse((response) =>
      response.url().endsWith(`/api/photobooks/${bookId}/orientation`) &&
      response.request().method() === "POST",
    );
    await page.getByRole("button", { name: "Khôi phục khổ trước" }).click();
    expect((await orientationRestoreResponse).status()).toBe(200);
    await expect(page.getByRole("main").getByText(/Bản nháp hiện tại · Khổ dọc/)).toBeVisible();
    expect((await db.query("SELECT orientation FROM photobooks.photobooks WHERE id=$1", [bookId])).rows[0].orientation).toBe("portrait");
    expect((await db.query(
      "SELECT COALESCE(jsonb_agg(to_jsonb(page) ORDER BY page.id),'[]'::jsonb) AS pages FROM photobooks.pages page WHERE book_id=$1",
      [bookId],
    )).rows[0].pages).toEqual(pagesBeforeOrientation);
    expect((await db.query(
      "SELECT id,pages FROM photobooks.photobook_publications WHERE id=$1",
      [publicationId],
    )).rows[0]).toEqual(publicationBeforeOrientation);
  } finally {
    await db.query("UPDATE account_platform.sessions SET revoked_at=clock_timestamp() WHERE id=ANY($1::uuid[])", [sessions]);
    if (bookId) await db.query("UPDATE account_platform.resources SET deleted_at=clock_timestamp() WHERE id=$1", [bookId]);
    if (mediaId) await db.query("UPDATE account_platform.resources SET deleted_at=clock_timestamp() WHERE id=$1", [mediaId]);
    await db.end();
  }
});
