/** M05 AC recovery drill: dump and restore only fresh synthetic databases. */
import assert from "node:assert/strict";
import { execFileSync } from "node:child_process";
import { createHash, randomBytes, randomUUID } from "node:crypto";
import { readFileSync } from "node:fs";
import { Pool } from "pg";

const runId = randomBytes(8).toString("hex");
const source = `ourspace_m05_recovery_source_${runId}`;
const target = `ourspace_m05_recovery_target_${runId}`;
const created = new Set();
const config = {
  host: "127.0.0.1", port: 55432, user: "ourspace_owner",
  password: readFileSync(".local/db-password", "utf8").trim(), max: 1,
};
const admin = new Pool({ ...config, database: "postgres" });

function docker(args, input) {
  return execFileSync("docker", ["compose", "-f", "compose.yaml", "exec", "-T", "db", ...args], {
    input, maxBuffer: 64 * 1024 * 1024, timeout: 120000, windowsHide: true,
  });
}

function assertGenerated(database) {
  assert.ok(database === source || database === target, "Only this run's generated databases are allowed");
}

async function createDatabase(database) {
  assertGenerated(database);
  await admin.query(`CREATE DATABASE ${database} TEMPLATE template0`);
  created.add(database);
  await admin.query(`COMMENT ON DATABASE ${database} IS 'synthetic-m05-recovery:${runId}'`);
}

async function dropDatabase(database) {
  assertGenerated(database);
  if (!created.has(database)) return;
  const marker = (await admin.query(
    "SELECT shobj_description(oid,'pg_database') AS marker FROM pg_database WHERE datname=$1", [database],
  )).rows[0]?.marker;
  assert.equal(marker, `synthetic-m05-recovery:${runId}`, "Refuse cleanup of an unrecognized database");
  await admin.query(`DROP DATABASE ${database}`);
  created.delete(database);
}

async function tableEvidence(db) {
  const tables = (await db.query(`SELECT schemaname,tablename FROM pg_tables
    WHERE schemaname NOT IN ('pg_catalog','information_schema') ORDER BY schemaname,tablename`)).rows;
  const result = [];
  for (const { schemaname, tablename } of tables) {
    assert.match(schemaname, /^[a-z_][a-z0-9_]*$/);
    assert.match(tablename, /^[a-z_][a-z0-9_]*$/);
    const value = (await db.query(`SELECT count(*)::integer AS rows,
      encode(sha256(convert_to(coalesce(string_agg(to_jsonb(t)::text,chr(10) ORDER BY to_jsonb(t)::text),''),'UTF8')),'hex') AS sha256
      FROM "${schemaname}"."${tablename}" t`)).rows[0];
    result.push({ table: `${schemaname}.${tablename}`, ...value });
  }
  return result;
}

