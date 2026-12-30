import { expect, test } from "@playwright/test";
import { createHash, randomBytes, randomUUID } from "node:crypto";
import { readFileSync } from "node:fs";
import { Pool } from "pg";
import { localStorageToken } from "../../support/local-storage";

test("M02 Viewer securely plays a synthetic WebM on desktop and mobile", async ({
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
  const owner = randomUUID();
  const partner = randomUUID();
  const session = randomUUID();
  const partnerSession = randomUUID();
  const token = randomBytes(32).toString("base64url");
  const partnerToken = randomBytes(32).toString("base64url");
  const space = randomUUID();
  const cookie = `${session}:${token}`;
  let mediaId: string | null = null;
  let fallbackMediaId: string | null = null;
  const objectKeys: string[] = [];
  try {
    await db.query(
      "INSERT INTO account_platform.accounts(id,state) VALUES ($1,'active'),($2,'active')",
      [owner, partner],
    );
    await db.query(
      "INSERT INTO account_platform.sessions(id,account_id,token_hash,expires_at) VALUES ($1,$2,$3,now()+interval '1 hour'),($4,$5,$6,now()+interval '1 hour')",
      [
        session,
        owner,
        createHash("sha256").update(token).digest("hex"),
        partnerSession,
        partner,
        createHash("sha256").update(partnerToken).digest("hex"),
      ],
    );
    await context.addCookies([
      {
        name: "ourspace_session",
        value: cookie,
        url: "http://127.0.0.1:3103",
        httpOnly: true,
        sameSite: "Lax",
      },
    ]);
    await page.goto("/media");

    const bytes = await page.evaluate(async () => {
      const mimeType = "video/webm";
      if (!MediaRecorder.isTypeSupported(mimeType))
        throw new Error("This browser cannot produce the synthetic WebM fixture");
      const canvas = document.createElement("canvas");
      canvas.width = 96;
      canvas.height = 64;
      const draw = canvas.getContext("2d");
      if (!draw) throw new Error("Canvas is unavailable");
      const stream = canvas.captureStream(12);
      const recorder = new MediaRecorder(stream, { mimeType });
      const chunks: BlobPart[] = [];
      recorder.addEventListener("dataavailable", (event) => {
        if (event.data.size) chunks.push(event.data);
      });
      const stopped = new Promise<void>((resolve) =>
        recorder.addEventListener("stop", () => resolve(), { once: true }),
      );
      recorder.start();
      const timer = window.setInterval(() => {
        draw.fillStyle = `hsl(${(Date.now() / 8) % 360} 70% 50%)`;
        draw.fillRect(0, 0, canvas.width, canvas.height);
        draw.fillStyle = "white";
        draw.fillRect((Date.now() / 25) % 80, 20, 16, 16);
      }, 40);
      await new Promise((resolve) => window.setTimeout(resolve, 1200));
      window.clearInterval(timer);
      recorder.stop();
      await stopped;
      for (const track of stream.getTracks()) track.stop();
      return Array.from(new Uint8Array(await new Blob(chunks).arrayBuffer()));
    });
    const original = Buffer.from(bytes);
    expect(original.length).toBeGreaterThan(500);

    const ownerHash = createHash("sha256").update(token).digest("hex");
    const objectKey = randomUUID();
    objectKeys.push(objectKey);
    const sha256 = createHash("sha256").update(original).digest("hex");
    mediaId = (
      await db.query(
        "SELECT app_internal.register_media($1,gen_random_uuid(),'Synthetic playback video','video/webm','media',$2,$3,$4) AS id",
        [ownerHash, objectKey, original.byteLength, sha256],
      )
    ).rows[0].id as string;
    await db.query("UPDATE media_library.media SET original_name='synthetic-playback.webm' WHERE id=$1", [mediaId]);
    const stored = await context.request.post(
      `http://127.0.0.1:55435/object/media/${objectKey}`,
      {
        headers: {
          Authorization: `Bearer ${localStorageToken()}`,
          "Content-Type": "application/octet-stream",
        },
        data: original,
      },
    );
    expect(stored.ok(), await stored.text()).toBe(true);

    const fallbackKey = randomUUID();
    objectKeys.push(fallbackKey);
    const unsupportedBytes = Buffer.from("synthetic invalid WebM container");
    const fallbackHash = createHash("sha256").update(unsupportedBytes).digest("hex");
    fallbackMediaId = (
      await db.query(
        "SELECT app_internal.register_media($1,gen_random_uuid(),'Synthetic unsupported codec','video/webm','media',$2,$3,$4) AS id",
        [ownerHash, fallbackKey, unsupportedBytes.byteLength, fallbackHash],
      )
    ).rows[0].id as string;
    await db.query(
      "UPDATE media_library.media SET original_name='synthetic-unsupported-codec.webm' WHERE id=$1",
      [fallbackMediaId],
    );
    const fallbackStored = await context.request.post(
      `http://127.0.0.1:55435/object/media/${fallbackKey}`,
      {
        headers: {
          Authorization: `Bearer ${localStorageToken()}`,
          "Content-Type": "application/octet-stream",
        },
        data: unsupportedBytes,
      },
    );
    expect(fallbackStored.ok(), await fallbackStored.text()).toBe(true);

    const noSession = await request.get(`/api/media/video/${mediaId}`, {
      headers: { Origin: "http://127.0.0.1:3103" },
    });
    expect(noSession.status()).toBe(401);
    const foreignRead = await request.get(
      `/api/media/video/${mediaId}`,
      {
        headers: {
          Origin: "http://127.0.0.1:3103",
          Cookie: `ourspace_session=${partnerSession}:${partnerToken}`,
        },
      },
    );
    expect(foreignRead.status()).toBe(404);

    await page.getByRole("button", { name: "Video", exact: true }).click();
    await page.getByRole("button", { name: "Xem Synthetic playback video" }).click();
    const viewer = page.getByRole("dialog", { name: "Xem video" });
    const player = viewer.locator("video");
    await expect(player).toBeVisible();
    await expect(viewer.getByRole("heading", { name: "Synthetic playback video" })).toBeVisible();
    const favorite = viewer.getByRole("button", { name: "Yêu thích" });
    await expect(favorite).toBeVisible();
    await favorite.click();
    await expect(viewer.getByRole("button", { name: "Bỏ yêu thích" })).toHaveAttribute("aria-pressed", "true");
    await expect(viewer.getByRole("button", { name: "Chỉnh sửa ảnh" })).toHaveCount(0);
    await expect(viewer.getByRole("link", { name: "Tải file gốc" })).toBeVisible();
    await player.evaluate(async (node) => {
      const video = node as HTMLVideoElement;
      video.muted = true;
      await video.play();
    });
    await expect
      .poll(() => player.evaluate((node) => (node as HTMLVideoElement).currentTime))
      .toBeGreaterThan(0.5);
    await expect
      .poll(() => player.evaluate((node) => (node as HTMLVideoElement).videoWidth))
      .toBe(96);
    const bounds = await player.boundingBox();
    const viewport = page.viewportSize();
    expect(bounds).not.toBeNull();
    expect(viewport).not.toBeNull();
    expect(bounds!.width).toBeLessThanOrEqual(viewport!.width);
    await viewer.getByText("Thông tin video", { exact: true }).click();
    await expect(viewer.getByText(/video\/webm/)).toBeVisible();

    await viewer.getByRole("button", { name: "Đóng video" }).click();
    await page.getByRole("button", { name: "Xem Synthetic unsupported codec" }).click();
    const fallbackViewer = page.getByRole("dialog", { name: "Xem video" });
    await expect(fallbackViewer.getByRole("heading", { name: "Synthetic unsupported codec" })).toBeVisible();
    await fallbackViewer.getByRole("button", { name: "Media tiếp" }).click();
    await expect(fallbackViewer.getByRole("heading", { name: "Synthetic playback video" })).toBeVisible();
    await fallbackViewer.getByRole("button", { name: "Media trước" }).click();
    await expect(fallbackViewer.getByRole("heading", { name: "Synthetic unsupported codec" })).toBeVisible();
    await expect(
      fallbackViewer.getByText(/không giải mã được video video\/webm/),
    ).toBeVisible();
    await expect(
      fallbackViewer.getByRole("link", { name: "Tải file gốc" }),
    ).toBeVisible();

    await db.query(`BEGIN;
      INSERT INTO account_platform.pairing_invitations(id,creator_id,token_hash) VALUES ('${randomUUID()}','${owner}','${createHash("sha256").update(randomBytes(32)).digest("hex")}');
      UPDATE account_platform.pairing_invitations SET state='awaiting_confirmation',accepted_by='${partner}',accepted_at=clock_timestamp() WHERE creator_id='${owner}' AND accepted_by IS NULL;
      UPDATE account_platform.pairing_invitations SET state='consumed',confirmed_at=clock_timestamp(),ended_at=clock_timestamp() WHERE creator_id='${owner}' AND accepted_by='${partner}' AND state='awaiting_confirmation';
      INSERT INTO account_platform.couple_spaces(id,invitation_id) SELECT '${space}',id FROM account_platform.pairing_invitations WHERE creator_id='${owner}' AND accepted_by='${partner}' AND state='consumed' ORDER BY confirmed_at DESC LIMIT 1;
      INSERT INTO account_platform.couple_memberships(space_id,account_id,slot) VALUES ('${space}','${owner}',1),('${space}','${partner}',2);
      INSERT INTO account_platform.resource_grants(id,resource_id,granted_by,grantee_id,space_id,role) VALUES ('${randomUUID()}','${fallbackMediaId}','${owner}','${partner}','${space}','viewer');
      COMMIT;`);
    await context.addCookies([
      {
        name: "ourspace_session",
        value: `${partnerSession}:${partnerToken}`,
        url: "http://127.0.0.1:3103",
        httpOnly: true,
        sameSite: "Lax",
      },
    ]);
    await page.goto("/media");
    await page.getByRole("button", { name: "Video", exact: true }).click();
    await page.getByRole("button", { name: "Xem Synthetic unsupported codec" }).click();
    const noDownloadViewer = page.getByRole("dialog", { name: "Xem video" });
    await expect(
      noDownloadViewer.getByText(/không giải mã được video video\/webm/),
    ).toBeVisible();
    await expect(
      noDownloadViewer.getByRole("link", { name: "Tải file gốc" }),
    ).toHaveCount(0);
  } finally {
    const mediaIds = [mediaId, fallbackMediaId].filter(
      (id): id is string => Boolean(id),
    );
    if (mediaIds.length)
      await db.query(
        "UPDATE account_platform.resources SET deleted_at=clock_timestamp() WHERE id=ANY($1::uuid[]) AND deleted_at IS NULL",
        [mediaIds],
      );
    if (objectKeys.length)
      await request.delete("http://127.0.0.1:55435/object/media", {
        headers: {
          Authorization: `Bearer ${localStorageToken()}`,
          "Content-Type": "application/json",
        },
        data: { prefixes: objectKeys },
      });
    await db.query(
      "UPDATE account_platform.sessions SET revoked_at=clock_timestamp() WHERE id=ANY($1::uuid[])",
      [[session, partnerSession]],
    );
    await db.end();
  }
});

test("M02 Viewer falls back cleanly when MP4 has auxiliary track (415)", async ({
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
  const owner = randomUUID();
  const session = randomUUID();
  const token = randomBytes(32).toString("base64url");
  const ownerHash = createHash("sha256").update(token).digest("hex");
  const objectKey = randomUUID();
  let mediaId: string | null = null;
  try {
    const box = (type: string, payload: Buffer) => {
      const header = Buffer.alloc(8);
      header.writeUInt32BE(payload.length + 8);
      header.write(type, 4, "ascii");
      return Buffer.concat([header, payload]);
    };
    const track = (handler: string) =>
      box(
        "trak",
        box(
          "mdia",
          box(
            "hdlr",
            Buffer.concat([
              Buffer.alloc(8),
              Buffer.from(handler, "ascii"),
              Buffer.alloc(4),
            ]),
          ),
        ),
      );
    const mp4 = Buffer.concat([
      box(
        "ftyp",
        Buffer.concat([
          Buffer.from("mp42", "ascii"),
          Buffer.alloc(4),
          Buffer.from("mp42", "ascii"),
        ]),
      ),
      box("moov", Buffer.concat([track("vide"), track("tmcd")])),
      box("mdat", Buffer.from([0, 0, 0, 0])),
    ]);
    await db.query("INSERT INTO account_platform.accounts(id,state) VALUES ($1,'active')", [owner]);
    await db.query(
      "INSERT INTO account_platform.sessions(id,account_id,token_hash,expires_at) VALUES ($1,$2,$3,now()+interval '1 hour')",
      [session, owner, ownerHash],
    );
    mediaId = (
      await db.query(
        "SELECT app_internal.register_media($1,gen_random_uuid(),'Auxiliary track MP4','video/mp4','media',$2,$3,$4) AS id",
        [ownerHash, objectKey, mp4.byteLength, createHash("sha256").update(mp4).digest("hex")],
      )
    ).rows[0].id as string;
    const stored = await context.request.post(
      `http://127.0.0.1:55435/object/media/${objectKey}`,
      {
        headers: {
          Authorization: `Bearer ${localStorageToken()}`,
          "Content-Type": "application/octet-stream",
        },
        data: mp4,
      },
    );
    expect(stored.ok(), await stored.text()).toBe(true);
    await context.addCookies([
      {
        name: "ourspace_session",
        value: `${session}:${token}`,
        url: "http://127.0.0.1:3103",
        httpOnly: true,
        sameSite: "Lax",
      },
    ]);
    await page.goto("/media");
    await page.getByRole("button", { name: "Video", exact: true }).click();
    const videoResponsePromise = page.waitForResponse(
      (res) => res.url().includes(`/api/media/video/${mediaId}`),
    );
    await page.getByRole("button", { name: "Xem Auxiliary track MP4" }).click();
    const videoResponse = await videoResponsePromise;
    expect(videoResponse.status()).toBe(415);
    const viewer = page.getByRole("dialog", { name: "Xem video" });
    await expect(viewer.getByRole("heading", { name: "Auxiliary track MP4" })).toBeVisible();
    await expect(viewer.getByRole("alert")).toContainText("chưa hỗ trợ phát video này");
    await expect(viewer.getByRole("link", { name: "Tải file gốc" })).toBeVisible();
    await viewer.getByRole("button", { name: "Đóng video" }).click();
    await expect(page.getByRole("button", { name: "Xem Auxiliary track MP4" })).toBeVisible();
  } finally {
    if (mediaId)
      await db.query(
        "UPDATE account_platform.resources SET deleted_at=clock_timestamp() WHERE id=$1 AND deleted_at IS NULL",
        [mediaId],
      );
    await request.delete("http://127.0.0.1:55435/object/media", {
      headers: {
        Authorization: `Bearer ${localStorageToken()}`,
        "Content-Type": "application/json",
      },
      data: { prefixes: [objectKey] },
    });
    await db.query(
      "UPDATE account_platform.sessions SET revoked_at=clock_timestamp() WHERE id=$1",
      [session],
    );
    await db.end();
  }
});
