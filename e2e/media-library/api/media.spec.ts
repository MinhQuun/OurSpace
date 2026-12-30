import { test, expect } from "@playwright/test";
import { createHash, randomBytes, randomUUID } from "node:crypto";
import { readFileSync } from "node:fs";
import { Pool } from "pg";
import sharp from "sharp";
import { localStorageToken } from "../../support/local-storage";

function mp4Box(type: string, payload: Buffer) {
  const header = Buffer.alloc(8);
  header.writeUInt32BE(payload.length + 8);
  header.write(type, 4, "ascii");
  return Buffer.concat([header, payload]);
}
function syntheticVideo(brand: string) {
  const ftyp = mp4Box("ftyp", Buffer.concat([
    Buffer.from(brand, "ascii"), Buffer.alloc(4), Buffer.from(brand, "ascii"),
  ]));
  const hdlr = mp4Box("hdlr", Buffer.concat([
    Buffer.alloc(8), Buffer.from("vide"), Buffer.alloc(4),
  ]));
  return Buffer.concat([
    ftyp,
    mp4Box("moov", mp4Box("trak", mp4Box("mdia", hdlr))),
    mp4Box("udta", mp4Box("©xyz", Buffer.from("synthetic GPS"))),
    mp4Box("mdat", Buffer.from([1, 2, 3, 4])),
  ]);
}

test("video upload HTTP validates MP4 and QuickTime before private storage", async ({ request }) => {
  test.setTimeout(120000);
  const db = new Pool({ host: "127.0.0.1", port: 55432, database: process.env.OURSPACE_E2E_DATABASE ?? "ourspace", user: "ourspace_owner", password: readFileSync(".local/db-password", "utf8").trim(), max: 1 });
  const users = [randomUUID(), randomUUID()], sessions = users.map(() => randomUUID()), tokens = users.map(() => randomBytes(32).toString("base64url"));
  const headers = (index = 0) => ({ Origin: "http://127.0.0.1:3103", Cookie: `ourspace_session=${sessions[index]}:${tokens[index]}` });
  const storageHeaders = { Authorization: `Bearer ${localStorageToken()}`, "Content-Type": "application/octet-stream" };
  const uploads: string[] = [];
  const storageKeys: string[] = [];
  const endpoint = "/api/media/upload";
  try {
    await request.post("http://127.0.0.1:55435/bucket", { headers: { ...storageHeaders, "Content-Type": "application/json" }, data: { id: "media", name: "media", public: false } });
    for (let index = 0; index < users.length; index++) {
      await db.query("INSERT INTO account_platform.accounts(id,state) VALUES ($1,'active')", [users[index]]);
      await db.query("INSERT INTO account_platform.sessions(id,account_id,token_hash,expires_at) VALUES ($1,$2,$3,now()+interval '1 hour')", [sessions[index], users[index], createHash("sha256").update(tokens[index]).digest("hex")]);
    }
    for (const sample of [
      { mimeType: "video/mp4", originalName: "clip.mp4", brand: "mp42" },
      { mimeType: "video/quicktime", originalName: "clip.mov", brand: "qt  " },
    ]) {
      const bytes = syntheticVideo(sample.brand);
      const intent = { commandId: randomUUID(), title: "Private synthetic video", originalName: sample.originalName, mimeType: sample.mimeType, byteSize: bytes.length, sha256: createHash("sha256").update(bytes).digest("hex") };
      expect((await request.post(endpoint, { headers: headers(), data: { ...intent, originalName: sample.originalName.replace(/\.[^.]+$/, ".jpg") } })).status()).toBe(400);
      const started = await request.post(endpoint, { headers: headers(), data: intent });
      expect(started.status()).toBe(200);
      const { uploadId } = await started.json();
      uploads.push(uploadId);
      const path = `${endpoint}?uploadId=${uploadId}`;
      expect((await request.put(path, { headers: { ...headers(), "Content-Type": "application/octet-stream" }, data: Buffer.from("not a video") })).status()).toBe(400);
      expect((await request.put(path, { headers: { ...headers(1), "Content-Type": "application/octet-stream" }, data: bytes })).status()).toBe(403);
      const stored = await request.put(path, { headers: { ...headers(), "Content-Type": "application/octet-stream" }, data: bytes });
      expect(stored.status()).toBe(200);
      const mediaId = (await stored.json()).mediaId;
      const retry = await request.put(path, { headers: { ...headers(), "Content-Type": "application/octet-stream" }, data: bytes });
      expect(retry.status()).toBe(200);
      expect(await retry.json()).toEqual({ mediaId });
      expect((await request.get(`/api/media/detail/${mediaId}`, { headers: headers() })).status()).toBe(200);
      expect((await request.get(`/api/media/detail/${mediaId}`, { headers: headers(1) })).status()).toBe(404);
      const binary = (await db.query("SELECT object_key,byte_size,sha256 FROM app_internal.binary_objects WHERE resource_id=$1 AND purpose='original'", [mediaId])).rows[0];
      storageKeys.push(binary.object_key);
      expect(Number(binary.byte_size)).toBe(bytes.length);
      expect(binary.sha256).toBe(intent.sha256);
      const object = await request.get(`http://127.0.0.1:55435/object/media/${binary.object_key}`, { headers: storageHeaders });
      expect(object.status()).toBe(200);
      expect(await object.body()).toEqual(bytes);
      expect((await db.query("SELECT mime_type,original_name FROM media_library.media WHERE id=$1", [mediaId])).rows[0]).toEqual({ mime_type: sample.mimeType, original_name: sample.originalName });

      if (sample.mimeType === "video/mp4") {
        const playback = await request.get(`/api/media/video/${mediaId}`, { headers: headers() });
        expect(playback.status()).toBe(200);
        expect((await playback.body()).includes("synthetic GPS")).toBe(false);
        expect(bytes.includes("synthetic GPS")).toBe(true);
      }
      const duplicateIntent = { ...intent, commandId: randomUUID(), originalName: `copy-${sample.originalName}` };
      const duplicateStart = await request.post(endpoint, { headers: headers(), data: duplicateIntent });
      expect(duplicateStart.status()).toBe(200);
      const duplicateId = (await duplicateStart.json()).uploadId;
      uploads.push(duplicateId);
      const duplicatePath = `${endpoint}?uploadId=${duplicateId}`;
      const duplicateList = await request.get(`${duplicatePath}&duplicates=true`, { headers: headers() });
      expect((await duplicateList.json()).items).toContainEqual({ mediaId, title: intent.title, mimeType: sample.mimeType });
      expect((await request.put(duplicatePath, { headers: { ...headers(), "Content-Type": "application/octet-stream" }, data: bytes })).status()).toBe(409);
      expect((await request.patch(duplicatePath, { headers: headers(), data: { mode: "separate", confirmed: true } })).status()).toBe(200);
      const separate = await request.put(duplicatePath, { headers: { ...headers(), "Content-Type": "application/octet-stream" }, data: bytes });
      expect(separate.status()).toBe(200);
      const separateMediaId = (await separate.json()).mediaId;
      expect(separateMediaId).not.toBe(mediaId);
      storageKeys.push((await db.query("SELECT object_key FROM app_internal.binary_objects WHERE resource_id=$1 AND purpose='original'", [separateMediaId])).rows[0].object_key);
    }
  } finally {
    if (storageKeys.length) await request.delete("http://127.0.0.1:55435/object/media", { headers: { ...storageHeaders, "Content-Type": "application/json" }, data: { prefixes: storageKeys } });
    await db.query("UPDATE account_platform.sessions SET revoked_at=clock_timestamp() WHERE account_id=ANY($1::uuid[]) AND revoked_at IS NULL", [users]);
    await db.end();
  }
});

test("HEIC upload HTTP preserves the private original and serves decoded previews and variants", async ({ request }) => {
  test.setTimeout(120000);
  const db = new Pool({ host: "127.0.0.1", port: 55432, database: process.env.OURSPACE_E2E_DATABASE ?? "ourspace", user: "ourspace_owner", password: readFileSync(".local/db-password", "utf8").trim(), max: 1 });
  const users = [randomUUID(), randomUUID()], sessions = users.map(() => randomUUID()), tokens = users.map(() => randomBytes(32).toString("base64url"));
  const headers = (index = 0) => ({ Origin: "http://127.0.0.1:3103", Cookie: `ourspace_session=${sessions[index]}:${tokens[index]}` });
  const storageHeaders = { Authorization: `Bearer ${localStorageToken()}`, "Content-Type": "application/octet-stream" };
  const storageKeys: string[] = [];
  try {
    await request.post("http://127.0.0.1:55435/bucket", { headers: { ...storageHeaders, "Content-Type": "application/json" }, data: { id: "media", name: "media", public: false } });
    for (let index = 0; index < users.length; index++) {
      await db.query("INSERT INTO account_platform.accounts(id,state) VALUES ($1,'active')", [users[index]]);
      await db.query("INSERT INTO account_platform.sessions(id,account_id,token_hash,expires_at) VALUES ($1,$2,$3,now()+interval '1 hour')", [sessions[index], users[index], createHash("sha256").update(tokens[index]).digest("hex")]);
    }
    const bytes = readFileSync("e2e/media-library/fixtures/heic-cc0-chart.heic");
    const intent = { commandId: randomUUID(), title: "CC0 chart", originalName: "chart.heic", mimeType: "image/heic", byteSize: bytes.length, sha256: createHash("sha256").update(bytes).digest("hex") };
    expect((await request.post("/api/media/upload", { headers: headers(), data: { ...intent, originalName: "chart.jpg" } })).status()).toBe(400);
    const unaffiliated = await request.post("/api/media/upload", { headers: headers(1), data: intent });
    expect(unaffiliated.status(), await unaffiliated.text()).toBe(200);
    const started = await request.post("/api/media/upload", { headers: headers(), data: intent });
    expect(started.status()).toBe(200);
    const { uploadId } = await started.json();
    const uploadPath = `/api/media/upload?uploadId=${uploadId}`;
    expect((await request.put(uploadPath, { headers: { ...headers(), "Content-Type": "application/octet-stream" }, data: bytes.subarray(0, 100_000) })).status()).toBe(400);
    const uploaded = await request.put(uploadPath, { headers: { ...headers(), "Content-Type": "application/octet-stream" }, data: bytes });
    expect(uploaded.status()).toBe(200);
    const { mediaId } = await uploaded.json();
    expect((await db.query("SELECT mime_type,original_name FROM media_library.media WHERE id=$1", [mediaId])).rows[0]).toEqual({ mime_type: "image/heic", original_name: "chart.heic" });
    const original = (await db.query("SELECT object_key,byte_size,sha256 FROM app_internal.binary_objects WHERE resource_id=$1 AND purpose='original'", [mediaId])).rows[0];
    storageKeys.push(original.object_key);
    expect(Number(original.byte_size)).toBe(bytes.length);
    expect(original.sha256).toBe(intent.sha256);
    expect(await (await request.get(`http://127.0.0.1:55435/object/media/${original.object_key}`, { headers: storageHeaders })).body()).toEqual(bytes);
    const preview = await request.get(`/api/media/preview/${mediaId}`, { headers: headers() });
    expect(preview.status()).toBe(200);
    expect(preview.headers()["content-type"]).toBe("image/webp");
    expect(await sharp(await preview.body()).metadata()).toMatchObject({ format: "webp", width: 8, height: 6 });
    expect((await request.get(`/api/media/preview/${mediaId}`, { headers: headers(1) })).status()).toBe(404);
    const dimensions = await request.get(`/api/media/variants/source?mediaId=${mediaId}`, { headers: headers() });
    expect(dimensions.status()).toBe(200);
    expect(await dimensions.json()).toEqual({ width: 1600, height: 1200 });
    const variant = await request.post("/api/media/variants", { headers: headers(), data: {
      commandId: randomUUID(), mediaId, expectedMediaVersion: (await db.query("SELECT version::text AS version FROM media_library.media WHERE id=$1", [mediaId])).rows[0].version,
      recipe: { version: 1, crop: { left: 100, top: 100, width: 400, height: 300 }, rotate: 0, flipHorizontal: false, flipVertical: false, brightness: 1, contrast: 1, saturation: 1 },
    } });
    const variantResult = await variant.json();
    expect(variant.status(), JSON.stringify(variantResult)).toBe(200);
    expect(variantResult).toMatchObject({ mimeType: "image/webp", width: 400, height: 300 });
    const persisted = await db.query("SELECT v.mime_type,v.state,b.object_key,b.sha256,b.byte_size FROM media_library.media_variants v JOIN app_internal.binary_objects b ON b.id=v.id WHERE v.media_id=$1", [mediaId]);
    expect(persisted.rows).toHaveLength(1);
    expect(persisted.rows[0]).toMatchObject({ mime_type: "image/webp", state: "ready" });
    storageKeys.push(persisted.rows[0].object_key);
    expect((await db.query("SELECT row_to_json(b) AS value FROM app_internal.binary_objects b WHERE b.resource_id=$1 AND b.purpose='original'", [mediaId])).rows[0].value).toMatchObject({ object_key: original.object_key, sha256: original.sha256, byte_size: bytes.length });
    expect((await request.post("/api/media/variants", { headers: headers(1), data: { commandId: randomUUID(), mediaId, expectedMediaVersion: "1", recipe: { version: 1, rotate: 0, flipHorizontal: false, flipVertical: false, brightness: 1, contrast: 1, saturation: 1 } } })).status()).toBe(403);
  } finally {
    if (storageKeys.length) await request.delete("http://127.0.0.1:55435/object/media", { headers: { ...storageHeaders, "Content-Type": "application/json" }, data: { prefixes: storageKeys } });
    await db.query("UPDATE account_platform.sessions SET revoked_at=clock_timestamp() WHERE account_id=ANY($1::uuid[]) AND revoked_at IS NULL", [users]);
    await db.end();
  }
});