async function setupFixture(db) {
  const accounts = [0, 1, 2].map(() => ({ id: randomUUID(), token: randomBytes(32).toString("base64url") }));
  for (const account of accounts) {
    account.hash = createHash("sha256").update(account.token).digest("hex");
    await db.query("INSERT INTO account_platform.accounts(id,state) VALUES ($1,'active')", [account.id]);
    await db.query(
      "INSERT INTO account_platform.sessions(id,account_id,token_hash,expires_at) VALUES ($1,$2,$3,clock_timestamp()+interval '1 hour')",
      [randomUUID(), account.id, account.hash],
    );
  }
  const [owner, partner, unrelated] = accounts;
  const invitation = randomUUID();
  const space = randomUUID();
  await db.query("BEGIN");
  await db.query("INSERT INTO account_platform.pairing_invitations(id,creator_id,token_hash) VALUES ($1,$2,$3)",
    [invitation, owner.id, createHash("sha256").update(randomBytes(32)).digest("hex")]);
  await db.query("UPDATE account_platform.pairing_invitations SET state='awaiting_confirmation',accepted_by=$2,accepted_at=clock_timestamp() WHERE id=$1",
    [invitation, partner.id]);
  await db.query("UPDATE account_platform.pairing_invitations SET state='consumed',confirmed_at=clock_timestamp(),ended_at=clock_timestamp() WHERE id=$1", [invitation]);
  await db.query("INSERT INTO account_platform.couple_spaces(id,invitation_id) VALUES ($1,$2)", [space, invitation]);
  await db.query("INSERT INTO account_platform.couple_memberships(space_id,account_id,slot) VALUES ($1,$2,1),($1,$3,2)",
    [space, owner.id, partner.id]);
  await db.query("COMMIT");
  await db.query("INSERT INTO account_platform.personal_preferences(user_id,timezone) VALUES ($1,'UTC'),($2,'America/New_York')",
    [owner.id, partner.id]);

  const today = (await db.query("SELECT current_date::text AS day")).rows[0].day;
  const addDays = (date, count) => new Date(Date.parse(`${date}T00:00:00Z`) + count * 86400000).toISOString().slice(0, 10);
  const register = async (actorHash, title, date, recurrence = null) => {
    const args = [actorHash, randomUUID(), title, "personal", null, "confirmed", true, date,
      null, null, null, null, null, null, null, null];
    const sql = recurrence
      ? "SELECT app_internal.register_calendar_event_with_recurrence($1,$2,$3,$4,$5,$6,$7,$8::date,$9::date,$10,$11::timestamp,$12::timestamptz,$13::smallint,$14::timestamp,$15::timestamptz,$16::smallint,$17::jsonb) AS id"
      : "SELECT app_internal.register_calendar_event($1,$2,$3,$4,$5,$6,$7,$8::date,$9::date,$10,$11::timestamp,$12::timestamptz,$13::smallint,$14::timestamp,$15::timestamptz,$16::smallint) AS id";
    const values = recurrence ? [...args, JSON.stringify(recurrence)] : args;
    return (await db.query(sql, values)).rows[0].id;
  };

  const seriesId = await register(owner.hash, "Recovery series", addDays(today, 5), {
    frequency: "weekly", interval: 1, count: 5,
  });
  const exceptionDate = addDays(today, 12);
  await db.query("SELECT app_internal.set_calendar_event_occurrence_scope($1,$2,$3,$4::date,'this_occurrence',NULL,true)",
    [owner.hash, randomUUID(), seriesId, exceptionDate]);

  const editedId = await register(owner.hash, "Before restore", addDays(today, 8));
  const edit = await db.query(`SELECT app_internal.edit_calendar_event(
    $1,$2,$3,1,'Edited after restore','personal',NULL,true,$4::date,NULL,NULL,NULL,NULL,NULL,NULL,NULL,NULL) AS version`,
  [owner.hash, randomUUID(), editedId, addDays(today, 10)]);
  assert.equal(Number(edit.rows[0].version), 2);

  const sharedId = await register(owner.hash, "Shared restored event", addDays(today, 20));
  const activeGrant = randomUUID();
  await db.query("INSERT INTO account_platform.resource_grants(id,resource_id,granted_by,grantee_id,space_id,role) VALUES ($1,$2,$3,$4,$5,'viewer')",
    [activeGrant, sharedId, owner.id, partner.id, space]);
  await db.query("SELECT app_internal.invite_calendar_participant($1,$2,$3,true)", [owner.hash, sharedId, partner.id]);
  const datePlanSourceId = randomUUID();
  const activitySourceId = randomUUID();
  await db.query("INSERT INTO account_platform.resources(id,module,kind,owner_id,access_mode) VALUES ($1,'M03','date_plan',$3,'standard'),($2,'M04','activity',$3,'standard')",
    [datePlanSourceId, activitySourceId, owner.id]);
  await db.query(`INSERT INTO couple_calendar.event_source_links(
    event_id,source_resource_id,source_module,purpose,scope,created_by,updated_by
  ) VALUES ($1,$2,'M03','calendar','event',$3,$3),($1,$4,'M04','calendar','event',$3,$3)`,
  [sharedId, datePlanSourceId, owner.id, activitySourceId]);

  const revokedId = await register(owner.hash, "Revoked restored event", addDays(today, 21));
  const revokedGrant = randomUUID();
  await db.query("INSERT INTO account_platform.resource_grants(id,resource_id,granted_by,grantee_id,space_id,role) VALUES ($1,$2,$3,$4,$5,'viewer')",
    [revokedGrant, revokedId, owner.id, partner.id, space]);
  await db.query("SELECT app_internal.invite_calendar_participant($1,$2,$3,true)", [owner.hash, revokedId, partner.id]);
  await db.query("UPDATE account_platform.resource_grants SET revoked_at=clock_timestamp() WHERE id=$1", [revokedGrant]);

  const reminderId = await register(owner.hash, "Processed reminder", today);
  await db.query(`SELECT app_internal.configure_calendar_reminders($1,$2,$3,$4::date,1,NULL,NULL,NULL,ARRAY[0],true)`,
    [owner.hash, randomUUID(), reminderId, today]);
  assert.equal(Number((await db.query("SELECT app_internal.process_due_calendar_reminders($1) AS count", [owner.hash])).rows[0].count), 1);
  const staleReminderId = await register(owner.hash, "Rescheduled reminder", today);
  await db.query("SELECT app_internal.configure_calendar_reminders($1,$2,$3,$4::date,1,NULL,NULL,NULL,ARRAY[0],true)",
    [owner.hash, randomUUID(), staleReminderId, today]);
  await db.query(`SELECT app_internal.edit_calendar_event(
    $1,$2,$3,1,'Rescheduled reminder','personal',NULL,true,$4::date,NULL,NULL,NULL,NULL,NULL,NULL,NULL,NULL)`,
  [owner.hash, randomUUID(), staleReminderId, addDays(today, 40)]);
  assert.equal((await db.query("SELECT state FROM couple_calendar.event_reminder_configs WHERE event_id=$1", [staleReminderId])).rows[0].state, "scheduled");
  assert.equal(Number((await db.query("SELECT app_internal.process_due_calendar_reminders($1) AS count", [owner.hash])).rows[0].count), 0,
    "A rescheduled future reminder must not deliver at its stale time");
  const deliveredBeforeRestore = Number((await db.query(
    "SELECT count(*)::int AS n FROM app_internal.read_notifications($1) WHERE source_id=$2", [owner.hash, reminderId],
  )).rows[0].n);
  assert.equal(deliveredBeforeRestore, 1);

  const trashId = await register(owner.hash, "Trashed restored event", addDays(today, 30));
  const trashItem = (await db.query("SELECT app_internal.trash_calendar_event($1,$2,$3,1,'event',true) AS id",
    [owner.hash, randomUUID(), trashId])).rows[0].id;

  return { owner, partner, unrelated, ids: { seriesId, editedId, sharedId, revokedId, reminderId, staleReminderId, trashId, trashItem, datePlanSourceId, activitySourceId, exceptionDate, deliveredBeforeRestore } };
}

