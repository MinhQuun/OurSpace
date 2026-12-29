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
    await db.query("INSERT INTO account_platform.accounts(id,state) VALUES ($1,'active'),($2,'active')", [
      ownerId,
      partnerId,
    ]);
    await db.query(
      "INSERT INTO account_platform.sessions(id,account_id,token_hash,expires_at) VALUES ($1,$2,$3,now()+interval '1 hour'),($4,$5,$6,now()+interval '1 hour')",
      [ownerSessionId, ownerId, tokenHashes[0], partnerSessionId, partnerId, tokenHashes[1]],
    );

    const invitationId = randomUUID();
    const spaceId = randomUUID();
    await db.query("BEGIN");
    try {
      await db.query(
        "INSERT INTO account_platform.pairing_invitations(id,creator_id,token_hash) VALUES ($1,$2,$3)",
        [invitationId, ownerId, createHash("sha256").update(randomBytes(32)).digest("hex")],
      );
      await db.query(
        "UPDATE account_platform.pairing_invitations SET state='awaiting_confirmation',accepted_by=$2,accepted_at=clock_timestamp() WHERE id=$1",
        [invitationId, partnerId],
      );
      await db.query(
        "UPDATE account_platform.pairing_invitations SET state='consumed',confirmed_at=clock_timestamp(),ended_at=clock_timestamp() WHERE id=$1",
        [invitationId],
      );
      await db.query("INSERT INTO account_platform.couple_spaces(id,invitation_id) VALUES ($1,$2)", [
        spaceId,
        invitationId,
      ]);
      await db.query(
        "INSERT INTO account_platform.couple_memberships(space_id,account_id,slot) VALUES ($1,$2,1),($1,$3,2)",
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

    const permissionHistory = page.getByRole("region", { name: "Lịch sử quyền truy cập" });
    let releaseHistory!: () => void;
    const held = new Promise<void>((resolve) => { releaseHistory = resolve; });
    await page.route(`**/api/photobooks/${bookId}/permission-history?*`, async (route) => {
      await held;
      await route.fulfill({ status: 503 });
    }, { times: 1 });
    try {
      await page.goto(`/photobooks/${encodeURIComponent(bookId)}`);
      await expect(permissionHistory.getByRole("status")).toContainText("Đang tải lịch sử quyền");
      await expect(permissionHistory.getByRole("listitem")).toHaveCount(0);
    } finally {
      releaseHistory();
    }
    await expect(permissionHistory.getByRole("alert")).toContainText("Không thể tải lịch sử quyền");
    await permissionHistory.getByRole("button", { name: "Tải lại lịch sử quyền" }).click();
    await expect(permissionHistory.getByRole("alert")).toHaveCount(0);
    await expect(permissionHistory).toContainText("Book chưa có thay đổi quyền nào.");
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
    await expect(
      page
        .getByText(
          /Partner.*Người chỉnh sửa|Tài khoản đã được cấp quyền — Người chỉnh sửa/,
        )
        .first(),
    ).toBeVisible();

    const grant = await db.query(
      "SELECT id FROM account_platform.resource_grants WHERE resource_id=$1 AND grantee_id=$2 AND role='editor' AND revoked_at IS NULL",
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
    const hiddenPublishState = await page.evaluate(async (id) =>
      (await fetch(`/api/photobooks/${encodeURIComponent(id)}/publish-permission`)).status,
    bookId);
    expect(hiddenPublishState).toBe(404);
    const deniedHistoryStatus = await page.evaluate(async (id) =>
      (await fetch(`/api/photobooks/${encodeURIComponent(id)}/permission-history`)).status,
    bookId);
    expect(deniedHistoryStatus).toBe(403);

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
    const publishPermissions = page.getByRole("region", { name: "Quyền xuất bản" });
    const partnerPublishConsent = publishPermissions.getByRole("checkbox");
    await expect(partnerPublishConsent).toBeVisible();
    await expect(publishPermissions).toContainText("Chỉ được sửa nội dung");
    await db.query("UPDATE photobooks.photobooks SET version=version+1 WHERE id=$1", [bookId]);
    await partnerPublishConsent.check();
    const staleGrantResponse = page.waitForResponse((response) =>
      response.url().endsWith("/api/photobooks/" + bookId + "/publish-permission") && response.request().method() === "POST",
    );
    await publishPermissions.getByRole("button", { name: "Cấp quyền xuất bản" }).click();
    expect((await staleGrantResponse).status()).toBe(409);
    await expect(page.getByText(/Photobook vừa thay đổi/)).toBeVisible();
    expect((await db.query(
      "SELECT can_publish FROM account_platform.resource_grants WHERE resource_id=$1 AND grantee_id=$2 AND role='editor' AND revoked_at IS NULL",
      [bookId, partnerId],
    )).rows[0].can_publish).toBe(false);

    await partnerPublishConsent.check();
    const successfulGrantResponse = page.waitForResponse((response) =>
      response.url().endsWith("/api/photobooks/" + bookId + "/publish-permission") && response.request().method() === "POST",
    );
    await publishPermissions.getByRole("button", { name: "Cấp quyền xuất bản" }).click();
    expect((await successfulGrantResponse).status()).toBe(200);
    await expect(publishPermissions).toContainText("Được phép xuất bản");
    await page.reload();
    await expect(
      page.getByRole("region", { name: "Lịch sử quyền truy cập" }),
    ).toContainText("Đã cấp editor cho");
    await expect(
      page.getByRole("region", { name: "Lịch sử quyền truy cập" }),
    ).toContainText("Đã cấp quyền xuất bản cho Book");
    expect((await db.query(
      "SELECT role,can_publish,revoked_at FROM account_platform.resource_grants WHERE resource_id=$1 AND grantee_id=$2 AND role='editor' AND revoked_at IS NULL",
      [bookId, partnerId],
    )).rows[0]).toMatchObject({ role: "editor", can_publish: true, revoked_at: null });

    await context.addCookies([
      {
        name: "ourspace_session",
        value: `${partnerSessionId}:${partnerToken}`,
        url: "http://127.0.0.1:3103",
        httpOnly: true,
        sameSite: "Lax",
      },
    ]);
    const currentVersion = Number((await db.query("SELECT version FROM photobooks.photobooks WHERE id=$1", [bookId])).rows[0].version);
    const unauthorizedPermissionMutation = await page.evaluate(async ({ id, partner, version }) => {
      const response = await fetch(`/api/photobooks/${encodeURIComponent(id)}/publish-permission`, {
        method: "POST",
        headers: { "Content-Type": "application/json" },
        body: JSON.stringify({ commandId: crypto.randomUUID(), granteeId: partner, canPublish: false, version, confirmed: true }),
      });
      return response.status;
    }, { id: bookId, partner: partnerId, version: currentVersion });
    expect(unauthorizedPermissionMutation).toBe(403);
    expect((await db.query(
      "SELECT can_publish FROM account_platform.resource_grants WHERE resource_id=$1 AND grantee_id=$2 AND role='editor' AND revoked_at IS NULL",
      [bookId, partnerId],
    )).rows[0].can_publish).toBe(true);
    const publishResult = await page.evaluate(async (id) => {
      const stateResponse = await fetch(`/api/photobooks/${encodeURIComponent(id)}`);
      const { book } = await stateResponse.json() as { book: { version: string } };
      const response = await fetch(`/api/photobooks/${encodeURIComponent(id)}/publish`, {
        method: "POST",
        headers: { "Content-Type": "application/json" },
        body: JSON.stringify({ commandId: crypto.randomUUID(), version: Number(book.version), confirmed: true }),
      });
      return response.status;
    }, bookId);
    expect(publishResult).toBe(201);
    expect((await db.query("SELECT status FROM photobooks.photobooks WHERE id=$1", [bookId])).rows[0].status).toBe("published");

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
    const publishedPermissions = page.getByRole("region", { name: "Quyền xuất bản" });
    await expect(publishedPermissions).toContainText("Được phép xuất bản");
    await publishedPermissions.getByRole("checkbox").check();
    const revokePublishResponse = page.waitForResponse((response) =>
      response.url().endsWith("/api/photobooks/" + bookId + "/publish-permission") && response.request().method() === "POST",
    );
    await publishedPermissions.getByRole("button", { name: "Thu hồi quyền" }).click();
    expect((await revokePublishResponse).status()).toBe(200);
    await expect(publishedPermissions).toContainText("Chỉ được sửa nội dung");
    expect((await db.query(
      "SELECT role,can_publish,revoked_at FROM account_platform.resource_grants WHERE resource_id=$1 AND grantee_id=$2 AND role='editor' AND revoked_at IS NULL",
      [bookId, partnerId],
    )).rows[0]).toMatchObject({ role: "editor", can_publish: false, revoked_at: null });

    await context.addCookies([
      {
        name: "ourspace_session",
        value: `${partnerSessionId}:${partnerToken}`,
        url: "http://127.0.0.1:3103",
        httpOnly: true,
        sameSite: "Lax",
      },
    ]);
    const deniedPublishResult = await page.evaluate(async (id) => {
      const response = await fetch(`/api/photobooks/${encodeURIComponent(id)}/publish`, {
        method: "POST",
        headers: { "Content-Type": "application/json" },
        body: JSON.stringify({ commandId: crypto.randomUUID(), version: 99, confirmed: true }),
      });
      return response.status;
    }, bookId);
    expect(deniedPublishResult).toBe(403);
    await page.goto(`/photobooks/${encodeURIComponent(bookId)}`);
    await expect(page.getByRole("heading", { name: "Private sharing test" })).toBeVisible();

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
          "SELECT revoked_at FROM account_platform.resource_grants WHERE id=$1",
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
