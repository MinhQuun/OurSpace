import { expect, test } from "@playwright/test";
import { createHash, randomBytes, randomUUID } from "node:crypto";
import { readFileSync } from "node:fs";
import { Pool } from "pg";
import sharp from "sharp";

test("DI-01/03 Diary reading, partner access, retained history and private restore", async ({ browser, page, context }) => {
  const db = new Pool({
    host: "127.0.0.1",
    port: 55432,
    database: process.env.OURSPACE_E2E_DATABASE ?? "ourspace",
    user: "ourspace_owner",
    password: readFileSync(".local/db-password", "utf8").trim(),
    max: 2,
  });
  const owner = randomUUID();
  const partner = randomUUID();
  const sessionIds = [randomUUID(), randomUUID()];
  const tokens = [randomBytes(32).toString("base64url"), randomBytes(32).toString("base64url")];
  const hashes = tokens.map((token) => createHash("sha256").update(token).digest("hex"));
  const partnerContext = await browser.newContext();
  const partnerPage = await partnerContext.newPage();
  try {
    await db.query("INSERT INTO account_platform.accounts(id,state) VALUES ($1,'active'),($2,'active')", [owner, partner]);
    await db.query(
      "INSERT INTO account_platform.sessions(id,account_id,token_hash,expires_at) VALUES ($1,$2,$3,now()+interval '1 hour'),($4,$5,$6,now()+interval '1 hour')",
      [sessionIds[0], owner, hashes[0], sessionIds[1], partner, hashes[1]],
    );
    await context.addCookies([{
      name: "ourspace_session",
      value: sessionIds[0] + ":" + tokens[0],
      url: "http://127.0.0.1:3103",
      httpOnly: true,
      sameSite: "Lax",
    }]);
    await partnerContext.addCookies([{
      name: "ourspace_session",
      value: sessionIds[1] + ":" + tokens[1],
      url: "http://127.0.0.1:3103",
      httpOnly: true,
      sameSite: "Lax",
    }]);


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
    const create = async (date: string, title: string, body: string) =>
      (await db.query(
        "SELECT app_internal.create_diary_entry_with_metadata($1,$2,$3,$4,$5,'Bình yên',ARRAY['trip']) AS id",
        [hashes[0], randomUUID(), date, title, body],
      )).rows[0].id as string;
    const name = "Mùa gió trên đồi";
    const entry = await create("2023-08-12", name, "Ngắm **hoàng hôn**");
    await db.query("SELECT app_internal.publish_diary_entry($1,$2,$3,1)", [hashes[0], randomUUID(), entry]);
    const other = "Bản nháp không chia sẻ";
    await create("2020-11-30", other, "Giấc mơ riêng tư");
    const detail = "/diary/read?entry=" + entry;
    await partnerPage.goto(detail);
    await expect(partnerPage.getByRole("main").getByRole("alert")).toContainText("Không thể đọc");
    await expect(partnerPage.getByText(name)).toHaveCount(0);
    await page.goto("/diary");
    await page.getByRole("link", { name: "Đọc và tìm nhật ký" }).click();
    const cards = page.locator("main h2");
    await expect(cards).toHaveText([name, other]);
    await page.getByText("Bộ lọc và sắp xếp").click();
    await page.getByLabel("Sắp xếp theo").selectOption("created");
    const apply = page.getByRole("button", { name: "Áp dụng bộ lọc" });
    await apply.click();
    await expect(cards).toHaveText([other, name]);
    await page.getByLabel("Từ ngày").fill("2023-08-01");
    await page.getByLabel("Đến ngày").fill("2023-08-31");
    await page.getByLabel("Thẻ", { exact: true }).fill("trip");
    await page.getByLabel("Tâm trạng").fill("Bình yên");
    await page.getByLabel("Tìm trong nhật ký").fill("hoàng hôn");
    await apply.click();
    await expect(cards).toHaveText([name]);
    await page.getByRole("link", { name: new RegExp(name) }).click();
    await expect(page.locator("article strong")).toHaveText("hoàng hôn");
    await expect(page.getByRole("heading", { name })).toBeVisible();
    expect(await page.evaluate(() => document.documentElement.scrollWidth <= window.innerWidth)).toBeTruthy();
    const confirmed = async (label: string) => {
      page.once("dialog", (dialog) => dialog.accept());
      const saved = page.waitForResponse((r) => r.url().endsWith("/api/diary/explore") && r.request().method() === "PATCH");
      await page.getByRole("button", { name: label, exact: true }).click();
      expect((await saved).status()).toBe(200);
    };
    await page.getByLabel("Địa điểm ghi trong bài").fill("Đà Lạt");
    await confirmed("Lưu địa điểm");
    await expect(page.getByText(/Đà Lạt · Bình yên/)).toBeVisible();
    page.once("dialog", (dialog) => dialog.dismiss());
    await page.getByRole("button", { name: "Chia sẻ với người ấy" }).click();
    expect((await db.query("SELECT count(*)::int AS n FROM account_platform.resource_grants WHERE resource_id=$1", [entry])).rows[0].n).toBe(0);
    const sent: string[] = [];
    await page.route("**/api/diary/explore", async route => {
      if (route.request().method() !== "PATCH") return route.continue();
      sent.push(route.request().postDataJSON().commandId);
      if (sent.length !== 1) return route.continue();
      const response = await route.fetch();
      expect(response.status()).toBe(200);
      await route.abort("failed");
    });
    page.once("dialog", (dialog) => dialog.accept());
    await page.getByRole("button", { name: "Chia sẻ với người ấy" }).click();
    await page.getByRole("button", { name: "Thử lại đúng thao tác" }).click();
    await expect(page.getByRole("button", { name: "Thu hồi chia sẻ" })).toBeVisible();
    expect(sent).toEqual([expect.any(String), sent[0]]);
    await partnerPage.goto("/diary/read");
    await expect(partnerPage.locator("main h2")).toHaveText([name]);
    await partnerPage.getByRole("link", { name: new RegExp(name) }).click();
    await expect(partnerPage.locator("article strong")).toHaveText("hoàng hôn");
    await expect(partnerPage.getByRole("link", { name: "Chỉnh sửa" })).toHaveCount(0);
    await expect(partnerPage.getByRole("button", { name: "Lịch sử chỉnh sửa" })).toHaveCount(0);
    const forbidden = await partnerPage.evaluate(async entryId => (await fetch("/api/diary/explore", {
      method:"PATCH",headers:{"Content-Type":"application/json"},
      body:JSON.stringify({entryId,commandId:crypto.randomUUID(),confirmed:true,action:"archive",expectedVersion:4}),
    })).status,entry);
    expect(forbidden).toBe(403);
    await confirmed("Thu hồi chia sẻ");
    await partnerPage.getByRole("button", { name: "Tải lại" }).click();
    await expect(partnerPage.getByRole("main").getByRole("alert")).toBeVisible();
    await expect(partnerPage.locator("article")).toHaveCount(0);
    await page.getByRole("button", { name: "Lịch sử chỉnh sửa" }).click();
    await expect(page.getByText(/Phiên bản 1 ·/)).toBeVisible();
    await page.getByRole("link", { name: "Thêm vào Photobook" }).click();
    await expect(page.getByLabel("Tiêu đề")).toHaveValue(name);
    await expect(page.locator("#diary-snapshot-book")).toBeVisible();
    await page.goto(detail);
    await confirmed("Lưu trữ");
    await confirmed("Bỏ lưu trữ");
    await confirmed("Chuyển vào thùng rác");
    await expect(page.getByRole("button", { name: "Khôi phục nhật ký" })).toBeVisible();
    await confirmed("Khôi phục nhật ký");
    await expect(page.getByRole("button", { name: "Chia sẻ với người ấy" })).toBeVisible();
    await partnerPage.reload();
    await expect(partnerPage.getByRole("main").getByRole("alert")).toBeVisible();
    await expect(partnerPage.getByText(name)).toHaveCount(0);
  } finally {
    await partnerContext.close();
    await db.query("UPDATE account_platform.sessions SET revoked_at=clock_timestamp() WHERE id=ANY($1::uuid[])", [sessionIds]);
    await db.end();
  }
});

