/** Extend the isolated Photobook drill with the source-side M02 §13.3 checks. */
import assert from "node:assert/strict";
import { randomUUID } from "node:crypto";
import sharp from "sharp";
import { sha256 } from "./local_recovery_artifact.mjs";

export async function seedMediaRecovery(db, { actors, space, sample, bucket, storage, storageKeys }) {
  const [a, b] = actors;
  const { mediaId } = sample;
  const albumIds = [];
  for (const title of ["Private album", "Shared album"]) {
    const album = await db.query(
      "SELECT app_internal.register_album($1,gen_random_uuid(),$2,NULL) AS id",
      [a.hash, title],
    );
    const id = album.rows[0].id;
    albumIds.push(id);
    await db.query("SELECT app_internal.add_media_to_album($1,gen_random_uuid(),$2,$3)", [a.hash, id, mediaId]);
  }
  await db.query(`SELECT app_internal.update_media_tags($1,gen_random_uuid(),$2,NULL,
      (SELECT version FROM media_library.media WHERE id=$2),ARRAY['recovered'])`, [a.hash, mediaId]);
  for (const id of [albumIds[1], mediaId]) {
    await db.query(`INSERT INTO account_platform.resource_grants
      (id,resource_id,granted_by,grantee_id,space_id,role)
      VALUES (gen_random_uuid(),$1,$2,$3,$4,'viewer')`, [id, a.id, b.id, space]);
  }
  // Save a different crop after publication. B's current reader must still resolve C1.
  const crop = await sharp({ create: { width: 32, height: 32, channels: 3,
    background: { r: 50, g: 80, b: 180 } } }).extract({ left: 0, top: 0, width: 16, height: 16 }).png().toBuffer();
  const cropKey = randomUUID(), cropId = randomUUID();
  assert.ok((await storage(`object/${bucket}/${cropKey}`, "POST", crop)).ok);
  storageKeys.push(cropKey);
  await db.query(`INSERT INTO media_library.media_variants
    (id,media_id,source_binary_id,created_by,begin_command_id,expected_media_version,recipe,mime_type,state,byte_size,sha256,ready_at)
    SELECT $1,media_id,source_binary_id,created_by,gen_random_uuid(),m.version,'{}','image/png','ready',$2,$3,clock_timestamp()
    FROM media_library.media_variants v JOIN media_library.media m ON m.id=v.media_id WHERE v.id=$4`,
    [cropId, crop.length, sha256(crop), sample.variantId]);
  await db.query(`INSERT INTO app_internal.binary_objects(id,resource_id,purpose,bucket,object_key,byte_size,sha256)
    VALUES ($1,$2,'variant',$3,$4,$5,$6)`, [cropId,mediaId,bucket,cropKey,crop.length,sha256(crop)]);
  await db.query(`INSERT INTO account_platform.resource_grants(id,resource_id,granted_by,grantee_id,space_id,role)
    VALUES(gen_random_uuid(),$1,$2,$3,$4,'viewer')`, [sample.bookId,a.id,b.id,space]);
  const published = (await db.query("SELECT pages FROM app_internal.read_photobook_source($1,$2,'current')", [b.hash,sample.bookId])).rows[0];
  assert.equal(published.pages[0].content.elements.find((e) => e.id === sample.imageId).variantId, sample.variantId);
  assert.ok(!JSON.stringify(published.pages).includes(cropId));
  await db.query("UPDATE account_platform.resource_grants SET revoked_at=clock_timestamp() WHERE resource_id=ANY($1::uuid[]) AND revoked_at IS NULL", [[mediaId,sample.bookId]]);
  const key = randomUUID();
  const bytes = Buffer.from("iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mP8/x8AAwMCAO+jRZkAAAAASUVORK5CYII=", "base64");
  assert.ok((await storage(`object/${bucket}/${key}`, "POST", bytes)).ok);
  storageKeys.push(key);
  const trashed = await db.query(
    "SELECT app_internal.register_media($1,gen_random_uuid(),'Recoverable','image/png',$2,$3,$4,$5) AS id",
    [a.hash, bucket, key, bytes.length, sha256(bytes)],
  );
  const other = trashed.rows[0].id;
  const receipt = await db.query("SELECT app_internal.trash_media($1,gen_random_uuid(),$2,1,true) AS id", [a.hash, other]);
  return {
    albumIds,
    other,
    cropId,
    cropKey,
    cropHash: sha256(crop),
    otherKey: key,
    otherHash: sha256(bytes),
    receipt: receipt.rows[0].id,
  };
}

