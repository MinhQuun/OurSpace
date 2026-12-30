import { MediaPreviewService } from "../src/modules/media-library/media/delivery/preview.server";
import { mediaUploadHandler } from "../src/server/media-library/uploads/media-upload-http.server";
import sharp from "sharp";
import { MediaUploadService } from "../src/modules/media-library/media/uploads/upload.server";
import { createHash, createHmac, randomBytes, randomUUID } from "node:crypto";
import { readFileSync } from "node:fs";
import { expect, test } from "vitest";
import { Pool } from "pg";
import { createServer, type Server } from "node:http";
import { once } from "node:events";
import { binaryDownloadHandler } from "../src/server/shared/binary-http.server";
import { SessionService } from "../src/modules/account-platform/auth/session.server";
import { AuthProvider } from "../src/modules/account-platform/auth/provider.server";
import { PairingService } from "../src/modules/account-platform/pairing/service.server";
import { createDatabase } from "../src/server/shared/database.server";
import { BinaryDownloadService } from "../src/server/shared/binary-download.server";
import { MediaOriginalDownloadService } from "../src/modules/media-library/media/delivery/original-download.server";
import { PermissionService } from "../src/modules/account-platform/permissions/service.server";
import {
  PrivateStorage,
  StorageObjectUnavailableError,
  StorageUnavailableError,
} from "../src/server/shared/private-storage.server";

const base = "http://127.0.0.1:55435";
function credential(role = "service_role") {
  const key = readFileSync(".local/storage-jwt-secret", "utf8").trim();
  const now = Math.floor(Date.now() / 1000);
  const data = [
    { alg: "HS256", typ: "JWT" },
    { role, iat: now, exp: now + 300 },
  ]
    .map((value) => Buffer.from(JSON.stringify(value)).toString("base64url"))
    .join(".");
  return (
    data + "." + createHmac("sha256", key).update(data).digest("base64url")
  );
}

test("private transport verifies real bytes and fails closed on integrity/access errors", async () => {
  const headers = {
    Authorization: `Bearer ${credential()}`,
    "Content-Type": "application/json",
  };
  const bucket = "adapter-" + randomUUID();
  const key = randomUUID();
  const bytes = randomBytes(8193);
  const location = {
    bucket,
    object_key: key,
    byte_size: bytes.length,
    sha256: createHash("sha256").update(bytes).digest("hex"),
  };
  const storage = new PrivateStorage(base, async () => credential(), 16384);
  expect(
    (
      await fetch(base + "/bucket", {
        method: "POST",
        headers,
        body: JSON.stringify({ id: bucket, name: bucket, public: false }),
      })
    ).status,
  ).toBe(200);
  try {
    expect(
      (
        await fetch(`${base}/object/${bucket}/${key}`, {
          method: "POST",
          headers: { ...headers, "Content-Type": "application/octet-stream" },
          body: bytes,
        })
      ).status,
    ).toBe(200);
    expect(await storage.read(location)).toEqual(bytes);
    for (const invalid of [
      { ...location, sha256: "0".repeat(64) },
      { ...location, byte_size: 8192 },
      { ...location, byte_size: 8194 },
      { ...location, object_key: randomUUID() },
    ])
      await expect(storage.read(invalid)).rejects.toThrow(
        StorageObjectUnavailableError,
      );
    for (const invalid of [
      { ...location, byte_size: 20000 },
      { ...location, object_key: "../other" },
      { ...location, bucket: "../other" },
    ])
      await expect(storage.read(invalid)).rejects.toThrow(
        StorageUnavailableError,
      );
    const unprivileged = new PrivateStorage(
      base,
      async () => credential("authenticated"),
      16384,
    );
    await expect(unprivileged.read(location)).rejects.toThrow(
      StorageObjectUnavailableError,
    );
    const controller = new AbortController();
    controller.abort();
    await expect(storage.read(location, controller.signal)).rejects.toThrow(
      StorageUnavailableError,
    );
  } finally {
    expect(
      (
        await fetch(base + "/bucket/" + bucket + "/empty", {
          method: "POST",
          headers,
          body: "{}",
        })
      ).status,
    ).toBe(200);
    expect(
      (await fetch(base + "/bucket/" + bucket, { method: "DELETE", headers }))
        .status,
    ).toBe(200);
  }
});