test("private Diary Timeline uses Event Date and prevents silent overwrites", async ({ browser, page, context }) => {
  const db = new Pool({
    host: "127.0.0.1",
    port: 55432,
    database: process.env.OURSPACE_E2E_DATABASE ?? "ourspace",
    user: "ourspace_owner",
    password: readFileSync(".local/db-password", "utf8").trim(),
    max: 2,
  });
  const owner = randomUUID();
  const partner = randomUUID();
  const sessionIds = [randomUUID(), randomUUID()];
  const tokens = [randomBytes(32).toString("base64url"), randomBytes(32).toString("base64url")];
  const hashes = tokens.map((token) => createHash("sha256").update(token).digest("hex"));
  const entryIds: string[] = [];
  const secondContext = await browser.newContext();
  const partnerContext = await browser.newContext();
  const secondPage = await secondContext.newPage();
  const partnerPage = await partnerContext.newPage();
  try {
    await db.query("INSERT INTO account_platform.accounts(id,state) VALUES ($1,'active'),($2,'active')", [owner, partner]);
    await db.query(
      "INSERT INTO account_platform.sessions(id,account_id,token_hash,expires_at) VALUES ($1,$2,$3,now()+interval '1 hour'),($4,$5,$6,now()+interval '1 hour')",
      [sessionIds[0], owner, hashes[0], sessionIds[1], partner, hashes[1]],
    );
    await context.addCookies([{
      name: "ourspace_session",
      value: sessionIds[0] + ":" + tokens[0],
      url: "http://127.0.0.1:3103",
      httpOnly: true,
      sameSite: "Lax",
    }]);
    await secondContext.addCookies([{
      name: "ourspace_session",
      value: sessionIds[0] + ":" + tokens[0],
      url: "http://127.0.0.1:3103",
      httpOnly: true,
      sameSite: "Lax",
    }]);
    await partnerContext.addCookies([{
      name: "ourspace_session",
      value: sessionIds[1] + ":" + tokens[1],
      url: "http://127.0.0.1:3103",
      httpOnly: true,
      sameSite: "Lax",
    }]);

    await page.goto("/diary");
    await expect(page.getByRole("heading", { name: "Nhật ký của chúng mình" })).toBeVisible();
    await page.getByRole("button", { name: "Viết bài mới" }).click();
    await page.getByLabel("Ngày sự kiện").fill("2020-02-14");
    await page.getByLabel("Tiêu đề").fill("Ngày kỷ niệm đầu tiên");
    await expect(page.getByRole("button", { name: "Xuất bản" })).toBeDisabled();
    const createResponse = page.waitForResponse((response) =>
      response.url().endsWith("/api/diary") && response.request().method() === "POST",
    );
    await page.getByRole("button", { name: "Lưu bản nháp" }).click();
    const created = await createResponse;
    expect(created.status()).toBe(201);
    const draft = await created.json() as { id: string };
    entryIds.push(draft.id);
    await expect(page.getByRole("status").getByText("Đã lưu bản nháp riêng tư.")).toBeVisible();
    const savedDate = await db.query(
      "SELECT e.event_date::text,r.owner_id,e.created_at<=clock_timestamp() AS server_time,e.status FROM photobooks.diary_entries e JOIN account_platform.resources r ON r.id=e.id WHERE e.id=$1",
      [draft.id],
    );
    expect(savedDate.rows[0]).toEqual({
      event_date: "2020-02-14",
      owner_id: owner,
      server_time: true,
      status: "draft",
    });

    const newerCommand = randomUUID();
    const newerEntry = await db.query<{ id: string }>(
      "SELECT app_internal.create_diary_entry($1,$2,'2024-08-23'::date,'A newer event','Dinner by the lake') AS id",
      [hashes[0], newerCommand],
    );
    entryIds.push(newerEntry.rows[0].id);
    await page.reload();
    const timelineItems = page.getByRole("listitem");
    await expect(timelineItems).toHaveCount(2);
    await expect(timelineItems.nth(0)).toContainText("23 tháng 8, 2024");
    await expect(timelineItems.nth(1)).toContainText("14 tháng 2, 2020");
    await expect(page.locator("html")).toHaveJSProperty(
      "scrollWidth",
      await page.locator("html").evaluate((node) => node.clientWidth),
    );

    const olderCard = page.getByRole("listitem").filter({ hasText: "Ngày kỷ niệm đầu tiên" });
    await olderCard.getByRole("button").click();
    await page.getByRole("textbox", { name: /^Câu chuyện/ }).fill("Nội dung từ phiên A vẫn còn trên màn hình");
    await secondPage.goto("/diary");
    const secondOlderCard = secondPage.getByRole("listitem").filter({ hasText: "Ngày kỷ niệm đầu tiên" });
    await secondOlderCard.getByRole("button").click();
    await secondPage.getByRole("textbox", { name: /^Câu chuyện/ }).fill("Phiên B lưu nội dung trước");
    const secondSave = secondPage.waitForResponse((response) =>
      response.url().endsWith("/api/diary/" + draft.id) && response.request().method() === "PATCH",
    );
    await secondPage.getByRole("button", { name: "Lưu bản nháp" }).click();
    expect((await secondSave).status()).toBe(200);
    await expect(secondPage.getByRole("status").getByText("Đã lưu nhật ký.")).toBeVisible();

    const staleSave = page.waitForResponse((response) =>
      response.url().endsWith("/api/diary/" + draft.id) && response.request().method() === "PATCH",
    );
    await page.getByRole("button", { name: "Lưu bản nháp" }).click();
    expect((await staleSave).status()).toBe(409);
    await expect(page.getByRole("alert").getByText(/thay đổi ở phiên khác/)).toBeVisible();
    await expect(page.getByRole("textbox", { name: /^Câu chuyện/ })).toHaveValue("Nội dung từ phiên A vẫn còn trên màn hình");
    expect((await db.query("SELECT body,version::int AS version FROM photobooks.diary_entries WHERE id=$1", [draft.id])).rows[0])
      .toMatchObject({ body: "Phiên B lưu nội dung trước", version: 2 });
    page.once("dialog", (dialog) => dialog.accept());
    await page.getByRole("button", { name: "Tải phiên bản mới từ máy chủ" }).click();
    await expect(page.getByRole("textbox", { name: /^Câu chuyện/ })).toHaveValue("Phiên B lưu nội dung trước");
    await expect(page.getByText("Đã tải nội dung mới từ máy chủ.")).toBeVisible();

    await page.getByRole("textbox", { name: /^Câu chuyện/ }).fill("Một câu chuyện đã sẵn sàng để chia sẻ trong phạm vi được cấp.");
    const publishSave = page.waitForResponse((response) =>
      response.url().endsWith("/api/diary/" + draft.id) && response.request().method() === "PATCH",
    );
    await page.getByRole("button", { name: "Lưu bản nháp" }).click();
    expect((await publishSave).status()).toBe(200);
    await expect(page.getByRole("status").getByText("Đã lưu nhật ký.")).toBeVisible();
    const publishResponse = page.waitForResponse((response) =>
      response.url().endsWith("/api/diary/" + draft.id + "/publish") && response.request().method() === "POST",
    );
    await page.getByRole("button", { name: "Xuất bản" }).click();
    expect((await publishResponse).status()).toBe(200);
    await expect(page.getByRole("status").getByText("Nhật ký đã được xuất bản.")).toBeVisible();
    expect((await db.query("SELECT status,published_at IS NOT NULL AS published FROM photobooks.diary_entries WHERE id=$1", [draft.id])).rows[0])
      .toEqual({ status: "published", published: true });

    await partnerPage.goto("/diary");
    await expect(partnerPage.getByRole("heading", { name: "Chưa có câu chuyện nào" })).toBeVisible();
    await expect(partnerPage.getByText("Ngày kỷ niệm đầu tiên", { exact: true })).toHaveCount(0);
    const outsiderDetail = await partnerPage.evaluate(async (id) => {
      const response = await fetch("/api/diary/" + id, { cache: "no-store" });
      return response.status;
    }, draft.id);
    expect(outsiderDetail).toBe(404);

    const olderHistory = await db.query<{ id: string }>(
      "SELECT app_internal.create_diary_entry($1,gen_random_uuid(),date '2019-01-01'+item,'Lịch sử '||item::text,'Entry beyond the first two hundred') AS id FROM generate_series(1,205) item",
      [hashes[0]],
    );
    entryIds.push(...olderHistory.rows.map((row) => row.id));
    await page.goto("/diary");
    const fullTimeline = page.getByRole("listitem");
    await expect(fullTimeline).toHaveCount(100);
    await page.getByRole("button", { name: "Tải nhật ký cũ hơn" }).click();
    await expect(fullTimeline).toHaveCount(200);
    await page.getByRole("button", { name: "Tải nhật ký cũ hơn" }).click();
    await expect(fullTimeline).toHaveCount(207);
    await expect(fullTimeline.last()).toContainText("Lịch sử 1");
  } finally {
    if (entryIds.length) {
      await db.query(
        "UPDATE account_platform.resources SET deleted_at=clock_timestamp() WHERE id=ANY($1::uuid[]) AND deleted_at IS NULL",
        [entryIds],
      );
    }
    await db.query("UPDATE account_platform.sessions SET revoked_at=clock_timestamp() WHERE id=ANY($1::uuid[])", [sessionIds]);
    await secondContext.close();
    await partnerContext.close();
    await db.end();
  }
});


