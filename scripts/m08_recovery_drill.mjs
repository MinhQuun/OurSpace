/** Exercise M08 recovery on generated local fixtures only. No backup or key is written to disk. */
import assert from "node:assert/strict";
import { randomBytes, randomUUID } from "node:crypto";
import sharp from "sharp";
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
      "INSERT INTO account_platform.sessions(id,account_id,token_hash,expires_at) VALUES ($1,$2,$3,clock_timestamp()+interval '1 hour')",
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

// Clock replacement is confined to the generated source and its restored clone.
async function clock(db, hours) {
  assert.match(
    await scalar(db, "SELECT current_database()"),
    /^ourspace_m08_recovery_(source|target)_[a-f0-9]{16}$/,
  );
  assert.ok([2, 5].includes(hours));
  await db.query(`CREATE OR REPLACE FUNCTION app_internal.m08_now() RETURNS timestamptz
 LANGUAGE sql VOLATILE SET search_path=pg_catalog,pg_temp AS $$
 SELECT clock_timestamp()+interval '${hours} hours' $$`);
}

async function seal(
  db,
  { a, b },
  { both = false, future = false, photo } = {},
) {
  const id = randomUUID();
  await db.query(
    "SELECT app_internal.create_capsule_draft($1,gen_random_uuid(),$2,'Recovery',clock_timestamp()+$3::interval,'UTC',$4,NULL)",
    [a.hash, id, future ? "4 hours" : "1 hour", both ? "countdown" : "secret"],
  );
  await db.query(
    "SELECT app_internal.set_capsule_recipients($1,gen_random_uuid(),$2,$3::uuid[])",
    [a.hash, id, both ? [a.id, b.id] : [b.id]],
  );
  if (photo) {
    await db.query(
      "SELECT app_internal.set_capsule_item($1,gen_random_uuid(),$2,0,'photo',NULL,$3,NULL)",
      [a.hash, id, photo.id],
    );
  } else {
    await db.query(
      "SELECT app_internal.set_capsule_item($1,gen_random_uuid(),$2,0,'text','Sealed fixture',NULL,NULL)",
      [a.hash, id],
    );
  }
  await db.query(
    "SELECT app_internal.confirm_capsule($1,gen_random_uuid(),$2,3)",
    [a.hash, id],
  );
  const pins = await scalar(
    db,
    "SELECT app_internal.m08_capsule_plan($1,$2,3)",
    [a.hash, id],
  );
  if (photo) {
    assert.equal(pins.length, 1);
    assert.equal(pins[0].digest, photo.digest);
  } else assert.deepEqual(pins, []);
  assert.equal(
    await scalar(
      db,
      "SELECT app_internal.m08_seal_verified($1,gen_random_uuid(),$2,true,3,$3::jsonb)",
      [a.hash, id, JSON.stringify(pins)],
    ),
    id,
  );
  return id;
}

async function image(
  db,
  { storage, bucket, storageKeys },
  { a, b, space },
  red,
) {
  const bytes = await sharp({
    create: {
      width: 32,
      height: 32,
      channels: 3,
      background: { r: red, g: 111, b: 181 },
    },
  })
    .png()
    .toBuffer();
  const key = randomUUID();
  assert.ok((await storage(`object/${bucket}/${key}`, "POST", bytes)).ok);
  storageKeys.push(key);
  const digest = sha256(bytes);
  const id = await scalar(
    db,
    "SELECT app_internal.register_media($1,gen_random_uuid(),'Synthetic','image/png',$2,$3,$4,$5)",
    [a.hash, bucket, key, bytes.length, digest],
  );
  await db.query(
    "INSERT INTO account_platform.resource_grants(id,resource_id,granted_by,grantee_id,space_id,role) VALUES(gen_random_uuid(),$1,$2,$3,$4,'viewer')",
    [id, a.id, b.id, space],
  );
  assert.equal(
    sha256(
      Buffer.from(
        await (await storage(`object/${bucket}/${key}`)).arrayBuffer(),
      ),
    ),
    digest,
  );
  return { id, key, digest };
}

