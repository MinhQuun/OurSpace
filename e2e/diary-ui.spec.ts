import { expect, test } from "@playwright/test";
import { createHash, randomBytes, randomUUID } from "node:crypto";
import { readFileSync } from "node:fs";
import { Pool } from "pg";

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
    await db.query("INSERT INTO m10.accounts(id,state) VALUES ($1,'active'),($2,'active')", [owner, partner]);
    await db.query(
      "INSERT INTO m10.sessions(id,account_id,token_hash,expires_at) VALUES ($1,$2,$3,now()+interval '1 hour'),($4,$5,$6,now()+interval '1 hour')",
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
      "SELECT e.event_date::text,r.owner_id,e.created_at<=clock_timestamp() AS server_time,e.status FROM m01.diary_entries e JOIN m10.resources r ON r.id=e.id WHERE e.id=$1",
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
    await page.getByLabel("Câu chuyện").fill("Nội dung từ phiên A vẫn còn trên màn hình");
    await secondPage.goto("/diary");
    const secondOlderCard = secondPage.getByRole("listitem").filter({ hasText: "Ngày kỷ niệm đầu tiên" });
    await secondOlderCard.getByRole("button").click();
    await secondPage.getByLabel("Câu chuyện").fill("Phiên B lưu nội dung trước");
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
    await expect(page.getByLabel("Câu chuyện")).toHaveValue("Nội dung từ phiên A vẫn còn trên màn hình");
    expect((await db.query("SELECT body,version::int AS version FROM m01.diary_entries WHERE id=$1", [draft.id])).rows[0])
      .toMatchObject({ body: "Phiên B lưu nội dung trước", version: 2 });
    page.once("dialog", (dialog) => dialog.accept());
    await page.getByRole("button", { name: "Tải phiên bản mới từ máy chủ" }).click();
    await expect(page.getByLabel("Câu chuyện")).toHaveValue("Phiên B lưu nội dung trước");
    await expect(page.getByText("Đã tải nội dung mới từ máy chủ.")).toBeVisible();

    await page.getByLabel("Câu chuyện").fill("Một câu chuyện đã sẵn sàng để chia sẻ trong phạm vi được cấp.");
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
    expect((await db.query("SELECT status,published_at IS NOT NULL AS published FROM m01.diary_entries WHERE id=$1", [draft.id])).rows[0])
      .toEqual({ status: "published", published: true });

    await partnerPage.goto("/diary");
    await expect(partnerPage.getByRole("heading", { name: "Chưa có câu chuyện nào" })).toBeVisible();
    await expect(partnerPage.getByText("Ngày kỷ niệm đầu tiên", { exact: true })).toHaveCount(0);
    const outsiderDetail = await partnerPage.evaluate(async (id) => {
      const response = await fetch("/api/diary/" + id, { cache: "no-store" });
      return response.status;
    }, draft.id);
    expect(outsiderDetail).toBe(404);
  } finally {
    if (entryIds.length) {
      await db.query(
        "UPDATE m10.resources SET deleted_at=clock_timestamp() WHERE id=ANY($1::uuid[]) AND deleted_at IS NULL",
        [entryIds],
      );
    }
    await db.query("UPDATE m10.sessions SET revoked_at=clock_timestamp() WHERE id=ANY($1::uuid[])", [sessionIds]);
    await secondContext.close();
    await partnerContext.close();
    await db.end();
  }
});
