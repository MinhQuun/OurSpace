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
      database: process.env.OURSPACE_E2E_DATABASE ?? "ourspace",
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
    const variantId = randomUUID();
    let mediaId = "";
    let albumId = "";
    const requests: Array<Record<string, unknown>> = [];
    const jobs: Array<Record<string, unknown>> = [];
    try {
      await db.query("INSERT INTO account_platform.accounts(id,state) VALUES ($1,'active')", [user]);
      await db.query(
        "INSERT INTO account_platform.sessions(id,account_id,token_hash,expires_at) VALUES ($1,$2,$3,now()+interval '1 hour')",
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
      const liveLibrary = await page.evaluate(async () => {
        const response = await fetch("/api/media/export", {
          method: "POST",
          headers: { "Content-Type": "application/json" },
          body: JSON.stringify({ commandId: crypto.randomUUID(), scope: "library" }),
        });
        return { status: response.status, body: await response.json() };
      });
      expect(liveLibrary.status, JSON.stringify(liveLibrary.body)).toBe(202);
      expect(liveLibrary.body).toMatchObject({ scope: "library", status: "queued" });
      const liveLibraryCancel = await page.evaluate(async (id) => {
        const response = await fetch(`/api/media/export/${id}/cancel`, { method: "POST" });
        return { status: response.status, body: await response.json() };
      }, liveLibrary.body.jobId);
      expect(liveLibraryCancel.status).toBe(200);
      expect(liveLibraryCancel.body).toMatchObject({ jobId: liveLibrary.body.jobId, status: "cancelled" });
      const liveCreate = await page.evaluate(async (id) => {
        const response = await fetch("/api/media/export", {
          method: "POST",
          headers: { "Content-Type": "application/json" },
          body: JSON.stringify({ commandId: crypto.randomUUID(), scope: "selection", mediaIds: [id] }),
        });
        return { status: response.status, body: await response.json() };
      }, mediaId);
      expect(liveCreate.status, JSON.stringify(liveCreate.body)).toBe(202);
      const liveCancel = await page.evaluate(async (id) => {
        const response = await fetch(`/api/media/export/${id}/cancel`, { method: "POST" });
        return { status: response.status, body: await response.json() };
      }, liveCreate.body.jobId);
      expect(liveCancel.status).toBe(200);
      expect(liveCancel.body).toMatchObject({ jobId: liveCreate.body.jobId, status: "cancelled" });
      const liveAfterCancel = await page.evaluate(async () => {
        const response = await fetch("/api/media/export", { cache: "no-store" });
        return { status: response.status, body: await response.json() };
      });
      expect(liveAfterCancel.status).toBe(200);
      expect(liveAfterCancel.body.jobs).toEqual(expect.arrayContaining([
        expect.objectContaining({ id: liveCreate.body.jobId, status: "cancelled" }),
      ]));

      await page.route("**/api/media/picker?*", async (route) => {
        const url = new URL(route.request().url());
        const ids = url.searchParams.getAll("mediaId");
        if (ids.length) {
          await route.fulfill({ json: { variantOptions: ids.map((id) => ({
            mediaId: id,
            title: mediaTitle,
            variants: [{ id: variantId, mimeType: "image/jpeg", byteSize: 2 }],
          })) } });
          return;
        }
        await route.fulfill({ json: {
          media: [{ id: mediaId, title: mediaTitle, variants: [{ id: variantId, mimeType: "image/jpeg", byteSize: 2 }] }],
          nextCursor: null,
        } });
      });
      await page.route("**/api/media/export/*/cancel", async (route) => {
        const jobId = route.request().url().split("/").at(-2);
        const job = jobs.find((value) => value.id === jobId);
        if (!job || (job.status !== "queued" && job.status !== "processing")) {
          await route.fulfill({ status: 409, json: { error: "not_cancellable" } });
          return;
        }
        job.status = "cancelled";
        await route.fulfill({ json: { jobId, status: "cancelled" } });
      });
      await page.route("**/api/media/export", async (route) => {
        if (route.request().method() === "POST") {
          const body = route.request().postDataJSON() as Record<string, unknown>;
          requests.push(body);
          jobs.unshift({
            id: randomUUID(),
            scope: body.scope,
            status: body.scope === "album" ? "completed" : "queued",
            item_count: 1,
            exported_count: body.scope === "album" ? 1 : 0,
            skipped_count: 0,
            created_at: new Date().toISOString(),
            completed_at: body.scope === "album" ? new Date().toISOString() : null,
            expires_at: body.scope === "album" ? new Date(Date.now() + 60_000).toISOString() : null,
            parts: body.scope === "album" ? [{ partNumber: 0, expiresAt: new Date(Date.now() + 60_000).toISOString() }] : [],
          });
          await route.fulfill({ status: 202, json: { jobId: jobs[0]?.id, scope: body.scope, status: "queued" } });
          return;
        }
        await route.fulfill({ json: { jobs } });
      });
      const multiPartJobId = randomUUID();
      jobs.push({
        id: multiPartJobId, scope: "library", status: "completed", item_count: 1005,
        exported_count: 1005, skipped_count: 0, created_at: new Date().toISOString(),
        completed_at: new Date().toISOString(), expires_at: new Date(Date.now() + 60_000).toISOString(),
        parts: [
          { partNumber: 1, expiresAt: new Date(Date.now() + 60_000).toISOString() },
          { partNumber: 2, expiresAt: new Date(Date.now() + 60_000).toISOString() },
        ],
      });
      jobs.push({
        id: randomUUID(), scope: "library", status: "expired", item_count: 1,
        exported_count: 1, skipped_count: 0, created_at: new Date().toISOString(),
        completed_at: new Date(Date.now() - 86_400_000).toISOString(),
        expires_at: new Date(Date.now() - 1_000).toISOString(),
        parts: [{ partNumber: 0, expiresAt: new Date(Date.now() - 1_000).toISOString() }],
      });
      await page.reload();
      await expect(page.getByText("Toàn bộ thư viện: Đã hết hạn", { exact: true })).toBeVisible();
      await expect(page.getByRole("link", { name: "Tải gói ZIP", exact: true })).toHaveCount(0);
      await expect(page.getByRole("link", { name: "Tải gói ZIP 1", exact: true })).toHaveAttribute("href", `/api/media/export/${multiPartJobId}?part=1`);
      await expect(page.getByRole("link", { name: "Tải gói ZIP 2", exact: true })).toHaveAttribute("href", `/api/media/export/${multiPartJobId}?part=2`);

      await page.getByRole("button", { name: "Xuất toàn bộ thư viện", exact: true }).click();
      await expect(page.getByRole("button", { name: "Hủy gói xuất", exact: true })).toBeVisible();
      expect(requests[0]).toEqual({ commandId: expect.any(String), scope: "library" });
      await page.getByRole("button", { name: "Hủy gói xuất", exact: true }).click({ force: true });
      await expect(page.getByText("Toàn bộ thư viện: Đã hủy", { exact: true })).toBeVisible();

      await page.getByRole("button", { name: "Chọn nhiều", exact: true }).click();
      await page.getByRole("checkbox", { name: `Chọn ${mediaTitle}`, exact: true }).check();
      await page.getByRole("button", { name: "Chọn phiên bản xuất", exact: true }).click();
      await page.getByRole("combobox", { name: `Phiên bản xuất cho ${mediaTitle}` }).selectOption(variantId);
      await page.getByRole("button", { name: "Tạo gói ZIP media đã chọn", exact: true }).click();
      await expect(page.getByRole("button", { name: "Hủy gói xuất", exact: true })).toBeVisible();
      expect(requests[1]).toMatchObject({ scope: "selection", mediaIds: [mediaId], variantChoices: [{ mediaId, variantId }] });
      await page.getByRole("button", { name: "Hủy gói xuất", exact: true }).click({ force: true });
      await expect(page.getByText("Media đã chọn: Đã hủy", { exact: true })).toBeVisible();

      await page.getByRole("button", { name: "Thoát chọn nhiều", exact: true }).click();
      await page.getByRole("button", { name: "Mở thư viện album", exact: true }).click();
      await page.getByRole("button", { name: `Mở album ${albumTitle}`, exact: true }).click();
      await page.getByRole("button", { name: "Chọn phiên bản xuất", exact: true }).click();
      await page.getByRole("combobox", { name: `Phiên bản xuất cho ${mediaTitle}` }).selectOption(variantId);
      await page.getByRole("button", { name: "Tạo gói ZIP album", exact: true }).click();
      await expect(page.getByRole("link", { name: "Tải gói ZIP", exact: true }).first()).toBeVisible();
      expect(requests[2]).toMatchObject({ scope: "album", albumId, variantChoices: [{ mediaId, variantId }] });
    } finally {
      await db.query(
        "UPDATE account_platform.sessions SET revoked_at=clock_timestamp() WHERE account_id=$1 AND revoked_at IS NULL",
        [user],
      );
      await db.end();
    }
  });
}
