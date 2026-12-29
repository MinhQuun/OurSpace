/** Exercise M09 backup/restore on fresh isolated synthetic databases. No dump or key is written to disk. */
import assert from "node:assert/strict";
import { randomBytes, randomUUID } from "node:crypto";
import { sha256 } from "./local_recovery_artifact.mjs";
import { runLocalRecovery } from "./local_recovery_drill.mjs";

async function pair(db) {
  const actors = [0, 1].map(() => ({
    id: randomUUID(),
    session: randomUUID(),
    token: randomBytes(32).toString("base64url"),
  }));
  for (const actor of actors) {
    actor.hash = sha256(Buffer.from(actor.token));
    await db.query(
      "INSERT INTO account_platform.accounts(id,state) VALUES ($1,'active')",
      [actor.id],
    );
    await db.query(
      "INSERT INTO account_platform.sessions(id,account_id,token_hash,expires_at) VALUES ($1,$2,$3,clock_timestamp()+interval '2 hours')",
      [actor.session, actor.id, actor.hash],
    );
  }
  const invitation = randomUUID();
  const space = randomUUID();
  await db.query("BEGIN");
  await db.query(
    "INSERT INTO account_platform.pairing_invitations(id,creator_id,token_hash) VALUES ($1,$2,$3)",
    [invitation, actors[0].id, sha256(randomBytes(32))],
  );
  await db.query(
    "UPDATE account_platform.pairing_invitations SET state='awaiting_confirmation',accepted_by=$2,accepted_at=clock_timestamp() WHERE id=$1",
    [invitation, actors[1].id],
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
    [space, actors[0].id, actors[1].id],
  );
  await db.query("COMMIT");
  return { a: actors[0], b: actors[1], space };
}

async function scalar(db, query, args = []) {
  const { rows } = await db.query(query, args);
  assert.equal(rows.length, 1);
  return Object.values(rows[0])[0];
}

async function seedFixture(db) {
  const { a, b } = await pair(db);
  const sharedMoment = randomUUID();
  const revokedMoment = randomUUID();
  const capsuleId = randomUUID();

  await db.query(
    "SELECT app_internal.create_moment($1,gen_random_uuid(),$2,'Shared','Body','2026-05-01',NULL,NULL,'published',true)",
    [a.hash, sharedMoment],
  );
  await db.query(
    "SELECT app_internal.create_moment($1,gen_random_uuid(),$2,'Revoked','Body','2026-05-02',NULL,NULL,'published',true)",
    [a.hash, revokedMoment],
  );
  await db.query(
    "SELECT app_internal.m09_set_source_capability($1,gen_random_uuid(),'M08','moment',$2,$3,true,true,0)",
    [a.hash, sharedMoment, b.id],
  );
  await db.query(
    "SELECT app_internal.m09_set_source_capability($1,gen_random_uuid(),'M08','moment',$2,$3,true,true,0)",
    [a.hash, revokedMoment, b.id],
  );
  await db.query(
    "SELECT app_internal.m09_set_target_mode($1,gen_random_uuid(),'M08','moment',$2,'both',0)",
    [a.hash, sharedMoment],
  );
  await db.query(
    "SELECT app_internal.update_notification_preferences($1,gen_random_uuid(),0,true,true,1320,360,'{\"m09_reaction\":false}'::jsonb)",
    [b.hash],
  );

  // Reactions (active + replaced history).
  await db.query(
    "SELECT app_internal.m09_set_reaction($1,gen_random_uuid(),'M08','moment',$2,'love')",
    [a.hash, sharedMoment],
  );
  await db.query(
    "SELECT app_internal.m09_set_reaction($1,gen_random_uuid(),'M08','moment',$2,'haha')",
    [a.hash, sharedMoment],
  );

  // 2-level thread + edit revision + soft-deleted root preserving B's reply.
  const root = await scalar(
    db,
    "SELECT app_internal.m09_create_comment($1,gen_random_uuid(),'M08','moment',$2,'Root v1',NULL,'{}')",
    [a.hash, sharedMoment],
  );
  await db.query(
    "SELECT app_internal.m09_edit_comment($1,gen_random_uuid(),$2,1,'Root v2','{}')",
    [a.hash, root.id],
  );
  const reply = await scalar(
    db,
    "SELECT app_internal.m09_create_comment($1,gen_random_uuid(),'M08','moment',$2,'Reply from B',$3,'{}')",
    [b.hash, sharedMoment, root.id],
  );
  await db.query(
    "SELECT app_internal.m09_delete_comment($1,gen_random_uuid(),$2,2)",
    [a.hash, root.id],
  );

  // Comment on revoked moment -> revoke grant after creating comment.
  const revComment = await scalar(
    db,
    "SELECT app_internal.m09_create_comment($1,gen_random_uuid(),'M08','moment',$2,'Should stay hidden',NULL,'{}')",
    [a.hash, revokedMoment],
  );
  await db.query(
    "UPDATE account_platform.resource_grants SET revoked_at=clock_timestamp() WHERE resource_id=$1 AND revoked_at IS NULL",
    [revokedMoment],
  );

  // M08 Capsule: A opened, B NOT opened (DEC-02.A4).
  const due = await scalar(db, "SELECT clock_timestamp()+interval '1 hour'");
  await db.query(
    "SELECT app_internal.create_capsule_draft($1,gen_random_uuid(),$2,'Recovery Cap',$3,'UTC','countdown',NULL)",
    [a.hash, capsuleId, due],
  );
  await db.query(
    "SELECT app_internal.set_capsule_recipients($1,gen_random_uuid(),$2,$3::uuid[])",
    [a.hash, capsuleId, [a.id, b.id]],
  );
  await db.query(
    "SELECT app_internal.set_capsule_item($1,gen_random_uuid(),$2,0,'text','Secret cap text',NULL,NULL)",
    [a.hash, capsuleId],
  );
  await db.query(
    "SELECT app_internal.confirm_capsule($1,gen_random_uuid(),$2,3)",
    [a.hash, capsuleId],
  );
  await db.query(
    "SELECT app_internal.m08_seal_verified($1,gen_random_uuid(),$2,true,3,'[]'::jsonb)",
    [a.hash, capsuleId],
  );
  assert.match(
    await scalar(db, "SELECT current_database()"),
    /^ourspace_m09_recovery_source_[a-f0-9]{16}$/,
  );
  await db.query(`CREATE OR REPLACE FUNCTION app_internal.m08_now() RETURNS timestamptz
    LANGUAGE sql VOLATILE SET search_path=pg_catalog,pg_temp AS $$
      SELECT clock_timestamp()+interval '2 hours' $$`);
  await db.query(
    "SELECT app_internal.m08_checked_capsule($1,$2,'open','[]'::jsonb)",
    [a.hash, capsuleId],
  );
  const capComment = await scalar(
    db,
    "SELECT app_internal.m09_create_comment($1,gen_random_uuid(),'M08','time_capsule',$2,'Opened by A only',NULL,'{}')",
    [a.hash, capsuleId],
  );

  return { a, b, sharedMoment, revokedMoment, capsuleId, rootId: root.id, replyId: reply.id, revCommentId: revComment.id, capCommentId: capComment.id };
}

