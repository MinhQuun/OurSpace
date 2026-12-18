import { expect, test } from "@playwright/test";
import { createHash, randomBytes, randomUUID } from "node:crypto";
import { readFileSync } from "node:fs";
import { Pool } from "pg";

test("Storage Dashboard counts only owned media and exact stored bytes", async ({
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
  const users = [randomUUID(), randomUUID()];
  const sessions = [randomUUID(), randomUUID()];
  const tokens = [
    randomBytes(32).toString("base64url"),
    randomBytes(32).toString("base64url"),
  ];
  const invitation = randomUUID();
  const space = randomUUID();
  const addCookie = async (index: number) =>
    context.addCookies([
      {
        name: "ourspace_session",
        value: `${sessions[index]}:${tokens[index]}`,
        url: "http://127.0.0.1:3103",
        httpOnly: true,
        sameSite: "Lax",
      },
    ]);
  const createMedia = async (
    owner: string,
    title: string,
    mimeType: string,
    bytes: number,
    trashed = false,
  ) => {
    const id = randomUUID();
    const binaryId = randomUUID();
    await db.query(
      "INSERT INTO account_platform.resources(id,module,kind,owner_id,deleted_at) VALUES ($1,'M02','media',$2,CASE WHEN $3 THEN clock_timestamp() ELSE NULL END)",
      [id, owner, trashed],
    );
    await db.query(
      "INSERT INTO media_library.media(id,title,mime_type,uploaded_by) VALUES ($1,$2,$3,$4)",
      [id, title, mimeType, owner],
    );
    await db.query(
      "INSERT INTO app_internal.binary_objects(id,resource_id,purpose,bucket,object_key,byte_size,sha256) VALUES ($1,$2,'original','media',$3,$4,$5)",
      [
        binaryId,
        id,
        randomUUID(),
        bytes,
        createHash("sha256").update(title).digest("hex"),
      ],
    );
    return { id, binaryId };
  };

  try {
    expect((await request.get("/api/media/storage")).status()).toBe(401);
    for (let i = 0; i < 2; i++) {
      await db.query(
        "INSERT INTO account_platform.accounts(id,state) VALUES ($1,'active')",
        [users[i]],
      );
      await db.query(
        "INSERT INTO account_platform.sessions(id,account_id,token_hash,expires_at) VALUES ($1,$2,$3,now()+interval '1 hour')",
        [
          sessions[i],
          users[i],
          createHash("sha256").update(tokens[i]).digest("hex"),
        ],
      );
    }
    await db.query("BEGIN");
    await db.query(
      "INSERT INTO account_platform.pairing_invitations(id,creator_id,token_hash) VALUES ($1,$2,$3)",
      [
        invitation,
        users[1],
        createHash("sha256").update(randomBytes(32)).digest("hex"),
      ],
    );
    await db.query(
      "UPDATE account_platform.pairing_invitations SET state='awaiting_confirmation',accepted_by=$2,accepted_at=clock_timestamp() WHERE id=$1",
      [invitation, users[0]],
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
      [space, users[0], users[1]],
    );
    await db.query("COMMIT");

    const ownerPhoto = await createMedia(
      users[0],
      "Owner private photo",
      "image/jpeg",
      100,
    );
    await db.query(
      "INSERT INTO app_internal.binary_objects(id,resource_id,purpose,bucket,object_key,byte_size,sha256) VALUES ($1,$2,'preview','media',$3,10,$4)",
      [
        randomUUID(),
        ownerPhoto.id,
        randomUUID(),
        createHash("sha256").update("preview").digest("hex"),
      ],
    );
    await db.query(
      `INSERT INTO media_library.media_variants(
        id,media_id,source_binary_id,created_by,begin_command_id,expected_media_version,
        recipe,mime_type,state,byte_size,sha256,ready_at
      ) VALUES ($1,$2,$3,$4,$5,1,'{"version":1}'::jsonb,'image/jpeg','ready',5,$6,clock_timestamp())`,
      [
        randomUUID(),
        ownerPhoto.id,
        ownerPhoto.binaryId,
        users[0],
        randomUUID(),
        createHash("sha256").update("variant").digest("hex"),
      ],
    );
    await createMedia(users[0], "Owner private video", "video/mp4", 200);
    const ownerTrash = await createMedia(
      users[0],
      "Owner trashed photo",
      "image/jpeg",
      50,
      true,
    );
    await db.query(
      `INSERT INTO media_library.media_variants(
        id,media_id,source_binary_id,created_by,begin_command_id,expected_media_version,
        recipe,mime_type,state,byte_size,sha256,ready_at
      ) VALUES ($1,$2,$3,$4,$5,1,'{"version":1}'::jsonb,'image/jpeg','ready',5,$6,clock_timestamp())`,
      [
        randomUUID(),
        ownerTrash.id,
        ownerTrash.binaryId,
        users[0],
        randomUUID(),
        createHash("sha256").update("trashed variant").digest("hex"),
      ],
    );
    const partnerMedia = await createMedia(
      users[1],
      "Partner owned shared asset",
      "image/png",
      900,
    );
    await db.query(
      "INSERT INTO account_platform.resource_grants(id,resource_id,granted_by,grantee_id,space_id,role) VALUES ($1,$2,$3,$4,$5,'viewer')",
      [randomUUID(), partnerMedia.id, users[1], users[0], space],
    );

    const headers = {
      Origin: "http://127.0.0.1:3103",
      Cookie: `ourspace_session=${sessions[0]}:${tokens[0]}`,
    };
    const response = await request.get("/api/media/storage", { headers });
    expect(response.status()).toBe(200);
    const dashboard = await response.json();
    expect(dashboard).toMatchObject({
      scope: "owned",
      counts: {
        photos: "1",
        videos: "1",
        logicalAssets: "2",
        trashAssets: "1",
      },
      storage: {
        originalBytes: "350",
        previewVariantBytes: "20",
        trashBytes: "55",
        totalBytes: "370",
      },
    });
    expect(dashboard.recentUploads).toHaveLength(2);
    expect(
      dashboard.recentUploads.map((item: { title: string }) => item.title),
    ).not.toContain("Partner owned shared asset");
    expect(JSON.stringify(dashboard)).not.toContain("900");
    expect(
      (
        await request.get("/api/media/storage?scope=all", { headers })
      ).status(),
    ).toBe(400);

    await addCookie(0);
    await page.goto("/media/storage");
    await expect(page.getByRole("heading", { name: "Thư viện của tôi" })).toBeVisible();
    await expect(page.getByText("Owner private photo", { exact: true })).toBeVisible();
    await expect(page.getByText("Owner private video", { exact: true })).toBeVisible();
    await expect(page.getByText("Partner owned shared asset", { exact: true })).toHaveCount(0);
    await expect(page.getByRole("region", { name: "Dung lượng đã lưu" })).toContainText(
      "Chưa có quota lưu trữ được phê duyệt",
    );

    const partnerResponse = await request.get("/api/media/storage", {
      headers: {
        Origin: "http://127.0.0.1:3103",
        Cookie: `ourspace_session=${sessions[1]}:${tokens[1]}`,
      },
    });
    expect(partnerResponse.status()).toBe(200);
    const partnerDashboard = await partnerResponse.json();
    expect(partnerDashboard.counts).toMatchObject({
      photos: "1",
      videos: "0",
      logicalAssets: "1",
      trashAssets: "0",
    });
    expect(partnerDashboard.storage.totalBytes).toBe("900");
    expect(partnerDashboard.recentUploads[0].title).toBe(
      "Partner owned shared asset",
    );

    await addCookie(1);
    await page.goto("/media/storage");
    await expect(page.getByText("Partner owned shared asset", { exact: true })).toBeVisible();
    await expect(page.getByText("Owner private photo", { exact: true })).toHaveCount(0);
  } finally {
    await db.query(
      "UPDATE account_platform.sessions SET revoked_at=clock_timestamp() WHERE account_id=ANY($1::uuid[])",
      [users],
    );
    await db.end();
  }
});
