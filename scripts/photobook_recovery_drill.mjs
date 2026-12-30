/** M01 AC-70: destructive recovery of newly generated synthetic fixtures only.
 * No existing database, bucket, remote URL or production credentials are accepted.
 * Run after the local DB/Storage and the production test build are ready.
 */
import assert from "node:assert/strict";
import { execFileSync } from "node:child_process";
import { randomBytes, randomUUID } from "node:crypto";
import { mkdirSync, mkdtempSync, writeFileSync } from "node:fs";
import { resolve } from "node:path";
import sharp from "sharp";
import { sha256 } from "./local_recovery_artifact.mjs";
import { seedMediaRecovery, verifyMediaRecovery } from "./media_recovery_fixture.mjs";
import { runLocalRecovery } from "./local_recovery_drill.mjs";

mkdirSync(".local", { recursive: true });
const directory = mkdtempSync(resolve(".local", "m01-recovery-"));

async function seedFixture(db, {bucket, storage, storageKeys}) {
  const actors = [0, 1].map(() => ({ id: randomUUID(), session: randomUUID(), token: randomBytes(32).toString("base64url") }));
  for (const actor of actors) {
    actor.hash = sha256(Buffer.from(actor.token));
    await db.query("INSERT INTO account_platform.accounts(id,state) VALUES ($1,'active')", [actor.id]);
    await db.query("INSERT INTO account_platform.sessions(id,account_id,token_hash,expires_at) VALUES ($1,$2,$3,clock_timestamp()+interval '1 hour')", [actor.session, actor.id, actor.hash]);
  }
  const expired = { session: randomUUID(), token: randomBytes(32).toString("base64url") };
  await db.query("INSERT INTO account_platform.sessions(id,account_id,token_hash,created_at,expires_at) VALUES ($1,$2,$3,clock_timestamp()-interval '2 hours',clock_timestamp()-interval '1 hour')",
    [expired.session, actors[0].id, sha256(Buffer.from(expired.token))]);
  const invitation = randomUUID();
  const space = randomUUID();
  await db.query("BEGIN");
  await db.query("INSERT INTO account_platform.pairing_invitations(id,creator_id,token_hash) VALUES ($1,$2,$3)", [invitation, actors[0].id, sha256(randomBytes(32))]);
  await db.query("UPDATE account_platform.pairing_invitations SET state='awaiting_confirmation',accepted_by=$2,accepted_at=clock_timestamp() WHERE id=$1", [invitation, actors[1].id]);
  await db.query("UPDATE account_platform.pairing_invitations SET state='consumed',confirmed_at=clock_timestamp(),ended_at=clock_timestamp() WHERE id=$1", [invitation]);
  await db.query("INSERT INTO account_platform.couple_spaces(id,invitation_id) VALUES ($1,$2)", [space, invitation]);
  await db.query("INSERT INTO account_platform.couple_memberships(space_id,account_id,slot) VALUES ($1,$2,1),($1,$3,2)", [space, actors[0].id, actors[1].id]);
  await db.query("COMMIT");
  const samples = [];
  for (const project of ["desktop", "mobile"]) {
    for (const [actorIndex, actor] of actors.entries()) {
      const title = `Recovered ${project} ${actorIndex}`;
      const bookId = (await db.query("SELECT app_internal.register_photobook($1,$2,$3,NULL,'portrait') AS id", [actor.hash, randomUUID(), title])).rows[0].id;
      const pageId = (await db.query("SELECT id FROM photobooks.pages WHERE book_id=$1", [bookId])).rows[0].id;
      const body = `Confirmed text ${project} ${actorIndex}`;
      const textId = randomUUID();
      await db.query("UPDATE photobooks.pages SET content=$2::jsonb WHERE id=$1", [pageId, JSON.stringify({ elements: [{ id: textId, type: "text", text: body }] })]);
      const pageVersion = async () => (await db.query("SELECT version FROM photobooks.pages WHERE id=$1", [pageId])).rows[0].version;
      const stickerId = randomUUID();
      await db.query("SELECT app_internal.add_photobook_page_sticker($1,$2,$3,$4,$5,$6,'✨',true)", [actor.hash, randomUUID(), bookId, pageId, await pageVersion(), stickerId]);
      const bytes = await sharp({ create: { width: 32, height: 32, channels: 3, background: { r: 50 + actorIndex * 100, g: 80, b: 180 } } }).png().toBuffer();
      const originalKey = randomUUID();
      const variantKey = randomUUID();
      for (const objectKey of [originalKey, variantKey]) {
        assert.ok((await storage(`object/${bucket}/${objectKey}`, "POST", bytes)).ok);
        storageKeys.push(objectKey);
      }
      const mediaId = (await db.query("SELECT app_internal.register_media($1,$2,'Recovery image','image/png',$3,$4,$5,$6) AS id", [actor.hash, randomUUID(), bucket, originalKey, bytes.length, sha256(bytes)])).rows[0].id;
      const originalId = (await db.query("SELECT id FROM app_internal.binary_objects WHERE resource_id=$1 AND purpose='original'", [mediaId])).rows[0].id;
      const variantId = randomUUID();
      await db.query(`INSERT INTO media_library.media_variants(id,media_id,source_binary_id,created_by,begin_command_id,expected_media_version,recipe,mime_type,state,byte_size,sha256,ready_at)
        VALUES ($1,$2,$3,$4,$5,1,'{}','image/png','ready',$6,$7,clock_timestamp())`, [variantId, mediaId, originalId, actor.id, randomUUID(), bytes.length, sha256(bytes)]);
      await db.query("INSERT INTO app_internal.binary_objects(id,resource_id,purpose,bucket,object_key,byte_size,sha256) VALUES ($1,$2,'variant',$3,$4,$5,$6)", [variantId, mediaId, bucket, variantKey, bytes.length, sha256(bytes)]);
      const imageId = randomUUID();
      await db.query("SELECT app_internal.place_photobook_page_media($1,$2,$3,$4,$5,$6,$7,$8,true)", [actor.hash, randomUUID(), bookId, pageId, await pageVersion(), imageId, mediaId, variantId]);
      const bookVersion = (await db.query("SELECT version FROM photobooks.photobooks WHERE id=$1", [bookId])).rows[0].version;
      await db.query("SELECT app_internal.publish_photobook($1,$2,$3,$4,true)", [actor.hash, randomUUID(), bookId, bookVersion]);
      // Real historical grant, then revoke it before the recovery point.
      await db.query("INSERT INTO account_platform.resource_grants(id,resource_id,granted_by,grantee_id,space_id,role) VALUES ($1,$2,$3,$4,$5,'editor')", [randomUUID(), bookId, actor.id, actors[1 - actorIndex].id, space]);
      await db.query("UPDATE account_platform.resource_grants SET revoked_at=clock_timestamp() WHERE resource_id=$1", [bookId]);
      samples.push({ project, actorIndex, bookId, pageId, title, body, textId, stickerId, imageId, mediaId, variantId, imageSha256: sha256(bytes) });
    }
  }
  const media = await seedMediaRecovery(db, { actors, space, sample: samples[0], bucket, storage, storageKeys });
  return { actors, expired, samples, media };
}

