import { test, expect } from "@playwright/test";
import { createHash, randomUUID, randomBytes } from "node:crypto";
import { readFileSync } from "node:fs";
import { Pool } from "pg";
import sharp from "sharp";
import { localStorageToken } from "../../support/local-storage";

test("album sharing UI grants and revokes library access", async ({
  page,
  context,
}) => {
  const db = new Pool({
    host: "127.0.0.1",
    port: 55432,
    database: process.env.OURSPACE_E2E_DATABASE ?? "ourspace",
    user: "ourspace_owner",
    password: readFileSync(".local/db-password", "utf8").trim(),
    max: 1,
  });
  const users = [randomUUID(), randomUUID()],
    sessions = users.map(() => randomUUID()),
    tokens = users.map(() => randomBytes(32).toString("base64url"));
  const invitation = randomUUID(),
    space = randomUUID();
  const login = async (i: number) => {
    await context.addCookies([
      {
        name: "ourspace_session",
        value: sessions[i] + ":" + tokens[i],
        url: "http://127.0.0.1:3103",
        httpOnly: true,
        sameSite: "Lax",
      },
    ]);
  };
  try {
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
        users[0],
        createHash("sha256").update(randomBytes(32)).digest("hex"),
      ],
    );
    await db.query(
      "UPDATE account_platform.pairing_invitations SET state='awaiting_confirmation',accepted_by=$2,accepted_at=clock_timestamp() WHERE id=$1",
      [invitation, users[1]],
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
    const album = (
      await db.query(
        "SELECT app_internal.register_album($1,gen_random_uuid(),'UI shared album',NULL) id",
        [createHash("sha256").update(tokens[0]).digest("hex")],
      )
    ).rows[0].id;
    await login(0);
    await page.goto("/media");
    await page.getByLabel("Album", { exact: true }).selectOption(album);
    await page
      .getByRole("link", { name: "Quản lý quyền album", exact: true })
      .click();
    const grant = page.getByRole("group", { name: /Cấp quyền Người xem cho/ });
    await grant.getByRole("checkbox").check();
    await grant.getByRole("button", { name: "Cấp quyền", exact: true }).click();
    await expect(
      page.getByRole("button", { name: "Thu hồi quyền", exact: true }),
    ).toBeVisible();
    expect(
      (
        await db.query(
          "SELECT role FROM account_platform.resource_grants WHERE resource_id=$1 AND revoked_at IS NULL",
          [album],
        )
      ).rows,
    ).toEqual([{ role: "viewer" }]);
    await login(1);
    await page.goto("/media");
    await page
      .getByRole("button", { name: "Mở thư viện album", exact: true })
      .click();
    const library = page.getByRole("region", {
      name: "Thư viện album",
      exact: true,
    });
    await library
      .getByLabel("Phạm vi album", { exact: true })
      .selectOption("shared");
    await library
      .getByRole("button", { name: "Mở album UI shared album", exact: true })
      .click();
    await expect(
      page.getByLabel("Tên album đang chọn", { exact: true }),
    ).toBeDisabled();
    await login(0);
    await page.goto("/account/permissions/" + album);
    const revoke = page
      .locator("form")
      .filter({
        has: page.getByRole("button", { name: "Thu hồi quyền", exact: true }),
      });
    await revoke.getByRole("checkbox").check();
    await revoke
      .getByRole("button", { name: "Thu hồi quyền", exact: true })
      .click();
    await expect(
      page.getByText("Chưa cấp quyền cho người khác.", { exact: true }),
    ).toBeVisible();
    await login(1);
    await page.goto("/media");
    await page
      .getByRole("button", { name: "Mở thư viện album", exact: true })
      .click();
    await library
      .getByLabel("Phạm vi album", { exact: true })
      .selectOption("shared");
    await expect(library.getByText(/Chưa có album được chia sẻ/)).toBeVisible();
    await expect(library.getByRole("listitem")).toHaveCount(0);
  } finally {
    await db.query(
      "UPDATE account_platform.sessions SET revoked_at=clock_timestamp() WHERE account_id=ANY($1::uuid[])",
      [users],
    );
    await db.end();
  }
});