async function verify({ db, fixture }) {
  const { a, b, sharedMoment, revokedMoment, capsuleId, rootId, replyId, capCommentId } = fixture;

  // Reaction uniqueness & final value preserved.
  const reacts = await scalar(
    db,
    "SELECT app_internal.m09_list_reactions($1,'M08','moment',$2)",
    [b.hash, sharedMoment],
  );
  assert.equal(reacts.total, 1);
  assert.equal(reacts.counts.haha, 1);
  assert.equal(reacts.counts.love, 0);

  // Thread structure, tombstone, preserved child reply & revision count intact.
  const thread = await scalar(
    db,
    "SELECT app_internal.m09_list_comments($1,'M08','moment',$2,NULL,NULL,20)",
    [b.hash, sharedMoment],
  );
  assert.equal(thread.comments.length, 1);
  assert.equal(thread.comments[0].id, rootId);
  assert.equal(thread.comments[0].isTombstone, true);
  assert.equal(thread.comments[0].body, null);
  assert.equal(thread.comments[0].replies.length, 1);
  assert.equal(thread.comments[0].replies[0].id, replyId);
  assert.equal(thread.comments[0].replies[0].body, "Reply from B");

  const revCount = await scalar(
    db,
    "SELECT count(*)::int FROM couple_interaction.comment_revisions WHERE comment_id=$1",
    [rootId],
  );
  assert.equal(revCount, 2);

  // Mode & notification preferences preserved.
  const pol = await scalar(
    db,
    "SELECT app_internal.m09_read_target_policy($1,'M08','moment',$2)",
    [a.hash, sharedMoment],
  );
  assert.equal(pol.mode, "both");
  const pref = await scalar(
    db,
    "SELECT type_preferences->>'m09_reaction' FROM account_platform.notification_preferences WHERE account_id=$1",
    [b.id],
  );
  assert.equal(pref, "false");

  // Revoked source MUST stay denied after restore!
  const revPol = await scalar(
    db,
    "SELECT app_internal.m09_read_target_policy($1,'M08','moment',$2)",
    [b.hash, revokedMoment],
  );
  assert.equal(revPol.allowedView, false);

  // M08 Capsule DEC-02.A4 isolation preserved: A sees comment, B sees nothing!
  const capA = await scalar(
    db,
    "SELECT app_internal.m09_list_comments($1,'M08','time_capsule',$2,NULL,NULL,20)",
    [a.hash, capsuleId],
  );
  assert.equal(capA.comments[0].id, capCommentId);
  const capBPol = await scalar(
    db,
    "SELECT app_internal.m09_read_target_policy($1,'M08','time_capsule',$2)",
    [b.hash, capsuleId],
  );
  assert.equal(capBPol.allowedView, false);

  // Audit events retained.
  const auditCount = await scalar(
    db,
    "SELECT count(*)::int FROM couple_interaction.audit_events WHERE target_id=$1",
    [sharedMoment],
  );
  assert.ok(auditCount >= 5);
}

const started = performance.now();
const result = await runLocalRecovery({
  moduleName: "m09",
  files: [
    "scripts/m09_recovery_drill.mjs",
    "src/modules/couple-interaction/service.server.ts",
  ],
  seedFixture,
  verify,
});
console.log("M09 recovery PASS", {
  ...result,
  elapsedMs: Math.round(performance.now() - started),
});