test("transport rejects unsafe configuration without exposing credentials", () => {
  for (const url of [
    "http://example.test",
    "https://user:secret@example.test",
    "https://example.test?key=secret",
    "https://example.test/other",
    "invalid",
  ]) {
    expect(() => new PrivateStorage(url, async () => "unused", 1024)).toThrow(
      "Storage operation unavailable",
    );
  }
});

test.each(["media", "media-exports"])("private %s bucket enforces access and cleanup", async (name) => {
  const headers = { Authorization: `Bearer ${credential()}` };
  const bucket = await fetch(`${base}/bucket/${name}`, { headers });
  expect(bucket.status).toBe(200);
  expect((await bucket.json()).public).toBe(false);
  const bytes = Buffer.from("synthetic private export artifact");
  const location = {
    bucket: name,
    object_key: randomUUID(),
    byte_size: bytes.byteLength,
    sha256: createHash("sha256").update(bytes).digest("hex"),
  };
  const storage = new PrivateStorage(base, async () => credential(), 1024);
  await storage.write(location, bytes);
  try {
    const actual = await storage.read(location);
    expect(actual).toEqual(bytes);
    expect(actual.byteLength).toBe(location.byte_size);
    expect(createHash("sha256").update(actual).digest("hex")).toBe(location.sha256);
    const denied = new PrivateStorage(base, async () => credential("authenticated"), 1024);
    await expect(denied.read(location)).rejects.toThrow(StorageObjectUnavailableError);
  } finally {
    await storage.remove(location);
  }
  await expect(storage.read(location)).rejects.toThrow(StorageObjectUnavailableError);
});

