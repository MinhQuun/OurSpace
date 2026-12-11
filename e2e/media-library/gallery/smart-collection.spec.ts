import { test, expect } from "@playwright/test";
import { createHash, randomBytes, randomUUID } from "node:crypto";
import { readFileSync } from "node:fs";
import { Pool } from "pg";

test("Gallery smart collections filter favorites upload year and type", async ({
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
  const fixtures = [
    {
      key: "local-year-start-photo",
      mime: "image/png",
      uploadedAt: "2019-12-31T18:00:00Z",
      favorite: true,
    },
    {
      key: "local-year-end-photo",
      mime: "image/jpeg",
      uploadedAt: "2020-12-31T16:59:00Z",
      favorite: false,
    },
    {
      key: "next-local-year-video",
      mime: "video/mp4",
      uploadedAt: "2020-12-31T17:00:00Z",
      favorite: false,
    },
  ];
  try {
    await db.query("INSERT INTO account_platform.accounts(id,state) VALUES ($1,'active')", [
      user,
    ]);
    await db.query(
      "INSERT INTO account_platform.sessions(id,account_id,token_hash,expires_at) VALUES ($1,$2,$3,now()+interval '1 hour')",
      [session, user, hash],
    );
    for (const fixture of fixtures) {
      const title = `Smart collection ${marker} ${fixture.key}`;
      const mediaId = (
        await db.query(
          "SELECT app_internal.register_media($1,gen_random_uuid(),$2,$3,'media',gen_random_uuid(),3,repeat('a',64)) AS id",
          [hash, title, fixture.mime],
        )
      ).rows[0].id as string;
      await db.query("UPDATE media_library.media SET created_at=$2 WHERE id=$1", [
        mediaId,
        fixture.uploadedAt,
      ]);
      if (fixture.favorite)
        await db.query(
          "SELECT app_internal.set_media_favorite($1,gen_random_uuid(),$2,0,true)",
          [hash, mediaId],
        );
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
    await page.goto("/media");
    const smart = page.locator(
      'section[aria-labelledby="smart-collections-heading"]',
    );
    const gallery = page.locator('section[aria-label="Thư viện media"]');
    const cards = gallery.locator("li");
    const expectCard = (title: string) =>
      expect(cards.filter({ hasText: title })).toHaveCount(1);
    await expect(cards).toHaveCount(3);

    await smart.getByRole("button", { name: "Yêu thích", exact: true }).click();
    await expect(cards).toHaveCount(1);
    await expectCard("local-year-start-photo");
    await expect(page.getByLabel("Hiển thị media", { exact: true })).toHaveValue(
      "favorites",
    );

    await smart.getByLabel("Năm tải lên", { exact: true }).fill("2020");
    await smart
      .getByRole("button", { name: "Mở bộ sưu tập năm tải lên", exact: true })
      .click();
    await expect(cards).toHaveCount(2);
    await expectCard("local-year-start-photo");
    await expectCard("local-year-end-photo");
    await expect(cards.filter({ hasText: "next-local-year-video" })).toHaveCount(
      0,
    );
    await expect(page.getByLabel("Hiển thị media", { exact: true })).toHaveValue(
      "all",
    );

    await smart.getByRole("button", { name: "Video", exact: true }).click();
    await expect(cards).toHaveCount(1);
    await expectCard("next-local-year-video");
    await expect(page.getByLabel("Loại media", { exact: true })).toHaveValue(
      "video",
    );

    await smart.getByRole("button", { name: "Ảnh", exact: true }).click();
    await expect(cards).toHaveCount(2);
    await expectCard("local-year-start-photo");
    await expectCard("local-year-end-photo");
    const counts = (
      await db.query(
        "SELECT count(*)::integer AS media_count,(SELECT count(*)::integer FROM media_library.media_copy_sources WHERE source_media_id IN (SELECT id FROM media_library.media WHERE title LIKE 'Smart collection '||$1||' %')) AS copy_count FROM media_library.media WHERE uploaded_by=$2 AND title LIKE 'Smart collection '||$1||' %'",
        [marker, user],
      )
    ).rows[0];
    expect(counts).toEqual({ media_count: 3, copy_count: 0 });
  } finally {
    await db.query(
      "UPDATE account_platform.sessions SET revoked_at=clock_timestamp() WHERE id=$1",
      [session],
    );
    await db.end();
  }
});
