import { test, expect } from "@playwright/test";
import { createHash, randomBytes, randomUUID } from "node:crypto";
import { readFileSync } from "node:fs";
import sharp from "sharp";
import { Pool } from "pg";
import { localStorageToken } from "../../support/local-storage";

test("viewer preserves the original filename independently from editable title", async ({
  page,
  context,
  request,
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
  const otherUser = randomUUID();
  const session = randomUUID();
  const otherSession = randomUUID();
  const token = randomBytes(32).toString("base64url");
  const otherToken = randomBytes(32).toString("base64url");
  const hash = createHash("sha256").update(token).digest("hex");
  const otherHash = createHash("sha256").update(otherToken).digest("hex");
  const headers = {
    Origin: "http://127.0.0.1:3103",
    Cookie: `ourspace_session=${session}:${token}`,
  };
  const bytes = await sharp({
    create: { width: 12, height: 9, channels: 3, background: "green" },
  })
    .png()
    .toBuffer();
  try {
    await request.post("http://127.0.0.1:55435/bucket", {
      headers: {
        Authorization: `Bearer ${localStorageToken()}`,
        "Content-Type": "application/json",
      },
      data: { id: "media", name: "media", public: false },
    });
    await db.query(
      "INSERT INTO account_platform.accounts(id,state) VALUES ($1,'active'),($2,'active')",
      [user, otherUser],
    );
    await db.query(
      "INSERT INTO account_platform.sessions(id,account_id,token_hash,expires_at) VALUES ($1,$2,$3,now()+interval '1 hour'),($4,$5,$6,now()+interval '1 hour')",
      [session, user, hash, otherSession, otherUser, otherHash],
    );
    await context.addCookies([
      {
        name: "ourspace_session",
        value: `${session}:${token}`,
        url: "http://127.0.0.1:3103",
        httpOnly: true,
        sameSite: "Lax",
      },
    ]);
    const begin = await request.post("/api/media/upload", {
      headers,
      data: {
        commandId: randomUUID(),
        title: "Editable title",
        originalName: "Camera export (2024).png",
        mimeType: "image/png",
        byteSize: bytes.length,
        sha256: createHash("sha256").update(bytes).digest("hex"),
      },
    });
    expect(begin.status()).toBe(200);
    const uploadId = (await begin.json()).uploadId as string;
    const uploaded = await request.put(`/api/media/upload?uploadId=${uploadId}`, {
      headers: { ...headers, "Content-Type": "application/octet-stream" },
      data: bytes,
    });
    expect(uploaded.status()).toBe(200);
    const mediaId = (await uploaded.json()).mediaId as string;
    expect(
      (
        await db.query("SELECT original_name FROM media_library.media WHERE id=$1", [
          mediaId,
        ])
      ).rows[0].original_name,
    ).toBe("Camera export (2024).png");

    await page.goto("/media");
    await page.getByRole("button", { name: "Xem Editable title" }).click();
    const viewer = page.getByRole("dialog", { name: "Xem ảnh" });
    await viewer.getByText("Thông tin ảnh", { exact: true }).click();
    await expect(
      viewer.getByText("Tên file gốc: Camera export (2024).png", {
        exact: true,
      }),
    ).toBeVisible();
    const editor = viewer.getByRole("form", { name: "Chỉnh thông tin ảnh" });
    await editor.getByLabel("Tiêu đề ảnh", { exact: true }).fill("Renamed title");
    await editor.getByRole("button", { name: "Lưu thông tin", exact: true }).click();
    await expect(viewer.getByRole("heading", { name: "Renamed title" })).toBeVisible();
    await expect(
      viewer.getByText("Tên file gốc: Camera export (2024).png", {
        exact: true,
      }),
    ).toBeVisible();
    expect(
      (
        await db.query("SELECT original_name FROM media_library.media WHERE id=$1", [
          mediaId,
        ])
      ).rows[0].original_name,
    ).toBe("Camera export (2024).png");

    const found = await request.get("/api/media/list?q=Camera%20export", { headers });
    expect((await found.json()).media.map((item: { id: string }) => item.id)).toEqual([mediaId]);
    const denied = await request.get(`/api/media/detail/${mediaId}`, {
      headers: {
        Origin: "http://127.0.0.1:3103",
        Cookie: `ourspace_session=${otherSession}:${otherToken}`,
      },
    });
    expect(denied.status()).toBe(404);
  } finally {
    const objectKeys = (
      await db.query(
        "SELECT object_key FROM media_library.upload_items WHERE owner_id=$1 AND object_key IS NOT NULL",
        [user],
      )
    ).rows.map((row) => row.object_key);
    if (objectKeys.length) {
      await request.delete("http://127.0.0.1:55435/object/media", {
        headers: {
          Authorization: `Bearer ${localStorageToken()}`,
          "Content-Type": "application/json",
        },
        data: { prefixes: objectKeys },
      });
    }
    await db.query(
      "UPDATE account_platform.sessions SET revoked_at=clock_timestamp() WHERE id=ANY($1::uuid[])",
      [[session, otherSession]],
    );
    await db.end();
  }
});