test("download service rechecks live source ACL around real Storage bytes", async () => {
  const owner = new Pool({
    host: "127.0.0.1",
    port: 55432,
    database: "ourspace",
    user: "ourspace_owner",
    password: readFileSync(".local/db-password", "utf8").trim(),
    max: 1,
  });
  const db = createDatabase(
    `postgresql://ourspace_runtime:${readFileSync(".local/runtime-db-password", "utf8").trim()}@127.0.0.1:55432/ourspace`,
  );
  const a = randomUUID(),
    b = randomUUID(),
    c = randomUUID(),
    resource = randomUUID(),
    binary = randomUUID();
  const invitation = randomUUID(),
    space = randomUUID(),
    grant = randomUUID();
  const tokens = [
    randomBytes(32).toString("base64url"),
    randomBytes(32).toString("base64url"),
    randomBytes(32).toString("base64url"),
  ];
  const bucket = "acl-" + randomUUID(),
    key = randomUUID(),
    bytes = randomBytes(1001);
  const headers = {
    Authorization: `Bearer ${credential()}`,
    "Content-Type": "application/json",
  };
  let bucketCreated = false;
  let http: Server | undefined;
  let mediaId: string | undefined;
  let mediaKey: string | undefined;
  const mediaBytes = randomBytes(733);
  try {
    await owner.query(
      "INSERT INTO account_platform.accounts(id,state) VALUES ($1,'active'),($2,'active'),($3,'active')",
      [a, b, c],
    );
    for (let i = 0; i < 3; i++)
      await owner.query(
        "INSERT INTO account_platform.sessions(id,account_id,token_hash,expires_at) VALUES ($1,$2,$3,now()+interval '1 hour')",
        [
          randomUUID(),
          [a, b, c][i],
          createHash("sha256").update(tokens[i]).digest("hex"),
        ],
      );
    await owner.query("BEGIN");
    await owner.query(
      "INSERT INTO account_platform.pairing_invitations(id,creator_id,token_hash) VALUES ($1,$2,$3)",
      [invitation, a, createHash("sha256").update(randomUUID()).digest("hex")],
    );
    await owner.query(
      "UPDATE account_platform.pairing_invitations SET state='awaiting_confirmation',accepted_by=$2,accepted_at=clock_timestamp() WHERE id=$1",
      [invitation, b],
    );
    await owner.query(
      "UPDATE account_platform.pairing_invitations SET state='consumed',confirmed_at=clock_timestamp(),ended_at=clock_timestamp() WHERE id=$1",
      [invitation],
    );
    await owner.query(
      "INSERT INTO account_platform.couple_spaces(id,invitation_id) VALUES ($1,$2)",
      [space, invitation],
    );
    await owner.query(
      "INSERT INTO account_platform.couple_memberships(space_id,account_id,slot) VALUES ($1,$2,1),($1,$3,2)",
      [space, a, b],
    );
    await owner.query("COMMIT");
    await owner.query(
      "INSERT INTO account_platform.resources(id,module,kind,owner_id) VALUES ($1,'M02','storage_poc',$2)",
      [resource, a],
    );
    await owner.query(
      "INSERT INTO app_internal.binary_objects(id,resource_id,purpose,bucket,object_key,byte_size,sha256) VALUES ($1,$2,'original',$3,$4,$5,$6)",
      [
        binary,
        resource,
        bucket,
        key,
        bytes.length,
        createHash("sha256").update(bytes).digest("hex"),
      ],
    );
    mediaKey = randomUUID();
    mediaId = (
      await owner.query<{ id: string }>(
        "SELECT app_internal.register_media($1,$2,'Download fixture.png','image/png',$3,$4,$5,$6) AS id",
        [
          createHash("sha256").update(tokens[0]).digest("hex"),
          randomUUID(),
          bucket,
          mediaKey,
          mediaBytes.length,
          createHash("sha256").update(mediaBytes).digest("hex"),
        ],
      )
    ).rows[0].id;
    await owner.query(
      "UPDATE media_library.media SET original_name='Download fixture.png' WHERE id=$1",
      [mediaId],
    );
    expect(
      (
        await fetch(base + "/bucket", {
          method: "POST",
          headers,
          body: JSON.stringify({ id: bucket, name: bucket, public: false }),
        })
      ).status,
    ).toBe(200);
    bucketCreated = true;
    expect(
      (
        await fetch(`${base}/object/${bucket}/${mediaKey}`, {
          method: "POST",
          headers: { ...headers, "Content-Type": "application/octet-stream" },
          body: mediaBytes,
        })
      ).status,
    ).toBe(200);
    expect(
      (
        await fetch(`${base}/object/${bucket}/${key}`, {
          method: "POST",
          headers: { ...headers, "Content-Type": "application/octet-stream" },
          body: bytes,
        })
      ).status,
    ).toBe(200);
    let reads = 0;
    const storage = new PrivateStorage(
      base,
      async () => {
        reads++;
        return credential();
      },
      4096,
    );
    // Explicit POC domain adapter, not a production canDownload implementation.
    const domain = async (_session: string, id: string, purpose: string) =>
      id === resource && purpose === "original";
    const service = new BinaryDownloadService(db, storage, domain);
    const mediaDownloads = new MediaOriginalDownloadService(db, storage);
    expect(await mediaDownloads.read(tokens[0], mediaId!)).toEqual({
      bytes: mediaBytes,
      filename: "Download fixture.png",
    });
    expect(await mediaDownloads.read(tokens[1], mediaId!)).toBeNull();
    expect(await mediaDownloads.read(tokens[2], mediaId!)).toBeNull();
    expect(
      (
        await db.query<{ allowed: boolean }>(
          "SELECT app_internal.media_can_download_original($1,$2) AS allowed",
          [createHash("sha256").update(tokens[1]).digest("hex"), mediaId],
        )
      ).rows[0].allowed,
    ).toBe(false);
    expect(await service.read(tokens[0], binary)).toEqual(bytes);
    expect(await service.read(tokens[1], binary)).toBeNull();
    expect(await service.read(tokens[1], randomUUID())).toBeNull();
    expect(await service.read("invalid", binary)).toBeNull();
    expect(reads).toBe(2);
    const denied = new BinaryDownloadService(db, storage, async () => false);
    expect(await denied.read(tokens[0], binary)).toBeNull();
    expect(reads).toBe(2);
    const handler = binaryDownloadHandler({
      origin: "http://127.0.0.1",
      sessions: new SessionService(
        db,
        new AuthProvider("http://127.0.0.1:55433"),
      ),
      budgets: new PairingService(db),
      downloads: service,
    });
    http = createServer(async (incoming, outgoing) => {
      try {
        const url = new URL(incoming.url!, "http://127.0.0.1");
        const requestHeaders = new Headers();
        for (const [key, value] of Object.entries(incoming.headers))
          if (value !== undefined)
            requestHeaders.set(
              key,
              Array.isArray(value) ? value.join(",") : value,
            );
        const result = await handler(
          new Request(url, {
            method: incoming.method,
            headers: requestHeaders,
          }),
          url.pathname.slice(1),
        );
        outgoing.writeHead(
          result.status,
          Object.fromEntries(result.headers.entries()),
        );
        outgoing.end(Buffer.from(await result.arrayBuffer()));
      } catch {
        outgoing.writeHead(500);
        outgoing.end();
      }
    });
    http.listen(0, "127.0.0.1");
    await once(http, "listening");
    const address = http.address();
    if (!address || typeof address === "string")
      throw new Error("Missing local server");
    const endpoint = `http://127.0.0.1:${address.port}/`;
    const cookie = (i: number) =>
      `ourspace_session=${randomUUID()}:${tokens[i]}`;
    const get = (
      id: string = binary,
      extra: Record<string, string> = {},
      account = 0,
    ) =>
      fetch(endpoint + id, { headers: { Cookie: cookie(account), ...extra } });
    expect((await fetch(endpoint + binary)).status).toBe(401);
    expect((await get(binary, { "Sec-Fetch-Site": "cross-site" })).status).toBe(
      403,
    );
    expect(
      (await get(binary, { Origin: "https://untrusted.test" })).status,
    ).toBe(403);
    expect((await get(binary + "?bucket=forged")).status).toBe(400);
    expect((await get(binary, { Range: "bytes=0-1" })).status).toBe(416);
    const privateResult = await get(binary, {}, 1),
      unknown = await get(randomUUID(), {}, 1);
    expect(privateResult.status).toBe(404);
    expect(unknown.status).toBe(404);
    expect(await privateResult.text()).toBe(await unknown.text());
    const download = await get(binary, { "If-None-Match": "*" });
    expect(download.status).toBe(200);
    expect(Buffer.from(await download.arrayBuffer())).toEqual(bytes);
    expect(download.headers.get("cache-control")).toContain("no-store");
    expect(download.headers.get("content-disposition")).toBe(
      'attachment; filename="download.bin"',
    );
    expect(download.headers.get("content-type")).toBe(
      "application/octet-stream",
    );
    for (const name of [
      "etag",
      "location",
      "authorization",
      "access-control-allow-origin",
    ])
      expect(download.headers.get(name)).toBeNull();
    await owner.query(
      "INSERT INTO account_platform.resource_grants(id,resource_id,granted_by,grantee_id,space_id,role) VALUES ($1,$2,$3,$4,$5,'viewer')",
      [grant, resource, a, b, space],
    );
    await owner.query(
      "INSERT INTO account_platform.resource_grants(id,resource_id,granted_by,grantee_id,space_id,role) VALUES ($1,$2,$3,$4,$5,'viewer')",
      [randomUUID(), mediaId, a, b, space],
    );
    expect(await mediaDownloads.read(tokens[1], mediaId!)).toBeNull();
    expect(await service.read(tokens[1], binary)).toEqual(bytes);
    expect((await get(binary, {}, 1)).status).toBe(200);
    // Revocation commits after the first ACL resolution, before the real fetch.
    const revoking = new PrivateStorage(
      base,
      async () => {
        await new PermissionService(db).revoke(tokens[0], {
          commandId: randomUUID(),
          resourceId: resource,
          grantId: grant,
          version: 1,
          confirmed: true,
        });
        return credential();
      },
      4096,
    );
    expect(
      await new BinaryDownloadService(db, revoking, domain).read(
        tokens[1],
        binary,
      ),
    ).toBeNull();
    expect(await service.read(tokens[1], binary)).toBeNull();
    expect((await get(binary, {}, 1)).status).toBe(404);
    expect(await service.read(tokens[0], binary)).toEqual(bytes);
    await owner.query(
      "UPDATE app_internal.pairing_request_budgets SET requests=10000,window_started_at=clock_timestamp() WHERE account_id=$1 AND action='binary_download'",
      [a],
    );
    const limited = await get();
    expect(limited.status).toBe(429);
    expect(Number(limited.headers.get("retry-after"))).toBeGreaterThan(0);
    const revokeDuringStorage = new PrivateStorage(
      base,
      async () => {
        await owner.query(
          "UPDATE account_platform.sessions SET revoked_at=clock_timestamp() WHERE account_id=$1 AND revoked_at IS NULL",
          [a],
        );
        return credential();
      },
      4096,
    );
    expect(
      await new MediaOriginalDownloadService(db, revokeDuringStorage).read(
        tokens[0],
        mediaId!,
      ),
    ).toBeNull();
    const endingSession = new PrivateStorage(
      base,
      async () => {
        await owner.query(
          "UPDATE account_platform.sessions SET revoked_at=clock_timestamp() WHERE account_id=$1 AND revoked_at IS NULL",
          [a],
        );
        return credential();
      },
      4096,
    );
    expect(
      await new BinaryDownloadService(db, endingSession, domain).read(
        tokens[0],
        binary,
      ),
    ).toBeNull();
    expect(await service.read(tokens[0], binary)).toBeNull();
    expect((await get()).status).toBe(401);
    await expect(
      db.query("SELECT * FROM app_internal.binary_objects"),
    ).rejects.toMatchObject({ reason: "denied" });
  } finally {
    if (http) {
      http.closeAllConnections();
      await new Promise<void>((resolve, reject) =>
        http!.close((error) => (error ? reject(error) : resolve())),
      );
    }
    await owner.query("ROLLBACK");
    await owner.query(
      "UPDATE account_platform.sessions SET revoked_at=clock_timestamp() WHERE account_id=ANY($1::uuid[]) AND revoked_at IS NULL",
      [[a, b, c]],
    );
    if (bucketCreated) {
      expect(
        (
          await fetch(base + "/bucket/" + bucket + "/empty", {
            method: "POST",
            headers,
            body: "{}",
          })
        ).status,
      ).toBe(200);
      expect(
        (await fetch(base + "/bucket/" + bucket, { method: "DELETE", headers }))
          .status,
      ).toBe(200);
    }
    await db.close();
    await owner.end();
  }
});

