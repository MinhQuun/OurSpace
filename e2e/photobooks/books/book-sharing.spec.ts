import { createHash, randomBytes, randomUUID } from "node:crypto";
import { readFileSync } from "node:fs";
import { Pool } from "pg";
import { expect, test } from "@playwright/test";

test("PB-12 Book owner grants and revokes sharing from the Photobook editor", async ({
  context,
  page,
}) => {
  const db = new Pool({
    host: "127.0.0.1",
    port: 55432,
    database: process.env.OURSPACE_E2E_DATABASE ?? "ourspace",
    user: "ourspace_owner",
    password: readFileSync(".local/db-password", "utf8").trim(),
    max: 1,
  });
  const [ownerId, partnerId] = [randomUUID(), randomUUID()];
  const [ownerSessionId, partnerSessionId] = [randomUUID(), randomUUID()];
  const [ownerToken, partnerToken] = [
    randomBytes(32).toString("base64url"),
    randomBytes(32).toString("base64url"),
  ];
  const tokenHashes = [ownerToken, partnerToken].map((token) =>
    createHash("sha256").update(token).digest("hex"),
  );
  let bookId = "";

  try {
    await db.query("INSERT INTO m10.accounts(id,state) VALUES ($1,'active'),($2,'active')", [
      ownerId,
      partnerId,
    ]);
    await db.query(
      "INSERT INTO m10.sessions(id,account_id,token_hash,expires_at) VALUES ($1,$2,$3,now()+interval '1 hour'),($4,$5,$6,now()+interval '1 hour')",
      [ownerSessionId, ownerId, tokenHashes[0], partnerSessionId, partnerId, tokenHashes[1]],
    );

    const invitationId = randomUUID();
    const spaceId = randomUUID();
    await db.query("BEGIN");
    try {
      await db.query(
        "INSERT INTO m10.pairing_invitations(id,creator_id,token_hash) VALUES ($1,$2,$3)",
        [invitationId, ownerId, createHash("sha256").update(randomBytes(32)).digest("hex")],
      );
      await db.query(
        "UPDATE m10.pairing_invitations SET state='awaiting_confirmation',accepted_by=$2,accepted_at=clock_timestamp() WHERE id=$1",
        [invitationId, partnerId],
      );
      await db.query(
        "UPDATE m10.pairing_invitations SET state='consumed',confirmed_at=clock_timestamp(),ended_at=clock_timestamp() WHERE id=$1",
        [invitationId],
      );
      await db.query("INSERT INTO m10.couple_spaces(id,invitation_id) VALUES ($1,$2)", [
        spaceId,
        invitationId,
      ]);
      await db.query(
        "INSERT INTO m10.couple_memberships(space_id,account_id,slot) VALUES ($1,$2,1),($1,$3,2)",
        [spaceId, ownerId, partnerId],
      );
      await db.query("COMMIT");
    } catch (error) {
      await db.query("ROLLBACK");
      throw error;
    }

    bookId = (
      await db.query(
        "SELECT app_internal.register_photobook($1,$2,'Private sharing test',NULL,'portrait') AS id",
        [tokenHashes[0], randomUUID()],
      )
    ).rows[0].id;
    await context.addCookies([
      {
        name: "ourspace_session",
        value: `${ownerSessionId}:${ownerToken}`,
        url: "http://127.0.0.1:3103",
        httpOnly: true,
        sameSite: "Lax",
      },
    ]);

    await page.goto(`/photobooks/${encodeURIComponent(bookId)}`);
    const sharingLink = page.getByRole("link", { name: "Quản lý chia sẻ photobook" });
    await expect(sharingLink).toBeVisible();
    await sharingLink.click();
    await expect(page.getByRole("heading", { name: "Quyền của bạn" })).toBeVisible();
    await expect(page.getByRole("heading", { name: "Chủ sở hữu" })).toBeVisible();
    const editorGrant = page.getByRole("group", { name: /Cấp quyền Người chỉnh sửa/ });
    await expect(editorGrant).toBeVisible();
    await expect(page.getByRole("group")).toHaveCount(3);
    await editorGrant.getByRole("checkbox").check();
    const grantResponse = page.waitForResponse((response) =>
      response.url().endsWith("/api/permissions/grant") && response.request().method() === "POST",
    );
    await editorGrant.getByRole("button", { name: "Cấp quyền", exact: true }).click();
    expect((await grantResponse).status()).toBe(200);
    await expect(page.getByText(/Partner.*Người chỉnh sửa|Tài khoản đã được cấp quyền — Người chỉnh sửa/)).toBeVisible();

    const grant = await db.query(
      "SELECT id FROM m10.resource_grants WHERE resource_id=$1 AND grantee_id=$2 AND role='editor' AND revoked_at IS NULL",
      [bookId, partnerId],
    );
    expect(grant.rowCount).toBe(1);
    await context.addCookies([
      {
        name: "ourspace_session",
        value: `${partnerSessionId}:${partnerToken}`,
        url: "http://127.0.0.1:3103",
        httpOnly: true,
        sameSite: "Lax",
      },
    ]);
    await page.goto(`/photobooks/${encodeURIComponent(bookId)}`);
    await expect(page.getByRole("heading", { name: "Private sharing test" })).toBeVisible();
    await expect(page.getByRole("link", { name: "Quản lý chia sẻ photobook" })).toHaveCount(0);
    await page.goto(`/account/permissions/${encodeURIComponent(bookId)}`);
    await expect(page.getByRole("heading", { name: "Quyền của bạn" })).toBeVisible();
    await expect(page.getByRole("heading", { name: "Quản lý chia sẻ" })).toHaveCount(0);
    await expect(page.getByRole("button", { name: "Cấp quyền", exact: true })).toHaveCount(0);

    await context.addCookies([
      {
        name: "ourspace_session",
        value: `${ownerSessionId}:${ownerToken}`,
        url: "http://127.0.0.1:3103",
        httpOnly: true,
        sameSite: "Lax",
      },
    ]);
    await page.goto(`/account/permissions/${encodeURIComponent(bookId)}`);
    const editorRevoke = page.getByRole("group", { name: /Người chỉnh sửa/ });
    await expect(editorRevoke).toContainText("Thu hồi chặn truy cập mới");
    await editorRevoke.getByRole("checkbox").check();
    const revokeResponse = page.waitForResponse((response) =>
      response.url().endsWith("/api/permissions/revoke") && response.request().method() === "POST",
    );
    await editorRevoke.getByRole("button", { name: "Thu hồi quyền", exact: true }).click();
    expect((await revokeResponse).status()).toBe(200);
    await expect(page.getByText("Chưa cấp quyền cho người khác.", { exact: true })).toBeVisible();
    expect(
      (
        await db.query(
          "SELECT revoked_at FROM m10.resource_grants WHERE id=$1",
          [grant.rows[0].id],
        )
      ).rows[0].revoked_at,
    ).not.toBeNull();

    await context.addCookies([
      {
        name: "ourspace_session",
        value: `${partnerSessionId}:${partnerToken}`,
        url: "http://127.0.0.1:3103",
        httpOnly: true,
        sameSite: "Lax",
      },
    ]);
    await page.goto(`/photobooks/${encodeURIComponent(bookId)}`);
    await expect(page.getByRole("heading", { name: "Không tìm thấy photobook" })).toBeVisible();
    await expect(page.locator("html")).toHaveJSProperty(
      "scrollWidth",
      await page.locator("html").evaluate((node) => node.clientWidth),
    );
  } finally {
    await db.end();
  }
});