test("album HTTP library filters and pages private results",async({request})=>{
 const db=new Pool({host:"127.0.0.1",port:55432,database: process.env.OURSPACE_E2E_DATABASE ?? "ourspace",user:"ourspace_owner",password:readFileSync(".local/db-password","utf8").trim(),max:1});
 const users=[randomUUID(),randomUUID()],sessions=users.map(()=>randomUUID()),tokens=users.map(()=>randomBytes(32).toString("base64url"));
 const headers=(i=0)=>({Origin:"http://127.0.0.1:3103",Cookie:`ourspace_session=${sessions[i]}:${tokens[i]}`});
 const path="/api/media/album?library=true";
 try{
  for(let i=0;i<2;i++){
   await db.query("INSERT INTO account_platform.accounts(id,state) VALUES ($1,'active')",[users[i]]);
   await db.query("INSERT INTO account_platform.sessions(id,account_id,token_hash,expires_at) VALUES ($1,$2,$3,now()+interval '1 hour')",[sessions[i],users[i],createHash("sha256").update(tokens[i]).digest("hex")]);
  }
  await db.query("SELECT app_internal.register_album($1,gen_random_uuid(),'Library '||lpad(n::text,3,'0'),NULL) FROM generate_series(1,53) n",[createHash("sha256").update(tokens[0]).digest("hex")]);
  const firstResponse=await request.get(path+"&sort=name",{headers:headers()});
  expect(firstResponse.status()).toBe(200);expect(firstResponse.headers()["cache-control"]).toBe("no-store");
  const first=await firstResponse.json();expect(first.albums).toHaveLength(50);expect(first.albums[0].title).toBe("Library 001");
  const second=await (await request.get(path+"&sort=name&after="+first.nextCursor,{headers:headers()})).json();
  expect(second.albums).toHaveLength(3);expect(second.nextCursor).toBeNull();
  expect(new Set([...first.albums,...second.albums].map(x=>x.id)).size).toBe(53);
  expect(first.albums[0]).toMatchObject({owner_id:users[0],is_shared:false,cover_media_id:null});
  expect(first.albums[0]).not.toHaveProperty("page_key");
  for(const sort of ["created","updated"]){
   const a=await (await request.get(path+"&sort="+sort,{headers:headers()})).json();
   const b=await request.get(path+"&sort="+sort+"&after="+a.nextCursor,{headers:headers()});
   expect(b.status()).toBe(200);expect((await b.json()).albums).toHaveLength(3);
  }
  expect((await (await request.get(path+"&q=library%20053&scope=mine",{headers:headers()})).json()).albums).toHaveLength(1);
  expect((await (await request.get(path+"&scope=shared",{headers:headers()})).json()).albums).toEqual([]);
  expect((await (await request.get(path,{headers:headers(1)})).json()).albums).toEqual([]);
  expect((await request.get(path)).status()).toBe(401);
  expect((await request.get(path,{headers:{...headers(),Origin:"https://example.invalid"}})).status()).toBe(403);
  for(const extra of ["&scope=bad","&sort=bad","&q="+ "x".repeat(201),"&library=true","&id="+randomUUID(),"&after=bad","&sort=updated&after="+first.nextCursor,"&sort=name&q=other&after="+first.nextCursor])
   expect((await request.get(path+extra,{headers:headers()})).status()).toBe(400);
 }finally{await db.query("UPDATE account_platform.sessions SET revoked_at=clock_timestamp() WHERE account_id=ANY($1::uuid[])",[users]);await db.end();}
});

test("M02 Save Version writes a private immutable variant with current authorization", async ({ request }) => {
  test.setTimeout(60000);
  const owner = new Pool({ host: "127.0.0.1", port: 55432, database: process.env.OURSPACE_E2E_DATABASE ?? "ourspace", user: "ourspace_owner", password: readFileSync(".local/db-password", "utf8").trim(), max: 1 });
  const users = [randomUUID(), randomUUID()], sessions = users.map(() => randomUUID()), tokens = users.map(() => randomBytes(32).toString("base64url"));
  const headers = (i = 0) => ({ Origin: "http://127.0.0.1:3103", Cookie: `ourspace_session=${sessions[i]}:${tokens[i]}` });
  const storageHeaders = { Authorization: `Bearer ${localStorageToken()}`, "Content-Type": "application/octet-stream" };
  let media: string | undefined;
  let sourceKey: string | undefined;
  let variantKey: string | undefined;
  const endpoint = "/api/media/variants";
  try {
    for (let i = 0; i < 2; i++) {
      await owner.query("INSERT INTO account_platform.accounts(id,state) VALUES ($1,'active')", [users[i]]);
      await owner.query("INSERT INTO account_platform.sessions(id,account_id,token_hash,expires_at) VALUES ($1,$2,$3,now()+interval '1 hour')", [sessions[i], users[i], createHash("sha256").update(tokens[i]).digest("hex")]);
    }
    const source = await sharp({ create: { width: 12, height: 10, channels: 3, background: "#204080" } }).png().toBuffer();
    sourceKey = randomUUID();
    media = (await owner.query("SELECT app_internal.register_media($1,gen_random_uuid(),'Synthetic variant source','image/png','media',$2,$3,$4) AS id", [createHash("sha256").update(tokens[0]).digest("hex"), sourceKey, source.byteLength, createHash("sha256").update(source).digest("hex")])).rows[0].id;
    expect((await request.post(`http://127.0.0.1:55435/object/media/${sourceKey}`, { headers: storageHeaders, data: source })).ok()).toBe(true);
    const original = (await owner.query("SELECT row_to_json(b) AS binding FROM app_internal.binary_objects b WHERE resource_id=$1 AND purpose='original'", [media])).rows[0].binding;
    const command = { commandId: randomUUID(), mediaId: media, expectedMediaVersion: "1", recipe: { version: 1, crop: { left: 2, top: 1, width: 8, height: 6 }, rotate: 90, flipHorizontal: true, flipVertical: false, brightness: 1, contrast: 1, saturation: 1 } };
    expect((await request.post(endpoint, { data: command })).status()).toBe(403);
    expect((await request.post(endpoint, { headers: { Origin: headers().Origin }, data: command })).status()).toBe(401);
    expect((await request.post(endpoint, { headers: { ...headers(), Origin: "https://foreign.invalid" }, data: command })).status()).toBe(403);
    expect((await request.post(endpoint, { headers: headers(1), data: command })).status()).toBe(403);
    expect((await request.post(endpoint, { headers: headers(), data: "{" })).status()).toBe(400);
    expect((await request.post(endpoint, { headers: headers(), data: { ...command, extra: true } })).status()).toBe(400);
    expect((await request.post(endpoint, { headers: headers(), data: { ...command, expectedMediaVersion: "2" } })).status()).toBe(409);
    expect((await request.post(endpoint, { headers: { ...headers(), "Content-Type": "application/json" }, data: JSON.stringify({ pad: "x".repeat(17000) }) })).status()).toBe(413);
    const response = await request.post(endpoint, { headers: headers(), data: command });
    expect(response.status()).toBe(200);
    expect(response.headers()["cache-control"]).toBe("no-store");
    const saved = await response.json();
    expect(saved).toMatchObject({ mimeType: "image/png", width: 6, height: 8 });
    expect(Object.keys(saved).sort()).toEqual(["height", "mimeType", "variantId", "width"]);
    expect(JSON.stringify(saved)).not.toMatch(/bucket|object_key|sha256/i);
    expect(await (await request.post(endpoint, { headers: headers(), data: command })).json()).toEqual(saved);
    const rows = await owner.query("SELECT v.state,v.source_binary_id,v.source_variant_id,v.recipe,b.purpose,b.resource_id,b.object_key,b.byte_size,b.sha256 FROM media_library.media_variants v JOIN app_internal.binary_objects b ON b.id=v.id WHERE v.id=$1", [saved.variantId]);
    expect(rows.rows).toHaveLength(1);
    expect(rows.rows[0]).toMatchObject({ state: "ready", source_variant_id: null, purpose: "variant", resource_id: media, recipe: command.recipe });
    expect(rows.rows[0].source_binary_id).toBe((await owner.query("SELECT id FROM app_internal.binary_objects WHERE resource_id=$1 AND purpose='original'", [media])).rows[0].id);
    expect(Number(rows.rows[0].byte_size)).toBeGreaterThan(0);
    expect((await owner.query("SELECT row_to_json(b) AS binding FROM app_internal.binary_objects b WHERE resource_id=$1 AND purpose='original'", [media])).rows[0].binding).toEqual(original);
    variantKey = rows.rows[0].object_key;
    const bytes = await (await request.get(`http://127.0.0.1:55435/object/media/${variantKey}`, { headers: storageHeaders })).body();
    const decoded = await sharp(bytes).metadata();
    expect(decoded).toMatchObject({ format: "png", width: 6, height: 8 });
    expect(decoded.exif).toBeUndefined();
    expect((await owner.query("SELECT count(*)::int AS n FROM media_library.media_variants WHERE media_id=$1 AND state='ready'", [media])).rows[0].n).toBe(1);

    const listed = await request.get(`/api/media/variants?mediaId=${media}`, { headers: headers() });
    expect(listed.status()).toBe(200);
    expect(listed.headers()["cache-control"]).toBe("no-store");
    const listing = await listed.json();
    expect(listing.variants).toHaveLength(1);
    expect(listing.variants[0]).toMatchObject({ id: saved.variantId, mimeType: "image/png", byteSize: Number(rows.rows[0].byte_size) });
    expect(JSON.stringify(listing)).not.toMatch(/bucket|object_key|sha256/i);
    const dimensions = await request.get(`/api/media/variants/source?mediaId=${media}`, { headers: headers() });
    expect(dimensions.status()).toBe(200);
    expect(dimensions.headers()["cache-control"]).toBe("no-store");
    expect(await dimensions.json()).toEqual({ width: 12, height: 10 });
    expect((await request.get(`/api/media/variants/source?mediaId=${media}`, { headers: headers(1) })).status()).toBe(404);
    const streamUrl = `/api/media/variants/${saved.variantId}`;
    const streamed = await request.get(streamUrl, { headers: headers() });
    expect(streamed.status()).toBe(200);
    expect(streamed.headers()["cache-control"]).toBe("no-store");
    expect(streamed.headers()["x-content-type-options"]).toBe("nosniff");
    expect(streamed.headers()["content-type"]).toBe("image/png");
    expect(await streamed.body()).toEqual(Buffer.from(bytes));
    expect((await request.get(streamUrl, { headers: headers(1) })).status()).toBe(404);
    expect((await request.get(`/api/media/variants/${randomUUID()}`, { headers: headers() })).status()).toBe(404);

    const invitation = randomUUID(), space = randomUUID();
    await owner.query("BEGIN");
    await owner.query("INSERT INTO account_platform.pairing_invitations(id,creator_id,token_hash) VALUES ($1,$2,$3)", [invitation, users[0], createHash("sha256").update(randomBytes(32)).digest("hex")]);
    await owner.query("UPDATE account_platform.pairing_invitations SET state='awaiting_confirmation',accepted_by=$2,accepted_at=clock_timestamp() WHERE id=$1", [invitation, users[1]]);
    await owner.query("UPDATE account_platform.pairing_invitations SET state='consumed',confirmed_at=clock_timestamp(),ended_at=clock_timestamp() WHERE id=$1", [invitation]);
    await owner.query("INSERT INTO account_platform.couple_spaces(id,invitation_id) VALUES ($1,$2)", [space, invitation]);
    await owner.query("INSERT INTO account_platform.couple_memberships(space_id,account_id,slot) VALUES ($1,$2,1),($1,$3,2)", [space, users[0], users[1]]);
    await owner.query("INSERT INTO account_platform.resource_grants(id,resource_id,granted_by,grantee_id,space_id,role) VALUES ($1,$2,$3,$4,$5,'viewer')", [randomUUID(), media, users[0], users[1], space]);
    await owner.query("COMMIT");
    expect((await (await request.get(`/api/media/variants?mediaId=${media}`, { headers: headers(1) })).json()).variants).toHaveLength(1);
    expect((await request.get(streamUrl, { headers: headers(1) })).status()).toBe(200);
    await owner.query("UPDATE account_platform.resource_grants SET revoked_at=clock_timestamp() WHERE resource_id=$1 AND revoked_at IS NULL", [media]);
    expect((await request.get(streamUrl, { headers: headers(1) })).status()).toBe(404);
    await owner.query("INSERT INTO account_platform.resource_grants(id,resource_id,granted_by,grantee_id,space_id,role) VALUES ($1,$2,$3,$4,$5,'editor')", [randomUUID(), media, users[0], users[1], space]);
    expect((await request.get(streamUrl, { headers: headers(1) })).status()).toBe(200);
    await owner.query("UPDATE account_platform.resource_grants SET revoked_at=clock_timestamp() WHERE resource_id=$1 AND revoked_at IS NULL", [media]);
    expect((await request.get(streamUrl, { headers: headers(1) })).status()).toBe(404);

    const damagedKey = randomUUID();
    const damagedMedia = (await owner.query("SELECT app_internal.register_media($1,gen_random_uuid(),'Synthetic corrupt source','image/png','media',$2,$3,$4) AS id", [createHash("sha256").update(tokens[0]).digest("hex"), damagedKey, source.byteLength, "c".repeat(64)])).rows[0].id;
    expect((await request.post(`http://127.0.0.1:55435/object/media/${damagedKey}`, { headers: storageHeaders, data: source })).ok()).toBe(true);
    const damagedCommand = { ...command, commandId: randomUUID(), mediaId: damagedMedia };
    expect((await request.post(endpoint, { headers: headers(), data: damagedCommand })).status()).toBe(503);
    const pending = (await owner.query("SELECT id,state FROM media_library.media_variants WHERE media_id=$1", [damagedMedia])).rows[0];
    expect(pending.state).toBe("processing");
    expect((await owner.query("SELECT count(*)::int AS n FROM app_internal.binary_objects WHERE id=$1", [pending.id])).rows[0].n).toBe(0);
    expect((await request.get(`/api/media/variants/${pending.id}`, { headers: headers() })).status()).toBe(404);
  } finally {
    await owner.query("UPDATE account_platform.sessions SET revoked_at=coalesce(revoked_at,clock_timestamp()) WHERE account_id=ANY($1::uuid[])", [users]);
    await owner.end();
  }
});