test("immutable upload verifies real storage, retries and rejects replacement", async () => {
  const headers = {
    Authorization: `Bearer ${credential()}`,
    "Content-Type": "application/json",
  };
  const bucket = "upload-" + randomUUID();
  const bytes = randomBytes(1025);
  const location = {
    bucket,
    object_key: randomUUID(),
    byte_size: bytes.length,
    sha256: createHash("sha256").update(bytes).digest("hex"),
  };
  const storage = new PrivateStorage(base, async () => credential(), 2048);
  expect(
    (
      await fetch(base + "/bucket", {
        method: "POST",
        headers,
        body: JSON.stringify({ id: bucket, name: bucket, public: false }),
      })
    ).status,
  ).toBe(200);
  try {
    await Promise.all([
      storage.write(location, bytes),
      storage.write(location, bytes),
    ]);
    await storage.write(location, bytes);
    expect(await storage.read(location)).toEqual(bytes);
    const streamedBytes = Buffer.alloc(1700, 0x37);
    const streamedAddress = {
      bucket,
      object_key: randomUUID(),
      byte_size: streamedBytes.byteLength,
    };
    const streamedLocation = await storage.writeStream(
      streamedAddress,
      new ReadableStream<Uint8Array>({
        start(controller) { controller.enqueue(streamedBytes); controller.close(); },
      }),
    );
    expect(await storage.read(streamedLocation)).toEqual(streamedBytes);
    const replacement = randomBytes(bytes.length);
    await expect(
      storage.write(
        {
          ...location,
          sha256: createHash("sha256").update(replacement).digest("hex"),
        },
        replacement,
      ),
    ).rejects.toThrow(StorageUnavailableError);
    expect(await storage.read(location)).toEqual(bytes);
    for (const invalid of [
      { ...location, object_key: "../escape" },
      { ...location, bucket: "../escape" },
      { ...location, byte_size: 4096 },
      { ...location, byte_size: bytes.length - 1 },
      { ...location, sha256: "0".repeat(64) },
    ])
      await expect(storage.write(invalid, bytes)).rejects.toThrow(
        StorageUnavailableError,
      );
    const unprivileged = new PrivateStorage(
      base,
      async () => credential("authenticated"),
      2048,
    );
    await expect(
      unprivileged.write({ ...location, object_key: randomUUID() }, bytes),
    ).rejects.toThrow(StorageUnavailableError);
    const aborted = new AbortController();
    aborted.abort();
    await expect(
      storage.write(location, bytes, aborted.signal),
    ).rejects.toThrow(StorageUnavailableError);
    // Hash validation must happen before obtaining backend credentials.
    let calls = 0;
    const guarded = new PrivateStorage(
      base,
      async () => {
        calls++;
        return credential();
      },
      2048,
    );
    await expect(guarded.write(location, replacement)).rejects.toThrow(
      StorageUnavailableError,
    );
    expect(calls).toBe(0);
    const original = Buffer.from(bytes);
    const snapshot = new PrivateStorage(
      base,
      async () => {
        bytes.fill(0);
        return credential();
      },
      2048,
    );
    const snapshotLocation = { ...location, object_key: randomUUID() };
    await snapshot.write(snapshotLocation, bytes);
    expect(await storage.read(snapshotLocation)).toEqual(original);
    expect(
      (await fetch(`${base}/object/public/${bucket}/${location.object_key}`))
        .status,
    ).not.toBe(200);
  } finally {
    expect(
      (
        await fetch(base + "/bucket/" + bucket + "/empty", {
          method: "POST",
          headers,
          body: "{}",
        })
      ).status,
    ).toBe(200);
    expect(
      (await fetch(base + "/bucket/" + bucket, { method: "DELETE", headers }))
        .status,
    ).toBe(200);
  }
});

