import { test, expect } from "@playwright/test";
import { createHash, randomBytes, randomUUID } from "node:crypto";
import { readFileSync } from "node:fs";
import { Pool } from "pg";

test("M02 picker pages current ACL-readable media and ready variants only", async ({ request }) => {
  const db = new Pool({ host: "127.0.0.1", port: 55432, database: process.env.OURSPACE_E2E_DATABASE ?? "ourspace", user: "ourspace_owner", password: readFileSync(".local/db-password", "utf8").trim(), max: 1 });
  const users = [randomUUID(), randomUUID(), randomUUID()];
  const sessions = users.map(() => randomUUID());
  const tokens = users.map(() => randomBytes(32).toString("base64url"));
  const headers = (index = 0) => ({ Origin: "http://127.0.0.1:3103", Cookie: `ourspace_session=${sessions[index]}:${tokens[index]}` });
  const hash = (index: number) => createHash("sha256").update(tokens[index]).digest("hex");
  const media = new Map<string, string>();
  try {
    for (let index = 0; index < users.length; index++) {
      await db.query("INSERT INTO account_platform.accounts(id,state) VALUES ($1,'active')", [users[index]]);
      await db.query("INSERT INTO account_platform.sessions(id,account_id,token_hash,expires_at) VALUES ($1,$2,$3,now()+interval '1 hour')", [sessions[index], users[index], hash(index)]);
    }
    for (const [key, owner, title] of [
      ["shared", 0, "Picker shared synthetic"],
      ["revoked", 0, "Picker revoked synthetic"],
      ["trash", 0, "Picker trash synthetic"],
      ["private", 2, "Picker foreign private synthetic"],
    ] as const) {
      media.set(key, (await db.query("SELECT app_internal.register_media($1,gen_random_uuid(),$2,'image/png','media',gen_random_uuid(),12,repeat('a',64)) AS id", [hash(owner), title])).rows[0].id);
    }

    const invitation = randomUUID(), space = randomUUID();
    await db.query("BEGIN");
    await db.query("INSERT INTO account_platform.pairing_invitations(id,creator_id,token_hash) VALUES ($1,$2,$3)", [invitation, users[0], createHash("sha256").update(randomBytes(32)).digest("hex")]);
    await db.query("UPDATE account_platform.pairing_invitations SET state='awaiting_confirmation',accepted_by=$2,accepted_at=clock_timestamp() WHERE id=$1", [invitation, users[1]]);
    await db.query("UPDATE account_platform.pairing_invitations SET state='consumed',confirmed_at=clock_timestamp(),ended_at=clock_timestamp() WHERE id=$1", [invitation]);
    await db.query("INSERT INTO account_platform.couple_spaces(id,invitation_id) VALUES ($1,$2)", [space, invitation]);
    await db.query("INSERT INTO account_platform.couple_memberships(space_id,account_id,slot) VALUES ($1,$2,1),($1,$3,2)", [space, users[0], users[1]]);
    const sharedGrant = randomUUID(), revokedGrant = randomUUID();
    await db.query("INSERT INTO account_platform.resource_grants(id,resource_id,granted_by,grantee_id,space_id,role) VALUES ($1,$2,$3,$4,$5,'viewer'),($6,$7,$3,$4,$5,'viewer')", [sharedGrant, media.get("shared"), users[0], users[1], space, revokedGrant, media.get("revoked")]);
    await db.query("UPDATE account_platform.resource_grants SET revoked_at=clock_timestamp() WHERE id=$1", [revokedGrant]);
    await db.query("COMMIT");

    const sharedMedia = media.get("shared")!;
    const variant = randomUUID();
    const source = (await db.query("SELECT id FROM app_internal.binary_objects WHERE resource_id=$1 AND purpose='original'", [sharedMedia])).rows[0].id;
    await db.query("INSERT INTO media_library.media_variants(id,media_id,source_binary_id,created_by,begin_command_id,expected_media_version,recipe,mime_type,state,byte_size,sha256,ready_at) VALUES ($1,$2,$3,$4,$5,1,'{}','image/jpeg','ready',8,repeat('b',64),clock_timestamp())", [variant, sharedMedia, source, users[0], randomUUID()]);
    await db.query("INSERT INTO app_internal.binary_objects(id,resource_id,purpose,bucket,object_key,byte_size,sha256) VALUES ($1,$2,'variant','media',gen_random_uuid(),8,repeat('b',64))", [variant, sharedMedia]);

    const trashed = await request.post("/api/media/trash", { headers: headers(0), data: { commandId: randomUUID(), mediaId: media.get("trash"), version: "1", confirmed: true } });
    expect(trashed.status()).toBe(200);
    expect((await request.get("/api/media/picker")).status()).toBe(401);
    expect((await request.get("/api/media/picker?after=bad&after=again", { headers: headers(1) })).status()).toBe(400);
    expect((await request.get("/api/media/picker?unknown=true", { headers: headers(1) })).status()).toBe(400);

    const response = await request.get("/api/media/picker?q=shared", { headers: headers(1) });
    expect(response.status()).toBe(200);
    expect(response.headers()["cache-control"]).toContain("no-store");
    const result = await response.json();
    expect(result.media).toHaveLength(1);
    expect(result.media[0]).toMatchObject({ id: sharedMedia, title: "Picker shared synthetic" });
    expect(result.media[0].variants).toEqual([{ id: variant, sourceVariantId: null, mimeType: "image/jpeg", byteSize: "8", createdAt: expect.any(String) }]);
    expect(JSON.stringify(result)).not.toMatch(/bucket|object_key|sha256|recipe|consumer/i);
    expect(JSON.stringify(result)).not.toContain(media.get("private"));
    expect(JSON.stringify(result)).not.toContain(media.get("revoked"));
    expect(JSON.stringify(result)).not.toContain(media.get("trash"));
    const privateOwnerPage = await (await request.get("/api/media/picker", { headers: headers(2) })).json();
    expect(privateOwnerPage.media.map((item: { id: string }) => item.id)).toEqual([media.get("private")]);

    await db.query("UPDATE account_platform.resource_grants SET revoked_at=clock_timestamp() WHERE id=$1", [sharedGrant]);
    expect((await (await request.get("/api/media/picker", { headers: headers(1) })).json()).media).toEqual([]);
  } finally {
    await db.query("UPDATE account_platform.sessions SET revoked_at=coalesce(revoked_at,clock_timestamp()) WHERE account_id=ANY($1::uuid[])", [users]);
    await db.end();
  }
});