test("owner chooses private existing or copied album media", async ({
  page,
  context,
  request,
}) => {
  test.setTimeout(150000);
  const db = new Pool({
    host: "127.0.0.1",
    port: 55432,
    database: process.env.OURSPACE_E2E_DATABASE ?? "ourspace",
    user: "ourspace_owner",
    password: readFileSync(".local/db-password", "utf8").trim(),
    max: 1,
  });
  const users = [randomUUID(), randomUUID()],
    sessions = [randomUUID(), randomUUID()];
  const tokens = [
    randomBytes(32).toString("base64url"),
    randomBytes(32).toString("base64url"),
  ];
  const invitation = randomUUID(),
    space = randomUUID();
  const storageHeaders = {
    Authorization: `Bearer ${localStorageToken()}`,
    "Content-Type": "application/json",
  };
  try {
    await request.post("http://127.0.0.1:55435/bucket", {
      headers: storageHeaders,
      data: { id: "media", name: "media", public: false },
    });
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
    await db.query(`BEGIN;
      INSERT INTO account_platform.pairing_invitations(id,creator_id,token_hash) VALUES ('${invitation}','${users[0]}','${createHash("sha256").update(randomBytes(32)).digest("hex")}');
      UPDATE account_platform.pairing_invitations SET state='awaiting_confirmation',accepted_by='${users[1]}',accepted_at=clock_timestamp() WHERE id='${invitation}';
      UPDATE account_platform.pairing_invitations SET state='consumed',confirmed_at=clock_timestamp(),ended_at=clock_timestamp() WHERE id='${invitation}';
      INSERT INTO account_platform.couple_spaces(id,invitation_id) VALUES ('${space}','${invitation}');
      INSERT INTO account_platform.couple_memberships(space_id,account_id,slot) VALUES ('${space}','${users[0]}',1),('${space}','${users[1]}',2);
      COMMIT;`);
    const bytes = await sharp({
      create: { width: 16, height: 12, channels: 3, background: "purple" },
    })
      .png()
      .toBuffer();
    const headers = {
      Origin: "http://127.0.0.1:3103",
      Cookie: `ourspace_session=${sessions[0]}:${tokens[0]}`,
    };
    const begin = await request.post("/api/media/upload", {
      headers,
      data: {
        commandId: randomUUID(),
        title: "Shared fixture",
        originalName: "shared-fixture.png",
        mimeType: "image/png",
        byteSize: bytes.length,
        sha256: createHash("sha256").update(bytes).digest("hex"),
      },
    });
    expect(begin.status()).toBe(200);
    const upload = await request.put(
      "/api/media/upload?uploadId=" + (await begin.json()).uploadId,
      {
        headers: { ...headers, "Content-Type": "application/octet-stream" },
        data: bytes,
      },
    );
    expect(upload.status()).toBe(200);
    const media = (await upload.json()).mediaId;

    const album = (
      await db.query(
        "SELECT app_internal.register_album($1,$2,'Decision album',NULL) AS id",
        [createHash("sha256").update(tokens[0]).digest("hex"), randomUUID()],
      )
    ).rows[0].id;
    await db.query(
      "INSERT INTO account_platform.resource_grants(id,resource_id,granted_by,grantee_id,space_id,role) VALUES ($1,$2,$3,$4,$5,'viewer')",
      [randomUUID(), album, users[0], users[1], space],
    );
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
    await page
      .getByRole("button", { name: "Xem Shared fixture", exact: true })
      .click();
    const viewer = page.getByRole("dialog");
    await viewer.getByText("Sắp xếp vào album", { exact: true }).click();
    await viewer.getByLabel("Album đích", { exact: true }).selectOption(album);
    const modes = viewer.getByLabel("Cách thêm vào album chia sẻ", {
      exact: true,
    });
    await expect(modes.locator("option")).toHaveCount(3);
    await expect(modes).toHaveValue("private");
    await viewer.getByLabel("Xác nhận lựa chọn chia sẻ", { exact: true }).check();
    await viewer
      .getByRole("button", { name: "Thêm ảnh vào album", exact: true })
      .click();
    await expect(
      viewer.getByText(
        "Đã thêm ảnh vào album; quyền của ảnh được giữ nguyên.",
        { exact: true },
      ),
    ).toBeVisible();
    const partnerHeaders = {
      Origin: "http://127.0.0.1:3103",
      Cookie: "ourspace_session=" + sessions[1] + ":" + tokens[1],
    };
    expect(
      (
        await request.get("/api/media/detail/" + media, {
          headers: partnerHeaders,
        })
      ).status(),
    ).toBe(404);
    await modes.selectOption("shared_copy");
    await viewer.getByLabel("Xác nhận lựa chọn chia sẻ", { exact: true }).check();
    const sent: string[] = [];
    let lost = true;
    await page.route("**/api/media/album/media", async (route) => {
      sent.push(route.request().postData()!);
      const result = await route.fetch();
      if (lost) {
        lost = false;
        expect(result.status()).toBe(200);
        await route.abort();
      } else await route.fulfill({ response: result });
    });
    await viewer
      .getByRole("button", { name: "Thêm ảnh vào album", exact: true })
      .click();
    await expect(viewer.getByRole("alert")).toContainText(
      "Thử lại sẽ gửi đúng thao tác cũ",
    );
    await expect(modes).toBeDisabled();
    await viewer
      .getByRole("button", { name: "Thử lại thao tác album", exact: true })
      .click();
    await expect(
      viewer.getByText(
        "Đã tạo bản sao chia sẻ trong album; quyền ảnh gốc được giữ nguyên.",
        { exact: true },
      ),
    ).toBeVisible();
    expect(sent).toHaveLength(2);
    expect(sent[0]).toBe(sent[1]);
    const copies = (
      await db.query(
        "SELECT copy_id FROM media_library.media_copy_sources WHERE source_media_id=$1",
        [media],
      )
    ).rows;
    expect(copies).toHaveLength(1);
    await db.query("UPDATE media_library.media SET title='Shared copy fixture' WHERE id=$1", [
      copies[0].copy_id,
    ]);
    expect(
      (
        await request.get("/api/media/detail/" + copies[0].copy_id, {
          headers: partnerHeaders,
        })
      ).status(),
    ).toBe(200);
    expect(
      (
        await request.get("/api/media/detail/" + media, {
          headers: partnerHeaders,
        })
      ).status(),
    ).toBe(404);
    await page.unroute("**/api/media/album/media");
    await db.query("UPDATE account_platform.resources SET version=version+1 WHERE id=$1", [
      media,
    ]);
    await modes.selectOption("share_existing");
    await viewer.getByLabel("Xác nhận lựa chọn chia sẻ", { exact: true }).check();
    await viewer
      .getByRole("button", { name: "Thêm ảnh vào album", exact: true })
      .click();
    await expect(viewer.getByRole("alert")).toContainText(
      "Hãy chọn lại và xác nhận",
    );
    await expect(viewer.getByLabel("Xác nhận lựa chọn chia sẻ", { exact: true })).not.toBeChecked();
    expect(
      (
        await request.get("/api/media/detail/" + media, {
          headers: partnerHeaders,
        })
      ).status(),
    ).toBe(404);
    await modes.selectOption("share_existing");
    await viewer.getByLabel("Cho phép tải file gốc", { exact: true }).check();
    await viewer.getByLabel("Xác nhận lựa chọn chia sẻ", { exact: true }).check();
    await viewer
      .getByRole("button", { name: "Thêm ảnh vào album", exact: true })
      .click();
    await expect(
      viewer.getByText("Đã chia sẻ ảnh hiện có và thêm vào album.", {
        exact: true,
      }),
    ).toBeVisible();
    expect(
      (
        await request.get("/api/media/detail/" + media, {
          headers: partnerHeaders,
        })
      ).status(),
    ).toBe(200);
    const recipientDetail = await (
      await request.get("/api/media/detail/" + media, {
        headers: partnerHeaders,
      })
    ).json();
    expect(recipientDetail).toMatchObject({
      media: { canDownloadOriginal: true },
    });
    const originalDownload = await request.get(`/api/media/download/${media}`, {
      headers: partnerHeaders,
    });
    expect(originalDownload.status()).toBe(200);
    expect(Buffer.from(await originalDownload.body())).toEqual(bytes);
    expect(originalDownload.headers()["content-disposition"]).toContain("shared-fixture.png");
    await context.addCookies([{
      name: "ourspace_session",
      value: sessions[1] + ":" + tokens[1],
      url: "http://127.0.0.1:3103",
      httpOnly: true,
      sameSite: "Lax",
    }]);
    await page.goto("/media");
    await page.getByRole("button", { name: "Xem Shared fixture", exact: true }).click();
    const recipientViewer = page.getByRole("dialog");
    await expect(recipientViewer.getByRole("link", { name: "Tải file gốc", exact: true })).toBeVisible();
    let warning = "";
    page.once("dialog", async (dialog) => { warning = dialog.message(); await dialog.accept(); });
    const downloadedWaiter = page.waitForEvent("download");
    await recipientViewer.getByRole("link", { name: "Tải file gốc", exact: true }).click();
    const downloaded = await downloadedWaiter;
    expect(warning).toContain("EXIF/GPS");
    expect(downloaded.suggestedFilename()).toBe("shared-fixture.png");
    expect(readFileSync((await downloaded.path())!, null)).toEqual(bytes);
    await db.query("UPDATE account_platform.resource_grants SET revoked_at=clock_timestamp() WHERE resource_id=$1 AND grantee_id=$2 AND revoked_at IS NULL", [media, users[1]]);
    expect((await request.get(`/api/media/download/${media}`, { headers: partnerHeaders })).status()).toBe(404);
    expect(
      (
        await db.query(
          "SELECT count(*)::int n FROM media_library.album_items WHERE album_id=$1",
          [album],
        )
      ).rows[0].n,
    ).toBe(2);
  } finally {
    await db.query(
      "UPDATE account_platform.sessions SET revoked_at=clock_timestamp() WHERE account_id=ANY($1::uuid[])",
      [users],
    );
    await db.end();
  }
});