test("upload service persists real private bytes and rechecks ownership after I/O", async () => {
  const owner = new Pool({
    host: "127.0.0.1",
    port: 55432,
    database: "ourspace",
    user: "ourspace_owner",
    password: readFileSync(".local/db-password", "utf8").trim(),
    max: 1,
  });
  const db = createDatabase(
    `postgresql://ourspace_runtime:${readFileSync(".local/runtime-db-password", "utf8").trim()}@127.0.0.1:55432/ourspace`,
  );
  const users = [randomUUID(), randomUUID()],
    tokens = users.map(() => randomBytes(32).toString("base64url"));
  const headers = {
    Authorization: `Bearer ${credential()}`,
    "Content-Type": "application/json",
  };
  const limits = { maxBytes: 100000, maxPixels: 10000, timeoutSeconds: 5 };
  const storage = new PrivateStorage(
    base,
    async () => credential(),
    limits.maxBytes,
  );
  const service = new MediaUploadService(db, storage, limits);
  const uploads: string[] = [];
  try {
    await fetch(base + "/bucket", {
      method: "POST",
      headers,
      body: JSON.stringify({ id: "media", name: "media", public: false }),
    });
    const bucket = await fetch(base + "/bucket/media", { headers });
    expect(bucket.status).toBe(200);
    expect((await bucket.json()).public).toBe(false);
    for (let i = 0; i < 2; i++) {
      await owner.query(
        "INSERT INTO account_platform.accounts(id,state) VALUES ($1,'active')",
        [users[i]],
      );
      await owner.query(
        "INSERT INTO account_platform.sessions(id,account_id,token_hash,expires_at) VALUES ($1,$2,$3,now()+interval '1 hour')",
        [
          randomUUID(),
          users[i],
          createHash("sha256").update(tokens[i]).digest("hex"),
        ],
      );
    }
    const bytes = await sharp({
      create: { width: 8, height: 8, channels: 3, background: "red" },
    })
      .withMetadata()
      .png()
      .toBuffer();
    const intent = {
      commandId: randomUUID(),
      title: "Synthetic upload",
      originalName: "synthetic-original.png",
      mimeType: "image/png",
      byteSize: bytes.length,
      sha256: createHash("sha256").update(bytes).digest("hex"),
    };
    const handler = mediaUploadHandler({
      origin: "http://127.0.0.1:3102",
      maxBytes: limits.maxBytes,
      uploads: service,
      sessions: new SessionService(
        db,
        new AuthProvider("http://127.0.0.1:55433"),
      ),
      budgets: new PairingService(db),
    });
    const call = (
      method: string,
      path = "",
      body?: BodyInit,
      i = 0,
      extra: Record<string, string> = {},
    ) =>
      handler(
        new Request("http://127.0.0.1:3102/api/media/upload" + path, {
          method,
          headers: {
            Cookie: `ourspace_session=${users[i]}:${tokens[i]}`,
            Origin: "http://127.0.0.1:3102",
            "Content-Type":
              method === "POST"
                ? "application/json"
                : "application/octet-stream",
            ...extra,
          },
          body,
        }),
      );
    expect(
      (
        await call("POST", "", JSON.stringify(intent), 0, {
          Origin: "https://foreign.invalid",
        })
      ).status,
    ).toBe(403);
    expect(
      (await call("POST", "", JSON.stringify(intent), 0, { Cookie: "" }))
        .status,
    ).toBe(401);
    expect(
      (
        await call(
          "POST",
          "",
          JSON.stringify({ ...intent, objectKey: randomUUID() }),
        )
      ).status,
    ).toBe(400);
    expect((await call("POST", "", "{")).status).toBe(400);
    expect((await call("POST", "", "x".repeat(5000))).status).toBe(413);
    const begun = await call("POST", "", JSON.stringify(intent));
    expect(begun.status).toBe(200);
    const started = await begun.json();
    uploads.push(started.uploadId);
    const path = "?uploadId=" + started.uploadId;
    expect((await call("GET", path, undefined, 1)).status).toBe(403);
    expect(
      (await call("GET", path + "&uploadId=" + started.uploadId)).status,
    ).toBe(400);
    expect((await call("PUT", path, bytes, 1)).status).toBe(403);
    expect(
      (await call("PUT", path, Buffer.alloc(limits.maxBytes + 1))).status,
    ).toBe(413);
    const posted = await call("PUT", path, bytes);
    expect(posted.status).toBe(200);
    expect(posted.headers.get("cache-control")).toBe("no-store");
    expect(await (await call("PUT", path, bytes)).json()).toEqual(
      await posted.json(),
    );
    expect(await (await call("GET", path)).json()).toMatchObject({
      state: "completed",
    });
    await owner.query(
      "UPDATE app_internal.pairing_request_budgets SET requests=10000,window_started_at=clock_timestamp() WHERE account_id=$1 AND action='media_upload_bytes'",
      [users[0]],
    );
    const limited = await call("PUT", path, bytes);
    expect(limited.status).toBe(429);
    expect(Number(limited.headers.get("retry-after"))).toBeGreaterThan(0);
    expect((await call("GET", path)).status).toBe(200);

    expect(await service.begin(tokens[0], intent)).toEqual(started);
    expect(await service.status(tokens[0], started.uploadId)).toMatchObject({
      state: "completed",
    });
    await expect(
      service.upload(tokens[1], started.uploadId, bytes),
    ).rejects.toThrow();
    await expect(service.status(tokens[1], started.uploadId)).rejects.toThrow();
    await expect(
      service.upload(tokens[0], started.uploadId, Buffer.from("corrupt")),
    ).rejects.toThrow();
    expect(await service.status(tokens[0], started.uploadId)).toMatchObject({
      state: "completed",
    });
    const results = await Promise.all([
      service.upload(tokens[0], started.uploadId, bytes),
      service.upload(tokens[0], started.uploadId, bytes),
    ]);
    expect(results[0]).toEqual(results[1]);
    expect(await service.upload(tokens[0], started.uploadId, bytes)).toEqual(
      results[0],
    );
    expect(await service.status(tokens[0], started.uploadId)).toMatchObject({
      state: "completed",
      mediaId: results[0].mediaId,
    });
    const binary = (
      await owner.query(
        "SELECT bucket,object_key,byte_size::integer,sha256 FROM app_internal.binary_objects WHERE resource_id=$1",
        [results[0].mediaId],
      )
    ).rows[0];
    expect(await storage.read(binary)).toEqual(bytes);
    expect(
      (
        await owner.query(
          "SELECT count(*)::integer n FROM media_library.media WHERE uploaded_by=$1",
          [users[0]],
        )
      ).rows[0].n,
    ).toBe(1);
    const previewService = new MediaPreviewService(db, storage, limits, 4);
    expect((await sharp(bytes).metadata()).exif).toBeTruthy();
    const preview = await previewService.read(tokens[0], results[0].mediaId);
    expect(preview).toBeTruthy();
    const previewMetadata = await sharp(preview!).metadata();
    expect(previewMetadata.format).toBe("webp");
    expect(previewMetadata.width).toBe(4);
    expect(previewMetadata.height).toBe(4);
    expect(previewMetadata.exif).toBeUndefined();
    expect(previewMetadata.icc).toBeUndefined();
    expect(previewMetadata.xmp).toBeUndefined();
    expect(await previewService.read(tokens[1], results[0].mediaId)).toBeNull();
    const previewToken = randomBytes(32).toString("base64url"),
      previewHash = createHash("sha256").update(previewToken).digest("hex");
    await owner.query(
      "INSERT INTO account_platform.sessions(id,account_id,token_hash,expires_at) VALUES ($1,$2,$3,now()+interval '1 hour')",
      [randomUUID(), users[0], previewHash],
    );
    const revokingPreviewStorage = new PrivateStorage(
      base,
      async () => {
        await owner.query(
          "UPDATE account_platform.sessions SET revoked_at=clock_timestamp() WHERE token_hash=$1",
          [previewHash],
        );
        return credential();
      },
      limits.maxBytes,
    );
    expect(
      await new MediaPreviewService(db, revokingPreviewStorage, limits, 4).read(
        previewToken,
        results[0].mediaId,
      ),
    ).toBeNull();
    const second = await service.begin(tokens[0], {
      ...intent,
      commandId: randomUUID(),
    });
    uploads.push(second.uploadId);
    await service.resolve(tokens[0], second.uploadId, {
      mode: "separate",
      confirmed: true,
    });
    const revokingStorage = new PrivateStorage(
      base,
      async () => {
        await owner.query(
          "UPDATE account_platform.sessions SET revoked_at=clock_timestamp() WHERE account_id=$1 AND revoked_at IS NULL",
          [users[0]],
        );
        return credential();
      },
      limits.maxBytes,
    );
    await expect(
      new MediaUploadService(db, revokingStorage, limits).upload(
        tokens[0],
        second.uploadId,
        bytes,
      ),
    ).rejects.toThrow();
    expect(
      (
        await owner.query("SELECT media_id FROM media_library.upload_items WHERE id=$1", [
          second.uploadId,
        ])
      ).rows[0].media_id,
    ).toBeNull();
    expect(
      (
        await owner.query(
          "SELECT count(*)::integer n FROM media_library.media WHERE uploaded_by=$1",
          [users[0]],
        )
      ).rows[0].n,
    ).toBe(1);
    await expect(
      db.query("SELECT * FROM media_library.upload_items"),
    ).rejects.toMatchObject({ reason: "denied" });
  } finally {
    const keys = (
      await owner.query(
        "SELECT object_key FROM media_library.upload_items WHERE id=ANY($1::uuid[])",
        [uploads],
      )
    ).rows.map((row) => row.object_key);
    if (keys.length)
      expect(
        (
          await fetch(base + "/object/media", {
            method: "DELETE",
            headers,
            body: JSON.stringify({ prefixes: keys }),
          })
        ).status,
      ).toBe(200);
    await owner.query(
      "UPDATE account_platform.sessions SET revoked_at=clock_timestamp() WHERE account_id=ANY($1::uuid[]) AND revoked_at IS NULL",
      [users],
    );
    await db.close();
    await owner.end();
  }
});