async function letter(db, { a, b }, now) {
  const id = randomUUID();
  await db.query(
    "SELECT app_internal.create_letter($1,gen_random_uuid(),$2,'Synthetic letter','Frozen delivery')",
    [a.hash, id],
  );
  if (now)
    await db.query(
      "SELECT app_internal.m08_letter_action($1,gen_random_uuid(),$2,'send',$3,1)",
      [a.hash, id, b.id],
    );
  else
    await db.query(
      "SELECT app_internal.schedule_letter($1,gen_random_uuid(),$2,$3,clock_timestamp()+interval '4 hours','UTC')",
      [a.hash, id, b.id],
    );
  return id;
}
const plan = (db, user, id) =>
  scalar(db, "SELECT app_internal.m08_open_plan($1,$2)", [user.hash, id]);
const open = (db, user, id, pins) =>
  scalar(
    db,
    "SELECT app_internal.m08_checked_capsule($1,$2,'open',$3::jsonb)->>'opened'",
    [user.hash, id, JSON.stringify(pins)],
  );

async function workers(db) {
  const delivered = await scalar(
    db,
    "SELECT (app_internal.m08_run_letters()->>'delivered_count')::int",
  );
  const notices = await scalar(
    db,
    "SELECT app_internal.m08_letter_notices()+app_internal.m08_capsule_notices()",
  );
  return { delivered, notices };
}
async function seedFixture(db, storage) {
  const active = await pair(db),
    disconnected = await pair(db);
  const { a, b } = active;
  const delivered = await letter(db, active, true);
  const scheduled = await letter(db, active, false);
  const waiting = await letter(db, disconnected, false);
  const photo = await image(db, storage, active, 48),
    hidden = await image(db, storage, active, 152);
  const joint = await seal(db, active, { both: true });
  const secret = await seal(db, active, { future: true, photo });
  const eligible = await seal(db, active);
  const removed = await seal(db, active, { photo: hidden });
  const cancelled = await seal(db, active);
  const revoked = await seal(db, active);
  const paused = await seal(db, disconnected);
  assert.deepEqual(
    await scalar(
      db,
      "SELECT app_internal.m08_checked_capsule($1,$2,'cancel',NULL)",
      [a.hash, cancelled],
    ),
    { cancelled: true },
  );
  assert.deepEqual(
    await scalar(
      db,
      "SELECT app_internal.m08_checked_capsule($1,$2,'revoke',NULL)",
      [a.hash, revoked],
    ),
    { revoked: true },
  );
  await db.query(
    "UPDATE account_platform.resource_grants SET revoked_at=clock_timestamp() WHERE resource_id=$1",
    [hidden.id],
  );
  await db.query(
    "UPDATE account_platform.couple_spaces SET state='disconnecting' WHERE id=$1",
    [disconnected.space],
  );
  await db.query(
    "INSERT INTO account_platform.space_disconnects(space_id,initiated_by) VALUES ($1,$2)",
    [disconnected.space, disconnected.a.id],
  );
  await db.query(
    "UPDATE account_platform.couple_spaces SET state='frozen' WHERE id=$1",
    [disconnected.space],
  );
  await clock(db, 2);
  await workers(db);
  assert.equal(await open(db, a, joint, []), "true");
  assert.equal(
    await scalar(
      db,
      "SELECT app_internal.m08_archive_capsule($1,gen_random_uuid(),$2)",
      [a.hash, joint],
    ),
    true,
  );
  assert.deepEqual(await plan(db, b, eligible), []);
  assert.equal(await plan(db, b, secret), null);
  assert.equal(await plan(db, b, removed), null);
  const point = await scalar(
    db,
    "SELECT app_internal.m08_backup_create($1,gen_random_uuid(),'personal')",
    [a.hash],
  );
  return {
    active,
    disconnected,
    delivered,
    scheduled,
    waiting,
    photo,
    hidden,
    joint,
    secret,
    eligible,
    removed,
    cancelled,
    revoked,
    paused,
    point,
  };
}