test("Diary authoring formats previews and auto-saves versioned metadata", async ({ page, context }) => {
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
  const hash = createHash("sha256").update(token).digest("hex");
  let entryId: string | null = null;
  try {
    await db.query("INSERT INTO account_platform.accounts(id,state) VALUES ($1,'active')", [owner]);
    await db.query(
      "INSERT INTO account_platform.sessions(id,account_id,token_hash,expires_at) VALUES ($1,$2,$3,now()+interval '1 hour')",
      [session, owner, hash],
    );
    await context.addCookies([{
      name: "ourspace_session",
      value: session + ":" + token,
      url: "http://127.0.0.1:3103",
      httpOnly: true,
      sameSite: "Lax",
    }]);
    await page.clock.install({ time: new Date("2026-12-15T00:00:00Z") });
    await page.goto("/diary");
    await page.clock.pauseAt(new Date("2026-12-16T00:00:00Z"));
    await page.getByRole("button", { name: "Viết bài mới" }).click();
    await page.getByLabel("Ngày sự kiện").fill("2020-02-14");
    await page.getByLabel("Tiêu đề").fill("Một kỷ niệm có định dạng");
    const body = page.getByRole("textbox", { name: /^Câu chuyện/ });
    await body.fill("Chuyện đẹp");
    await body.evaluate((element) => {
      const textarea = element as HTMLTextAreaElement;
      textarea.setSelectionRange(0, textarea.value.length);
    });
    await page.getByRole("button", { name: "In đậm" }).click();
    await expect(body).toHaveValue("**Chuyện đẹp**");
    await page.getByText("Xem trước nội dung", { exact: true }).click();
    await expect(page.getByLabel("Bản xem trước câu chuyện").locator("strong")).toHaveText("Chuyện đẹp");
    await page.getByLabel("Tâm trạng").fill("Vui vẻ");
    await page.getByLabel(/Tags/).fill("kỷ niệm, bên nhau");

    const createResponse = page.waitForResponse((response) =>
      response.url().endsWith("/api/diary") &&
      response.request().method() === "POST",
    );
    await page.clock.runFor(900);
    const created = await createResponse;
    expect(created.status()).toBe(201);
    entryId = (await created.json() as { id: string }).id;
    const stored = await db.query(
      "SELECT mood,tags,body,version::int AS version FROM photobooks.diary_entries WHERE id=$1",
      [entryId],
    );
    expect(stored.rows[0]).toMatchObject({
      mood: "Vui vẻ",
      tags: ["kỷ niệm", "bên nhau"],
      body: "**Chuyện đẹp**",
      version: 1,
    });
    await expect(page.getByRole("status").filter({ hasText: "Đã lưu." })).toBeVisible();

    const updateResponse = page.waitForResponse((response) =>
      response.url().endsWith("/api/diary/" + entryId) &&
      response.request().method() === "PATCH",
    );
    await body.fill("Đi dạo bên hồ.");
    await page.clock.runFor(900);
    const updated = await updateResponse;
    expect(updated.status()).toBe(200);
    await expect.poll(async () => (
      await db.query(
        "SELECT body,version::int AS version FROM photobooks.diary_entries WHERE id=$1",
        [entryId],
      )
    ).rows[0]).toEqual({ body: "Đi dạo bên hồ.", version: 2 });

    await body.fill("Thay đổi tạm thời.");
    await body.fill("Đi dạo bên hồ.");
    await expect(page.getByRole("status").filter({ hasText: "Đã lưu." })).toBeVisible();

    await body.fill("Thay đổi chưa được xác nhận.");
    const dialogPromise = page.waitForEvent("dialog");
    const reload = page.reload({ timeout: 3_000 }).catch(() => null);
    const dialog = await dialogPromise;
    expect(dialog.type()).toBe("beforeunload");
    await dialog.dismiss();
    await reload;
    await expect(body).toHaveValue("Thay đổi chưa được xác nhận.");
  } finally {
    if (entryId) {
      await db.query(
        "UPDATE account_platform.resources SET deleted_at=clock_timestamp() WHERE id=$1 AND deleted_at IS NULL",
        [entryId],
      );
    }
    await db.query(
      "UPDATE account_platform.sessions SET revoked_at=clock_timestamp() WHERE id=$1",
      [session],
    );
    await db.end();
  }
});
test("Diary retries an ambiguous create without duplicates and confirms soft navigation", async ({ page, context }) => {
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
  const hash = createHash("sha256").update(token).digest("hex");
  let entryId: string | null = null;
  let releaseFirstResponse: (() => void) | undefined;
  let resolveFirstCommitted: (() => void) | undefined;
  const firstCommitted = new Promise<void>((resolve) => {
    resolveFirstCommitted = resolve;
  });
  const firstResponseReleased = new Promise<void>((resolve) => {
    releaseFirstResponse = resolve;
  });
  let firstPayload: unknown;
  let retryPayload: unknown;
  let postCount = 0;

  try {
    await db.query("INSERT INTO account_platform.accounts(id,state) VALUES ($1,'active')", [owner]);
    await db.query(
      "INSERT INTO account_platform.sessions(id,account_id,token_hash,expires_at) VALUES ($1,$2,$3,now()+interval '1 hour')",
      [session, owner, hash],
    );
    await context.addCookies([{
      name: "ourspace_session",
      value: session + ":" + token,
      url: "http://127.0.0.1:3103",
      httpOnly: true,
      sameSite: "Lax",
    }]);
    await page.route("**/api/diary", async (route) => {
      if (route.request().method() !== "POST") {
        await route.continue();
        return;
      }
      postCount += 1;
      if (postCount === 1) {
        firstPayload = route.request().postDataJSON();
        const committed = await route.fetch();
        expect(committed.status()).toBe(201);
        entryId = (await committed.json() as { id: string }).id;
        resolveFirstCommitted?.();
        await firstResponseReleased;
        await route.fulfill({
          status: 503,
          contentType: "application/json",
          body: JSON.stringify({ error: "Simulated lost response" }),
        });
        return;
      }
      retryPayload = route.request().postDataJSON();
      await route.continue();
    });

    await page.clock.install({ time: new Date("2026-12-15T00:00:00Z") });
    await page.goto("/diary");
    await page.clock.pauseAt(new Date("2026-12-16T00:00:00Z"));
    await page.getByRole("button", { name: "Viết bài mới" }).click();
    await page.getByLabel("Ngày sự kiện").fill("2020-02-14");
    const body = page.getByRole("textbox", { name: /^Câu chuyện/ });
    await body.fill("Bản đầu đã được ghi");
    const firstFailure = page.waitForResponse((response) =>
      response.url().endsWith("/api/diary") &&
      response.request().method() === "POST" &&
      response.status() === 503,
    );
    await page.clock.runFor(900);
    await firstCommitted;
    await expect(page.getByRole("button", { name: "Viết bài mới" })).toBeDisabled();
    await body.fill("Nội dung mới nhất sau khi mất phản hồi");
    releaseFirstResponse?.();
    await firstFailure;
    await page.getByRole("button", { name: "Tải lại nhật ký" }).click();
    await expect(page.getByRole("region", { name: "Viết nhật ký" }).getByRole("alert")).toContainText("Lệnh lưu trước đó chưa được xác nhận");
    await expect(body).toHaveValue("Nội dung mới nhất sau khi mất phản hồi");
    expect(postCount).toBe(1);

    const retryResponse = page.waitForResponse((response) =>
      response.url().endsWith("/api/diary") &&
      response.request().method() === "POST" &&
      response.status() === 201,
    );
    await page.clock.runFor(900);
    const retried = await retryResponse;
    expect(retried.status()).toBe(201);
    expect(retryPayload).toEqual(firstPayload);
    expect(postCount).toBe(2);
    expect(entryId).not.toBeNull();
    expect((await db.query(
      "SELECT count(*)::int AS count FROM photobooks.diary_entries WHERE owner_id=$1 AND status='draft'",
      [owner],
    )).rows[0].count).toBe(1);

    const dialogPromise = page.waitForEvent("dialog");
    page.once("dialog", (navigationDialog) => void navigationDialog.dismiss());
    await page.getByRole("link", { name: "Photobook" }).click();
    const dialog = await dialogPromise;
    expect(dialog.type()).toBe("confirm");
    await expect(page).toHaveURL(/\/diary$/);
    await expect(body).toHaveValue("Nội dung mới nhất sau khi mất phản hồi");

    const latestUpdate = page.waitForResponse((response) =>
      response.url().endsWith("/api/diary/" + entryId) &&
      response.request().method() === "PATCH" &&
      response.status() === 200,
    );
    await page.clock.runFor(900);
    await latestUpdate;
    await expect.poll(async () => (
      await db.query("SELECT body FROM photobooks.diary_entries WHERE id=$1", [entryId])
    ).rows[0]?.body).toBe("Nội dung mới nhất sau khi mất phản hồi");

    await page.getByRole("link", { name: "Photobook" }).click();
    await expect(page).toHaveURL(/\/photobooks$/);
  } finally {
    if (entryId) {
      await db.query(
        "UPDATE account_platform.resources SET deleted_at=clock_timestamp() WHERE id=$1 AND deleted_at IS NULL",
        [entryId],
      );
    }
    await db.query(
      "UPDATE account_platform.sessions SET revoked_at=clock_timestamp() WHERE id=$1",
      [session],
    );
    await db.end();
  }
});
test("Diary picker attaches private M02 media and supports media-only publish", async ({ browser, page, context }) => {
  test.setTimeout(60000);
  const db = new Pool({ host: "127.0.0.1", port: 55432, database: process.env.OURSPACE_E2E_DATABASE ?? "ourspace", user: "ourspace_owner", password: readFileSync(".local/db-password", "utf8").trim(), max: 1 });
  const owner = randomUUID(), partner = randomUUID(), session = randomUUID(), partnerSession = randomUUID();
  const token = randomBytes(32).toString("base64url"), partnerToken = randomBytes(32).toString("base64url");
  const hash = createHash("sha256").update(token).digest("hex"), partnerHash = createHash("sha256").update(partnerToken).digest("hex");
  let entryId: string | null = null, textEntry: string | null = null, mediaId: string | null = null;
  const partnerContext = await browser.newContext();
  const partnerPage = await partnerContext.newPage();
  try {
    await db.query("INSERT INTO account_platform.accounts(id,state) VALUES ($1,'active'),($2,'active')", [owner, partner]);
    await db.query("INSERT INTO account_platform.sessions(id,account_id,token_hash,expires_at) VALUES ($1,$2,$3,now()+interval '1 hour'),($4,$5,$6,now()+interval '1 hour')", [session, owner, hash, partnerSession, partner, partnerHash]);
    const headers = { Origin: "http://127.0.0.1:3103", Cookie: "ourspace_session=" + session + ":" + token };
    const image = await sharp({ create: { width: 12, height: 9, channels: 3, background: "#c98482" } }).png().toBuffer();
    const begin = await context.request.post("/api/media/upload", { headers, data: { commandId: randomUUID(), title: "Diary gallery fixture", originalName: "diary-gallery.png", mimeType: "image/png", byteSize: image.length, sha256: createHash("sha256").update(image).digest("hex") } });
    const beginBody = await begin.text();
    expect(begin.status(), beginBody).toBe(200);
    const uploaded = await context.request.put("/api/media/upload?uploadId=" + (await begin.json()).uploadId, { headers: { ...headers, "Content-Type": "application/octet-stream" }, data: image });
    expect(uploaded.status()).toBe(200);
    mediaId = (await uploaded.json()).mediaId as string;
    await context.addCookies([{ name: "ourspace_session", value: session + ":" + token, url: "http://127.0.0.1:3103", httpOnly: true, sameSite: "Lax" }]);

    await page.goto("/diary");
    await page.getByRole("button", { name: "Viết bài mới" }).click();
    await page.getByLabel("Ngày sự kiện").fill("2024-02-29");
    await page.getByLabel("Tiêu đề").fill("Kỷ niệm chỉ bằng một bức ảnh");
    const create = page.waitForResponse((r) => r.url().endsWith("/api/diary") && r.request().method() === "POST");
    await page.getByRole("button", { name: "Lưu bản nháp" }).click();
    const created = await create;
    expect(created.status()).toBe(201);
    entryId = (await created.json()).id as string;
    const pickerResponse = page.waitForResponse((response) => response.url().includes("/api/media/picker"), { timeout: 12000 });
    if (!(await page.getByText("Chọn ảnh từ thư viện", { exact: true }).evaluate((node) => (node.parentElement as HTMLDetailsElement).open))) await page.getByText("Chọn ảnh từ thư viện", { exact: true }).click();
    const pickerResult = await pickerResponse;
    expect(pickerResult.status()).toBe(200);
    const card = page.getByRole("listitem").filter({ hasText: "Diary gallery fixture" }).last();
    const attach = page.waitForResponse((r) => r.url().endsWith("/api/diary/" + entryId + "/media") && r.request().method() === "POST");
    await card.getByRole("button", { name: "Đính kèm ảnh" }).click();
    expect((await attach).status()).toBe(201);
    await expect(page.getByRole("button", { name: "Xuất bản" })).toBeEnabled();
    expect((await db.query("SELECT version::int FROM photobooks.diary_entries WHERE id=$1", [entryId])).rows[0].version).toBe(2);
    const publish = page.waitForResponse((r) => r.url().endsWith("/api/diary/" + entryId + "/publish") && r.request().method() === "POST");
    await page.getByRole("button", { name: "Xuất bản" }).click();
    expect((await publish).status()).toBe(200);
    expect((await db.query("SELECT status FROM photobooks.diary_entries WHERE id=$1", [entryId])).rows[0].status).toBe("published");
    await partnerContext.addCookies([{ name: "ourspace_session", value: partnerSession + ":" + partnerToken, url: "http://127.0.0.1:3103", httpOnly: true, sameSite: "Lax" }]);
    await partnerPage.goto("/diary");
    expect(await partnerPage.evaluate(async (id) => (await fetch("/api/diary/" + id + "/media", { cache: "no-store" })).json(), entryId)).toMatchObject({ media: [] });
    await expect(partnerPage.getByText("Kỷ niệm chỉ bằng một bức ảnh", { exact: true })).toHaveCount(0);

    const invitation = randomUUID();
    const space = randomUUID();
    const pairingTx = await db.connect();
    try {
      await pairingTx.query("BEGIN");
      await pairingTx.query("INSERT INTO account_platform.pairing_invitations(id,creator_id,token_hash) VALUES ($1,$2,$3)", [invitation, owner, createHash("sha256").update(randomBytes(32)).digest("hex")]);
      await pairingTx.query("UPDATE account_platform.pairing_invitations SET state='awaiting_confirmation',accepted_by=$2,accepted_at=clock_timestamp() WHERE id=$1", [invitation, partner]);
      await pairingTx.query("UPDATE account_platform.pairing_invitations SET state='consumed',confirmed_at=clock_timestamp(),ended_at=clock_timestamp() WHERE id=$1", [invitation]);
      await pairingTx.query("INSERT INTO account_platform.couple_spaces(id,invitation_id) VALUES ($1,$2)", [space, invitation]);
      await pairingTx.query("INSERT INTO account_platform.couple_memberships(space_id,account_id,slot) VALUES ($1,$2,1),($1,$3,2)", [space, owner, partner]);
      await pairingTx.query("COMMIT");
    } catch (error) {
      await pairingTx.query("ROLLBACK");
      throw error;
    } finally {
      pairingTx.release();
    }
    const bookResponse = await context.request.post("/api/photobooks", { headers, data: { commandId: randomUUID(), title: "Snapshot destination", orientation: "portrait" } });
    expect(bookResponse.status()).toBe(201);
    const bookId = (await bookResponse.json()).id as string;
    const bookDetails = await context.request.get("/api/photobooks/" + bookId, { headers });
    expect(bookDetails.status()).toBe(200);
    const book = (await bookDetails.json()).book as { version: string; pages: { id: string; version: number }[] };
    const pageId = book.pages[0].id;
    await db.query(
      "INSERT INTO account_platform.resource_grants(id,resource_id,granted_by,grantee_id,space_id,role) VALUES ($1,$2,$3,$4,$5,'editor'),($6,$7,$3,$4,$5,'viewer')",
      [randomUUID(), bookId, owner, partner, space, randomUUID(), mediaId],
    );
    await page.getByRole("button", { name: "Thêm vào photobook" }).click();
    await page.locator("#diary-snapshot-book").selectOption(bookId);
    await page.locator("#diary-snapshot-page").selectOption(pageId);
    await page.getByLabel("Diary gallery fixture").check();
    const preview = page.getByRole("region", { name: "Xem trước bản sao" });
    await expect(preview).toContainText("Kỷ niệm chỉ bằng một bức ảnh");
    await expect(preview.getByRole("listitem")).toHaveCount(2);
    await expect(preview.getByRole("img", { name: "Diary gallery fixture" })).toBeVisible();
    await expect.poll(() => preview.getByRole("img").evaluate((node: HTMLImageElement) => node.naturalWidth)).toBeGreaterThan(0);
    const snapshotConfirm = page.getByLabel(/Tôi xác nhận chỉ bản sao đã chọn/);
    const snapshotButton = page.getByRole("button", { name: "Xác nhận chèn bản sao" });
    await expect(snapshotButton).toBeDisabled();
    await snapshotConfirm.check();
    await page.getByLabel("Diary gallery fixture").uncheck();
    await expect(snapshotButton).toBeDisabled();
    await page.getByLabel("Diary gallery fixture").check();
    await snapshotConfirm.check();
    const snapshotResponse = page.waitForResponse((r) => r.url().endsWith("/api/diary/" + entryId + "/snapshot") && r.request().method() === "POST");
    await snapshotButton.click();
    expect((await snapshotResponse).status()).toBe(201);
    await expect(page.getByText(/Đã chèn bản sao độc lập/)).toBeVisible();
    const storedSnapshot = await db.query(
      "SELECT p.version::int AS page_version,p.content->'elements' AS elements FROM photobooks.pages p WHERE p.id=$1",
      [pageId],
    );
    const originalSnapshotElements = storedSnapshot.rows[0].elements as { type: string; text?: string; mediaId?: string }[];
    expect(originalSnapshotElements.some((element) => element.type === "text" && element.text?.includes("Kỷ niệm chỉ bằng một bức ảnh"))).toBe(true);
    expect(originalSnapshotElements.some((element) => element.type === "image" && element.mediaId === mediaId)).toBe(true);
    expect((await db.query("SELECT count(*)::int AS n FROM photobooks.diary_snapshot_provenance WHERE page_id=$1 AND source_entry_id=$2", [pageId, entryId])).rows[0].n).toBe(1);
    expect((await db.query("SELECT count(*)::int AS n FROM media_library.media_usage_links WHERE consumer_resource_id=$1 AND revoked_at IS NULL", [pageId])).rows[0].n).toBe(1);
    await page.locator("#diary-snapshot-page").selectOption("new");
    await expect(preview.getByRole("listitem")).toHaveCount(2);
    await expect(preview).toContainText("Tạo trang mới");
    await snapshotConfirm.check();
    await db.query("UPDATE account_platform.resource_grants SET revoked_at=clock_timestamp() WHERE resource_id=$1 AND grantee_id=$2 AND revoked_at IS NULL", [bookId, partner]);
    const staleResponse = page.waitForResponse((r) => r.url().endsWith("/snapshot") && r.request().method() === "POST");
    await snapshotButton.click();
    expect((await staleResponse).status()).toBe(409);
    await expect(preview.getByRole("alert")).toContainText("quyền truy cập đã thay đổi");
    await expect(snapshotButton).toBeDisabled();
    expect((await db.query("SELECT count(*)::int AS n FROM photobooks.pages WHERE book_id=$1", [bookId])).rows[0].n).toBe(1);
    await preview.getByRole("button", { name: "Xem trước lại" }).click();
    await expect(preview.getByRole("listitem")).toHaveCount(1);
    await expect(snapshotConfirm).not.toBeChecked();
    await db.query(
      "INSERT INTO account_platform.resource_grants(id,resource_id,granted_by,grantee_id,space_id,role) VALUES ($1,$2,$3,$4,$5,'editor')",
      [randomUUID(), bookId, owner, partner, space],
    );
    await page.getByLabel("Diary gallery fixture").uncheck();
    await expect(preview.getByRole("listitem")).toHaveCount(2);
    await expect(preview.getByRole("img")).toHaveCount(0);
    await page.getByLabel("Diary gallery fixture").check();
    await expect(preview.getByRole("img")).toHaveCount(1);
    await expect(snapshotConfirm).not.toBeChecked();
    await snapshotConfirm.check();
    const snapshotPath = "/api/diary/" + entryId + "/snapshot";
    let committedCommand = "";
    await page.route("**" + snapshotPath, async (route) => {
      committedCommand = route.request().postDataJSON().commandId;
      const committed = await route.fetch();
      expect(committed.status()).toBe(201);
      await route.abort("failed");
    }, { times: 1 });
    await snapshotButton.click();
    await expect(preview.getByRole("alert")).toContainText("Chưa xác nhận được kết quả");
    const retried = page.waitForResponse((r) => r.url().endsWith(snapshotPath));
    await snapshotButton.click();
    const retry = await retried;
    expect(retry.status()).toBe(201);
    expect(retry.request().postDataJSON().commandId).toBe(committedCommand);
    const newPageId = (await retry.json()).pageId;
    expect(newPageId).not.toBe(pageId);
    await expect(page.getByText(/Đã chèn bản sao độc lập/)).toBeVisible();
    expect((await db.query("SELECT count(*)::int AS n FROM photobooks.pages WHERE book_id=$1", [bookId])).rows[0].n).toBe(2);
    expect((await db.query("SELECT count(*)::int AS n FROM photobooks.diary_snapshot_provenance WHERE page_id=$1 AND source_entry_id=$2", [newPageId, entryId])).rows[0].n).toBe(1);
    expect((await db.query("SELECT jsonb_array_length(content->'elements') AS n FROM photobooks.pages WHERE id=$1", [newPageId])).rows[0].n).toBe(2);
    expect((await db.query("SELECT count(*)::int AS n FROM media_library.media_usage_links WHERE consumer_resource_id=$1 AND media_id=$2 AND revoked_at IS NULL", [newPageId, mediaId])).rows[0].n).toBe(1);
    expect((await db.query("SELECT count(*)::int AS n FROM account_platform.resource_grants WHERE resource_id=$1", [entryId])).rows[0].n).toBe(0);
    const destination = page.getByRole("link", { name: "Mở trang vừa chèn trong trình sửa" });
    await expect(destination).toHaveAttribute("href", `/photobooks/${bookId}#page=${newPageId}`);
    const editor = await context.newPage();
    const editedCopy = "Chỉ sửa bản sao trong sách.";
    try {
      await editor.goto((await destination.getAttribute("href"))!);
      await expect(editor.getByRole("button", { name: "Mở trang 2 trong trình sửa" })).toHaveAttribute("aria-pressed", "true");
      const body = editor.getByRole("region", { name: "Simple Editor" }).getByLabel("Nội dung chữ");
      await expect(body).toHaveValue(/Kỷ niệm chỉ bằng một bức ảnh/);
      await expect(editor.locator('[data-collaboration-status="saved"]')).toBeVisible();
      await body.fill(editedCopy);
      await expect.poll(async () => (await db.query(
        "SELECT content #>> '{elements,0,text}' AS body FROM photobooks.pages WHERE id=$1", [newPageId],
      )).rows[0].body).toBe(editedCopy);
      await expect(editor.locator('[data-collaboration-status="saved"]')).toBeVisible();
      expect((await db.query("SELECT title,body FROM photobooks.diary_entries WHERE id=$1", [entryId])).rows[0])
        .toEqual({ title: "Kỷ niệm chỉ bằng một bức ảnh", body: "" });
    } finally {
      await editor.close();
    }
    const reader = await context.newPage();
    try {
      await reader.goto("/diary/read?entry=" + entryId);
      const imageLink = reader.getByRole("link", { name: "Mở ảnh lớn: Diary gallery fixture" });
      await expect(imageLink).toBeVisible();
      await expect.poll(() => imageLink.locator("img").evaluate((img: HTMLImageElement) => img.naturalWidth)).toBeGreaterThan(0);
      const photoPath = await imageLink.getAttribute("href");
      expect(photoPath).toContain("/api/media/");
      const photo = await context.request.get(photoPath!, { headers });
      expect(photo.status()).toBe(200);
      expect(photo.headers()["content-type"]).toMatch(/^image\//);
    } finally {
      await reader.close();
    }
    const current = await context.request.get("/api/diary/" + entryId, { headers });
    const revision = (await current.json()).entry.version;
    const changed = await context.request.patch("/api/diary/" + entryId, {
      headers,
      data: { commandId: randomUUID(), expectedVersion: revision, eventDate: "2024-02-29", title: "Changed source title", body: "Changed source body", mood: null, tags: [] },
    });
    expect(changed.status()).toBe(200);
    const trashed = await context.request.patch("/api/diary/explore", {
      headers,
      data: { entryId, commandId: randomUUID(), expectedVersion: revision + 1, action: "trash", confirmed: true },
    });
    expect(trashed.status()).toBe(200);
    expect((await db.query("SELECT content #>> '{elements,0,text}' AS body FROM photobooks.pages WHERE id=$1", [newPageId])).rows[0].body).toBe(editedCopy);
    const partnerBook = await partnerContext.request.get("/api/photobooks/" + bookId, { headers: { Origin: "http://127.0.0.1:3103", Cookie: "ourspace_session=" + partnerSession + ":" + partnerToken } });
    expect(partnerBook.status()).toBe(200);
    const partnerSnapshot = (await partnerBook.json()).book.pages[0].content.elements as { type: string; text?: string }[];
    expect(partnerSnapshot.some((element) => element.type === "text" && element.text?.includes("Kỷ niệm chỉ bằng một bức ảnh"))).toBe(true);
    const privateDiary = await partnerContext.request.get("/api/diary/" + entryId, { headers: { Origin: "http://127.0.0.1:3103", Cookie: "ourspace_session=" + partnerSession + ":" + partnerToken } });
    expect(privateDiary.status()).toBe(404);

    await page.getByRole("button", { name: "Viết bài mới" }).click();
    await page.getByLabel("Ngày sự kiện").fill("2024-03-01");
    await page.getByLabel("Tiêu đề").fill("Bài có chữ và ảnh");
    await page.getByRole("textbox", { name: /^Câu chuyện/ }).fill("Ảnh gốc vẫn phải còn sau khi bỏ liên kết.");
    const secondCreate = page.waitForResponse((r) => r.url().endsWith("/api/diary") && r.request().method() === "POST");
    await page.getByRole("button", { name: "Lưu bản nháp" }).click();
    const second = await secondCreate;
    expect(second.status()).toBe(201);
    textEntry = (await second.json()).id as string;
    if (!(await page.getByText("Chọn ảnh từ thư viện", { exact: true }).evaluate((node) => (node.parentElement as HTMLDetailsElement).open))) await page.getByText("Chọn ảnh từ thư viện", { exact: true }).click();
    await page.getByLabel("Tìm trong thư viện").fill("Diary gallery fixture");
    await page.getByRole("button", { name: "Tìm ảnh", exact: true }).click();
    const secondCard = page.getByRole("listitem").filter({ hasText: "Diary gallery fixture" }).last();
    await db.query("UPDATE photobooks.diary_entries SET version=version+1 WHERE id=$1", [textEntry]);
    const staleAttach = page.waitForResponse((r) => r.url().endsWith("/api/diary/" + textEntry + "/media") && r.request().method() === "POST");
    await secondCard.getByRole("button", { name: "Đính kèm ảnh" }).click();
    expect((await staleAttach).status()).toBe(409);
    await expect(page.getByRole("textbox", { name: /^Câu chuyện/ })).toHaveValue("Ảnh gốc vẫn phải còn sau khi bỏ liên kết.");
    page.once("dialog", (dialog) => dialog.accept());
    await page.getByRole("button", { name: "Tải phiên bản mới từ máy chủ" }).click();
    const secondAttach = page.waitForResponse((r) => r.url().endsWith("/api/diary/" + textEntry + "/media") && r.request().method() === "POST");
    await secondCard.getByRole("button", { name: "Đính kèm ảnh" }).click();
    expect((await secondAttach).status()).toBe(201);
    page.once("dialog", (dialog) => dialog.accept());
    const unlink = page.waitForResponse((r) => r.url().endsWith("/api/diary/" + textEntry + "/media") && r.request().method() === "DELETE");
    await page.getByRole("button", { name: "Gỡ ảnh", exact: true }).last().click();
    expect((await unlink).status()).toBe(200);
    expect((await db.query("SELECT count(*)::int AS n FROM media_library.media WHERE id=$1", [mediaId])).rows[0].n).toBe(1);
    expect((await db.query("SELECT count(*)::int AS n FROM app_internal.binary_objects WHERE resource_id=$1 AND purpose='original'", [mediaId])).rows[0].n).toBe(1);
    expect((await db.query("SELECT count(*)::int AS n FROM media_library.media_usage_links WHERE consumer_resource_id=$1 AND revoked_at IS NULL", [textEntry])).rows[0].n).toBe(0);
    await db.query("UPDATE account_platform.resources SET deleted_at=clock_timestamp() WHERE id=$1", [mediaId]);
    await page.getByLabel("Tìm trong thư viện").fill("Diary gallery fixture");
    await page.getByRole("button", { name: "Tìm ảnh", exact: true }).click();
    await expect(page.getByRole("listitem").filter({ hasText: "Diary gallery fixture" })).toHaveCount(0);
  } finally {
    const resources = [entryId, textEntry, mediaId].filter((id): id is string => Boolean(id));
    if (resources.length) await db.query("UPDATE account_platform.resources SET deleted_at=clock_timestamp() WHERE id=ANY($1::uuid[]) AND deleted_at IS NULL", [resources]);
    await db.query("UPDATE account_platform.sessions SET revoked_at=clock_timestamp() WHERE id=ANY($1::uuid[])", [[session, partnerSession]]);
    await partnerContext.close();
    await db.end();
  }
});