export async function verifyMediaRecovery(db, fixture, { storage, bucket } = {}) {
  const [a, b] = fixture.actors;
  const { albumIds, other, receipt } = fixture.media;
  const { mediaId, pageId, variantId, imageSha256 } = fixture.samples[0];
  const readable = async (actor, id) => (await db.query(
    "SELECT app_internal.can_read_resource($1,$2) AS ok", [actor.hash, id],
  )).rows[0].ok;
  assert.equal(await readable(b, albumIds[0]), false);
  assert.equal(await readable(b, albumIds[1]), true);
  assert.equal(await readable(b, mediaId), false);
  assert.equal(await readable(a, mediaId), true);
  assert.equal(await readable(a, other), false);
  assert.equal((await db.query(`SELECT 1 FROM account_platform.trashed_items
    WHERE id=$1 AND expires_at-trashed_at=interval '30 days'`, [receipt])).rowCount, 1);
  await db.query("SELECT app_internal.restore_trashed_item($1,gen_random_uuid(),$2)", [a.hash, receipt]);
  assert.equal(await readable(a, other), true);
  assert.equal(await readable(b, other), false);
  assert.equal((await db.query(`SELECT 1 FROM media_library.album_items
    WHERE media_id=$1 AND album_id=ANY($2::uuid[])`, [mediaId, albumIds])).rowCount, 2);
  assert.equal((await db.query(`SELECT 1 FROM media_library.media_tags mt
    JOIN media_library.tags t ON t.id=mt.tag_id WHERE mt.media_id=$1 AND t.value='recovered'`, [mediaId])).rowCount, 1);
  assert.equal((await db.query(`SELECT 1 FROM app_internal.binary_objects
    WHERE resource_id=$1 AND sha256=$2 AND (purpose='original' OR (purpose='variant' AND id=$3))`,
    [mediaId, imageSha256, variantId])).rowCount, 2);
  assert.equal((await db.query("SELECT 1 FROM app_internal.binary_objects WHERE id=$1 AND sha256=$2", [fixture.media.cropId, fixture.media.cropHash])).rowCount, 1);
  if (storage && bucket) {
    for (const [key, expectedHash] of [
      [fixture.media.cropKey, fixture.media.cropHash],
      [fixture.media.otherKey, fixture.media.otherHash],
    ]) {
      const response = await storage(`object/${bucket}/${key}`);
      assert.equal(response.ok, true);
      assert.equal(sha256(Buffer.from(await response.arrayBuffer())), expectedHash);
    }
  }
  await db.query("SELECT app_internal.remove_media_from_album($1,gen_random_uuid(),$2,$3)", [a.hash, albumIds[0], mediaId]);
  assert.deepEqual((await db.query("SELECT album_id FROM media_library.album_items WHERE media_id=$1", [mediaId])).rows, [{ album_id: albumIds[1] }]);
  assert.equal(await readable(a,mediaId), true);
  const usage = "SELECT 1 FROM app_internal.read_media_usage_links($1,$2) WHERE consumer_resource_id=$3 AND variant_id=$4";
  assert.equal((await db.query(usage, [a.hash, mediaId, pageId, variantId])).rowCount, 1);
  assert.equal((await db.query(usage, [b.hash, mediaId, pageId, variantId])).rowCount, 0);
  console.log("M02 recovered original, variant, album memberships, tag, usage, Trash and A/B access after revoke.");
}
