import { test, expect } from "@playwright/test";
import { createHash, randomBytes, randomUUID } from "node:crypto";
import { readFileSync } from "node:fs";
import { Pool } from "pg";

test("Gallery select-all follows every ACL-filtered result page", async ({
  page,
  context,
}) => {
  test.setTimeout(60_000);
  const db = new Pool({
    host: "127.0.0.1",
    port: 55432,
    database: process.env.OURSPACE_E2E_DATABASE ?? "ourspace",
    user: "ourspace_owner",
    password: readFileSync(".local/db-password", "utf8").trim(),
    max: 1,
  });
  const user = randomUUID();
  const session = randomUUID();
  const token = randomBytes(32).toString("base64url");
  const hash = createHash("sha256").update(token).digest("hex");
  const marker = randomUUID();
  const mediaIds: string[] = [];
  let originalMediaShareMax: number | null = null;
  try {
    await db.query("INSERT INTO account_platform.accounts(id,state) VALUES ($1,'active')", [
      user,
    ]);
    await db.query(
      "INSERT INTO account_platform.sessions(id,account_id,token_hash,expires_at) VALUES ($1,$2,$3,now()+interval '1 hour')",
      [session, user, hash],
    );
    const mediaSharePolicy = await db.query<{ max_requests: number }>(
      "SELECT max_requests FROM app_internal.pairing_request_policies WHERE action='media_share'",
    );
    originalMediaShareMax = mediaSharePolicy.rows[0].max_requests;
    await db.query(
      "UPDATE app_internal.pairing_request_policies SET max_requests=100 WHERE action='media_share'",
    );
    for (let index = 0; index < 51; index += 1) {
      const created = await db.query<{ id: string }>(
        "SELECT app_internal.register_media($1,gen_random_uuid(),$2,'image/png','media',gen_random_uuid(),3,repeat('a',64)) AS id",
        [hash, "Pagination " + marker + " " + index],
      );
      mediaIds.push(created.rows[0].id);
    }
    await context.addCookies([
      {
        name: "ourspace_session",
        value: session + ":" + token,
        url: "http://127.0.0.1:3103",
        httpOnly: true,
        sameSite: "Lax",
      },
    ]);
    await page.route("**/api/media/preview/*", async (route) => {
      await route.fulfill({ status: 404, body: "" });
    });
    const listRequests: string[] = [];
    page.on("request", (request) => {
      if (request.url().includes("/api/media/list?"))
        listRequests.push(request.url());
    });
    await page.goto("/media");
    const gallery = page.locator('section[aria-label="Thư viện media"]');
    await expect(gallery.locator("li")).toHaveCount(50, { timeout: 20_000 });
    await page.getByRole("button", { name: "Chọn nhiều", exact: true }).click();
    const secondPage = page.waitForResponse((response) => {
      const url = new URL(response.url());
      return (
        url.pathname === "/api/media/list" && url.searchParams.has("after")
      );
    });
    await page
      .getByRole("button", { name: "Chọn toàn bộ kết quả", exact: true })
      .click();
    const secondPageResponse = await secondPage;
    expect(secondPageResponse.status(), await secondPageResponse.text()).toBe(
      200,
    );
    await expect(
      page.getByRole("status").filter({ hasText: "Đã chọn 51 ảnh/video" }),
    ).toBeVisible();
    expect(
      listRequests.some((value) => new URL(value).searchParams.has("after")),
    ).toBe(true);
    await expect(
      gallery.getByRole("button", { name: "Bỏ chọn tất cả" }),
    ).toBeVisible();
    await page
      .getByRole("button", { name: "Yêu thích đã chọn", exact: true })
      .click();
    await expect(
      page
        .getByRole("status")
        .filter({ hasText: "Đã cập nhật yêu thích cho 51 media." }),
    ).toBeVisible({ timeout: 20_000 });
    const favorites = await db.query(
      "SELECT count(*)::integer AS total FROM media_library.media_favorites WHERE account_id=$1 AND media_id=ANY($2::uuid[]) AND favorited",
      [user, mediaIds],
    );
    expect(favorites.rows[0].total).toBe(51);
  } finally {
    await db.query(
      "UPDATE account_platform.sessions SET revoked_at=clock_timestamp() WHERE id=$1",
      [session],
    );
    if (originalMediaShareMax !== null)
      await db.query(
        "UPDATE app_internal.pairing_request_policies SET max_requests=$1 WHERE action='media_share'",
        [originalMediaShareMax],
      );
    await db.end();
  }
});