async function verify({ db, fixture, storage, bucket, result }) {
  const {
    active: { a, b },
    disconnected,
    delivered,
    scheduled,
    waiting,
    photo,
    hidden,
    joint,
    secret,
    eligible,
    removed,
    cancelled,
    revoked,
    paused,
    point,
  } = fixture;
  assert.equal(result.assets, 2);
  assert.equal(
    await scalar(
      db,
      `SELECT count(*)::int FROM special_moments.time_capsule_snapshots s
 JOIN special_moments.time_capsules c ON c.id=s.capsule_id
 WHERE s.original_unlock_at=c.unlock_at AND s.manifest=s.snapshot->'items'
 AND s.sha256=encode(sha256(convert_to(s.snapshot::text,'UTF8')),'hex')
 AND s.sealed_version=4`,
    ),
    7,
  );
  const state = (id) =>
    scalar(db, "SELECT state FROM special_moments.love_letters WHERE id=$1", [
      id,
    ]);
  const unread = (id) =>
    scalar(
      db,
      "SELECT opened_at IS NULL FROM special_moments.letter_recipient_state WHERE letter_id=$1 AND recipient_id=$2",
      [id, b.id],
    );
  const card = (actor, id) =>
    scalar(
      db,
      "SELECT item->>'status' FROM app_internal.m08_capsule_inbox($1) item WHERE item->>'id'=$2",
      [actor.hash, id],
    );
  const opened = () =>
    scalar(
      db,
      "SELECT count(*)::int FROM special_moments.time_capsule_recipients WHERE opened_at IS NOT NULL",
    );
  assert.equal(await state(delivered), "delivered");
  assert.equal(await unread(delivered), true);
  assert.equal(await state(scheduled), "scheduled");
  assert.equal(
    await scalar(
      db,
      "SELECT (app_internal.m08_restore_backup($1,gen_random_uuid(),$2)->>'total')::int",
      [a.hash, point],
    ),
    0,
  );
  assert.equal(await opened(), 1);
  assert.equal(await card(a, joint), "archived");
  assert.equal(await card(b, joint), "available");
  assert.equal(await card(b, eligible), "available");
  assert.equal(await plan(db, b, secret), null);
  assert.equal(await open(db, b, secret, []), null);
  assert.equal(
    await scalar(db, "SELECT app_internal.m08_reveal_policy($1)", [
      disconnected.space,
    ]),
    "PausedDueToDisconnect",
  );
  assert.equal(
    await scalar(db, "SELECT app_internal.can_read_resource($1,$2)", [
      b.hash,
      hidden.id,
    ]),
    false,
  );
  const denied = async () => {
    for (const id of [cancelled, revoked, removed])
      assert.equal(await plan(db, b, id), null);
    assert.equal(await plan(db, disconnected.b, paused), null);
    assert.equal(
      await scalar(
        db,
        "SELECT count(*)::int FROM account_platform.notifications WHERE source_id=ANY($1::uuid[])",
        [[cancelled, revoked, paused, waiting]],
      ),
      0,
    );
    assert.equal(await state(waiting), "scheduled");
  };
  await denied();
  assert.deepEqual(await workers(db), { delivered: 0, notices: 0 });
  assert.equal(await opened(), 1);
  assert.equal(await open(db, b, joint, []), "true");
  assert.equal(await card(a, joint), "archived");
  assert.equal(await card(b, joint), "opened");
  await clock(db, 5);
  assert.equal((await workers(db)).delivered, 1);
  assert.deepEqual(await workers(db), { delivered: 0, notices: 0 });
  await denied();
  assert.equal(await unread(scheduled), true);
  assert.equal(await unread(delivered), true);
  assert.equal(
    await scalar(
      db,
      "SELECT count(*)::int FROM account_platform.notifications WHERE source_id=$1",
      [scheduled],
    ),
    1,
  );
  const pins = await plan(db, b, secret);
  assert.equal(pins.length, 1);
  assert.equal(pins[0].digest, photo.digest);
  const bytes = Buffer.from(
    await (await storage(`object/${bucket}/${photo.key}`)).arrayBuffer(),
  );
  assert.equal(sha256(bytes), pins[0].digest);
  assert.equal(await opened(), 2);
  assert.equal(await open(db, b, secret, pins), "true");
  assert.equal(await opened(), 3);
}

const started = performance.now();
const result = await runLocalRecovery({
  moduleName: "m08",
  files: [
    "scripts/m08_recovery_drill.mjs",
    "src/modules/special-moments/service.server.ts",
  ],
  seedFixture,
  verify,
});
console.log("M08 recovery PASS", {
  ...result,
  capsules: 7,
  letters: 3,
  elapsedMs: Math.round(performance.now() - started),
});