test("album HTTP trash restores source and preserves media",async({request})=>{
 const db=new Pool({host:"127.0.0.1",port:55432,database: process.env.OURSPACE_E2E_DATABASE ?? "ourspace",user:"ourspace_owner",password:readFileSync(".local/db-password","utf8").trim(),max:1});
 const users=[randomUUID(),randomUUID()],sessions=users.map(()=>randomUUID()),tokens=users.map(()=>randomBytes(32).toString("base64url"));
 const headers=(i=0)=>({Origin:"http://127.0.0.1:3103",Cookie:`ourspace_session=${sessions[i]}:${tokens[i]}`});
 try{
  for(let i=0;i<2;i++){
   await db.query("INSERT INTO account_platform.accounts(id,state) VALUES ($1,'active')",[users[i]]);
   await db.query("INSERT INTO account_platform.sessions(id,account_id,token_hash,expires_at) VALUES ($1,$2,$3,now()+interval '1 hour')",[sessions[i],users[i],createHash("sha256").update(tokens[i]).digest("hex")]);
  }
  const hash=createHash("sha256").update(tokens[0]).digest("hex");
  const album=(await db.query("SELECT app_internal.register_album($1,gen_random_uuid(),'Trash HTTP album',NULL) AS id",[hash])).rows[0].id;
  const media=(await db.query("SELECT app_internal.register_media($1,gen_random_uuid(),'Preserved media','image/png','media',gen_random_uuid(),3,repeat('a',64)) AS id",[hash])).rows[0].id;
  await db.query("INSERT INTO media_library.album_items(media_id,album_id) VALUES ($1,$2)",[media,album]);
  const input={commandId:randomUUID(),albumId:album,version:"1",confirmed:true};
  const remove=(data:unknown=input,i=0)=>request.delete("/api/media/album",{headers:headers(i),data});
  expect((await remove(input,1)).status()).toBe(403);
  expect((await request.delete("/api/media/album",{headers:{...headers(),Origin:"https://example.invalid"},data:input})).status()).toBe(403);
  for(const invalid of [{...input,confirmed:false},{...input,version:1},{...input,extra:true}])
   expect((await remove(invalid)).status()).toBe(400);
  expect((await remove({...input,version:"99"})).status()).toBe(409);
  const deleted=await remove();expect(deleted.status()).toBe(200);const result=await deleted.json();
  expect(await (await remove()).json()).toEqual(result);
  expect((await request.get("/api/media/album?id="+album,{headers:headers()})).status()).toBe(404);
  expect((await request.get("/api/media/detail/"+media,{headers:headers()})).status()).toBe(200);
  const trashed=await (await request.get("/api/trash/list",{headers:headers()})).json();
  expect(trashed.items).toHaveLength(1);expect(trashed.items[0]).toMatchObject({id:result.id,source_id:album,source_module:"M02",source_type:"album"});
  expect((await (await request.get("/api/trash/list",{headers:headers(1)})).json()).items).toEqual([]);
  const restore={commandId:randomUUID(),itemId:result.id};
  for(let i=0;i<2;i++){
   const response=await request.post("/api/trash/restore",{headers:headers(),data:restore});
   expect(response.status()).toBe(200);expect(await response.json()).toEqual({restored:result.id});
  }
  expect((await request.get("/api/media/album?id="+album,{headers:headers()})).status()).toBe(200);
  expect((await db.query("SELECT media_id FROM media_library.album_items WHERE album_id=$1",[album])).rows).toEqual([{media_id:media}]);
  expect((await db.query("SELECT deleted_at FROM account_platform.resources WHERE id=$1",[media])).rows[0].deleted_at).toBeNull();
 }finally{await db.query("UPDATE account_platform.sessions SET revoked_at=clock_timestamp() WHERE account_id=ANY($1::uuid[])",[users]);await db.end();}
});
test("media HTTP trash restores the authorized source on safe retry",async({request})=>{
 const db=new Pool({host:"127.0.0.1",port:55432,database: process.env.OURSPACE_E2E_DATABASE ?? "ourspace",user:"ourspace_owner",password:readFileSync(".local/db-password","utf8").trim(),max:1});
 const users=[randomUUID(),randomUUID()],sessions=users.map(()=>randomUUID()),tokens=users.map(()=>randomBytes(32).toString("base64url"));
 const headers=(i=0)=>({Origin:"http://127.0.0.1:3103",Cookie:`ourspace_session=${sessions[i]}:${tokens[i]}`});
 try{
  for(let i=0;i<2;i++){
   await db.query("INSERT INTO account_platform.accounts(id,state) VALUES ($1,'active')",[users[i]]);
   await db.query("INSERT INTO account_platform.sessions(id,account_id,token_hash,expires_at) VALUES ($1,$2,$3,now()+interval '1 hour')",[sessions[i],users[i],createHash("sha256").update(tokens[i]).digest("hex")]);
  }
  const media=(await db.query("SELECT app_internal.register_media($1,gen_random_uuid(),'Trash HTTP media','image/png','media',gen_random_uuid(),3,repeat('a',64)) AS id",[createHash("sha256").update(tokens[0]).digest("hex")])).rows[0].id;
  const path="/api/media/trash",commandId=randomUUID();
  const input={commandId,mediaId:media,version:"1",confirmed:true};
  const trash=(data:unknown=input,i=0)=>request.post(path,{headers:headers(i),data});
  expect((await trash(input,1)).status()).toBe(403);
  expect((await request.post(path,{headers:{...headers(),Origin:"https://example.invalid"},data:input})).status()).toBe(403);
  for(const invalid of [{...input,confirmed:false},{...input,version:1},{...input,extra:true}])
   expect((await trash(invalid)).status()).toBe(400);
  expect((await trash({...input,version:"99"})).status()).toBe(409);
  const deleted=await trash();expect(deleted.status()).toBe(200);const result=await deleted.json();
  expect(await (await trash()).json()).toEqual(result);
  const listed=await (await request.get("/api/trash/list",{headers:headers()})).json();
  expect(listed.items).toHaveLength(1);expect(listed.items[0]).toMatchObject({id:result.id,source_id:media,source_module:"M02",source_type:"media"});
  expect((await request.get("/api/media/detail/"+media,{headers:headers()})).status()).toBe(404);
  const restore={commandId:randomUUID(),itemId:result.id};
  for(let i=0;i<2;i++){
   const response=await request.post("/api/trash/restore",{headers:headers(),data:restore});
   expect(response.status()).toBe(200);expect(await response.json()).toEqual({restored:result.id});
  }
  expect((await request.get("/api/media/detail/"+media,{headers:headers()})).status()).toBe(200);
  expect((await db.query("SELECT count(*) FROM media_library.media WHERE id=$1",[media])).rows[0].count).toBe("1");
 }finally{await db.query("UPDATE account_platform.sessions SET revoked_at=clock_timestamp() WHERE account_id=ANY($1::uuid[])",[users]);await db.end();}
});

