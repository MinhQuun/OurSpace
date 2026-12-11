import { test, expect } from "@playwright/test";
import { createHash, randomBytes, randomUUID } from "node:crypto";
import { readFileSync } from "node:fs";
import { Pool } from "pg";

test("M02 album metadata export pages current read permissions without private fields", async ({ request }) => {
  test.setTimeout(120_000);
  const db = new Pool({ host: "127.0.0.1", port: 55432, database: process.env.OURSPACE_E2E_DATABASE ?? "ourspace", user: "ourspace_owner", password: readFileSync(".local/db-password", "utf8").trim(), max: 1 });
  const users = [randomUUID(), randomUUID()];
  const sessions = users.map(() => randomUUID());
  const tokens = users.map(() => randomBytes(32).toString("base64url"));
  const headers = (index = 0) => ({ Origin: "http://127.0.0.1:3103", Cookie: `ourspace_session=${sessions[index]}:${tokens[index]}` });
  const hash = (index: number) => createHash("sha256").update(tokens[index]).digest("hex");
  const mediaIds: string[] = [];
  try {
    for (let index = 0; index < users.length; index++) {
      await db.query("INSERT INTO account_platform.accounts(id,state) VALUES ($1,'active')", [users[index]]);
      await db.query("INSERT INTO account_platform.sessions(id,account_id,token_hash,expires_at) VALUES ($1,$2,$3,now()+interval '1 hour')", [sessions[index], users[index], hash(index)]);
    }
    const album = (await db.query("SELECT app_internal.register_album($1,gen_random_uuid(),'Metadata export synthetic album',NULL) AS id", [hash(0)])).rows[0].id as string;
    const media = await db.query("SELECT app_internal.register_media($1,gen_random_uuid(),'Metadata item '||lpad(n::text,3,'0'),'image/png','media',gen_random_uuid(),12,repeat(md5(n::text),2)) AS id FROM generate_series(1,55) n ORDER BY n", [hash(0)]);
    mediaIds.push(...media.rows.map((row: { id: string }) => row.id));
    await db.query("INSERT INTO media_library.album_items(media_id,album_id) SELECT media_id,$1 FROM unnest($2::uuid[]) media_id", [album, mediaIds]);

    const invitation = randomUUID(), space = randomUUID();
    await db.query("BEGIN");
    await db.query("INSERT INTO account_platform.pairing_invitations(id,creator_id,token_hash) VALUES ($1,$2,$3)", [invitation, users[0], createHash("sha256").update(randomBytes(32)).digest("hex")]);
    await db.query("UPDATE account_platform.pairing_invitations SET state='awaiting_confirmation',accepted_by=$2,accepted_at=clock_timestamp() WHERE id=$1", [invitation, users[1]]);
    await db.query("UPDATE account_platform.pairing_invitations SET state='consumed',confirmed_at=clock_timestamp(),ended_at=clock_timestamp() WHERE id=$1", [invitation]);
    await db.query("INSERT INTO account_platform.couple_spaces(id,invitation_id) VALUES ($1,$2)", [space, invitation]);
    await db.query("INSERT INTO account_platform.couple_memberships(space_id,account_id,slot) VALUES ($1,$2,1),($1,$3,2)", [space, users[0], users[1]]);
    const albumGrant = randomUUID();
    await db.query("INSERT INTO account_platform.resource_grants(id,resource_id,granted_by,grantee_id,space_id,role) VALUES ($1,$2,$3,$4,$5,'viewer')", [albumGrant, album, users[0], users[1], space]);
    await db.query("INSERT INTO account_platform.resource_grants(id,resource_id,granted_by,grantee_id,space_id,role) SELECT gen_random_uuid(),media_id,$3,$4,$5,'viewer' FROM unnest($1::uuid[]) media_id WHERE media_id<>$2", [mediaIds, mediaIds[54], users[0], users[1], space]);
    await db.query("COMMIT");

    const trashed = await request.post("/api/media/trash", { headers: headers(0), data: { commandId: randomUUID(), mediaId: mediaIds[0], version: "1", confirmed: true } });
    expect(trashed.status()).toBe(200);

    const path = `/api/media/export/album-metadata?albumId=${album}`;
    expect((await request.get(path)).status()).toBe(401);
    expect((await request.get(path, { headers: { ...headers(1), Origin: "https://foreign.invalid" } })).status()).toBe(403);
    expect((await request.get(path + "&albumId=" + album, { headers: headers(1) })).status()).toBe(400);
    expect((await request.get(path + "&scope=all", { headers: headers(1) })).status()).toBe(400);

    const response = await request.get(path, { headers: headers(1) });
    expect(response.status()).toBe(200);
    expect(response.headers()["content-disposition"]).toContain("attachment;");
    expect(response.headers()["cache-control"]).toContain("no-store");
    const manifest = await response.json();
    expect(manifest).toMatchObject({ format: "our-space.media-album-metadata", version: 1, album: { id: album, title: "Metadata export synthetic album" } });
    expect(manifest.media).toHaveLength(53);
    expect(manifest.media[0]).toHaveProperty("id");
    expect(JSON.stringify(manifest)).not.toMatch(/gps|latitude|longitude|object_key|bucket|sha256|recipe|private field/i);
    expect(manifest.media.map((item: { id: string }) => item.id)).not.toContain(mediaIds[0]);
    expect(manifest.media.map((item: { id: string }) => item.id)).not.toContain(mediaIds[54]);

    const ownerManifest = await (await request.get(path, { headers: headers(0) })).json();
    expect(ownerManifest.media).toHaveLength(54);
    await db.query("UPDATE account_platform.resource_grants SET revoked_at=clock_timestamp() WHERE resource_id=$1 AND grantee_id=$2 AND revoked_at IS NULL", [mediaIds[1], users[1]]);
    const afterRevoke = await (await request.get(path, { headers: headers(1) })).json();
    expect(afterRevoke.media).toHaveLength(52);
    expect(afterRevoke.media.map((item: { id: string }) => item.id)).not.toContain(mediaIds[1]);
    await db.query("UPDATE account_platform.resource_grants SET revoked_at=clock_timestamp() WHERE id=$1", [albumGrant]);
    expect((await request.get(path, { headers: headers(1) })).status()).toBe(404);
  } finally {
    await db.query("UPDATE account_platform.sessions SET revoked_at=coalesce(revoked_at,clock_timestamp()) WHERE account_id=ANY($1::uuid[])", [users]);
    await db.end();
  }
});