test("shared metadata respects viewer editor revoke and frozen Space", async ({
  page,
  context,
  request,
}) => {
  test.setTimeout(180000);
  const db = new Pool({
    host: "127.0.0.1",
    port: 55432,
    database: process.env.OURSPACE_E2E_DATABASE ?? "ourspace",
    user: "ourspace_owner",
    password: readFileSync(".local/db-password", "utf8").trim(),
    max: 1,
  });
  const users = [randomUUID(), randomUUID()],
    sessions = [randomUUID(), randomUUID()];
  const tokens = [
    randomBytes(32).toString("base64url"),
    randomBytes(32).toString("base64url"),
  ];
  const invitation = randomUUID(),
    space = randomUUID();
  const storageHeaders = {
    Authorization: `Bearer ${localStorageToken()}`,
    "Content-Type": "application/json",
  };
  try {
    await request.post("http://127.0.0.1:55435/bucket", {
      headers: storageHeaders,
      data: { id: "media", name: "media", public: false },
    });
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
    await db.query(`BEGIN;
      INSERT INTO account_platform.pairing_invitations(id,creator_id,token_hash) VALUES ('${invitation}','${users[0]}','${createHash("sha256").update(randomBytes(32)).digest("hex")}');
      UPDATE account_platform.pairing_invitations SET state='awaiting_confirmation',accepted_by='${users[1]}',accepted_at=clock_timestamp() WHERE id='${invitation}';
      UPDATE account_platform.pairing_invitations SET state='consumed',confirmed_at=clock_timestamp(),ended_at=clock_timestamp() WHERE id='${invitation}';
      INSERT INTO account_platform.couple_spaces(id,invitation_id) VALUES ('${space}','${invitation}');
      INSERT INTO account_platform.couple_memberships(space_id,account_id,slot) VALUES ('${space}','${users[0]}',1),('${space}','${users[1]}',2);
      COMMIT;`);
    const bytes = await sharp({
      create: { width: 16, height: 12, channels: 3, background: "purple" },
    })
      .png()
      .toBuffer();
    const headers = {
      Origin: "http://127.0.0.1:3103",
      Cookie: `ourspace_session=${sessions[0]}:${tokens[0]}`,
    };
    const begin = await request.post("/api/media/upload", {
      headers,
      data: {
        commandId: randomUUID(),
        title: "Shared fixture",
        originalName: "shared-fixture.png",
        mimeType: "image/png",
        byteSize: bytes.length,
        sha256: createHash("sha256").update(bytes).digest("hex"),
      },
    });
    expect(begin.status()).toBe(200);
    const upload = await request.put(
      "/api/media/upload?uploadId=" + (await begin.json()).uploadId,
      {
        headers: { ...headers, "Content-Type": "application/octet-stream" },
        data: bytes,
      },
    );
    expect(upload.status()).toBe(200);
    const media = (await upload.json()).mediaId;
    await context.addCookies([
      {
        name: "ourspace_session",
        value: `${sessions[1]}:${tokens[1]}`,
        url: "http://127.0.0.1:3103",
        httpOnly: true,
        sameSite: "Lax",
      },
    ]);
    await page.goto("/media");
    await expect(
      page.getByText("Chưa có media. Tải ảnh đầu tiên để lưu kỷ niệm."),
    ).toBeVisible();
    const grant = async (role: string) => {
      await db.query(
        "INSERT INTO account_platform.resource_grants(id,resource_id,granted_by,grantee_id,space_id,role) VALUES ($1,$2,$3,$4,$5,$6)",
        [randomUUID(), media, users[0], users[1], space, role],
      );
    };
    const revoke = async () => {
      await db.query(
        "UPDATE account_platform.resource_grants SET revoked_at=clock_timestamp() WHERE resource_id=$1 AND revoked_at IS NULL",
        [media],
      );
    };
    const open = async (title: string) => {
      await page.getByRole("button", { name: "Làm mới thư viện" }).click();
      await page
        .getByRole("button", { name: `Xem ${title}`, exact: true })
        .click();
      await expect(
        page
          .getByRole("dialog")
          .getByRole("heading", { name: title, exact: true }),
      ).toBeVisible();
      await page
        .getByRole("dialog")
        .getByText("Thông tin ảnh", { exact: true })
        .click();
    };
    const albumTitle = "Shared synthetic album";
    const ownerHash = createHash("sha256").update(tokens[0]).digest("hex");
    const album = (
      await db.query(
        "SELECT app_internal.register_album($1,$2,$3,NULL) AS id",
        [ownerHash, randomUUID(), albumTitle],
      )
    ).rows[0].id;
    await db.query("SELECT app_internal.add_media_to_album($1,$2,$3,$4)", [
      ownerHash,
      randomUUID(),
      album,
      media,
    ]);
    const albumGrant = randomUUID();
    await db.query(
      "INSERT INTO account_platform.resource_grants(id,resource_id,granted_by,grantee_id,space_id,role) VALUES ($1,$2,$3,$4,$5,'viewer')",
      [albumGrant, album, users[0], users[1], space],
    );
    await page.getByRole("button", { name: "Mở thư viện album", exact: true }).click();
    const library = page.getByRole("region", { name: "Thư viện album", exact: true });
    await library.getByLabel("Phạm vi album").selectOption("received");
    await expect(library.getByText("Được xem · Quyền tải bản gốc tùy từng ảnh hoặc video")).toBeVisible();
    await expect(library.getByRole("listitem")).toHaveCount(1);
    await page.getByRole("button", { name: "Đóng thư viện album", exact: true }).click();
    await page
      .getByRole("button", { name: "Làm mới album", exact: true })
      .click();
    await expect(
      page.getByRole("option", { name: albumTitle, exact: true }),
    ).toHaveCount(1);
    await page.getByLabel("Album", { exact: true }).selectOption(album);
    await expect(
      page.getByText("Không có media phù hợp với bộ lọc.", { exact: true }),
    ).toBeVisible();
    await expect(
      page.getByRole("button", { name: "Xem Shared fixture", exact: true }),
    ).toHaveCount(0);
    await grant("viewer");
    await page
      .getByRole("button", { name: "Làm mới thư viện", exact: true })
      .click();
    await expect(
      page.getByRole("button", { name: "Xem Shared fixture", exact: true }),
    ).toBeVisible();
    await db.query(
      "UPDATE account_platform.resource_grants SET revoked_at=clock_timestamp() WHERE id=$1",
      [albumGrant],
    );
    await page.evaluate(() => window.dispatchEvent(new Event("pageshow")));
    await expect(
      page.getByRole("option", { name: albumTitle, exact: true }),
    ).toHaveCount(0);
    await expect(page.getByLabel("Album", { exact: true })).toHaveValue(album);
    await expect(
      page.getByRole("option", {
        name: "Album đã chọn (chưa xác minh lại)",
        exact: true,
      }),
    ).toHaveCount(1);
    await expect(
      page.getByText("Không có media phù hợp với bộ lọc.", { exact: true }),
    ).toBeVisible();
    await expect(
      page.getByRole("button", { name: "Xem Shared fixture", exact: true }),
    ).toHaveCount(0);
    await page
      .getByRole("button", { name: "Xóa tất cả bộ lọc", exact: true })
      .click();
    await expect(
      page.getByRole("button", { name: "Xem Shared fixture", exact: true }),
    ).toBeVisible();
    await open("Shared fixture");
    await expect(
      page.getByRole("form", { name: "Chỉnh thông tin ảnh" }),
    ).toHaveCount(0);
    await page
      .getByRole("dialog", { name: "Xem ảnh" })
      .getByRole("button", { name: "Yêu thích", exact: true })
      .click();
    await expect(
      page.getByRole("button", { name: "Bỏ yêu thích", exact: true }),
    ).toHaveAttribute("aria-pressed", "true");
    expect(
      (
        await db.query(
          "SELECT account_id FROM media_library.media_favorites WHERE media_id=$1 AND favorited",
          [media],
        )
      ).rows,
    ).toEqual([{ account_id: users[1] }]);
    await db.query(
      "UPDATE media_library.media_favorites SET favorited=false,version=version+1 WHERE media_id=$1 AND account_id=$2",
      [media, users[1]],
    );
    await page
      .getByRole("button", { name: "Bỏ yêu thích", exact: true })
      .click();
    await expect(
      page.getByText(
        "Yêu thích đã đổi ở nơi khác. Đã tải lựa chọn mới; bạn có thể chọn lại.",
        { exact: true },
      ),
    ).toBeVisible();
    const viewerFavorite = page
      .getByRole("dialog", { name: "Xem ảnh" })
      .getByRole("button", { name: "Yêu thích", exact: true });
    await expect(viewerFavorite).toHaveAttribute("aria-pressed", "false");
    await viewerFavorite.click();
    await expect(
      page.getByRole("button", { name: "Bỏ yêu thích", exact: true }),
    ).toBeVisible();
    await page.getByRole("button", { name: "Đóng ảnh", exact: true }).click();
    await expect(page.getByRole("dialog")).toHaveCount(0);
    await page
      .getByLabel("Hiển thị media", { exact: true })
      .selectOption("favorites");
    await expect(
      page.locator('section[aria-label="Thư viện media"] li'),
    ).toHaveCount(1);
    await page
      .getByRole("button", { name: "Xem Shared fixture", exact: true })
      .click();
    const favoritesViewer = page.getByRole("dialog", { name: "Xem ảnh" });
    await favoritesViewer
      .getByRole("button", { name: "Bỏ yêu thích", exact: true })
      .click();
    await expect(
      favoritesViewer.getByRole("button", { name: "Yêu thích", exact: true }),
    ).toBeVisible();
    await favoritesViewer.getByRole("button", { name: "Đóng ảnh", exact: true }).click();
    await expect(
      page.getByText("Chưa có media yêu thích còn khả dụng.", { exact: true }),
    ).toBeVisible({ timeout: 60000 });
    await page
      .getByLabel("Hiển thị media", { exact: true })
      .selectOption("all");
    await open("Shared fixture");
    const allMediaViewer = page.getByRole("dialog", { name: "Xem ảnh" });
    await allMediaViewer
      .getByRole("button", { name: "Yêu thích", exact: true })
      .click();
    await expect(
      allMediaViewer.getByRole("button", { name: "Bỏ yêu thích", exact: true }),
    ).toBeVisible();
    await page.getByRole("button", { name: "Đóng ảnh", exact: true }).click();
    await expect(page.getByRole("dialog")).toHaveCount(0);
    await revoke();
    await page
      .getByLabel("Hiển thị media", { exact: true })
      .selectOption("favorites");
    await expect(
      page.getByText("Chưa có media yêu thích còn khả dụng.", { exact: true }),
    ).toBeVisible({ timeout: 60000 });
    await page
      .getByLabel("Hiển thị media", { exact: true })
      .selectOption("all");
    await expect(
      page.getByText("Chưa có media. Tải ảnh đầu tiên để lưu kỷ niệm.", {
        exact: true,
      }),
    ).toBeVisible();
    await grant("editor");
    await open("Shared fixture");
    const initialMediaVersion = BigInt(
      (
        await db.query("SELECT version::text FROM account_platform.resources WHERE id=$1", [media])
      ).rows[0].version,
    );
    const editor = page.getByRole("form", { name: "Chỉnh thông tin ảnh" });
    await editor.getByLabel("Tiêu đề ảnh").fill("Edited by partner");
    await editor.getByLabel("Mô tả ảnh").fill("Allowed active Space edit");
    await editor
      .getByRole("button", { name: "Lưu thông tin", exact: true })
      .click();
    await expect(
      page
        .getByRole("dialog")
        .getByRole("heading", { name: "Edited by partner" }),
    ).toBeVisible();
    expect(
      (await db.query("SELECT description FROM media_library.media WHERE id=$1", [media]))
        .rows[0].description,
    ).toBe("Allowed active Space edit");
    await revoke();
    await editor.getByLabel("Mô tả ảnh").fill("Revoked edit must fail");
    await editor
      .getByRole("button", { name: "Lưu thông tin", exact: true })
      .click();
    await expect(page.locator("main").getByRole("alert")).toContainText(
      "Media không còn khả dụng",
    );
    await expect(page.getByRole("dialog")).toHaveCount(0);
    await grant("editor");
    await open("Edited by partner");
    await db.query(
      "UPDATE account_platform.couple_spaces SET state='disconnecting' WHERE id=$1",
      [space],
    );
    await db.query("UPDATE account_platform.couple_spaces SET state='frozen' WHERE id=$1", [
      space,
    ]);
    await editor.getByLabel("Mô tả ảnh").fill("Frozen edit must fail");
    await editor
      .getByRole("button", { name: "Lưu thông tin", exact: true })
      .click();
    await expect(page.locator("main").getByRole("alert")).toContainText(
      "Media không còn khả dụng",
    );
    expect(
      (
        await db.query(
          "SELECT description,version::text FROM media_library.media WHERE id=$1",
          [media],
        )
      ).rows[0],
    ).toMatchObject({ description: "Allowed active Space edit" });
    expect(
      BigInt(
        (
          await db.query("SELECT version::text FROM account_platform.resources WHERE id=$1", [media])
        ).rows[0].version,
      ),
    ).toBe(initialMediaVersion + 1n);
  } finally {
    const keys = (
      await db.query(
        "SELECT object_key FROM media_library.upload_items WHERE owner_id=$1",
        [users[0]],
      )
    ).rows.map((row) => row.object_key);
    if (keys.length)
      await request.delete("http://127.0.0.1:55435/object/media", {
        headers: storageHeaders,
        data: { prefixes: keys },
      });
    await db.query(
      "UPDATE account_platform.sessions SET revoked_at=clock_timestamp() WHERE account_id=ANY($1::uuid[]) AND revoked_at IS NULL",
      [users],
    );
    await db.end();
  }
});
