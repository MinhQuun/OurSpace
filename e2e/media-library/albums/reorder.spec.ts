import { test, expect } from "@playwright/test";
import { createHash, randomBytes, randomUUID } from "node:crypto";
import { readFileSync } from "node:fs";
import { Pool } from "pg";

test("album reorder controls load every readable page and retry safely", async ({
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
  const users = [randomUUID(), randomUUID()];
  const sessions = [randomUUID(), randomUUID()];
  const tokens = [
    randomBytes(32).toString("base64url"),
    randomBytes(32).toString("base64url"),
  ];
  const hashes = tokens.map((token) =>
    createHash("sha256").update(token).digest("hex"),
  );
  const marker = randomUUID();
  let album = "";
  let hiddenMedia = "";
  try {
    for (let i = 0; i < users.length; i++) {
      await db.query("INSERT INTO account_platform.accounts(id,state) VALUES ($1,'active')", [
        users[i],
      ]);
      await db.query(
        "INSERT INTO account_platform.sessions(id,account_id,token_hash,expires_at) VALUES ($1,$2,$3,now()+interval '1 hour')",
        [sessions[i], users[i], hashes[i]],
      );
    }
    album = (
      await db.query(
        "SELECT app_internal.register_album($1,gen_random_uuid(),'Reorder UI fixture',NULL) AS id",
        [hashes[0]],
      )
    ).rows[0].id;
    await db.query(
      "SELECT app_internal.register_media($1,gen_random_uuid(),'Reorder fixture '||$2||' '||lpad(n::text,3,'0'),'image/png','media',gen_random_uuid(),3,repeat('a',64)) FROM generate_series(1,51) n",
      [hashes[0], marker],
    );
    hiddenMedia = (
      await db.query(
        "SELECT app_internal.register_media($1,gen_random_uuid(),'Hidden fixture '||$2,'image/png','media',gen_random_uuid(),3,repeat('b',64)) AS id",
        [hashes[1], marker],
      )
    ).rows[0].id;
    await db.query(
      `INSERT INTO media_library.album_items(media_id,album_id)
      SELECT id,$2::uuid FROM media_library.media WHERE title LIKE 'Reorder fixture '||$1||' %'
      UNION ALL SELECT $3::uuid,$2::uuid`,
      [marker, album, hiddenMedia],
    );
    await db.query(
      "UPDATE media_library.album_items SET position=position+200 WHERE album_id=$1",
      [album],
    );
    await db.query(
      `WITH ranked AS (
        SELECT media.id,row_number() OVER (ORDER BY media.title)::integer AS ordinal
        FROM media_library.album_items JOIN media_library.media ON media.id=media_album.media_id
        WHERE album_id=$1
      )
      UPDATE media_library.album_items ma SET position=CASE WHEN ranked.id=$2 THEN 2 ELSE ranked.ordinal*2-1 END
      FROM ranked WHERE ma.album_id=$1 AND ma.media_id=ranked.id`,
      [album, hiddenMedia],
    );
    const initial = (
      await db.query(
        "SELECT id,title,position FROM media_library.album_items JOIN media_library.media ON media.id=media_album.media_id WHERE album_id=$1 AND media.title LIKE 'Reorder fixture '||$2||' %' ORDER BY position",
        [album, marker],
      )
    ).rows;
    expect(initial).toHaveLength(51);
    const hiddenSlot = (
      await db.query(
        "SELECT position FROM media_library.album_items WHERE album_id=$1 AND media_id=$2",
        [album, hiddenMedia],
      )
    ).rows[0].position;

    await context.addCookies([
      {
        name: "ourspace_session",
        value: sessions[0] + ":" + tokens[0],
        url: "http://127.0.0.1:3103",
        httpOnly: true,
        sameSite: "Lax",
      },
    ]);
    await page.goto("/media");
    await page.getByLabel("Album", { exact: true }).selectOption(album);
    const gallery = page.locator('section[aria-label="Thư viện media"]');
    const cards = gallery.locator("li");
    await expect(cards).toHaveCount(50);
    await expect(
      page.getByLabel("Tên album đang chọn", { exact: true }),
    ).toHaveValue("Reorder UI fixture");
    await expect(
      page.getByRole("button", {
        name: `Di chuyển ${initial[0].title} lên trong album`,
        exact: true,
      }),
    ).toBeDisabled();
    await expect(page.getByText(`Hidden fixture ${marker}`, { exact: true })).toHaveCount(0);

    const bodies: string[] = [];
    let loseFirstResponse = true;
    await page.route("**/api/media/album/media", async (route) => {
      bodies.push(route.request().postData() ?? "");
      const response = await route.fetch();
      if (loseFirstResponse) {
        loseFirstResponse = false;
        expect(response.status()).toBe(200);
        await route.abort();
      } else {
        await route.fulfill({ response });
      }
    });
    await page
      .getByRole("button", {
        name: `Di chuyển ${initial[0].title} xuống trong album`,
        exact: true,
      })
      .click();
    await expect(gallery.getByRole("alert")).toContainText(
      "Thử lại sẽ gửi đúng yêu cầu cũ",
      { timeout: 20_000 },
    );
    expect(bodies).toHaveLength(1);
    const command = JSON.parse(bodies[0]) as {
      albumId: string;
      version: string;
      mediaIds: string[];
    };
    expect(command.albumId).toBe(album);
    expect(command.version).toBe("1");
    expect(command.mediaIds).toHaveLength(51);
    expect(command.mediaIds).not.toContain(hiddenMedia);
    expect(command.mediaIds.slice(0, 2)).toEqual([
      initial[1].id,
      initial[0].id,
    ]);
    await page
      .getByRole("button", { name: "Thử lại sắp xếp album", exact: true })
      .click();
    await expect(
      gallery.getByRole("status").filter({
        hasText: "Đã cập nhật thứ tự media trong album.",
      }),
    ).toBeVisible();
    expect(bodies).toHaveLength(2);
    expect(bodies[0]).toBe(bodies[1]);

    const persisted = (
      await db.query(
        "SELECT media.title,media_album.position FROM media_library.album_items JOIN media_library.media ON media.id=media_album.media_id WHERE album_id=$1 AND (media.title LIKE 'Reorder fixture '||$2||' %' OR media.id=$3) ORDER BY position",
        [album, marker, hiddenMedia],
      )
    ).rows;
    expect(persisted.slice(0, 3).map((row) => row.title)).toEqual([
      `Hidden fixture ${marker}`,
      initial[1].title,
      initial[0].title,
    ]);
    expect(
      persisted.find((row) => row.title === `Hidden fixture ${marker}`)
        ?.position,
    ).toBe(hiddenSlot);
    await expect(cards).toHaveCount(50);
    await expect(cards.nth(0)).toContainText(initial[1].title);
    await expect(cards.nth(1)).toContainText(initial[0].title);
  } finally {
    await db.query(
      "UPDATE account_platform.sessions SET revoked_at=clock_timestamp() WHERE account_id=ANY($1::uuid[])",
      [users],
    );
    await db.end();
  }
});