test("album HTTP creation persists one private album on retry",async({request})=>{
 test.setTimeout(60000);
 const db=new Pool({host:"127.0.0.1",port:55432,database: process.env.OURSPACE_E2E_DATABASE ?? "ourspace",user:"ourspace_owner",password:readFileSync(".local/db-password","utf8").trim(),max:1});
 const users=[randomUUID(),randomUUID()],sessions=users.map(()=>randomUUID()),tokens=users.map(()=>randomBytes(32).toString("base64url"));
 const headers=(i=0)=>({Origin:"http://127.0.0.1:3103",Cookie:`ourspace_session=${sessions[i]}:${tokens[i]}`});
 try {
  for(let i=0;i<2;i++){
   await db.query("INSERT INTO account_platform.accounts(id,state) VALUES ($1,'active')",[users[i]]);
   await db.query("INSERT INTO account_platform.sessions(id,account_id,token_hash,expires_at) VALUES ($1,$2,$3,now()+interval '1 hour')",[sessions[i],users[i],createHash("sha256").update(tokens[i]).digest("hex")]);
  }
  const input={commandId:randomUUID(),title:"Synthetic album HTTP",description:"Private fixture"};
  const created=await request.post("/api/media/album",{headers:headers(),data:input});
  expect(created.status()).toBe(200);
  const result=await created.json();
  const repeated=await request.post("/api/media/album",{headers:headers(),data:input});
  expect(repeated.status()).toBe(200);expect(await repeated.json()).toEqual(result);
  const albums=await (await request.get("/api/media/album",{headers:headers()})).json();
  expect(albums.albums).toHaveLength(1);expect(albums.albums[0].title).toBe(input.title);
  expect(await (await request.get("/api/media/album",{headers:headers(1)})).json()).toEqual({albums:[],nextCursor:null});
  expect((await request.post("/api/media/album",{headers:{...headers(),Origin:"https://example.invalid"},data:{...input,commandId:randomUUID()}})).status()).toBe(403);
  expect((await request.post("/api/media/album",{headers:headers(),data:{...input,title:"Changed retry"}})).status()).toBe(400);
  expect((await db.query("SELECT count(*)::int n FROM media_library.albums WHERE created_by=$1",[users[0]])).rows[0].n).toBe(1);
  await db.query("SELECT app_internal.register_album($1,gen_random_uuid(),'Synthetic paged album',NULL) FROM generate_series(1,51)",[createHash("sha256").update(tokens[0]).digest("hex")]);
  const albumPage=await (await request.get("/api/media/album",{headers:headers()})).json();
  expect(albumPage.albums).toHaveLength(50);
  expect(Object.keys(albumPage.albums[0]).sort()).toEqual(["id","title"]);
  const editablePage=await (await request.get("/api/media/album?editable=true",{headers:headers()})).json();
  expect(editablePage.albums).toHaveLength(50);
  expect(editablePage.albums.every((item:{is_shared:boolean})=>item.is_shared===false)).toBe(true);
  expect(Object.keys(editablePage.albums[0]).sort()).toEqual(["id","is_shared","title"]);
  const editableTail=await (await request.get("/api/media/album?editable=true&after="+editablePage.nextCursor,{headers:headers()})).json();
  expect(editableTail.albums).toHaveLength(2);expect(editableTail.nextCursor).toBeNull();
  expect(await (await request.get("/api/media/album?editable=true",{headers:headers(1)})).json()).toEqual({albums:[],nextCursor:null});
  for(const query of ["editable=","editable=false","editable=true&editable=true"])
   expect((await request.get("/api/media/album?"+query,{headers:headers()})).status()).toBe(400);
  const albumTail=await (await request.get("/api/media/album?after="+albumPage.nextCursor,{headers:headers()})).json();
  expect(albumTail.albums).toHaveLength(2);expect(albumTail.nextCursor).toBeNull();
  expect(new Set([...albumPage.albums,...albumTail.albums].map((item:{id:string})=>item.id)).size).toBe(52);
  expect(await (await request.get("/api/media/album?after="+albumPage.nextCursor,{headers:headers(1)})).json()).toEqual({albums:[],nextCursor:null});
  for(const query of ["after=","after=bad","after="+result.id+"&after="+result.id,"unknown=x"])
    expect((await request.get("/api/media/album?"+query,{headers:headers()})).status()).toBe(400);
  const detail=()=>request.get("/api/media/album?id="+result.id,{headers:headers()});
  expect(await (await detail()).json()).toEqual({id:result.id,title:input.title,description:input.description,version:"1",can_edit:true,is_shared:false,cover_media_id:null,can_trash:true});
  expect((await request.get("/api/media/album?id="+result.id,{headers:headers(1)})).status()).toBe(404);
  expect((await request.get("/api/media/album?id="+randomUUID(),{headers:headers()})).status()).toBe(404);
  for(const query of ["id=","id=bad","id="+result.id+"&after="+result.id,"id="+result.id+"&id="+result.id])
    expect((await request.get("/api/media/album?"+query,{headers:headers()})).status()).toBe(400);
  const metadata={commandId:randomUUID(),albumId:result.id,version:"1",title:"Renamed album",description:null};
  const patch=(data:unknown=metadata,i=0)=>request.patch("/api/media/album",{headers:headers(i),data});
  expect((await patch(metadata,1)).status()).toBe(403);
  expect((await request.patch("/api/media/album",{headers:{...headers(),Origin:"https://example.invalid"},data:metadata})).status()).toBe(403);
  expect((await request.patch("/api/media/album",{headers:{Origin:headers().Origin},data:metadata})).status()).toBe(401);
  for(const value of ["", "01", "0", "-1", "1.2", "9223372036854775808",1,null])
    expect((await patch({...metadata,version:value})).status()).toBe(400);
  expect((await patch({...metadata,title:" "})).status()).toBe(400);
  expect((await patch({...metadata,ownerId:users[0]})).status()).toBe(400);
  for(let i=0;i<2;i++){
    const response=await patch();
    expect(response.status()).toBe(200);expect(await response.json()).toEqual(result);
  }
  expect((await patch({...metadata,title:"Changed retry"})).status()).toBe(400);
  expect((await patch({...metadata,commandId:randomUUID()})).status()).toBe(409);
  expect((await db.query("SELECT title,description,version::text FROM media_library.albums WHERE id=$1",[result.id])).rows[0]).toEqual({title:"Renamed album",description:null,version:"2"});
  const hash=createHash("sha256").update(tokens[0]).digest("hex");
  const member=(await db.query("SELECT app_internal.register_media($1,gen_random_uuid(),'Synthetic membership photo','image/png','media',gen_random_uuid(),3,repeat('a',64)) AS id",[hash])).rows[0].id;
  const cover={commandId:randomUUID(),albumId:result.id,version:"2",mediaId:member};
  const put=(data:unknown=cover,i=0)=>request.put("/api/media/album",{headers:headers(i),data});
  expect((await put(cover,1)).status()).toBe(403);
  expect((await request.put("/api/media/album",{headers:{...headers(),Origin:"https://example.invalid"},data:cover})).status()).toBe(403);
  for(const invalid of [{...cover,mediaId:"bad"},{...cover,version:2},{...cover,extra:true}])
    expect((await put(invalid)).status()).toBe(400);
  for(let i=0;i<2;i++)expect(await (await put()).json()).toEqual(result);
  expect((await (await detail()).json()).cover_media_id).toBe(member);
  expect((await put({...cover,commandId:randomUUID()})).status()).toBe(409);
  expect((await put({...cover,commandId:randomUUID(),version:"3",mediaId:null})).status()).toBe(200);
  expect((await (await detail()).json()).cover_media_id).toBeNull();
  expect((await put({...cover,commandId:randomUUID(),version:"4"})).status()).toBe(200);
  const otherAlbum=albumPage.albums.find((item:{id:string})=>item.id!==result.id).id;
  const membership={commandId:randomUUID(),albumId:result.id,mediaId:member};
  const endpoint="/api/media/album/media";
  expect((await request.post(endpoint,{headers:headers(1),data:membership})).status()).toBe(403);
  expect((await request.post(endpoint,{headers:{...headers(),Origin:"https://example.invalid"},data:membership})).status()).toBe(403);
  expect((await request.post(endpoint,{headers:headers(),data:{...membership,mediaId:"invalid"}})).status()).toBe(400);
  for(let i=0;i<2;i++)expect((await request.post(endpoint,{headers:headers(),data:membership})).status()).toBe(200);
  expect((await request.post(endpoint,{headers:headers(),data:{...membership,commandId:randomUUID(),albumId:otherAlbum}})).status()).toBe(200);
  const removal={...membership,commandId:randomUUID()};
  expect((await request.delete(endpoint,{headers:headers(1),data:removal})).status()).toBe(403);
  for(let i=0;i<2;i++)expect((await request.delete(endpoint,{headers:headers(),data:removal})).status()).toBe(200);
  expect((await db.query("SELECT album_id FROM media_library.album_items WHERE media_id=$1",[member])).rows).toEqual([{album_id:otherAlbum}]);
  expect((await db.query("SELECT deleted_at FROM account_platform.resources WHERE id=$1",[member])).rows[0].deleted_at).toBeNull();
  expect((await request.post(endpoint,{headers:headers(),data:{...membership,commandId:randomUUID()}})).status()).toBe(200);
  expect((await request.delete(endpoint,{headers:headers(),data:{...membership,commandId:randomUUID()}})).status()).toBe(200);
  const query="/api/media/list?album="+result.id;
  expect(await (await request.get(query,{headers:headers()})).json()).toEqual({media:[],nextCursor:null});
  await db.query("SELECT app_internal.register_media($1,gen_random_uuid(),'Synthetic album photo','image/png','media',gen_random_uuid(),3,repeat('a',64)) FROM generate_series(1,52)",[createHash("sha256").update(tokens[0]).digest("hex")]);
  await db.query("INSERT INTO media_library.album_items(media_id,album_id) SELECT id,$1 FROM media_library.media WHERE uploaded_by=$2 AND id<>$3",[result.id,users[0],member]);
  const filtered=query+"&type=photo&q=ALBUM&uploader="+users[0];
  const first=await (await request.get(filtered,{headers:headers()})).json();
  expect(first.media).toHaveLength(50);
  const tail=await (await request.get(filtered+"&after="+encodeURIComponent(first.nextCursor),{headers:headers()})).json();
  expect(tail.media).toHaveLength(2);expect(tail.nextCursor).toBeNull();
  expect(new Set([...first.media,...tail.media].map((item:{id:string})=>item.id)).size).toBe(52);
  const orderIds=[...first.media,...tail.media].map((item:{id:string})=>item.id).reverse();
  const orderVersion=(await (await detail()).json()).version;
  const orderCommand={commandId:randomUUID(),albumId:result.id,version:orderVersion,mediaIds:orderIds};
  const reorder=(data:unknown=orderCommand,i=0)=>request.patch(endpoint,{headers:headers(i),data});
  expect((await reorder(orderCommand,1)).status()).toBe(403);
  expect((await reorder({...orderCommand,mediaIds:[orderIds[0],orderIds[0]]})).status()).toBe(400);
  for(let i=0;i<2;i++)expect(await (await reorder()).json()).toEqual(result);
  expect((await reorder({...orderCommand,commandId:randomUUID()})).status()).toBe(409);
  const reordered=await (await request.get(query,{headers:headers()})).json();
  expect(reordered.media.map((item:{id:string})=>item.id)).toEqual(orderIds.slice(0,50));
  expect(await (await request.get(query+"&type=video",{headers:headers()})).json()).toEqual({media:[],nextCursor:null});
  expect(await (await request.get(query,{headers:headers(1)})).json()).toEqual({media:[],nextCursor:null});
  expect(await (await request.get("/api/media/list?album="+randomUUID(),{headers:headers()})).json()).toEqual({media:[],nextCursor:null});
  expect((await request.get(filtered.replace(result.id,randomUUID())+"&after="+encodeURIComponent(first.nextCursor),{headers:headers()})).status()).toBe(400);
  const invitation=randomUUID(),space=randomUUID();
  await db.query("BEGIN");
  await db.query("INSERT INTO account_platform.pairing_invitations(id,creator_id,token_hash) VALUES ($1,$2,$3)",[invitation,users[0],createHash("sha256").update(randomBytes(32)).digest("hex")]);
  await db.query("UPDATE account_platform.pairing_invitations SET state='awaiting_confirmation',accepted_by=$2,accepted_at=clock_timestamp() WHERE id=$1",[invitation,users[1]]);
  await db.query("UPDATE account_platform.pairing_invitations SET state='consumed',confirmed_at=clock_timestamp(),ended_at=clock_timestamp() WHERE id=$1",[invitation]);
  await db.query("INSERT INTO account_platform.couple_spaces(id,invitation_id) VALUES ($1,$2)",[space,invitation]);
  await db.query("INSERT INTO account_platform.couple_memberships(space_id,account_id,slot) VALUES ($1,$2,1),($1,$3,2)",[space,users[0],users[1]]);
  await db.query("INSERT INTO account_platform.resource_grants(id,resource_id,granted_by,grantee_id,space_id,role) VALUES ($1,$2,$3,$4,$5,'editor')",[randomUUID(),result.id,users[0],users[1],space]);
  await db.query("COMMIT");
  const partnerAlbum=()=>request.get("/api/media/album?id="+result.id,{headers:headers(1)});
  const partnerLibrary=async()=>{const response=await request.get("/api/media/album?library=true&scope=shared",{headers:headers(1)});expect(response.status()).toBe(200);return (await response.json()).albums;};
  expect(await partnerLibrary()).toEqual([expect.objectContaining({id:result.id,is_shared:true,cover_media_id:null})]);
  expect(await (await partnerAlbum()).json()).toMatchObject({can_edit:true,cover_media_id:null,can_trash:false});
  await db.query("UPDATE account_platform.resource_grants SET revoked_at=clock_timestamp() WHERE resource_id=$1 AND revoked_at IS NULL",[result.id]);
  expect((await partnerAlbum()).status()).toBe(404);
  expect(await partnerLibrary()).toEqual([]);
  await db.query("INSERT INTO account_platform.resource_grants(id,resource_id,granted_by,grantee_id,space_id,role) VALUES ($1,$2,$3,$4,$5,'viewer')",[randomUUID(),result.id,users[0],users[1],space]);
  expect(await (await partnerAlbum()).json()).toMatchObject({id:result.id,can_edit:false,is_shared:true});
  await db.query("UPDATE account_platform.resource_grants SET revoked_at=clock_timestamp() WHERE resource_id=$1 AND revoked_at IS NULL",[result.id]);
  await db.query("INSERT INTO account_platform.resource_grants(id,resource_id,granted_by,grantee_id,space_id,role) VALUES ($1,$2,$3,$4,$5,'editor')",[randomUUID(),result.id,users[0],users[1],space]);
  const decision={commandId:randomUUID(),albumId:result.id,mediaId:member,mode:"private",sourceVersion:null as string|null,confirmed:true};
  for(const invalid of [{...decision,confirmed:false},{...decision,mode:"unknown"},{...decision,sourceVersion:1},{...decision,sourceVersion:"01"},{...decision,sourceVersion:"9223372036854775808"},{...decision,mode:"shared_copy"},{...decision,granteeId:users[1]}])
   expect((await request.post(endpoint,{headers:headers(),data:invalid})).status()).toBe(400);
  expect(await (await request.post(endpoint,{headers:headers(),data:decision})).json()).toEqual({id:member});
  expect((await request.get("/api/media/detail/"+member,{headers:headers(1)})).status()).toBe(404);
  const sourceDetail=(await (await request.get("/api/media/detail/"+member,{headers:headers()})).json()).media;
  expect(sourceDetail.sharingVersion).toBe("1");
  const copyDecision={...decision,commandId:randomUUID(),mode:"shared_copy",sourceVersion:sourceDetail.sharingVersion};
  const copiedResponse=await request.post(endpoint,{headers:headers(),data:copyDecision});
  expect(copiedResponse.status()).toBe(200);const copied=await copiedResponse.json();
  expect(copied.id).not.toBe(member);
  expect(await (await request.post(endpoint,{headers:headers(),data:copyDecision})).json()).toEqual(copied);
  const partnerCopy=await request.get("/api/media/detail/"+copied.id,{headers:headers(1)});
  expect(partnerCopy.status()).toBe(200);
  expect((await partnerCopy.json()).media.sharingVersion).toBeNull();
  expect((await request.get("/api/media/detail/"+member,{headers:headers(1)})).status()).toBe(404);
  expect((await request.post(endpoint,{headers:headers(),data:{...copyDecision,commandId:randomUUID(),sourceVersion:"99"}})).status()).toBe(409);
  expect(await (await request.post(endpoint,{headers:headers(),data:{...copyDecision,commandId:randomUUID(),mode:"share_existing"}})).json()).toEqual({id:member});
  expect((await (await request.get("/api/media/detail/"+member,{headers:headers(1)})).json()).media.sharingVersion).toBeNull();
  const sharedSource=(await (await request.get("/api/media/detail/"+member,{headers:headers()})).json()).media;
  expect(sharedSource.sharingVersion).toBe("2");
  expect((await (await partnerAlbum()).json()).cover_media_id).toBe(member);
  expect(await partnerLibrary()).toEqual([expect.objectContaining({id:result.id,cover_media_id:member})]);
  expect(sharedSource.version).toBe(sourceDetail.version);
  expect((await db.query("SELECT count(*)::int n FROM media_library.media_copy_sources WHERE source_media_id=$1",[member])).rows[0].n).toBe(1);
  await db.query("UPDATE account_platform.couple_spaces SET state='disconnecting' WHERE id=$1",[space]);
  expect((await request.post(endpoint,{headers:headers(),data:copyDecision})).status()).toBe(403);
  expect((await (await detail()).json()).can_edit).toBe(false);
  expect((await partnerAlbum()).status()).toBe(404);
  expect(await partnerLibrary()).toEqual([]);
  for(const value of ["","invalid",result.id+"&album="+result.id])
    expect((await request.get("/api/media/list?album="+value,{headers:headers()})).status()).toBe(400);
 } finally {
  await db.query("UPDATE account_platform.sessions SET revoked_at=clock_timestamp() WHERE account_id=ANY($1::uuid[])",[users]);
  await db.end();
 }
});