async function verify({db,fixture,target,storage,bucket,sourceCommit,sourceFiles,artifactSha256,result}){
  await verifyMediaRecovery(db, fixture, { storage, bucket });
  const fixturePath = resolve(directory, "browser-fixture.json");
  writeFileSync(fixturePath, JSON.stringify({ ...fixture, database: target }), { flag: "wx", mode: 0o600 });
  const browserEnv = { ...process.env, OURSPACE_E2E_DATABASE: target, OURSPACE_RECOVERY_FIXTURE: fixturePath };
  delete browserEnv.OURSPACE_E2E_DATABASE_URL;
  execFileSync(process.execPath, ["node_modules/@playwright/test/cli.js", "test", "--config", "config/playwright/recovery.config.ts"], {
    windowsHide: true, stdio: "inherit", timeout: 240000,
    env: browserEnv,
  });
  writeFileSync(resolve(directory, "result.json"), JSON.stringify({ sourceCommit, sourceFiles, artifactSha256, ...result, corruptRejected: true, replayRejected: true, browser: "desktop/mobile passed" }, null, 2), { flag: "wx", mode: 0o600 });
  console.log(`M01 recovery drill PASS: ${JSON.stringify(result)}; evidence ${directory}`);
}

await runLocalRecovery({
  moduleName: "m01", directory, seedFixture, verify,
  files: [
    "scripts/photobook_recovery_drill.mjs", "scripts/media_recovery_fixture.mjs",
    "config/playwright/recovery.config.ts", "config/playwright/media.global-setup.ts",
    "e2e/photobooks/recovery/backup.spec.ts",
    "src/modules/photobooks/service.server.ts", "src/modules/photobooks/service.test.ts",
  ],
});