async function readDetail(db, hash, eventId) {
  return (await db.query("SELECT id,title,status,version FROM app_internal.read_calendar_event_detail($1,$2)", [hash, eventId])).rows[0] ?? null;
}

try {
  await createDatabase(source);
  execFileSync("python", ["-c", "import sys; sys.path.insert(0,'scripts'); from migrate_db import migrate; from provision_runtime import provision; migrate(database=sys.argv[1]); provision(database=sys.argv[1])", source],
    { windowsHide: true, timeout: 120000, stdio: "pipe" });
  const sourceDb = new Pool({ ...config, database: source });
  let fixture;
  let sourceTables;
  let dump;
  try {
    fixture = await setupFixture(sourceDb);
    sourceTables = await tableEvidence(sourceDb);
    await sourceDb.query("BEGIN ISOLATION LEVEL REPEATABLE READ READ ONLY");
    try {
      const snapshot = (await sourceDb.query("SELECT pg_export_snapshot() AS id")).rows[0].id;
      dump = docker(["pg_dump", "-U", "ourspace_owner", "-d", source, "-Fc", `--snapshot=${snapshot}`]);
      await sourceDb.query("COMMIT");
    } catch (error) {
      await sourceDb.query("ROLLBACK");
      throw error;
    }
  } finally {
    await sourceDb.end();
  }

  await createDatabase(target);
  docker(["pg_restore", "-U", "ourspace_owner", "-d", target, "--single-transaction", "--exit-on-error", "--no-owner"], dump);
  const restoredDb = new Pool({ ...config, database: target });
  try {
    assert.deepEqual(await tableEvidence(restoredDb), sourceTables, "Restored tables must match the captured synthetic backup");
    const { owner, partner, unrelated, ids } = fixture;
    const edited = await restoredDb.query("SELECT title,version::int AS version FROM couple_calendar.events WHERE id=$1", [ids.editedId]);
    assert.deepEqual(edited.rows[0], { title: "Edited after restore", version: 2 });
    assert.equal((await restoredDb.query("SELECT count(*)::int AS n FROM couple_calendar.event_occurrence_exceptions WHERE series_event_id=$1 AND original_date=$2 AND is_cancelled", [ids.seriesId, ids.exceptionDate])).rows[0].n, 1);
    assert.equal((await restoredDb.query("SELECT count(*)::int AS n FROM couple_calendar.event_series WHERE event_id=$1", [ids.seriesId])).rows[0].n, 1);
    assert.equal((await restoredDb.query("SELECT count(*)::int AS n FROM couple_calendar.event_attendance WHERE event_id=$1 AND participant_id=$2", [ids.sharedId, partner.id])).rows[0].n, 1);
    assert.equal((await restoredDb.query("SELECT count(*)::int AS n FROM account_platform.resource_grants WHERE resource_id=$1 AND revoked_at IS NULL", [ids.sharedId])).rows[0].n, 1);
    assert.equal((await restoredDb.query("SELECT count(*)::int AS n FROM account_platform.resource_grants WHERE resource_id=$1 AND revoked_at IS NOT NULL", [ids.revokedId])).rows[0].n, 1);
    const restoredLinks = await restoredDb.query(`SELECT l.source_module,r.id AS source_id,r.kind
      FROM couple_calendar.event_source_links l JOIN account_platform.resources r ON r.id=l.source_resource_id
      WHERE l.event_id=$1 AND l.state='linked' ORDER BY l.source_module`, [ids.sharedId]);
    assert.deepEqual(restoredLinks.rows, [
      { source_module: "M03", source_id: ids.datePlanSourceId, kind: "date_plan" },
      { source_module: "M04", source_id: ids.activitySourceId, kind: "activity" },
    ], "M03/M04 canonical resources and links must survive backup restore");
    assert.equal((await restoredDb.query("SELECT count(*)::int AS n FROM app_internal.list_calendar_event_sources($1,$2)", [owner.hash, ids.sharedId])).rows[0].n, 2);
    assert.equal((await restoredDb.query("SELECT count(*)::int AS n FROM app_internal.list_calendar_event_sources($1,$2)", [partner.hash, ids.sharedId])).rows[0].n, 0,
      "Shared Event readers must not learn private source references without source ACL");
    assert.equal((await restoredDb.query("SELECT count(*)::int AS n FROM account_platform.trashed_items WHERE id=$1 AND state='trashed'", [ids.trashItem])).rows[0].n, 1);
    assert.equal((await restoredDb.query("SELECT count(*)::int AS n FROM couple_calendar.event_trash_recoveries WHERE trash_item_id=$1 AND event_id=$2", [ids.trashItem, ids.trashId])).rows[0].n, 1);
    assert.equal((await restoredDb.query("SELECT state FROM couple_calendar.event_reminder_configs WHERE event_id=$1", [ids.reminderId])).rows[0].state, "processed");
    assert.equal((await restoredDb.query("SELECT state FROM couple_calendar.event_reminder_configs WHERE event_id=$1", [ids.staleReminderId])).rows[0].state, "scheduled");
    assert.equal(Number((await restoredDb.query("SELECT app_internal.process_due_calendar_reminders($1) AS count", [owner.hash])).rows[0].count), 0, "Processed reminders must not replay after restore");
    assert.equal(Number((await restoredDb.query(
      "SELECT count(*)::int AS n FROM app_internal.read_notifications($1) WHERE source_id=$2", [owner.hash, ids.reminderId],
    )).rows[0].n), ids.deliveredBeforeRestore, "Recovery must not add another notification for a processed reminder");
    assert.equal(await readDetail(restoredDb, owner.hash, ids.editedId) !== null, true);
    assert.equal(await readDetail(restoredDb, partner.hash, ids.sharedId) !== null, true);
    assert.equal(await readDetail(restoredDb, partner.hash, ids.revokedId), null, "Revoked participant must not see restored Event");
    assert.equal(await readDetail(restoredDb, unrelated.hash, ids.editedId), null, "Unrelated account must not see restored Event");
    console.log(`M05 recovery drill PASS: ${JSON.stringify({ tableCount: sourceTables.length, source, target, ...ids, linkedSourceCoverage: 2 })}`);
  } finally {
    await restoredDb.end();
  }
} finally {
  await dropDatabase(source);
  await dropDatabase(target);
  await admin.end();
}