test("favorite HTTP state is personal and retries preserve newer choices",async({request})=>{
 test.setTimeout(120_000);
 const db=new Pool({host:"127.0.0.1",port:55432,database: process.env.OURSPACE_E2E_DATABASE ?? "ourspace",user:"ourspace_owner",password:readFileSync(".local/db-password","utf8").trim(),max:1});
 const users=[randomUUID(),randomUUID()], sessions=users.map(()=>randomUUID()),tokens=users.map(()=>randomBytes(32).toString("base64url"));
 const headers=(i=0)=>({Origin:"http://127.0.0.1:3103",Cookie:`ourspace_session=${sessions[i]}:${tokens[i]}`});
 try {
  for(let i=0;i<2;i++){
   await db.query("INSERT INTO account_platform.accounts(id,state) VALUES ($1,'active')",[users[i]]);
   await db.query("INSERT INTO account_platform.sessions(id,account_id,token_hash,expires_at) VALUES ($1,$2,$3,now()+interval '1 hour')",[sessions[i],users[i],createHash("sha256").update(tokens[i]).digest("hex")]);
  }
  const media=(await db.query("SELECT app_internal.register_media($1,$2,'Synthetic favorite','image/png','media',$3,3,repeat('a',64)) AS id",[createHash("sha256").update(tokens[0]).digest("hex"),randomUUID(),randomUUID()])).rows[0].id;
  const path="/api/media/detail/"+media;
  const read=async(i=0)=>(await (await request.get(path,{headers:headers(i)})).json()).media;
  expect((await read()).favorite).toEqual({favorited:false,version:"0"});
  const command={commandId:randomUUID(),favoriteVersion:"0",favorited:true};
  expect((await request.patch(path,{headers:headers(1),data:command})).status()).toBe(403);
  expect((await request.patch(path,{headers:{Cookie:headers().Cookie},data:command})).status()).toBe(403);
  for(const invalid of [{...command,favorited:"true"},{...command,favoriteVersion:0},{...command,favoriteVersion:"00"},{...command,accountId:users[1]}])
   expect((await request.patch(path,{headers:headers(),data:invalid})).status()).toBe(400);
  for(let i=0;i<2;i++) expect((await request.patch(path,{headers:headers(),data:command})).status()).toBe(200);
  expect((await read()).favorite).toEqual({favorited:true,version:"1"});
  expect((await (await request.get("/api/media/list?favorites=true",{headers:headers()})).json()).media.map((item:{id:string})=>item.id)).toEqual([media]);
  expect(await (await request.get("/api/media/list?favorites=true",{headers:headers(1)})).json()).toEqual({media:[],nextCursor:null});
  for(const query of ["favorites=false","favorites=true&favorites=true","favorites="])
   expect((await request.get("/api/media/list?"+query,{headers:headers()})).status()).toBe(400);
  expect((await read()).version).toBe("1");
  expect((await request.patch(path,{headers:headers(),data:{...command,commandId:randomUUID()}})).status()).toBe(409);
  expect((await request.patch(path,{headers:headers(),data:{...command,favorited:false}})).status()).toBe(400);
  expect((await request.patch(path,{headers:headers(),data:{commandId:randomUUID(),favoriteVersion:"1",favorited:false}})).status()).toBe(200);
  expect((await request.patch(path,{headers:headers(),data:command})).status()).toBe(200);
  expect((await read()).favorite).toEqual({favorited:false,version:"2"});
  expect(await (await request.get("/api/media/list?favorites=true",{headers:headers()})).json()).toEqual({media:[],nextCursor:null});
  await db.query("SELECT app_internal.register_media($1,gen_random_uuid(),'Synthetic favorite page','image/png','media',gen_random_uuid(),3,repeat('b',64)) FROM generate_series(1,52)",[createHash("sha256").update(tokens[0]).digest("hex")]);
  await db.query("INSERT INTO media_library.media_favorites(account_id,media_id,favorited) SELECT $1,id,true FROM media_library.media WHERE uploaded_by=$1 AND id<>$2",[users[0],media]);
  const first=await (await request.get("/api/media/list?favorites=true",{headers:headers()})).json();
  expect(first.media).toHaveLength(50);
  const second=await (await request.get("/api/media/list?favorites=true&after="+encodeURIComponent(first.nextCursor),{headers:headers()})).json();
  expect(second.media).toHaveLength(2); expect(second.nextCursor).toBeNull();
  const choicesResponse=await request.get("/api/media/uploaders",{headers:headers()});
  expect(choicesResponse.headers()["cache-control"]).toBe("no-store");
  expect(await choicesResponse.json()).toEqual({uploaders:[{id:users[0],isSelf:true,displayName:null}],nextCursor:null});
  expect(await (await request.get("/api/media/uploaders",{headers:headers(1)})).json()).toEqual({uploaders:[],nextCursor:null});
  expect(await (await request.get("/api/media/uploaders?after="+users[0],{headers:headers()})).json()).toEqual({uploaders:[],nextCursor:null});
  for(const query of ["after=","after=bad","after="+users[0]+"&after="+users[0],"q=x"])
    expect((await request.get("/api/media/uploaders?"+query,{headers:headers()})).status()).toBe(400);
  expect((await request.get("/api/media/uploaders")).status()).toBe(401);
  expect((await request.get("/api/media/uploaders",{headers:{...headers(),Origin:"https://example.invalid"}})).status()).toBe(403);
  expect(await (await request.get("/api/media/list?memoryFrom=0001-01-01",{headers:headers()})).json()).toEqual({media:[],nextCursor:null});
  await db.query("UPDATE media_library.media SET memory_date='2024-02-29',memory_date_set_by=$1,memory_date_set_at=clock_timestamp() WHERE uploaded_by=$1 AND id<>$2",[users[0],media]);
  await db.query("UPDATE media_library.media SET created_at='2024-03-10 04:59:59+00' WHERE uploaded_by=$1 AND id<>$2",[users[0],media]);
  const uploadQuery="uploadedFrom=2024-03-09&uploadedTo=2024-03-09&timezone=America%2FNew_York&favorites=true";
  const uploadPage=await (await request.get("/api/media/list?"+uploadQuery,{headers:headers()})).json();
  expect(uploadPage.media).toHaveLength(50);
  const uploadTail=await (await request.get("/api/media/list?"+uploadQuery+"&after="+encodeURIComponent(uploadPage.nextCursor),{headers:headers()})).json();
  expect(uploadTail.media).toHaveLength(2);expect(uploadTail.nextCursor).toBeNull();
  expect(await (await request.get("/api/media/list?"+uploadQuery.replace("America%2FNew_York","UTC"),{headers:headers()})).json()).toEqual({media:[],nextCursor:null});
  expect((await request.get("/api/media/list?"+uploadQuery.replace("America%2FNew_York","UTC")+"&after="+encodeURIComponent(uploadPage.nextCursor),{headers:headers()})).status()).toBe(400);
  expect((await request.get("/api/media/list?timezone=UTC",{headers:headers()})).status()).toBe(200);
  for(const query of ["uploadedFrom=2024-03-10","uploadedFrom=2024-03-10&timezone=Invalid%2FZone","uploadedFrom=2024-03-10&timezone=UTC&timezone=UTC","uploadedFrom=2024-02-30&timezone=UTC","uploadedFrom=2024-03-11&uploadedTo=2024-03-10&timezone=UTC"])
    expect((await request.get("/api/media/list?"+query,{headers:headers()})).status()).toBe(400);
  expect(await (await request.get("/api/media/list?"+uploadQuery,{headers:headers(1)})).json()).toEqual({media:[],nextCursor:null});
  const dateQuery="memoryFrom=2024-02-29&memoryTo=2024-02-29&type=photo&favorites=true";
  const dated=await (await request.get("/api/media/list?"+dateQuery,{headers:headers()})).json();
  expect(dated.media).toHaveLength(50);
  const datedTail=await (await request.get("/api/media/list?"+dateQuery+"&after="+encodeURIComponent(dated.nextCursor),{headers:headers()})).json();
  expect(datedTail.media).toHaveLength(2);expect(datedTail.nextCursor).toBeNull();
  expect((await request.get("/api/media/list?"+dateQuery.replace("memoryTo=2024-02-29","memoryTo=2024-03-01")+"&after="+encodeURIComponent(dated.nextCursor),{headers:headers()})).status()).toBe(400);
  for(const query of ["memoryFrom=","memoryFrom=2023-02-29","memoryTo=0000-01-01","memoryFrom=2024-03-01&memoryTo=2024-02-29","memoryTo=2024-02-29&memoryTo=2024-02-29"])
    expect((await request.get("/api/media/list?"+query,{headers:headers()})).status()).toBe(400);
  expect(await (await request.get("/api/media/list?memoryFrom=2024-03-01",{headers:headers()})).json()).toEqual({media:[],nextCursor:null});
  expect(await (await request.get("/api/media/list?"+dateQuery,{headers:headers(1)})).json()).toEqual({media:[],nextCursor:null});
  const uploaderQuery="uploader="+users[0]+"&type=photo&q=PAGE&favorites=true";
  const uploaded=await (await request.get("/api/media/list?"+uploaderQuery,{headers:headers()})).json();
  expect(uploaded.media).toHaveLength(50);
  const uploadedTail=await (await request.get("/api/media/list?"+uploaderQuery+"&after="+encodeURIComponent(uploaded.nextCursor),{headers:headers()})).json();
  expect(uploadedTail.media).toHaveLength(2); expect(uploadedTail.nextCursor).toBeNull();
  expect(new Set([...uploaded.media,...uploadedTail.media].map((item:{id:string})=>item.id)).size).toBe(52);
  for(const value of ["","invalid",users[0]+"&uploader="+users[0]])
    expect((await request.get("/api/media/list?uploader="+value,{headers:headers()})).status()).toBe(400);
  expect((await request.get("/api/media/list?"+uploaderQuery.replace(users[0],users[1])+"&after="+encodeURIComponent(uploaded.nextCursor),{headers:headers()})).status()).toBe(400);
  for(const uploader of [users[1],randomUUID()])
    expect(await (await request.get("/api/media/list?uploader="+uploader,{headers:headers()})).json()).toEqual({media:[],nextCursor:null});
  expect(await (await request.get("/api/media/list?uploader="+users[0],{headers:headers(1)})).json()).toEqual({media:[],nextCursor:null});
  const typed=await (await request.get("/api/media/list?type=photo&q=PAGE&favorites=true",{headers:headers()})).json();
  expect(typed.media).toHaveLength(50);
  const typedTail=await (await request.get("/api/media/list?type=photo&q=PAGE&favorites=true&after="+encodeURIComponent(typed.nextCursor),{headers:headers()})).json();
  expect(typedTail.media).toHaveLength(2); expect(typedTail.nextCursor).toBeNull();
  for(const type of ["","audio","photo&type=video"])
    expect((await request.get("/api/media/list?type="+type,{headers:headers()})).status()).toBe(400);
  expect((await request.get("/api/media/list?type=video&q=PAGE&favorites=true&after="+encodeURIComponent(typed.nextCursor),{headers:headers()})).status()).toBe(400);
  expect(await (await request.get("/api/media/list?type=photo",{headers:headers(1)})).json()).toEqual({media:[],nextCursor:null});
  expect(await (await request.get("/api/media/list?type=video",{headers:headers()})).json()).toEqual({media:[],nextCursor:null});
  const searched=await (await request.get("/api/media/list?q=PAGE&favorites=true",{headers:headers()})).json();
  expect(searched.media).toHaveLength(50);
  const tail=await (await request.get("/api/media/list?q=PAGE&favorites=true&after="+encodeURIComponent(searched.nextCursor),{headers:headers()})).json();
  expect(tail.media).toHaveLength(2); expect(tail.nextCursor).toBeNull();
  for(const filter of ["q=other&favorites=true","q=PAGE","favorites=true"])
   expect((await request.get("/api/media/list?"+filter+"&after="+encodeURIComponent(searched.nextCursor),{headers:headers()})).status()).toBe(400);
  for(const filter of ["q=","q=a&q=b","tag=","tag=a&tag=b","q=%00"])
   expect((await request.get("/api/media/list?"+filter,{headers:headers()})).status()).toBe(400);
  expect(await (await request.get("/api/media/list?q=PAGE",{headers:headers(1)})).json()).toEqual({media:[],nextCursor:null});
  expect(await (await request.get("/api/media/list?q=%25",{headers:headers()})).json()).toEqual({media:[],nextCursor:null});
  expect(new Set([...first.media,...second.media].map((item:{id:string})=>item.id)).size).toBe(52);
  // Metadata-only fixture proves filtering, not video ingestion/playback.
  const videoId=first.media[0].id;
  await db.query("UPDATE media_library.media SET mime_type='video/mp4' WHERE id=$1",[videoId]);
  const videos=await (await request.get("/api/media/list?type=video&q=PAGE&favorites=true",{headers:headers()})).json();
  expect(videos.media.map((item:{id:string})=>item.id)).toEqual([videoId]);
  expect(await (await request.get("/api/media/list?type=video",{headers:headers(1)})).json()).toEqual({media:[],nextCursor:null});
  await db.query("UPDATE media_library.media SET mime_type='image/png' WHERE id=$1",[videoId]);
  expect((await request.get("/api/media/list?after="+encodeURIComponent(first.nextCursor),{headers:headers()})).status()).toBe(400);
  expect((await db.query("SELECT count(*)::int n FROM app_internal.audit_events WHERE command_id=$1",[command.commandId])).rows[0].n).toBe(1);
  expect((await db.query("SELECT count(*)::int n FROM account_platform.resource_grants WHERE resource_id=$1",[media])).rows[0].n).toBe(0);
  expect((await read()).tags).toEqual([]);
  const tagCommand={commandId:randomUUID(),spaceId:null,version:"1",tags:["Synthetic tag","<b>plain tag</b>"]};
  for(const tags of [[""],["duplicate","duplicate"],[null]])
   expect((await request.patch(path,{headers:headers(),data:{...tagCommand,tags}})).status()).toBe(400);
  expect((await request.patch(path,{headers:headers(1),data:tagCommand})).status()).toBe(403);
  for(let i=0;i<2;i++) expect((await request.patch(path,{headers:headers(),data:tagCommand})).status()).toBe(200);
  const tagged=await read();
  expect(tagged.version).toBe("2");
  expect(tagged.tags.map((tag:{value:string})=>tag.value)).toEqual(["<b>plain tag</b>","Synthetic tag"]);
  expect(Object.keys(tagged.tags[0]).sort()).toEqual(["id","value"]);
  expect((await (await request.get("/api/media/list?q=plain&tag="+encodeURIComponent("<b>plain tag</b>"),{headers:headers()})).json()).media.map((item:{id:string})=>item.id)).toEqual([media]);
  expect(await (await request.get("/api/media/list?q=plain&favorites=true",{headers:headers()})).json()).toEqual({media:[],nextCursor:null});
  expect((await request.patch(path,{headers:headers(),data:{...tagCommand,commandId:randomUUID()}})).status()).toBe(409);
  expect((await request.patch(path,{headers:headers(),data:{...tagCommand,commandId:randomUUID(),version:"2",tags:[]}})).status()).toBe(200);
  expect((await read()).tags).toEqual([]);
  await db.query("UPDATE account_platform.sessions SET revoked_at=clock_timestamp() WHERE id=$1",[sessions[0]]);
  expect((await request.patch(path,{headers:headers(),data:command})).status()).toBe(401);
 } finally {
  await db.query("UPDATE account_platform.sessions SET revoked_at=coalesce(revoked_at,clock_timestamp()) WHERE id=ANY($1::uuid[])",[sessions]);
  await db.end();
 }
});

