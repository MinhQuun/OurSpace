import { test, expect } from "@playwright/test";
import { createHash, randomBytes, randomUUID } from "node:crypto";
import { readFileSync } from "node:fs";
import { Pool } from "pg";

test("Gallery multi-select favorites report partial failures and retry only failed media", async ({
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
  const partner = randomUUID();
  const session = randomUUID();
  const partnerSession = randomUUID();
  const token = randomBytes(32).toString("base64url");
  const partnerToken = randomBytes(32).toString("base64url");
  const hash = createHash("sha256").update(token).digest("hex");
  const partnerHash = createHash("sha256").update(partnerToken).digest("hex");
  const marker = randomUUID();
  const mediaIds: string[] = [];
  let albumId = "";
  let sharedAlbumId = "";
  try {
    await db.query("INSERT INTO account_platform.accounts(id,state) VALUES ($1,'active')", [
      user,
    ]);
    await db.query("INSERT INTO account_platform.accounts(id,state) VALUES ($1,'active')", [
      partner,
    ]);
    await db.query(
      "INSERT INTO account_platform.sessions(id,account_id,token_hash,expires_at) VALUES ($1,$2,$3,now()+interval '1 hour')",
      [session, user, hash],
    );
    await db.query(
      "INSERT INTO account_platform.sessions(id,account_id,token_hash,expires_at) VALUES ($1,$2,$3,now()+interval '1 hour')",
      [partnerSession, partner, partnerHash],
    );
    const invitation = randomUUID();
    const space = randomUUID();
    await db.query("BEGIN");
    await db.query(
      "INSERT INTO account_platform.pairing_invitations(id,creator_id,token_hash) VALUES ($1,$2,$3)",
      [
        invitation,
        user,
        createHash("sha256").update(randomBytes(32)).digest("hex"),
      ],
    );
    await db.query(
      "UPDATE account_platform.pairing_invitations SET state='awaiting_confirmation',accepted_by=$2,accepted_at=clock_timestamp() WHERE id=$1",
      [invitation, partner],
    );
    await db.query(
      "UPDATE account_platform.pairing_invitations SET state='consumed',confirmed_at=clock_timestamp(),ended_at=clock_timestamp() WHERE id=$1",
      [invitation],
    );
    await db.query(
      "INSERT INTO account_platform.couple_spaces(id,invitation_id) VALUES ($1,$2)",
      [space, invitation],
    );
    await db.query(
      "INSERT INTO account_platform.couple_memberships(space_id,account_id,slot) VALUES ($1,$2,1),($1,$3,2)",
      [space, user, partner],
    );
    await db.query("COMMIT");
    albumId = (
      await db.query(
        "SELECT app_internal.register_album($1,gen_random_uuid(),$2,NULL) AS id",
        [hash, `Bulk destination ${marker}`],
      )
    ).rows[0].id as string;
    sharedAlbumId = (
      await db.query(
        "SELECT app_internal.register_album($1,gen_random_uuid(),$2,NULL) AS id",
        [hash, `Bulk shared destination ${marker}`],
      )
    ).rows[0].id as string;
    await db.query(
      "INSERT INTO account_platform.resource_grants(id,resource_id,granted_by,grantee_id,space_id,role) VALUES ($1,$2,$3,$4,$5,'editor')",
      [randomUUID(), sharedAlbumId, user, partner, space],
    );
    for (const suffix of ["first", "second"]) {
      const mediaId = (
        await db.query(
          "SELECT app_internal.register_media($1,gen_random_uuid(),$2,'image/png','media',gen_random_uuid(),3,repeat('a',64)) AS id",
          [hash, `Bulk fixture ${marker} ${suffix}`],
        )
      ).rows[0].id as string;
      mediaIds.push(mediaId);
    }
    const existingTag = `existing-${marker}`;
    const existingTagId = (
      await db.query(
        "INSERT INTO media_library.tags(owner_id,value) VALUES ($1,$2) RETURNING id",
        [user, existingTag],
      )
    ).rows[0].id as string;
    await db.query(
      "INSERT INTO media_library.media_tags(media_id,tag_id) VALUES ($1,$2)",
      [mediaIds[0], existingTagId],
    );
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
    const gallery = page.locator('section[aria-label="Thư viện media"]');
    const cards = gallery.locator("li");
    const selectLoadedMedia = async () => {
      for (const checkbox of await cards
        .locator('input[type="checkbox"]')
        .all())
        await checkbox.check();
    };
    await expect(cards).toHaveCount(2, { timeout: 15_000 });
    await page.getByRole("button", { name: "Chọn nhiều", exact: true }).click();
    await selectLoadedMedia();
    await expect(
      page.getByRole("status").filter({ hasText: "Đã chọn 2 ảnh/video" }),
    ).toBeVisible();

    let failOnce = true;
    await page.route(`**/api/media/detail/${mediaIds[0]}`, async (route) => {
      if (route.request().method() === "PATCH" && failOnce) {
        failOnce = false;
        await route.fulfill({
          status: 503,
          contentType: "application/json",
          body: JSON.stringify({ error: "unavailable" }),
        });
        return;
      }
      await route.continue();
    });

    await page
      .getByRole("button", { name: "Yêu thích đã chọn", exact: true })
      .click();
    await expect(
      page
        .getByRole("status")
        .filter({ hasText: "Đã cập nhật 1 media; 1 media chưa cập nhật" }),
    ).toBeVisible();
    await expect(
      page.getByRole("status").filter({ hasText: "Đã chọn 1 ảnh/video" }),
    ).toBeVisible();
    const partial = await db.query(
      "SELECT id,(f.favorited IS TRUE) AS favorited FROM media_library.media m LEFT JOIN media_library.media_favorites f ON f.media_id=m.id AND f.account_id=$2 WHERE m.id=ANY($1::uuid[])",
      [mediaIds, user],
    );
    expect(partial.rows.filter((row) => row.favorited)).toHaveLength(1);
    expect(partial.rows.filter((row) => !row.favorited)).toHaveLength(1);

    await page
      .getByRole("button", { name: "Yêu thích đã chọn", exact: true })
      .click();
    await expect(
      page
        .getByRole("status")
        .filter({ hasText: "Đã cập nhật yêu thích cho 1 media." }),
    ).toBeVisible();
    await expect(
      page.getByRole("button", { name: "Chọn nhiều", exact: true }),
    ).toBeVisible();
    const completed = await db.query(
      "SELECT count(*)::integer AS total FROM media_library.media_favorites WHERE account_id=$1 AND media_id=ANY($2::uuid[]) AND favorited",
      [user, mediaIds],
    );
    expect(completed.rows[0].total).toBe(2);

    await page.getByRole("button", { name: "Chọn nhiều", exact: true }).click();
    await selectLoadedMedia();
    const tagInput = page.getByLabel("Nhãn áp dụng", { exact: true });
    await tagInput.fill("holiday");
    let failTagOnce = true;
    const tagCommandsSeen: Array<{
      commandId: string;
      tags: string[];
      mediaId: string;
    }> = [];
    await page.route("**/api/media/detail/*", async (route) => {
      if (route.request().method() === "PATCH") {
        const command = JSON.parse(route.request().postData() ?? "{}") as {
          commandId: string;
          tags?: string[];
        };
        if (command.tags) {
          tagCommandsSeen.push({
            commandId: command.commandId,
            tags: command.tags,
            mediaId: route.request().url().split("/").at(-1) ?? "",
          });
          if (failTagOnce) {
            failTagOnce = false;
            await route.fulfill({
              status: 503,
              contentType: "application/json",
              body: JSON.stringify({ error: "unavailable" }),
            });
            return;
          }
        }
      }
      await route.continue();
    });
    const addTagButton = page.getByRole("button", {
      name: "Gắn nhãn đã chọn",
      exact: true,
    });
    await tagInput.press("Tab");
    await expect(addTagButton).toBeFocused();
    await addTagButton.press("Enter");
    await expect(
      page
        .getByRole("status")
        .filter({
          hasText: "Đã gắn nhãn “holiday” cho 1 media; 1 media chưa cập nhật",
        }),
    ).toBeVisible();
    const partialTags = await db.query(
      "SELECT m.id,t.value FROM media_library.media m LEFT JOIN media_library.media_tags mt ON mt.media_id=m.id LEFT JOIN media_library.tags t ON t.id=mt.tag_id WHERE m.id=ANY($1::uuid[]) ORDER BY m.id,t.value",
      [mediaIds],
    );
    expect(
      partialTags.rows.filter((row) => row.value === "holiday"),
    ).toHaveLength(1);
    expect(
      partialTags.rows.filter((row) => row.value === existingTag),
    ).toHaveLength(1);
    await page
      .getByRole("button", { name: "Thử lại gắn nhãn đã chọn", exact: true })
      .click();
    await expect(
      page
        .getByRole("status")
        .filter({ hasText: "Đã gắn nhãn “holiday” cho 1 media." }),
    ).toBeVisible();
    expect(tagCommandsSeen).toHaveLength(3);
    expect(tagCommandsSeen[0].mediaId).toBe(tagCommandsSeen[2].mediaId);
    expect(tagCommandsSeen[0].commandId).toBe(tagCommandsSeen[2].commandId);
    const allAddedTags = await db.query(
      "SELECT count(*)::integer AS total FROM media_library.media_tags mt JOIN media_library.tags t ON t.id=mt.tag_id WHERE mt.media_id=ANY($1::uuid[]) AND t.value='holiday'",
      [mediaIds],
    );
    expect(allAddedTags.rows[0].total).toBe(2);

    await page.getByRole("button", { name: "Chọn nhiều", exact: true }).click();
    await selectLoadedMedia();
    await page
      .getByRole("button", { name: "Bỏ nhãn đã chọn", exact: true })
      .click();
    await expect(
      page
        .getByRole("status")
        .filter({ hasText: "Đã bỏ nhãn “holiday” cho 2 media." }),
    ).toBeVisible();
    const finalTags = await db.query(
      "SELECT m.id,t.value FROM media_library.media m LEFT JOIN media_library.media_tags mt ON mt.media_id=m.id LEFT JOIN media_library.tags t ON t.id=mt.tag_id WHERE m.id=ANY($1::uuid[]) ORDER BY m.id,t.value",
      [mediaIds],
    );
    expect(
      finalTags.rows.filter((row) => row.value === "holiday"),
    ).toHaveLength(0);
    expect(
      finalTags.rows.filter((row) => row.value === existingTag),
    ).toHaveLength(1);

    await page.getByRole("button", { name: "Chọn nhiều", exact: true }).click();
    const albumTarget = page.getByLabel("Album nhận media", { exact: true });
    await expect(albumTarget.locator(`option[value="${albumId}"]`)).toHaveCount(
      1,
    );
    await albumTarget.selectOption(albumId);
    await selectLoadedMedia();
    let failedAlbumRequest = true;
    let failedMediaId = "";
    const albumCommandsSeen: Array<{ commandId: string; mediaId: string }> = [];
    await page.route("**/api/media/album/media", async (route) => {
      if (route.request().method() === "POST") {
        const command = JSON.parse(route.request().postData() ?? "{}") as {
          commandId: string;
          mediaId: string;
        };
        albumCommandsSeen.push(command);
        if (failedAlbumRequest) {
          failedAlbumRequest = false;
          failedMediaId = command.mediaId;
          await route.fulfill({
            status: 503,
            contentType: "application/json",
            body: JSON.stringify({ error: "unavailable" }),
          });
          return;
        }
      }
      await route.continue();
    });
    await page
      .getByRole("button", {
        name: "Thêm media đã chọn vào album",
        exact: true,
      })
      .click();
    await expect(
      page
        .getByRole("status")
        .filter({ hasText: "Đã thêm 1 media; 1 media chưa thêm vào album" }),
    ).toBeVisible();
    expect(failedMediaId).toBeTruthy();
    const partialMemberships = await db.query(
      "SELECT count(*)::integer AS total FROM media_library.album_items WHERE album_id=$1 AND media_id=ANY($2::uuid[])",
      [albumId, mediaIds],
    );
    expect(partialMemberships.rows[0].total).toBe(1);

    await page
      .getByRole("button", { name: "Thử lại thêm vào album", exact: true })
      .click();
    await expect(
      page.getByRole("status").filter({ hasText: `Đã thêm 1 media vào album` }),
    ).toBeVisible();
    const finalMemberships = await db.query(
      "SELECT count(*)::integer AS total FROM media_library.album_items WHERE album_id=$1 AND media_id=ANY($2::uuid[])",
      [albumId, mediaIds],
    );
    expect(finalMemberships.rows[0].total).toBe(2);
    expect(albumCommandsSeen).toHaveLength(3);
    expect(albumCommandsSeen[0].mediaId).toBe(failedMediaId);
    expect(albumCommandsSeen[2]).toEqual(albumCommandsSeen[0]);
    const sourceCount = await db.query(
      "SELECT count(*)::integer AS total FROM media_library.media WHERE id=ANY($1::uuid[])",
      [mediaIds],
    );
    expect(sourceCount.rows[0].total).toBe(2);

    await page.getByRole("button", { name: "Chọn nhiều", exact: true }).click();
    const sharedTarget = page.getByLabel("Album nhận media", { exact: true });
    await expect(
      sharedTarget.locator(`option[value="${sharedAlbumId}"]`),
    ).toHaveCount(1);
    await sharedTarget.selectOption(sharedAlbumId);
    await selectLoadedMedia();
    const sharingMode = page.getByLabel("Cách thêm media vào album chia sẻ", {
      exact: true,
    });
    await sharingMode.selectOption("shared_copy");
    const confirmSharing = page.getByLabel(
      "Tôi xác nhận thay đổi quyền truy cập cho từng media đã chọn.",
      { exact: true },
    );
    const addSharedMedia = page.getByRole("button", {
      name: "Thêm media đã chọn vào album",
      exact: true,
    });
    await expect(addSharedMedia).toBeDisabled();
    await confirmSharing.check();
    failedAlbumRequest = true;
    albumCommandsSeen.length = 0;
    await addSharedMedia.click();
    await expect(
      page
        .getByRole("status")
        .filter({ hasText: "Đã thêm 1 media; 1 media chưa thêm vào album" }),
    ).toBeVisible();
    const partialCopies = await db.query(
      "SELECT count(*)::integer AS total FROM media_library.media_copy_sources WHERE source_media_id=ANY($1::uuid[])",
      [mediaIds],
    );
    expect(partialCopies.rows[0].total).toBe(1);
    await page
      .getByRole("button", { name: "Thử lại thêm vào album", exact: true })
      .click();
    await expect(
      page.getByRole("status").filter({ hasText: "Đã thêm 1 media vào album" }),
    ).toBeVisible();
    const completedCopies = await db.query(
      "SELECT count(*)::integer AS total FROM media_library.media_copy_sources WHERE source_media_id=ANY($1::uuid[])",
      [mediaIds],
    );
    expect(completedCopies.rows[0].total).toBe(2);
    const sharedMemberships = await db.query(
      "SELECT count(*)::integer AS total FROM media_library.album_items a JOIN media_library.media_copy_sources c ON c.copy_id=a.media_id WHERE a.album_id=$1 AND c.source_media_id=ANY($2::uuid[])",
      [sharedAlbumId, mediaIds],
    );
    expect(sharedMemberships.rows[0].total).toBe(2);
    expect(albumCommandsSeen).toHaveLength(3);
    expect(albumCommandsSeen[0].mediaId).toBe(failedMediaId);
    expect(albumCommandsSeen[2]).toEqual(albumCommandsSeen[0]);

    await page.getByRole("button", { name: "Chọn nhiều", exact: true }).click();
    await selectLoadedMedia();
    await page
      .getByLabel("Album gỡ media", { exact: true })
      .selectOption(albumId);
    let failRemovalOnce = true;
    const removalCommandsSeen: Array<{
      commandId: string;
      albumId: string;
      mediaId: string;
    }> = [];
    await page.route("**/api/media/album/media", async (route) => {
      if (route.request().method() === "DELETE") {
        const command = JSON.parse(route.request().postData() ?? "{}") as {
          commandId: string;
          albumId: string;
          mediaId: string;
        };
        removalCommandsSeen.push(command);
        if (failRemovalOnce) {
          failRemovalOnce = false;
          await route.fulfill({
            status: 503,
            contentType: "application/json",
            body: JSON.stringify({ error: "unavailable" }),
          });
          return;
        }
      }
      await route.continue();
    });
    await page
      .getByRole("button", {
        name: "Gỡ media đã chọn khỏi album",
        exact: true,
      })
      .click();
    await expect(
      page
        .getByRole("status")
        .filter({ hasText: "Đã gỡ 1 media; 1 media chưa gỡ khỏi album" }),
    ).toBeVisible();
    const partialRemovals = await db.query(
      "SELECT count(*)::integer AS total FROM media_library.album_items WHERE album_id=$1 AND media_id=ANY($2::uuid[])",
      [albumId, mediaIds],
    );
    expect(partialRemovals.rows[0].total).toBe(1);
    await page
      .getByRole("button", { name: "Thử lại gỡ khỏi album", exact: true })
      .click();
    await expect(
      page.getByRole("status").filter({ hasText: "Đã gỡ 1 media khỏi album" }),
    ).toBeVisible();
    expect(removalCommandsSeen).toHaveLength(3);
    expect(removalCommandsSeen[0].mediaId).toBeTruthy();
    expect(removalCommandsSeen[0]).toEqual(removalCommandsSeen[2]);
    const finalRemovals = await db.query(
      "SELECT count(*)::integer AS total FROM media_library.album_items WHERE album_id=$1 AND media_id=ANY($2::uuid[])",
      [albumId, mediaIds],
    );
    expect(finalRemovals.rows[0].total).toBe(0);
    const retainedAssetsAndSharedMemberships = await db.query(
      "SELECT count(DISTINCT m.id)::integer AS assets,(SELECT count(*)::integer FROM media_library.album_items a JOIN media_library.media_copy_sources c ON c.copy_id=a.media_id WHERE a.album_id=$2 AND c.source_media_id=ANY($1::uuid[])) AS shared_memberships FROM media_library.media m WHERE m.id=ANY($1::uuid[])",
      [mediaIds, sharedAlbumId],
    );
    expect(retainedAssetsAndSharedMemberships.rows[0]).toEqual({
      assets: 2,
      shared_memberships: 2,
    });
  } finally {
    await db.query(
      "UPDATE account_platform.sessions SET revoked_at=clock_timestamp() WHERE id=$1",
      [session],
    );
    await db.query(
      "UPDATE account_platform.sessions SET revoked_at=clock_timestamp() WHERE id=$1",
      [partnerSession],
    );
    await db.end();
  }
});