test("Next upload HTTP stores real images and preserves private ownership",async({request})=>{
 test.setTimeout(240000);
 const owner=new Pool({host:"127.0.0.1",port:55432,database: process.env.OURSPACE_E2E_DATABASE ?? "ourspace",user:"ourspace_owner",password:readFileSync(".local/db-password","utf8").trim(),max:1});
 const users=[randomUUID(),randomUUID()], sessions=users.map(()=>randomUUID()),tokens=users.map(()=>randomBytes(32).toString("base64url"));
 const headers=(i=0)=>({Origin:"http://127.0.0.1:3103",Cookie:`ourspace_session=${sessions[i]}:${tokens[i]}`});
 const storageHeaders={Authorization:`Bearer ${localStorageToken()}`,"Content-Type":"application/json"};
 const uploads:string[]=[]; const endpoint="/api/media/upload";
 try {
  await request.post("http://127.0.0.1:55435/bucket",{headers:storageHeaders,data:{id:"media",name:"media",public:false}});
  const bucket=await request.get("http://127.0.0.1:55435/bucket/media",{headers:storageHeaders});
  expect(bucket.status()).toBe(200); expect((await bucket.json()).public).toBe(false);
  for(let i=0;i<2;i++) {
   await owner.query("INSERT INTO account_platform.accounts(id,state) VALUES ($1,'active')",[users[i]]);
   await owner.query("INSERT INTO account_platform.sessions(id,account_id,token_hash,expires_at) VALUES ($1,$2,$3,now()+interval '1 hour')",[sessions[i],users[i],createHash("sha256").update(tokens[i]).digest("hex")]);
  }
  for(const format of ["png","jpeg","webp"] as const) {
   const bytes=await sharp({create:{width:12,height:10,channels:3,background:"blue"}}).toFormat(format).toBuffer();
   const intent={commandId:randomUUID(),title:"Synthetic "+format,originalName:`synthetic-${format}.${format}`,mimeType:`image/${format}`,byteSize:bytes.length,sha256:createHash("sha256").update(bytes).digest("hex")};
   expect((await request.post(endpoint,{data:intent})).status()).toBe(403);
   expect((await request.post(endpoint,{headers:{Origin:headers().Origin},data:intent})).status()).toBe(401);
   const started=await request.post(endpoint,{headers:headers(),data:intent});expect(started.status()).toBe(200);
   const result=await started.json(); uploads.push(result.uploadId);
   expect(await (await request.post(endpoint,{headers:headers(),data:intent})).json()).toEqual(result);
   const path=endpoint+"?uploadId="+result.uploadId;
   const pending=await (await request.get(endpoint,{headers:headers()})).json();
   expect(pending.items).toContainEqual({uploadId:result.uploadId,title:intent.title,mimeType:intent.mimeType,byteSize:bytes.length,sha256:intent.sha256});
   expect(JSON.stringify(pending)).not.toContain("object_key");
   expect(await (await request.get(endpoint,{headers:headers(1)})).json()).toEqual({items:[],nextCursor:null});
   expect((await request.get(endpoint+"?after=bad",{headers:headers()})).status()).toBe(400);

   expect(await (await request.get(path,{headers:headers()})).json()).toMatchObject({state:"pending",mediaId:null});
   expect((await request.get(path,{headers:headers(1)})).status()).toBe(403);
   expect((await request.get(path+"&uploadId="+result.uploadId,{headers:headers()})).status()).toBe(400);
   const put=(data:Buffer,i=0)=>request.put(path,{headers:{...headers(i),"Content-Type":"application/octet-stream"},data});
   expect((await put(bytes,1)).status()).toBe(403);
   // The Playwright server permits 300000 bytes. A smaller malformed body fails validation.
   expect((await put(Buffer.alloc(100001))).status()).toBe(400);
   expect((await put(Buffer.alloc(300001))).status()).toBe(413);
   expect((await put(Buffer.from("invalid"))).status()).toBe(400);
   const responses=await Promise.all([put(bytes),put(bytes)]);
   expect(responses.map(r=>r.status())).toEqual([200,200]);
   const completed=await responses[0].json();expect(await responses[1].json()).toEqual(completed);
   const status=await request.get(path,{headers:headers()});expect(status.headers()["cache-control"]).toBe("no-store");
   expect(await status.json()).toEqual({uploadId:result.uploadId,mediaId:completed.mediaId,state:"completed"});
   const previewPath="/api/media/preview/"+completed.mediaId;
   const preview=await request.get(previewPath,{headers:headers()});expect(preview.status()).toBe(200);
   expect(preview.headers()["content-type"]).toBe("image/webp");expect(preview.headers()["cache-control"]).toContain("no-store");
   expect(preview.headers()["cross-origin-resource-policy"]).toBe("same-origin");
   const metadata=await sharp(await preview.body()).metadata();expect(metadata.format).toBe("webp");expect(metadata.width).toBeLessThanOrEqual(8);expect(metadata.height).toBeLessThanOrEqual(8);expect(metadata.exif).toBeUndefined();
   expect((await request.get(previewPath,{headers:headers(1)})).status()).toBe(404);
   expect((await request.get(previewPath)).status()).toBe(401);
   expect((await request.get(previewPath,{headers:{...headers(),Origin:"https://foreign.invalid"}})).status()).toBe(403);
   expect((await request.get(previewPath,{headers:{...headers(),Range:"bytes=0-1"}})).status()).toBe(416);
   expect((await request.get(previewPath+"?raw=true",{headers:headers()})).status()).toBe(400);
   const duplicatePath=path+"&duplicates=true";
   const candidates=await request.get(duplicatePath,{headers:headers()});
   expect(candidates.status()).toBe(200);expect(candidates.headers()["cache-control"]).toBe("no-store");
   expect(await candidates.json()).toEqual({items:[{mediaId:completed.mediaId,title:intent.title,mimeType:intent.mimeType}],nextCursor:null});
   expect((await request.get(duplicatePath,{headers:headers(1)})).status()).toBe(403);
   for(const suffix of ["&after=bad","&duplicates=true","&unknown=x"]) expect((await request.get(duplicatePath+suffix,{headers:headers()})).status()).toBe(400);
   expect(await (await request.get(duplicatePath+"&after="+completed.mediaId,{headers:headers()})).json()).toEqual({items:[],nextCursor:null});
   const foreign=await request.post(endpoint,{headers:headers(1),data:{...intent,commandId:randomUUID()}});
   expect(foreign.status()).toBe(200);const foreignId=(await foreign.json()).uploadId;uploads.push(foreignId);
   expect(await (await request.get(endpoint+"?uploadId="+foreignId+"&duplicates=true",{headers:headers(1)})).json()).toEqual({items:[],nextCursor:null});
   expect((await request.delete(endpoint+"?uploadId="+foreignId,{headers:headers(1)})).status()).toBe(200);
   const reuseStart=await request.post(endpoint,{headers:headers(),data:{...intent,commandId:randomUUID()}});
   expect(reuseStart.status()).toBe(200);const reuseId=(await reuseStart.json()).uploadId;uploads.push(reuseId);
   const reusePath=endpoint+"?uploadId="+reuseId;
   const choice={mediaId:completed.mediaId,confirmed:true};
   expect((await request.patch(reusePath,{headers:headers(),data:{...choice,confirmed:false}})).status()).toBe(400);
   expect((await request.patch(reusePath,{headers:headers(1),data:choice})).status()).toBe(403);
   expect((await request.patch(reusePath,{headers:{Cookie:headers().Cookie},data:choice})).status()).toBe(403);
   for(let i=0;i<2;i++){
    const reused=await request.patch(reusePath,{headers:headers(),data:choice});expect(reused.status()).toBe(200);
    expect(await reused.json()).toEqual({uploadId:reuseId,mediaId:completed.mediaId,state:"reused"});
   }
   expect(await (await request.get(reusePath,{headers:headers()})).json()).toEqual({uploadId:reuseId,mediaId:completed.mediaId,state:"reused"});
   expect((await request.put(reusePath,{headers:{...headers(),"Content-Type":"application/octet-stream"},data:bytes})).status()).toBe(409);
   const unused=(await owner.query("SELECT object_key FROM media_library.upload_items WHERE id=$1",[reuseId])).rows[0];
   const missing=await request.get("http://127.0.0.1:55435/object/media/"+unused.object_key,{headers:storageHeaders});
   expect(missing.ok()).toBe(false);
   expect((await owner.query("SELECT count(*)::int AS n FROM media_library.media WHERE uploaded_by=$1 AND mime_type=$2",[users[0],intent.mimeType])).rows[0].n).toBe(1);
   const separateStart=await request.post(endpoint,{headers:headers(),data:{...intent,commandId:randomUUID()}});
   expect(separateStart.status()).toBe(200);const separateId=(await separateStart.json()).uploadId;uploads.push(separateId);
   const separatePath=endpoint+"?uploadId="+separateId;
   const separateChoice={mode:"separate",confirmed:true};
   expect((await request.put(separatePath,{headers:{...headers(),"Content-Type":"application/octet-stream"},data:bytes})).status()).toBe(409);
   const blockedKey=(await owner.query("SELECT object_key FROM media_library.upload_items WHERE id=$1",[separateId])).rows[0].object_key;
   expect((await request.get("http://127.0.0.1:55435/object/media/"+blockedKey,{headers:storageHeaders})).ok()).toBe(false);
   expect((await request.patch(separatePath,{headers:headers(1),data:separateChoice})).status()).toBe(403);
   expect((await request.patch(separatePath,{headers:headers(),data:{mode:"separate"}})).status()).toBe(400);
   for(let i=0;i<2;i++) expect(await (await request.patch(separatePath,{headers:headers(),data:separateChoice})).json()).toEqual({uploadId:separateId,mediaId:null,state:"pending",separate:true});
   expect((await request.patch(separatePath,{headers:headers(),data:choice})).status()).toBe(409);
   const separatePut=await request.put(separatePath,{headers:{...headers(),"Content-Type":"application/octet-stream"},data:bytes});
   expect(separatePut.status()).toBe(200);const separateMedia=(await separatePut.json()).mediaId;
   expect(separateMedia).not.toBe(completed.mediaId);
   expect(await (await request.get(separatePath,{headers:headers()})).json()).toEqual({uploadId:separateId,mediaId:separateMedia,state:"completed",separate:true});
   expect((await request.patch(separatePath,{headers:headers(),data:separateChoice})).status()).toBe(200);
   const separateKey=(await owner.query("SELECT object_key FROM app_internal.binary_objects WHERE resource_id=$1",[separateMedia])).rows[0].object_key;
   expect(await (await request.get("http://127.0.0.1:55435/object/media/"+separateKey,{headers:storageHeaders})).body()).toEqual(bytes);
   expect((await owner.query("SELECT count(*)::int AS n FROM account_platform.resource_grants WHERE resource_id=$1",[separateMedia])).rows[0].n).toBe(0);
   const binary=(await owner.query("SELECT object_key FROM app_internal.binary_objects WHERE resource_id=$1",[completed.mediaId])).rows[0];
   const stored=await request.get("http://127.0.0.1:55435/object/media/"+binary.object_key,{headers:storageHeaders});
   expect(await stored.body()).toEqual(bytes);
   expect((await (await request.get(endpoint,{headers:headers()})).json()).items).toEqual([]);

  }
  const gallery=await request.get("/api/media/list",{headers:headers()});expect(gallery.status()).toBe(200);
  expect(gallery.headers()["cache-control"]).toBe("no-store");
  const galleryData=await gallery.json();expect(galleryData.media).toHaveLength(6);expect(galleryData.nextCursor).toBeNull();
  expect(Object.keys(galleryData.media[0]).sort()).toEqual(["id","title","mimeType","createdAt","byteSize","timelineDate","timelineMissing","capturedAt","accessRole","canDownload"].sort());
  expect(galleryData.media[0]).toMatchObject({accessRole:"owner",canDownload:true});
  expect(galleryData.media.every((item:{timelineDate:string|null;timelineMissing:boolean})=>item.timelineMissing===(item.timelineDate===null))).toBe(true);
  expect(await (await request.get("/api/media/list",{headers:headers(1)})).json()).toEqual({media:[],nextCursor:null});
  for(const query of ["?after=bad","?after=","?after=a&after=b","?limit=100"]){expect((await request.get("/api/media/list"+query,{headers:headers()})).status()).toBe(400);}
  expect((await request.get("/api/media/list",{headers:{...headers(),Cookie:headers().Cookie+"; "+headers().Cookie}})).status()).toBe(401);
  const detailPath="/api/media/detail/"+galleryData.media[0].id;
  const detail=await request.get(detailPath,{headers:headers()});
  expect(detail.status()).toBe(200);
  expect(detail.headers()["cache-control"]).toBe("no-store");
  const detailMedia=(await detail.json()).media;
  expect(Object.keys(detailMedia).sort()).toEqual(["id","title","originalName","description","mimeType","createdAt","updatedAt","version","sharingVersion","byteSize","edit","canDownloadOriginal","memoryDate","favorite","tags"].sort());
  expect(detailMedia).toMatchObject({id:galleryData.media[0].id,title:galleryData.media[0].title,description:null,version:"2",byteSize:galleryData.media[0].byteSize,edit:{spaceId:null}});
  expect(new Date(detailMedia.createdAt).toISOString()).toBe(detailMedia.createdAt);
  const foreignDetail=await request.get(detailPath,{headers:headers(1)});
  const missingDetail=await request.get("/api/media/detail/"+randomUUID(),{headers:headers(1)});
  expect(foreignDetail.status()).toBe(404);expect(missingDetail.status()).toBe(404);
  expect(await foreignDetail.json()).toEqual(await missingDetail.json());
  expect((await request.get(detailPath)).status()).toBe(401);
  expect((await request.get(detailPath+"?raw=true",{headers:headers()})).status()).toBe(400);
  expect((await request.get("/api/media/detail/bad",{headers:headers()})).status()).toBe(400);
  expect((await request.get(detailPath,{headers:{...headers(),Origin:"https://else.example"}})).status()).toBe(403);
  expect((await request.get(detailPath,{headers:{...headers(),Cookie:headers().Cookie+"; "+headers().Cookie}})).status()).toBe(401);
  const metadataCommand={commandId:randomUUID(),spaceId:null,version:"2",title:"Updated metadata",description:"Synthetic description"};
  const changed=await request.patch(detailPath,{headers:headers(),data:metadataCommand});
  expect(changed.status()).toBe(200);
  expect(await changed.json()).toEqual({mediaId:galleryData.media[0].id});
  expect((await request.patch(detailPath,{headers:headers(),data:metadataCommand})).status()).toBe(200);
  expect((await (await request.get(detailPath,{headers:headers()})).json()).media).toMatchObject({title:"Updated metadata",description:"Synthetic description",version:"3"});
  expect((await request.patch(detailPath,{headers:headers(),data:{...metadataCommand,commandId:randomUUID()}})).status()).toBe(409);
  expect((await request.patch(detailPath,{headers:headers(),data:{...metadataCommand,title:"Conflicting retry"}})).status()).toBe(400);
  expect((await request.patch(detailPath,{headers:headers(),data:{...metadataCommand,version:2}})).status()).toBe(400);
  expect((await request.patch(detailPath,{headers:headers(),data:{...metadataCommand,originalKey:"bad"}})).status()).toBe(400);
  expect((await request.patch(detailPath,{headers:headers(),data:{...metadataCommand,description:"x".repeat(17000)}})).status()).toBe(413);
  expect((await request.patch(detailPath,{headers:headers(1),data:{...metadataCommand,commandId:randomUUID(),version:"2"}})).status()).toBe(403);
  expect((await request.patch(detailPath,{headers:{Cookie:headers().Cookie},data:metadataCommand})).status()).toBe(403);
  expect((await request.patch(detailPath,{headers:{Origin:"http://127.0.0.1:3103"},data:metadataCommand})).status()).toBe(401);
  expect(detailMedia.memoryDate).toBeNull();
  const dateCommand={commandId:randomUUID(),spaceId:null,version:"3",memoryDate:"2024-02-29"};
  for(const memoryDate of ["2023-02-29","0000-01-01","2024-02-29T00:00:00Z"])
    expect((await request.patch(detailPath,{headers:headers(),data:{...dateCommand,memoryDate}})).status()).toBe(400);
  expect((await request.patch(detailPath,{headers:headers(1),data:dateCommand})).status()).toBe(403);
  for(let i=0;i<2;i++) expect((await request.patch(detailPath,{headers:headers(),data:dateCommand})).status()).toBe(200);
  expect((await (await request.get(detailPath,{headers:headers()})).json()).media).toMatchObject({memoryDate:"2024-02-29",version:"4"});
  expect((await request.patch(detailPath,{headers:headers(),data:{...dateCommand,commandId:randomUUID()}})).status()).toBe(409);
  expect((await request.patch(detailPath,{headers:headers(),data:{...dateCommand,commandId:randomUUID(),version:"4",memoryDate:null}})).status()).toBe(200);
  expect((await (await request.get(detailPath,{headers:headers()})).json()).media).toMatchObject({memoryDate:null,version:"5"});
  const previewPath="/api/media/preview?mediaId="+galleryData.media[0].id;
  const preview=await request.get(previewPath,{headers:headers()});
  expect(preview.status()).toBe(200);
  expect(preview.headers()).toMatchObject({"cache-control":"no-store","content-type":"image/webp","cross-origin-resource-policy":"same-origin"});
  const thumbnail=await sharp(await preview.body()).metadata();
  expect(thumbnail).toMatchObject({format:"webp",width:8,height:7});
  expect(thumbnail.exif).toBeUndefined();
  const viewerPath="/api/media/view/"+galleryData.media[0].id;
  const viewer=await request.get(viewerPath,{headers:headers()});
  expect(viewer.status()).toBe(200);
  expect(viewer.headers()).toMatchObject({"cache-control":"no-store","content-type":"image/webp"});
  const large=await sharp(await viewer.body()).metadata();
  expect(large).toMatchObject({format:"webp",width:12,height:10});
  expect(large.exif).toBeUndefined();
  expect(large.icc).toBeUndefined();
  expect((await request.get(viewerPath,{headers:headers(1)})).status()).toBe(404);
  expect((await request.get(viewerPath)).status()).toBe(401);
  const foreignPreview=await request.get(previewPath,{headers:headers(1)});
  const missingPreview=await request.get("/api/media/preview?mediaId="+randomUUID(),{headers:headers(1)});
  expect(foreignPreview.status()).toBe(404);expect(missingPreview.status()).toBe(404);
  expect(await foreignPreview.json()).toEqual(await missingPreview.json());
  expect((await request.get(previewPath,{headers:{...headers(),Origin:"https://else.example"}})).status()).toBe(403);
  expect((await request.get(previewPath)).status()).toBe(401);
  const additional=(await owner.query("SELECT app_internal.register_media($1,gen_random_uuid(),'Synthetic page','image/png','media',gen_random_uuid(),3,repeat('b',64)) AS id FROM generate_series(1,52)",[createHash("sha256").update(tokens[0]).digest("hex")])).rows.map(row=>row.id);
  const galleryFirst=await (await request.get("/api/media/list",{headers:headers()})).json();expect(galleryFirst.media).toHaveLength(50);
  const galleryLast=await (await request.get("/api/media/list?after="+galleryFirst.nextCursor,{headers:headers()})).json();expect(galleryLast.media).toHaveLength(8);expect(galleryLast.nextCursor).toBeNull();
  expect(new Set([...galleryFirst.media,...galleryLast.media].map((row:{id:string})=>row.id))).toEqual(new Set([...additional,...galleryData.media.map((row:{id:string})=>row.id)]));
  const cancelled=await request.post(endpoint,{headers:headers(),data:{commandId:randomUUID(),title:"Cancel synthetic",originalName:"cancel.png",mimeType:"image/png",byteSize:3,sha256:"a".repeat(64)}});
  const cancelId=(await cancelled.json()).uploadId;uploads.push(cancelId);
  const cancelPath=endpoint+"?uploadId="+cancelId;
  expect((await request.delete(cancelPath,{headers:headers(1)})).status()).toBe(403);
  expect((await request.delete(cancelPath,{headers:{Cookie:headers().Cookie}})).status()).toBe(403);
  expect((await request.delete(cancelPath,{headers:headers(),data:{confirm:true}})).status()).toBe(400);
  for(let i=0;i<2;i++) expect((await request.delete(cancelPath,{headers:headers()})).status()).toBe(200);
  expect(await (await request.get(cancelPath,{headers:headers()})).json()).toEqual({uploadId:cancelId,mediaId:null,state:"cancelled"});
  expect((await request.put(cancelPath,{headers:{...headers(),"Content-Type":"application/octet-stream"},data:Buffer.from("bad")})).status()).toBe(403);
  expect((await request.delete(endpoint+"?uploadId="+uploads[0],{headers:headers()})).status()).toBe(409);
  expect((await (await request.get(endpoint,{headers:headers()})).json()).items).toEqual([]);
  const extra=(await owner.query("SELECT app_internal.begin_media_upload($1,gen_random_uuid(),'Synthetic page '||n,'image/png',3,repeat('a',64)) AS id FROM generate_series(1,52) n",[createHash("sha256").update(tokens[0]).digest("hex")])).rows.map(row=>row.id);
  uploads.push(...extra);
  const page1=await (await request.get(endpoint,{headers:headers()})).json();
  expect(page1.items).toHaveLength(50);expect(page1.nextCursor).toBeTruthy();
  const page2=await (await request.get(endpoint+"?after="+page1.nextCursor,{headers:headers()})).json();
  expect(page2.items).toHaveLength(2);expect(page2.nextCursor).toBeNull();
  expect(new Set([...page1.items,...page2.items].map((row:{uploadId:string})=>row.uploadId))).toEqual(new Set(extra));
  await owner.query("UPDATE account_platform.sessions SET revoked_at=clock_timestamp() WHERE id=$1",[sessions[0]]);
  expect((await request.get(endpoint+"?uploadId="+uploads[0],{headers:headers()})).status()).toBe(401);
  expect((await request.get(endpoint+"?uploadId="+uploads[0]+"&duplicates=true",{headers:headers()})).status()).toBe(401);
  expect((await request.get(endpoint,{headers:headers()})).status()).toBe(401);
  expect((await request.get("/api/media/list",{headers:headers()})).status()).toBe(401);
  expect((await request.get("/api/media/preview/"+galleryData.media[0].id,{headers:headers()})).status()).toBe(401);
  expect((await request.get(previewPath,{headers:headers()})).status()).toBe(401);
  expect((await request.get(viewerPath,{headers:headers()})).status()).toBe(401);
  expect((await request.get(detailPath,{headers:headers()})).status()).toBe(401);
 } finally {
  const keys=(await owner.query("SELECT object_key FROM media_library.upload_items WHERE id=ANY($1::uuid[])",[uploads])).rows.map(r=>r.object_key);
  if(keys.length) expect((await request.delete("http://127.0.0.1:55435/object/media",{headers:storageHeaders,data:{prefixes:keys}})).status()).toBe(200);
  await owner.query("UPDATE account_platform.sessions SET revoked_at=clock_timestamp() WHERE account_id=ANY($1::uuid[]) AND revoked_at IS NULL",[users]);
  await owner.end();
 }
});
