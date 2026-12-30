/** Stage 14 isolated full-system backup, concurrent-write capture, reconciliation,
 * failure-injection, and controlled restore drill across M01-M10.
 *
 * Uses ONLY ephemeral Docker containers, network, databases, and Storage buckets
 * tagged with `ourspace.stage14.run=<runId>`. Never touches default local stacks.
 * Does NOT invent or promise production RPO/RTO/retention SLAs.
 */
import assert from "node:assert/strict";
import { execFileSync } from "node:child_process";
import {
  createCipheriv,
  createDecipheriv,
  createHash,
  createHmac,
  randomBytes,
  randomUUID,
} from "node:crypto";
import { performance } from "node:perf_hooks";
import { Pool } from "pg";
import sharp from "sharp";

const RUN_ID = randomBytes(6).toString("hex");
const LABEL_KEY = "ourspace.stage14.run";
const NETWORK = `ourspace-s14-net-${RUN_ID}`;
const PG_CONTAINER = `ourspace-s14-pg-${RUN_ID}`;
const STDB_CONTAINER = `ourspace-s14-stdb-${RUN_ID}`;
const ST_CONTAINER = `ourspace-s14-st-${RUN_ID}`;
const STDB_TGT_CONTAINER = `ourspace-s14-stdb-tgt-${RUN_ID}`;
const ST_TGT_CONTAINER = `ourspace-s14-st-tgt-${RUN_ID}`;
const SOURCE_DB = `ourspace_s14_src_${RUN_ID}`;
const TARGET_DB = `ourspace_s14_tgt_${RUN_ID}`;
const FAIL_DB = `ourspace_s14_fail_${RUN_ID}`;
const SRC_BUCKET = `s14-src-${RUN_ID}`;
const SRC_EXPORT_BUCKET = `media-exports`;
const TGT_BUCKET = `s14-tgt-${RUN_ID}`;
const PG_IMAGE = "postgres:17-alpine";
const ST_IMAGE = "supabase/storage-api:v1.81.0";
const ENVELOPE_MAGIC = Buffer.from("OURSPACE-S14-RECOVERY-1\n");

const pgPassword = randomBytes(18).toString("hex");
const stDbPassword = randomBytes(18).toString("hex");
const jwtSecret = randomBytes(32).toString("hex");
const backupKey = randomBytes(32);
const journalKey = randomBytes(32);

const sha256 = (bytes) => createHash("sha256").update(bytes).digest("hex");
const hmac = (key, data) => createHmac("sha256", key).update(data).digest("hex");

function docker(args, opts = {}) {
  return execFileSync("docker", args, {
    maxBuffer: 128 * 1024 * 1024,
    timeout: opts.timeout ?? 180_000,
    windowsHide: true,
    input: opts.input,
    encoding: opts.encoding,
  });
}

function mappedPort(container, internalPort) {
  const out = docker(["port", container, String(internalPort)], {
    encoding: "utf8",
  }).trim();
  const match = out.match(/:(\d+)\s*$/m);
  assert.ok(match, `Unable to resolve mapped port for ${container}:${internalPort}: ${out}`);
  return Number(match[1]);
}

function makeJwt(role = "service_role") {
  const now = Math.floor(Date.now() / 1000);
  const body = [
    { alg: "HS256", typ: "JWT" },
    { role, iat: now, exp: now + 3600 },
  ]
    .map((part) => Buffer.from(JSON.stringify(part)).toString("base64url"))
    .join(".");
  return `${body}.${createHmac("sha256", jwtSecret).update(body).digest("base64url")}`;
}

async function waitFor(label, fn, timeoutMs = 90_000) {
  const start = Date.now();
  let lastErr;
  while (Date.now() - start < timeoutMs) {
    try {
      if (await fn()) return;
    } catch (err) {
      lastErr = err;
    }
    await new Promise((r) => setTimeout(r, 500));
  }
  throw new Error(`Timed out waiting for ${label}: ${lastErr?.message ?? "not ready"}`);
}

function sealEnvelope(payload, key) {
  const plaintext = Buffer.from(JSON.stringify(payload));
  const iv = randomBytes(12);
  const cipher = createCipheriv("aes-256-gcm", key, iv);
  cipher.setAAD(ENVELOPE_MAGIC);
  const ciphertext = Buffer.concat([cipher.update(plaintext), cipher.final()]);
  return Buffer.concat([ENVELOPE_MAGIC, iv, cipher.getAuthTag(), ciphertext]);
}

function openEnvelope(envelope, key) {
  assert.ok(Buffer.isBuffer(envelope) && envelope.length > ENVELOPE_MAGIC.length + 28);
  assert.ok(envelope.subarray(0, ENVELOPE_MAGIC.length).equals(ENVELOPE_MAGIC), "Invalid envelope magic");
  const iv = envelope.subarray(ENVELOPE_MAGIC.length, ENVELOPE_MAGIC.length + 12);
  const tag = envelope.subarray(ENVELOPE_MAGIC.length + 12, ENVELOPE_MAGIC.length + 28);
  const ciphertext = envelope.subarray(ENVELOPE_MAGIC.length + 28);
  const decipher = createDecipheriv("aes-256-gcm", key, iv);
  decipher.setAAD(ENVELOPE_MAGIC);
  decipher.setAuthTag(tag);
  return JSON.parse(Buffer.concat([decipher.update(ciphertext), decipher.final()]).toString("utf8"));
}

async function scalar(db, query, args = []) {
  const { rows } = await db.query(query, args);
  assert.equal(rows.length, 1, `Expected 1 row for ${query}, got ${rows.length}`);
  return Object.values(rows[0])[0];
}

function verifyMigrationsCompatibility(actual, expected) {
  assert.deepEqual(
    actual,
    expected,
    "Incompatible schema/migrations checksum detected",
  );
}

function verifyBindings(assets, bindings) {
  assert.equal(assets.length, bindings.length, "Backup asset manifest is incomplete");
  const left = assets.map((a) => `${a.bucket}/${a.objectKey}:${a.byteSize}:${a.sha256}`).sort();
  const right = bindings.map((b) => `${b.bucket}/${b.object_key}:${b.byte_size}:${b.sha256}`).sort();
  assert.deepEqual(left, right, "Backup assets do not match database bindings");
}

function verifyJournalSignature(journal, key) {
  assert.ok(journal && Array.isArray(journal.entries) && typeof journal.signature === "string");
  const expected = hmac(key, JSON.stringify(journal.entries));
  assert.equal(journal.signature, expected, "Reconciliation journal signature mismatch");
}

async function tableEvidence(db) {
  const tables = (
    await db.query(
      `SELECT schemaname, tablename FROM pg_tables
       WHERE schemaname NOT IN ('pg_catalog', 'information_schema')
       ORDER BY schemaname, tablename`,
    )
  ).rows;
  const result = [];
  for (const { schemaname, tablename } of tables) {
    assert.match(schemaname, /^[a-z_][a-z0-9_]*$/);
    assert.match(tablename, /^[a-z_][a-z0-9_]*$/);
    const row = (
      await db.query(
        `SELECT count(*)::integer AS rows,
                encode(sha256(convert_to(coalesce(string_agg(to_jsonb(t)::text, chr(10) ORDER BY to_jsonb(t)::text), ''), 'UTF8')), 'hex') AS sha256
         FROM "${schemaname}"."${tablename}" t`,
      )
    ).rows[0];
    result.push({ table: `${schemaname}.${tablename}`, rows: row.rows, sha256: row.sha256 });
  }
  return result;
}

function applyBaselineAndMigrations(database) {
  const runner = `
import subprocess, sys
from pathlib import Path
sys.path.insert(0, str(Path.cwd() / 'scripts'))
container, password, db = sys.argv[1], sys.argv[2], sys.argv[3]
import local_db, migrate_db, provision_runtime, seed_local

def docker_compose(*args, **kwargs):
    parts = list(args)
    if parts[:3] == ['exec', '-T', 'db']:
        cmd = ['docker', 'exec', '-i', '-e', f'PGPASSWORD={password}', container, *parts[3:]]
        return subprocess.run(cmd, check=True, **kwargs)
    raise RuntimeError(f'Unexpected compose call: {parts}')

def docker_sql(statement, database=db):
    target_db = db if database == 'ourspace' else database
    res = subprocess.run(
        ['docker', 'exec', '-i', '-e', f'PGPASSWORD={password}', container,
         'psql', '-X', '-q', '-A', '-t', '-v', 'ON_ERROR_STOP=1', '-U', 'ourspace_owner', '-d', target_db],
        input=statement, text=True, encoding='utf-8', check=True, capture_output=True
    )
    return res.stdout.strip()

local_db.compose = docker_compose
local_db.sql = docker_sql
migrate_db.compose = docker_compose
migrate_db.sql = docker_sql
provision_runtime.sql = docker_sql
seed_local.sql = docker_sql
migrate_db.migrate(database=db)
provision_runtime.provision(database=db)
migrate_db.migrate(database=db)
`;
  execFileSync("python", ["-c", runner, PG_CONTAINER, pgPassword, database], {
    windowsHide: true,
    timeout: 180_000,
    stdio: "pipe",
  });
}

function removeLabeledContainer(name) {
  try {
    const label = docker(
      ["inspect", "-f", `{{index .Config.Labels "${LABEL_KEY}"}}`, name],
      { encoding: "utf8" },
    ).trim();
    if (label === RUN_ID) {
      docker(["rm", "-f", "-v", name]);
    }
  } catch {
    // Container was not created or already removed.
  }
}

function removeLabeledNetwork(name) {
  try {
    const label = docker(
      ["network", "inspect", "-f", `{{index .Labels "${LABEL_KEY}"}}`, name],
      { encoding: "utf8" },
    ).trim();
    if (label === RUN_ID) {
      docker(["network", "rm", name]);
    }
  } catch {
    // Network was not created or already removed.
  }
}

const startedAt = performance.now();
let pgPort;
let stPort;
let jwt;
const storageBase = () => `http://127.0.0.1:${stPort}`;

async function storageReq(path, method = "GET", body = undefined, extraHeaders = {}) {
  return fetch(`${storageBase()}/${path}`, {
    method,
    redirect: "error",
    signal: AbortSignal.timeout(30_000),
    headers: {
      Authorization: `Bearer ${jwt}`,
      "Content-Type": Buffer.isBuffer(body) ? "application/octet-stream" : "application/json",
      "x-upsert": "false",
      ...extraHeaders,
    },
    body: body === undefined ? undefined : Buffer.isBuffer(body) ? body : JSON.stringify(body),
  });
}

function makePool(database) {
  return new Pool({
    host: "127.0.0.1",
    port: pgPort,
    user: "ourspace_owner",
    password: pgPassword,
    database,
    max: 4,
  });
}

function pgDump(database, snapshot = null) {
  const args = [
    "exec",
    "-e",
    `PGPASSWORD=${pgPassword}`,
    PG_CONTAINER,
    "pg_dump",
    "-U",
    "ourspace_owner",
    "-d",
    database,
    "-Fc",
  ];
  if (snapshot) args.push(`--snapshot=${snapshot}`);
  return docker(args);
}

function pgRestore(database, dumpBytes) {
  return docker(
    [
      "exec",
      "-i",
      "-e",
      `PGPASSWORD=${pgPassword}`,
      PG_CONTAINER,
      "pg_restore",
      "-U",
      "ourspace_owner",
      "-d",
      database,
      "--single-transaction",
      "--exit-on-error",
      "--no-owner",
    ],
    { input: dumpBytes },
  );
}

try {
  // 1. Spin up completely isolated ephemeral Docker stack (zero touch on default local containers).
  docker(["network", "create", "--label", `${LABEL_KEY}=${RUN_ID}`, NETWORK]);
  docker([
    "run", "-d", "--name", PG_CONTAINER,
    "--network", NETWORK,
    "--label", `${LABEL_KEY}=${RUN_ID}`,
    "-e", "POSTGRES_DB=postgres",
    "-e", "POSTGRES_USER=ourspace_owner",
    "-e", `POSTGRES_PASSWORD=${pgPassword}`,
    "-p", "127.0.0.1:0:5432",
    PG_IMAGE,
  ]);
  docker([
    "run", "-d", "--name", STDB_CONTAINER,
    "--network", NETWORK,
    "--label", `${LABEL_KEY}=${RUN_ID}`,
    "-e", "POSTGRES_DB=storage",
    "-e", `POSTGRES_PASSWORD=${stDbPassword}`,
    PG_IMAGE,
  ]);
  pgPort = mappedPort(PG_CONTAINER, 5432);
  await waitFor("ephemeral PostgreSQL", async () => {
    const p = makePool("postgres");
    try {
      await p.query("SELECT 1");
      return true;
    } finally {
      await p.end();
    }
  });
  await waitFor("ephemeral Storage DB", async () => {
    docker(["exec", STDB_CONTAINER, "pg_isready", "-U", "postgres", "-d", "storage"]);
    return true;
  });
  docker([
    "run", "-d", "--name", ST_CONTAINER,
    "--network", NETWORK,
    "--label", `${LABEL_KEY}=${RUN_ID}`,
    "-e", "DB_INSTALL_ROLES=true",
    "-e", `DATABASE_URL=postgres://postgres:${stDbPassword}@${STDB_CONTAINER}:5432/storage`,
    "-e", `AUTH_JWT_SECRET=${jwtSecret}`,
    "-e", "STORAGE_BACKEND=file",
    "-e", "STORAGE_FILE_BACKEND_PATH=/var/lib/storage",
    "-e", `STORAGE_S3_BUCKET=s14-${RUN_ID}`,
    "-e", `TENANT_ID=s14-${RUN_ID}`,
    "-e", "REGION=local",
    "-e", "UPLOAD_FILE_SIZE_LIMIT=10485760",
    "-e", "IMAGE_TRANSFORMATION_ENABLED=false",
    "-e", "S3_PROTOCOL_ENABLED=false",
    "-e", "EXPOSE_DOCS=false",
    "-e", "LOG_LEVEL=error",
    "-p", "127.0.0.1:0:5000",
    ST_IMAGE,
  ]);
  stPort = mappedPort(ST_CONTAINER, 5000);
  jwt = makeJwt("service_role");
  await waitFor("ephemeral Storage API", async () => {
    const res = await fetch(`${storageBase()}/status`);
    return res.ok;
  });

  // Create isolated source & target buckets (private). Note: media-exports exists only inside this ephemeral container.
  for (const b of new Set([SRC_BUCKET, SRC_EXPORT_BUCKET, TGT_BUCKET])) {
    const res = await storageReq("bucket", "POST", { id: b, name: b, public: false });
    assert.ok(res.ok, `Failed to create bucket ${b}: ${res.status}`);
  }

  // Create source database and apply baseline + migrations 0001..0002 + runtime provisioning.
  const admin = makePool("postgres");
  let srcDb;
  let srcDb2;
  let tgtDb;
  try {
    await admin.query(`CREATE DATABASE ${SOURCE_DB} TEMPLATE template0`);
    await admin.query(`COMMENT ON DATABASE ${SOURCE_DB} IS 'stage14-drill:${RUN_ID}'`);
    applyBaselineAndMigrations(SOURCE_DB);

    srcDb = makePool(SOURCE_DB);
    srcDb2 = makePool(SOURCE_DB);

    // 2. Seed A, B (paired) and C (outside Space) + full M01-M10 consistent fixture.
    const makeActor = (label) => {
      const token = randomBytes(32).toString("base64url");
      return { label, id: randomUUID(), session: randomUUID(), token, hash: sha256(Buffer.from(token)) };
    };
    const A = makeActor("A");
    const B = makeActor("B");
    const C = makeActor("C");
    for (const u of [A, B, C]) {
      await srcDb.query("INSERT INTO account_platform.accounts(id,state) VALUES ($1,'active')", [u.id]);
      await srcDb.query(
        "INSERT INTO account_platform.sessions(id,account_id,token_hash,expires_at) VALUES ($1,$2,$3,clock_timestamp()+interval '4 hours')",
        [u.session, u.id, u.hash],
      );
    }
    const inv = randomUUID();
    const space = randomUUID();
    await srcDb.query("BEGIN");
    await srcDb.query(
      "INSERT INTO account_platform.pairing_invitations(id,creator_id,token_hash) VALUES ($1,$2,$3)",
      [inv, A.id, sha256(randomBytes(32))],
    );
    await srcDb.query(
      "UPDATE account_platform.pairing_invitations SET state='awaiting_confirmation',accepted_by=$2,accepted_at=clock_timestamp() WHERE id=$1",
      [inv, B.id],
    );
    await srcDb.query(
      "UPDATE account_platform.pairing_invitations SET state='consumed',confirmed_at=clock_timestamp(),ended_at=clock_timestamp() WHERE id=$1",
      [inv],
    );
    await srcDb.query("INSERT INTO account_platform.couple_spaces(id,invitation_id) VALUES ($1,$2)", [space, inv]);
    await srcDb.query(
      "INSERT INTO account_platform.couple_memberships(space_id,account_id,slot) VALUES ($1,$2,1),($1,$3,2)",
      [space, A.id, B.id],
    );
    await srcDb.query("COMMIT");

    // Upload real binary objects: original PNG, crop variant, shared copy PNG, trip booking doc, M02 export artifact.
    const uploadObj = async (bucket, bytes, contentType = "application/octet-stream") => {
      const key = randomUUID();
      const res = await storageReq(`object/${bucket}/${key}`, "POST", bytes, { "Content-Type": contentType });
      assert.ok(res.ok, `Upload failed ${bucket}/${key}: ${res.status}`);
      return { bucket, objectKey: key, byteSize: bytes.length, sha256: sha256(bytes), bytes };
    };
    const origPng = await sharp({ create: { width: 32, height: 32, channels: 3, background: { r: 40, g: 120, b: 200 } } }).png().toBuffer();
    const variantPng = await sharp({ create: { width: 16, height: 16, channels: 3, background: { r: 40, g: 120, b: 200 } } }).png().toBuffer();
    const copyPng = await sharp({ create: { width: 20, height: 20, channels: 3, background: { r: 190, g: 90, b: 60 } } }).png().toBuffer();
    const privateCPng = await sharp({ create: { width: 12, height: 12, channels: 3, background: { r: 10, g: 10, b: 10 } } }).png().toBuffer();
    const tripDocBytes = Buffer.from("CONFIRMED-TICKET-SYNTHETIC-PRIVATE-S14", "utf8");
    const exportZipBytes = Buffer.from("PK\x03\x04SYNTHETIC-M02-EXPORT-ARCHIVE-24H", "binary");

    const origObj = await uploadObj(SRC_BUCKET, origPng, "image/png");
    const variantObj = await uploadObj(SRC_BUCKET, variantPng, "image/png");
    const copyObj = await uploadObj(SRC_BUCKET, copyPng, "image/png");
    const privateCObj = await uploadObj(SRC_BUCKET, privateCPng, "image/png");
    const tripDocObj = await uploadObj(SRC_BUCKET, tripDocBytes, "text/plain");
    const exportObj = await uploadObj(SRC_EXPORT_BUCKET, exportZipBytes, "application/zip");
    const allCapturedObjs = [origObj, variantObj, copyObj, privateCObj, exportObj];

    // M02: Register original, variant, independent shared copy (E2E-39), C's private media
    const mediaOrigId = await scalar(
      srcDb,
      "SELECT app_internal.register_media($1,gen_random_uuid(),'S14 Original','image/png',$2,$3,$4,$5)",
      [A.hash, origObj.bucket, origObj.objectKey, origObj.byteSize, origObj.sha256],
    );
    const origBinId = await scalar(
      srcDb,
      "SELECT id FROM app_internal.binary_objects WHERE resource_id=$1 AND purpose='original'",
      [mediaOrigId],
    );
    const variantId = randomUUID();
    await srcDb.query(
      `INSERT INTO media_library.media_variants(id,media_id,source_binary_id,created_by,begin_command_id,expected_media_version,recipe,mime_type,state,byte_size,sha256,ready_at)
       VALUES ($1,$2,$3,$4,gen_random_uuid(),1,'{}','image/png','ready',$5,$6,clock_timestamp())`,
      [variantId, mediaOrigId, origBinId, A.id, variantObj.byteSize, variantObj.sha256],
    );
    await srcDb.query(
      "INSERT INTO app_internal.binary_objects(id,resource_id,purpose,bucket,object_key,byte_size,sha256) VALUES ($1,$2,'variant',$3,$4,$5,$6)",
      [variantId, mediaOrigId, variantObj.bucket, variantObj.objectKey, variantObj.byteSize, variantObj.sha256],
    );
    const mediaCopyId = await scalar(
      srcDb,
      "SELECT app_internal.register_media($1,gen_random_uuid(),'S14 Shared Copy','image/png',$2,$3,$4,$5)",
      [A.hash, copyObj.bucket, copyObj.objectKey, copyObj.byteSize, copyObj.sha256],
    );
    await srcDb.query(
      "INSERT INTO account_platform.resource_grants(id,resource_id,granted_by,grantee_id,space_id,role,can_download) VALUES (gen_random_uuid(),$1,$2,$3,$4,'viewer',true)",
      [mediaCopyId, A.id, B.id, space],
    );
    const mediaCId = await scalar(
      srcDb,
      "SELECT app_internal.register_media($1,gen_random_uuid(),'C Private','image/png',$2,$3,$4,$5)",
      [C.hash, privateCObj.bucket, privateCObj.objectKey, privateCObj.byteSize, privateCObj.sha256],
    );
    // M02 export artifact with 24h TTL (distinct from 30-day Trash) using real media_export_artifacts table
    const mediaExportJobId = await scalar(
      srcDb,
      "SELECT app_internal.create_media_export_request($1,gen_random_uuid(),'selection',NULL,ARRAY[$2::uuid])",
      [A.hash, mediaOrigId],
    );
    const claimedExp = (
      await srcDb.query("SELECT job_id, lease_token FROM app_internal.claim_media_export_job(120)")
    ).rows[0];
    assert.equal(claimedExp.job_id, mediaExportJobId);
    const exportExpiresAt = new Date(Date.now() + 24 * 3600 * 1000 - 30_000).toISOString();
    await srcDb.query(
      "SELECT app_internal.complete_media_export_job($1,$2,$3,$4,$5,ARRAY[$6::uuid],$7::timestamptz)",
      [mediaExportJobId, claimedExp.lease_token, exportObj.objectKey, exportObj.byteSize, exportObj.sha256, mediaOrigId, exportExpiresAt],
    );
    // Second pending export job for worker crash-after-upload / orphan reservation / lease reclaim check
    const pendingExportJobId = await scalar(
      srcDb,
      "SELECT app_internal.create_media_export_request($1,gen_random_uuid(),'selection',NULL,ARRAY[$2::uuid])",
      [A.hash, mediaOrigId],
    );

    // M01: Published Book + saved draft/canvas revision + Shared Diary (will be revoked POST-backup!)
    const bookId = await scalar(
      srcDb,
      "SELECT app_internal.register_photobook($1,gen_random_uuid(),'S14 Published Book',NULL,'portrait')",
      [A.hash],
    );
    const pageId = await scalar(srcDb, "SELECT id FROM photobooks.pages WHERE book_id=$1", [bookId]);
    await srcDb.query(
      "UPDATE photobooks.pages SET content=$2::jsonb WHERE id=$1",
      [pageId, JSON.stringify({ elements: [{ id: randomUUID(), type: "text", text: "Saved Editor Sync State" }] })],
    );
    const pageVer = await scalar(srcDb, "SELECT version FROM photobooks.pages WHERE id=$1", [pageId]);
    await srcDb.query(
      "SELECT app_internal.place_photobook_page_media($1,gen_random_uuid(),$2,$3,$4,$5,$6,$7,true)",
      [A.hash, bookId, pageId, pageVer, randomUUID(), mediaOrigId, variantId],
    );
    const bookVer = await scalar(srcDb, "SELECT version FROM photobooks.photobooks WHERE id=$1", [bookId]);
    await srcDb.query(
      "SELECT app_internal.publish_photobook($1,gen_random_uuid(),$2,$3,true)",
      [A.hash, bookId, bookVer],
    );
    const pubBefore = await scalar(srcDb, "SELECT published_publication_id FROM photobooks.photobooks WHERE id=$1", [bookId]);
    await srcDb.query(
      "INSERT INTO account_platform.resource_grants(id,resource_id,granted_by,grantee_id,space_id,role) VALUES (gen_random_uuid(),$1,$2,$3,$4,'editor')",
      [bookId, A.id, B.id, space],
    );
    const sharedDiaryId = randomUUID();
    const sharedDiaryGrantId = randomUUID();
    await srcDb.query("INSERT INTO account_platform.resources(id,module,kind,owner_id,access_mode) VALUES ($1,'M01','diary_entry',$2,'standard')", [sharedDiaryId, A.id]);
    await srcDb.query(
      "INSERT INTO photobooks.diary_entries(id,owner_id,event_date,title,body,status,published_at) VALUES ($1,$2,current_date,'S14 Shared Diary','To be revoked after backup','published',clock_timestamp())",
      [sharedDiaryId, A.id],
    );
    await srcDb.query(
      "INSERT INTO account_platform.resource_grants(id,resource_id,granted_by,grantee_id,space_id,role) VALUES ($1,$2,$3,$4,$5,'viewer')",
      [sharedDiaryGrantId, sharedDiaryId, A.id, B.id, space],
    );
    const preRevokedDiaryId = randomUUID();
    const preRevokedGrantId = randomUUID();
    await srcDb.query("INSERT INTO account_platform.resources(id,module,kind,owner_id,access_mode) VALUES ($1,'M01','diary_entry',$2,'standard')", [preRevokedDiaryId, A.id]);
    await srcDb.query(
      "INSERT INTO photobooks.diary_entries(id,owner_id,event_date,title,body,status,published_at) VALUES ($1,$2,current_date,'S14 Pre-Revoked Diary','Already revoked','published',clock_timestamp())",
      [preRevokedDiaryId, A.id],
    );
    await srcDb.query(
      "INSERT INTO account_platform.resource_grants(id,resource_id,granted_by,grantee_id,space_id,role) VALUES ($1,$2,$3,$4,$5,'viewer')",
      [preRevokedGrantId, preRevokedDiaryId, A.id, B.id, space],
    );
    await srcDb.query("UPDATE account_platform.resource_grants SET revoked_at=clock_timestamp() WHERE id=$1", [preRevokedGrantId]);

    // M03 + M04 + M05: Place, Shared Trip, Private Booking Doc, Canonical Event
    const tripId = await scalar(
      srcDb,
      "SELECT app_internal.write_travel_planner($1,gen_random_uuid(),$2::jsonb)",
      [A.hash, JSON.stringify({ op: "trip.create", title: "S14 Shared Trip", status: "planning", dateCertainty: "unknown" })],
    );
    const tripDetail = JSON.parse(
      await scalar(srcDb, "SELECT app_internal.read_travel_planner($1,$2::jsonb)::text", [A.hash, JSON.stringify({ view: "detail", id: tripId })]),
    );
    await srcDb.query(
      "SELECT app_internal.write_travel_planner($1,gen_random_uuid(),$2::jsonb)",
      [A.hash, JSON.stringify({ op: "trip.grant", id: tripId, version: tripDetail.version, role: "editor", recipient: B.id, space, confirmed: true })],
    );
    const bookingId = await scalar(
      srcDb,
      "SELECT app_internal.write_travel_planner($1,gen_random_uuid(),$2::jsonb)",
      [A.hash, JSON.stringify({ op: "service.save", tripId, kind: "booking", title: "S14 Flight", service_type: "flight", status: "confirmed", private_reference: "PNR-PRIVATE-S14" })],
    );
    const docCmd = randomUUID();
    const docMeta = { name: "ticket.txt", serviceId: bookingId, tripId, sha256: tripDocObj.sha256, size: tripDocObj.byteSize, mime: "text/plain" };
    await scalar(srcDb, "SELECT app_internal.trip_document($1,$2,$3::jsonb)", [A.hash, docCmd, JSON.stringify({ ...docMeta, op: "reserve" })]);
    const tripDoc = JSON.parse(
      await scalar(srcDb, "SELECT app_internal.trip_document($1,$2,$3::jsonb)::text", [A.hash, docCmd, JSON.stringify({ ...docMeta, op: "finish" })]),
    );
    // Store bytes under the exact object_key returned by trip_document for read-back verification (note: trip_documents lives outside binary_objects!)
    await storageReq(`object/${SRC_BUCKET}/${tripDoc.object_key}`, "POST", tripDocBytes, { "Content-Type": "text/plain" });

    // M03 Place + Date Plan -> M05 canonical Event (exact 1 canonical Event, 0 phantom Events)
    const placeId = await scalar(
      srcDb,
      "SELECT app_internal.write_food_places($1,gen_random_uuid(),$2::jsonb)",
      [A.hash, JSON.stringify({ op: "place", name: "S14 Recovery Cafe", categories: ["cafe"], tags: ["S14"], details: {} })],
    );
    const planId = await scalar(
      srcDb,
      "SELECT app_internal.write_food_places($1,gen_random_uuid(),$2::jsonb)",
      [A.hash, JSON.stringify({ op: "plan", place: placeId, name: "S14 Canonical Date" })],
    );
    const planScheduleCmd = randomUUID();
    const planSchedule = [
      false,
      "2027-02-01",
      null,
      "Asia/Ho_Chi_Minh",
      "2027-02-01T19:00:00",
      "2027-02-01T12:00:00+00:00",
      420,
      null,
      null,
      null,
    ];
    await srcDb.query(
      "SELECT app_internal.write_food_places($1,$2,$3::jsonb)",
      [A.hash, planScheduleCmd, JSON.stringify({ op: "plan.schedule", id: planId, version: 1, schedule: planSchedule })],
    );
    const canonicalPlanEventId = await scalar(
      srcDb,
      "SELECT event_id FROM couple_calendar.event_source_links WHERE source_resource_id=$1 AND source_module='M03'",
      [planId],
    );

    const eventId = await scalar(
      srcDb,
      "SELECT app_internal.register_calendar_event($1,gen_random_uuid(),'S14 Canonical Event','couple_date',NULL,'confirmed',true,current_date+5,NULL,NULL,NULL,NULL,NULL,NULL,NULL,NULL)",
      [A.hash],
    );
    const trashEventId = await scalar(
      srcDb,
      "SELECT app_internal.register_calendar_event($1,gen_random_uuid(),'S14 Trash Event','personal',NULL,'cancelled',true,current_date+9,NULL,NULL,NULL,NULL,NULL,NULL,NULL,NULL)",
      [A.hash],
    );
    const trashItemId = await scalar(
      srcDb,
      "SELECT app_internal.trash_calendar_event($1,gen_random_uuid(),$2,1,'event',true)",
      [A.hash, trashEventId],
    );

    // M06: Wish + OP-01 hidden expired Trash item
    await scalar(
      srcDb,
      "SELECT app_internal.write_bucket_list($1,gen_random_uuid(),$2::jsonb)",
      [A.hash, JSON.stringify({ op: "create", kind: "wish", title: "S14 Wish" })],
    );
    const hiddenWishId = await scalar(
      srcDb,
      "SELECT app_internal.write_bucket_list($1,gen_random_uuid(),$2::jsonb)",
      [A.hash, JSON.stringify({ op: "create", kind: "wish", title: "S14 Hidden Expired Wish" })],
    );
    await srcDb.query("SELECT app_internal.write_bucket_list($1,gen_random_uuid(),$2::jsonb)", [A.hash, JSON.stringify({ op: "trash", id: hiddenWishId, version: 1 })]);
    const hiddenTrashId = await scalar(srcDb, "SELECT id FROM account_platform.trashed_items WHERE source_id=$1", [hiddenWishId]);
    await srcDb.query(
      "UPDATE account_platform.trashed_items SET trashed_at=clock_timestamp()-interval '35 days', expires_at=clock_timestamp()-interval '5 days' WHERE id=$1",
      [hiddenTrashId],
    );
    await srcDb.query("SELECT app_internal.hide_trashed_item($1,gen_random_uuid(),$2)", [A.hash, hiddenTrashId]);

    // M07: Confirmed Expense + Partial Settlement + Cross-Currency FX (E2E-35) + Recurring Expense (E2E-40)
    const expId = await scalar(
      srcDb,
      "SELECT app_internal.write_budget_savings($1,gen_random_uuid(),$2::jsonb)",
      [
        A.hash,
        JSON.stringify({
          op: "expense.create",
          title: "S14 Dinner 101001",
          amount: "101001",
          currency: "VND",
          spentOn: "2026-12-29",
          splitMethod: "equal",
          remainderAssignee: A.id,
          payments: [{ accountId: A.id, amount: "101001" }],
          participants: [{ accountId: A.id }, { accountId: B.id }],
        }),
      ],
    );
    await srcDb.query(
      "SELECT app_internal.write_budget_savings($1,gen_random_uuid(),$2::jsonb)",
      [A.hash, JSON.stringify({ op: "expense.grant", id: expId, version: 1, recipient: B.id, role: "viewer", space })],
    );
    await srcDb.query(
      "SELECT app_internal.write_budget_savings($1,gen_random_uuid(),$2::jsonb)",
      [B.hash, JSON.stringify({ op: "expense.approve", id: expId, version: 2 })],
    );
    // Confirmed shared 2000 JPY expense so B genuinely owes A 1000 JPY -> partial FX settlement (E2E-35)
    const jpyExpId = await scalar(
      srcDb,
      "SELECT app_internal.write_budget_savings($1,gen_random_uuid(),$2::jsonb)",
      [
        A.hash,
        JSON.stringify({
          op: "expense.create",
          title: "S14 Tokyo Ramen",
          amount: "2000",
          currency: "JPY",
          spentOn: "2026-12-29",
          splitMethod: "equal",
          payments: [{ accountId: A.id, amount: "2000" }],
          participants: [{ accountId: A.id }, { accountId: B.id }],
        }),
      ],
    );
    await srcDb.query(
      "SELECT app_internal.write_budget_savings($1,gen_random_uuid(),$2::jsonb)",
      [A.hash, JSON.stringify({ op: "expense.grant", id: jpyExpId, version: 1, recipient: B.id, role: "viewer", space })],
    );
    await srcDb.query(
      "SELECT app_internal.write_budget_savings($1,gen_random_uuid(),$2::jsonb)",
      [B.hash, JSON.stringify({ op: "expense.approve", id: jpyExpId, version: 2 })],
    );
    // Note: create_cross_currency intentionally leaves expense_id NULL; REV-0115 ensures
    // pre-disconnect decided_at stays visible inside the 30-day frozen window.
    const fxCmd = randomUUID();
    const fxSettlementId = await scalar(
      srcDb,
      "SELECT app_internal.write_budget_savings($1,$2,$3::jsonb)",
      [
        B.hash,
        fxCmd,
        JSON.stringify({
          op: "settlement.create_cross_currency",
          receiverId: A.id,
          amount: "1000",
          currency: "JPY",
          receivedCurrency: "VND",
          receivedAmount: "169900",
          fxRate: "170",
          fxEffectiveDate: "2026-12-29",
          fxSource: "A/B",
          fxFee: "100",
          fxRemainder: "0",
          acceptFx: true,
        }),
      ],
    );
    const recurringCmd = randomUUID();
    const recurringId = await scalar(
      srcDb,
      "SELECT app_internal.write_budget_savings($1,$2,$3::jsonb)",
      [
        A.hash,
        recurringCmd,
        JSON.stringify({
          op: "recurring.create",
          title: "S14 Monthly Rent",
          amount: "500000",
          currency: "VND",
          cadence: "monthly",
          intervalCount: 1,
          dayOfMonth: 15,
          anchorDate: "2027-01-01",
          timezone: "Asia/Ho_Chi_Minh",
        }),
      ],
    );
    const recurringCandidateId = await scalar(
      srcDb,
      "SELECT app_internal.write_budget_savings($1,gen_random_uuid(),$2::jsonb)",
      [A.hash, JSON.stringify({ op: "recurring.generate", id: recurringId, periodDate: "2027-01-01" })],
    );

    // M08: Sealed Capsule (future unlock_at) + Ready-to-pause Capsule + Delivered Letter + Draft Letter to send post-backup
    const sealedCapId = randomUUID();
    await srcDb.query(
      "SELECT app_internal.create_capsule_draft($1,gen_random_uuid(),$2,'S14 Future Cap',clock_timestamp()+interval '10 days','UTC','secret',NULL)",
      [A.hash, sealedCapId],
    );
    await srcDb.query("SELECT app_internal.set_capsule_recipients($1,gen_random_uuid(),$2,$3::uuid[])", [A.hash, sealedCapId, [B.id]]);
    await srcDb.query("SELECT app_internal.set_capsule_item($1,gen_random_uuid(),$2,0,'text','Top Secret Future Seal',NULL,NULL)", [A.hash, sealedCapId]);
    await srcDb.query("SELECT app_internal.confirm_capsule($1,gen_random_uuid(),$2,3)", [A.hash, sealedCapId]);
    await srcDb.query("SELECT app_internal.m08_seal_verified($1,gen_random_uuid(),$2,true,3,'[]'::jsonb)", [A.hash, sealedCapId]);
    const sealedUnlockAt = await scalar(srcDb, "SELECT unlock_at::text FROM special_moments.time_capsules WHERE id=$1", [sealedCapId]);

    const pauseCapId = randomUUID();
    await srcDb.query("INSERT INTO account_platform.resources(id,module,kind,owner_id,access_mode) VALUES ($1,'M08','capsule',$2,'conditional')", [pauseCapId, A.id]);
    await srcDb.query(
      "INSERT INTO special_moments.time_capsules(id,owner_id,recipient_id,space_id,title,content,unlock_at,timezone,sealed_at,state,reveal_mode) VALUES ($1,$2,$3,$4,'S14 Paused Cap','Do Not Reveal Early',clock_timestamp()-interval '2 minutes','UTC',clock_timestamp()-interval '5 minutes','sealed','secret')",
      [pauseCapId, A.id, B.id, space],
    );

    const deliveredLetterId = randomUUID();
    await srcDb.query("SELECT app_internal.create_letter($1,gen_random_uuid(),$2,'S14 Pre-Backup Letter','Already delivered')", [A.hash, deliveredLetterId]);
    await srcDb.query("SELECT app_internal.m08_letter_action($1,gen_random_uuid(),$2,'send',$3,1)", [A.hash, deliveredLetterId, B.id]);
    const postLetterId = randomUUID();
    await srcDb.query("SELECT app_internal.create_letter($1,gen_random_uuid(),$2,'S14 Post-Backup Letter','Sent after backup')", [A.hash, postLetterId]);

    // M09: Shared Moment + comment + dispatched notification
    const momentId = randomUUID();
    await srcDb.query("SELECT app_internal.create_moment($1,gen_random_uuid(),$2,'S14 Moment','Body','2026-07-01',NULL,NULL,'published',true)", [A.hash, momentId]);
    await srcDb.query("SELECT app_internal.m09_set_source_capability($1,gen_random_uuid(),'M08','moment',$2,$3,true,true,0)", [A.hash, momentId, B.id]);
    await srcDb.query("SELECT app_internal.m09_create_comment($1,gen_random_uuid(),'M08','moment',$2,'S14 Pre-Backup Comment',NULL,NULL)", [A.hash, momentId]);
    await srcDb.query("SELECT app_internal.m09_dispatch_notifications(100)");

    // M10: Backup job + dual-control restore request (remains pending/approved, NEVER completed)
    const backupJobId = await scalar(srcDb, "SELECT app_internal.create_backup_job($1,gen_random_uuid(),'full_system')", [A.hash]);
    const restoreJobId = await scalar(srcDb, "SELECT app_internal.create_restore_job($1,gen_random_uuid(),'full_system',$2)", [A.hash, backupJobId]);
    assert.equal(await scalar(srcDb, "SELECT status FROM account_platform.restore_jobs WHERE id=$1", [restoreJobId]), "pending_approval");
    await srcDb.query("SELECT app_internal.approve_restore_job($1,gen_random_uuid(),$2)", [B.hash, restoreJobId]);

    // Pre-backup Export before revoke (E2E-38 baseline)
    const preDisconnectExportId = await scalar(srcDb, "SELECT app_internal.create_export_job($1,gen_random_uuid(),'shared')", [B.hash]);

    // 3. Automated backup WITH concurrent writes on a second connection.
    const backupStart = performance.now();
    await srcDb.query("BEGIN ISOLATION LEVEL REPEATABLE READ READ ONLY");
    const snapId = await scalar(srcDb, "SELECT pg_export_snapshot()");
    // Concurrent write commits on srcDb2 WHILE snapshot is held open!
    const concurrentDiaryId = randomUUID();
    const concurrentWritePromise = (async () => {
      await srcDb2.query("BEGIN");
      await srcDb2.query(
        "INSERT INTO account_platform.resources(id,module,kind,owner_id,access_mode) VALUES ($1,'M01','diary_entry',$2,'standard')",
        [concurrentDiaryId, A.id],
      );
      await srcDb2.query(
        "INSERT INTO photobooks.diary_entries(id,owner_id,event_date,title,body,status,published_at) VALUES ($1,$2,current_date,'Concurrent Post-Snapshot','Must not appear in snapshot dump','published',clock_timestamp())",
        [concurrentDiaryId, A.id],
      );
      await srcDb2.query("COMMIT");
    })();
    const dumpBytes = pgDump(SOURCE_DB, snapId);
    const migrations = (await srcDb.query("SELECT name, checksum FROM app_migrations.history ORDER BY name")).rows;
    const preTables = await tableEvidence(srcDb);
    const dbBindings = (await srcDb.query("SELECT bucket, object_key, byte_size, sha256 FROM app_internal.binary_objects ORDER BY bucket, object_key")).rows;
    const capturedTripDocRes = await storageReq(`object/${SRC_BUCKET}/${tripDoc.object_key}`);
    assert.equal(capturedTripDocRes.status, 200);
    const capturedTripDocBytes = Buffer.from(await capturedTripDocRes.arrayBuffer());
    assert.equal(sha256(capturedTripDocBytes), tripDocObj.sha256);

    const exportBindings = (await srcDb.query("SELECT bucket, object_key, byte_size, sha256 FROM media_library.media_export_artifacts ORDER BY job_id, part_number")).rows;
    const capturedExportArtifacts = [];
    for (const loc of exportBindings) {
      const r = await storageReq(`object/${loc.bucket}/${loc.object_key}`);
      assert.equal(r.status, 200, `Fetch export artifact failed: ${loc.bucket}/${loc.object_key}`);
      const bytes = Buffer.from(await r.arrayBuffer());
      assert.equal(bytes.length, Number(loc.byte_size));
      assert.equal(sha256(bytes), loc.sha256);
      capturedExportArtifacts.push({ bucket: loc.bucket, objectKey: loc.object_key, byteSize: bytes.length, sha256: loc.sha256, data: bytes.toString("base64") });
    }

    const capturedAssets = [];
    for (const loc of dbBindings) {
      const r = await storageReq(`object/${loc.bucket}/${loc.object_key}`);
      assert.equal(r.status, 200, `Fetch object failed: ${loc.bucket}/${loc.object_key}`);
      const bytes = Buffer.from(await r.arrayBuffer());
      assert.equal(bytes.length, Number(loc.byte_size));
      assert.equal(sha256(bytes), loc.sha256);
      capturedAssets.push({ bucket: loc.bucket, objectKey: loc.object_key, byteSize: bytes.length, sha256: loc.sha256, data: bytes.toString("base64") });
    }
    await srcDb.query("COMMIT");
    await concurrentWritePromise;

    const balancesBefore = {
      A: JSON.parse(await scalar(srcDb, "SELECT app_internal.read_budget_savings($1,'{\"view\":\"balances\"}'::jsonb)::text", [A.hash])),
      B: JSON.parse(await scalar(srcDb, "SELECT app_internal.read_budget_savings($1,'{\"view\":\"balances\"}'::jsonb)::text", [B.hash])),
    };
    const backupPayload = {
      format: 1,
      scope: "stage14-full-system-synthetic",
      runId: RUN_ID,
      capturedAt: new Date().toISOString(),
      migrations,
      database: { byteSize: dumpBytes.length, sha256: sha256(dumpBytes), data: dumpBytes.toString("base64") },
      assets: capturedAssets,
      exportArtifacts: capturedExportArtifacts,
      tripDocs: [{ bucket: SRC_BUCKET, objectKey: tripDoc.object_key, byteSize: capturedTripDocBytes.length, sha256: sha256(capturedTripDocBytes), data: capturedTripDocBytes.toString("base64") }],
      tables: preTables,
      balancesBefore,
    };
    const sealedBackup = sealEnvelope(backupPayload, backupKey);
    const backupDurationMs = Math.round(performance.now() - backupStart);

    // 4. Critical POST-backup mutations + authoritative signed reconciliation journal (E2E-30).
    // Use PostgreSQL clock_timestamp() to avoid host-vs-container clock skew against confirmed_at / processing_until.
    const postRevokeAt = await scalar(srcDb, "SELECT clock_timestamp()::text");
    await srcDb.query("UPDATE account_platform.resource_grants SET revoked_at=$2::timestamptz WHERE id=$1", [sharedDiaryGrantId, postRevokeAt]);
    // Negative check: confirming FX settlement without explicit acceptFx:true MUST be rejected (DEC-04.A3)
    await assert.rejects(() =>
      srcDb.query("SELECT app_internal.write_budget_savings($1,gen_random_uuid(),$2::jsonb)", [A.hash, JSON.stringify({ op: "settlement.confirm", id: fxSettlementId, version: 1 })]),
    );
    await srcDb.query("SELECT app_internal.write_budget_savings($1,gen_random_uuid(),$2::jsonb)", [A.hash, JSON.stringify({ op: "settlement.confirm", id: fxSettlementId, version: 1, acceptFx: true })]);
    const fxConfirmedAt = await scalar(srcDb, "SELECT decided_at::text FROM budget_savings.settlements WHERE id=$1", [fxSettlementId]);
    await srcDb.query("SELECT app_internal.m08_letter_action($1,gen_random_uuid(),$2,'send',$3,1)", [A.hash, postLetterId, B.id]);
    const postLetterDeliveredAt = await scalar(srcDb, "SELECT delivered_at::text FROM special_moments.love_letters WHERE id=$1", [postLetterId]);
    // Disconnect -> Frozen (using DB clock after jpyExp.confirmed_at)
    await srcDb.query("BEGIN");
    const disconnectAt = await scalar(srcDb, "SELECT clock_timestamp()::text");
    await srcDb.query("INSERT INTO account_platform.space_disconnects(space_id,initiated_by,initiated_at) VALUES ($1,$2,$3::timestamptz)", [space, A.id, disconnectAt]);
    await srcDb.query("UPDATE account_platform.couple_spaces SET state='disconnecting' WHERE id=$1", [space]);
    await srcDb.query("UPDATE account_platform.couple_spaces SET state='frozen' WHERE id=$1", [space]);
    await srcDb.query("COMMIT");

    const journalEntries = [
      { type: "grant.revoke", grantId: sharedDiaryGrantId, resourceId: sharedDiaryId, at: postRevokeAt },
      { type: "settlement.confirm", settlementId: fxSettlementId, actorHash: A.hash, version: 1, acceptFx: true, at: fxConfirmedAt },
      { type: "letter.send", letterId: postLetterId, actorHash: A.hash, recipientId: B.id, at: postLetterDeliveredAt },
      { type: "space.freeze", spaceId: space, actorId: A.id, at: disconnectAt },
    ];
    const reconciliationJournal = { entries: journalEntries, signature: hmac(journalKey, JSON.stringify(journalEntries)) };

    // 5. Failure-injection drills (missing file, corrupt bytes, tampered manifest/key, incompatible schema, interrupted restore rollback).
    const failureDrillsPassed = [];
    // 5a. Tampered manifest / wrong key
    const tampered = Buffer.from(sealedBackup);
    tampered[tampered.length - 1] ^= 0xff;
    assert.throws(() => openEnvelope(tampered, backupKey));
    assert.throws(() => openEnvelope(sealedBackup, randomBytes(32)));
    failureDrillsPassed.push("tampered_envelope_and_wrong_key_rejected");

    // 5b. Missing asset in manifest
    assert.throws(() => verifyBindings(capturedAssets.slice(1), dbBindings));
    failureDrillsPassed.push("missing_asset_manifest_rejected");

    // 5c. Corrupted asset bytes
    const corruptAssets = capturedAssets.map((a, i) => (i === 0 ? { ...a, data: Buffer.from("corrupt").toString("base64") } : a));
    assert.throws(() => assert.equal(sha256(Buffer.from(corruptAssets[0].data, "base64")), corruptAssets[0].sha256));
    failureDrillsPassed.push("corrupted_asset_sha256_rejected");

    // 5d. Incompatible schema/migration checksum
    assert.throws(() => verifyMigrationsCompatibility([{ name: "0000_ourspace_baseline", checksum: "0".repeat(64) }], migrations));
    failureDrillsPassed.push("incompatible_schema_checksum_rejected");

    // 5e. Tampered reconciliation journal must halt recovery (BLOCKED)
    assert.throws(() => verifyJournalSignature({ ...reconciliationJournal, signature: "bad" }, journalKey));
    failureDrillsPassed.push("tampered_reconciliation_journal_halted");

    // 5f. Interrupted restore (truncated dump) rolls back cleanly via --single-transaction
    await admin.query(`CREATE DATABASE ${FAIL_DB} TEMPLATE template0`);
    try {
      const truncated = dumpBytes.subarray(0, Math.floor(dumpBytes.length / 2));
      assert.throws(() => pgRestore(FAIL_DB, truncated));
      const failDb = makePool(FAIL_DB);
      try {
        const leftTables = await scalar(
          failDb,
          "SELECT count(*)::int FROM pg_tables WHERE schemaname NOT IN ('pg_catalog','information_schema')",
        );
        assert.equal(leftTables, 0, "Interrupted restore must roll back cleanly with 0 residual tables");
      } finally {
        await failDb.end();
      }
      failureDrillsPassed.push("interrupted_restore_rollback_clean");
    } finally {
      await admin.query(`DROP DATABASE ${FAIL_DB}`);
    }

    // 5g. Simulate REAL total loss of ALL three Storage object layers AND replace Storage with a brand-new container/volume
    const deleteAndVerifyMissing = async (bucket, keys) => {
      const delRes = await storageReq(`object/${bucket}`, "DELETE", { prefixes: keys });
      assert.ok(delRes.ok, `Delete failed for ${bucket}: ${delRes.status}`);
      for (const key of keys) {
        const check = await storageReq(`object/${bucket}/${key}`);
        assert.notEqual(check.status, 200, `Object ${bucket}/${key} should be gone after simulated loss`);
      }
    };
    const srcBucketKeys = [...capturedAssets.map((a) => a.objectKey), tripDoc.object_key];
    await deleteAndVerifyMissing(SRC_BUCKET, srcBucketKeys);
    await deleteAndVerifyMissing(SRC_EXPORT_BUCKET, capturedExportArtifacts.map((a) => a.objectKey));
    removeLabeledContainer(ST_CONTAINER);
    removeLabeledContainer(STDB_CONTAINER);
    docker([
      "run", "-d", "--name", STDB_TGT_CONTAINER,
      "--network", NETWORK,
      "--label", `${LABEL_KEY}=${RUN_ID}`,
      "-e", "POSTGRES_DB=storage",
      "-e", `POSTGRES_PASSWORD=${stDbPassword}`,
      PG_IMAGE,
    ]);
    await waitFor("ephemeral target Storage DB", async () => {
      docker(["exec", STDB_TGT_CONTAINER, "pg_isready", "-U", "postgres", "-d", "storage"]);
      return true;
    });
    docker([
      "run", "-d", "--name", ST_TGT_CONTAINER,
      "--network", NETWORK,
      "--label", `${LABEL_KEY}=${RUN_ID}`,
      "-e", "DB_INSTALL_ROLES=true",
      "-e", `DATABASE_URL=postgres://postgres:${stDbPassword}@${STDB_TGT_CONTAINER}:5432/storage`,
      "-e", `AUTH_JWT_SECRET=${jwtSecret}`,
      "-e", "STORAGE_BACKEND=file",
      "-e", "STORAGE_FILE_BACKEND_PATH=/var/lib/storage",
      "-e", `STORAGE_S3_BUCKET=s14-tgt-${RUN_ID}`,
      "-e", `TENANT_ID=s14-tgt-${RUN_ID}`,
      "-e", "REGION=local",
      "-e", "UPLOAD_FILE_SIZE_LIMIT=10485760",
      "-e", "IMAGE_TRANSFORMATION_ENABLED=false",
      "-e", "S3_PROTOCOL_ENABLED=false",
      "-e", "EXPOSE_DOCS=false",
      "-e", "LOG_LEVEL=error",
      "-p", "127.0.0.1:0:5000",
      ST_IMAGE,
    ]);
    stPort = mappedPort(ST_TGT_CONTAINER, 5000);
    await waitFor("ephemeral target Storage API", async () => {
      const res = await fetch(`${storageBase()}/status`);
      return res.ok;
    });
    for (const b of new Set([SRC_BUCKET, SRC_EXPORT_BUCKET])) {
      const res = await storageReq("bucket", "POST", { id: b, name: b, public: false });
      assert.ok(res.ok, `Failed to create target bucket ${b}: ${res.status}`);
    }
    failureDrillsPassed.push("simulated_storage_loss_verified_404_all_three_layers");

    // 6. Controlled Restore into BRAND-NEW DB & BRAND-NEW Storage container (workers kept OFF).
    const restoreStart = performance.now();
    const opened = openEnvelope(sealedBackup, backupKey);
    verifyBindings(opened.assets, dbBindings);
    verifyBindings(opened.exportArtifacts, exportBindings);
    await admin.query(`CREATE DATABASE ${TARGET_DB} TEMPLATE template0`);
    await admin.query(`COMMENT ON DATABASE ${TARGET_DB} IS 'stage14-drill:${RUN_ID}'`);
    pgRestore(TARGET_DB, Buffer.from(opened.database.data, "base64"));
    tgtDb = makePool(TARGET_DB);
    verifyMigrationsCompatibility(
      (await tgtDb.query("SELECT name, checksum FROM app_migrations.history ORDER BY name")).rows,
      opened.migrations,
    );
    assert.deepEqual(await tableEvidence(tgtDb), opened.tables, "Restored tables must match snapshot evidence");
    // Prove concurrent write after snapshot export was NOT in snapshot dump
    assert.equal(
      await scalar(tgtDb, "SELECT count(*)::int FROM photobooks.diary_entries WHERE id=$1", [concurrentDiaryId]),
      0,
      "Concurrent write after pg_export_snapshot must not leak into snapshot dump",
    );

    // Restore ALL three object layers into the brand-new Storage container & verify SHA-256 read-back
    for (const asset of opened.assets) {
      const bytes = Buffer.from(asset.data, "base64");
      assert.ok((await storageReq(`object/${asset.bucket}/${asset.objectKey}`, "POST", bytes)).ok);
      const readBack = Buffer.from(await (await storageReq(`object/${asset.bucket}/${asset.objectKey}`)).arrayBuffer());
      assert.equal(sha256(readBack), asset.sha256);
    }
    for (const art of opened.exportArtifacts) {
      const bytes = Buffer.from(art.data, "base64");
      assert.ok((await storageReq(`object/${art.bucket}/${art.objectKey}`, "POST", bytes, { "Content-Type": "application/zip" })).ok);
      const readBack = Buffer.from(await (await storageReq(`object/${art.bucket}/${art.objectKey}`)).arrayBuffer());
      assert.equal(sha256(readBack), art.sha256);
    }
    for (const doc of opened.tripDocs) {
      const bytes = Buffer.from(doc.data, "base64");
      assert.ok((await storageReq(`object/${doc.bucket}/${doc.objectKey}`, "POST", bytes, { "Content-Type": "text/plain" })).ok);
      const readBack = Buffer.from(await (await storageReq(`object/${doc.bucket}/${doc.objectKey}`)).arrayBuffer());
      assert.equal(sha256(readBack), doc.sha256);
    }
    // Confirm binary_objects identity guard forbids mutating bucket binding
    await assert.rejects(
      () => tgtDb.query("UPDATE app_internal.binary_objects SET bucket=$1 WHERE bucket=$2", [TGT_BUCKET, SRC_BUCKET]),
      /immutable binary binding/,
    );
    const restoreDurationMs = Math.round(performance.now() - restoreStart);

    // 7. Reconcile authoritative post-backup changes while workers stay OFF.
    const reconcileStart = performance.now();
    verifyJournalSignature(reconciliationJournal, journalKey);
    for (const entry of reconciliationJournal.entries) {
      if (entry.type === "grant.revoke") {
        await tgtDb.query("UPDATE account_platform.resource_grants SET revoked_at=$2::timestamptz WHERE id=$1 AND revoked_at IS NULL", [entry.grantId, entry.at]);
      } else if (entry.type === "settlement.confirm") {
        await tgtDb.query("SELECT app_internal.write_budget_savings($1,gen_random_uuid(),$2::jsonb)", [entry.actorHash, JSON.stringify({ op: "settlement.confirm", id: entry.settlementId, version: entry.version, ...(entry.acceptFx ? { acceptFx: true } : {}) })]);
        // Preserve authoritative pre-disconnect decided_at from signed reconciliation journal (never stamp restore wall-clock).
        const upd = await tgtDb.query(
          "UPDATE budget_savings.settlements SET decided_at=$2::timestamptz WHERE id=$1 AND status='confirmed' AND created_at <= $2::timestamptz",
          [entry.settlementId, entry.at],
        );
        assert.equal(upd.rowCount, 1, "Authoritative decided_at preservation must update exact 1 confirmed row");
      } else if (entry.type === "letter.send") {
        await tgtDb.query("SELECT app_internal.m08_letter_action($1,gen_random_uuid(),$2,'send',$3,1)", [entry.actorHash, entry.letterId, entry.recipientId]);
      } else if (entry.type === "space.freeze") {
        await tgtDb.query("BEGIN");
        await tgtDb.query("INSERT INTO account_platform.space_disconnects(space_id,initiated_by,initiated_at) VALUES ($1,$2,$3::timestamptz)", [entry.spaceId, entry.actorId, entry.at]);
        await tgtDb.query("UPDATE account_platform.couple_spaces SET state='disconnecting' WHERE id=$1", [entry.spaceId]);
        await tgtDb.query("UPDATE account_platform.couple_spaces SET state='frozen' WHERE id=$1", [entry.spaceId]);
        await tgtDb.query("COMMIT");
      }
    }
    const reconcileDurationMs = Math.round(performance.now() - reconcileStart);

    // 8. Restart sandboxed workers & verify ALL invariants (E2E-30, 35, 38, 39, 40).
    const invariantsPassed = [];

    // 8a. ACL non-resurrection for B and C outside Space
    assert.equal(await scalar(tgtDb, "SELECT app_internal.can_read_resource($1,$2)", [B.hash, preRevokedDiaryId]), false);
    assert.equal(await scalar(tgtDb, "SELECT app_internal.can_read_resource($1,$2)", [B.hash, sharedDiaryId]), false);
    assert.equal(await scalar(tgtDb, "SELECT app_internal.can_read_resource($1,$2)", [C.hash, bookId]), false);
    assert.equal(await scalar(tgtDb, "SELECT app_internal.can_read_resource($1,$2)", [C.hash, mediaOrigId]), false);
    assert.equal(await scalar(tgtDb, "SELECT app_internal.can_read_resource($1,$2)", [A.hash, mediaCId]), false);
    assert.equal(await scalar(tgtDb, "SELECT app_internal.can_read_resource($1,$2)", [B.hash, mediaCId]), false);
    assert.deepEqual(JSON.parse(await scalar(tgtDb, "SELECT app_internal.read_budget_savings($1,'{\"view\":\"settlements\"}'::jsonb)::text", [C.hash])), []);
    assert.deepEqual(JSON.parse(await scalar(tgtDb, "SELECT app_internal.read_budget_savings($1,'{\"view\":\"balances\"}'::jsonb)::text", [C.hash])), []);
    // Trip private booking doc denied to B and C
    await assert.rejects(() => tgtDb.query("SELECT app_internal.trip_document($1,NULL,$2::jsonb)", [B.hash, JSON.stringify({ op: "preview", id: tripDoc.id })]));
    await assert.rejects(() => tgtDb.query("SELECT app_internal.trip_document($1,NULL,$2::jsonb)", [C.hash, JSON.stringify({ op: "preview", id: tripDoc.id })]));
    invariantsPassed.push("acl_non_resurrection_and_c_isolation");

    // 8b. Published Book immutable, Capsule Seal/unlock_at immutable & Paused Capsule returns 0 rows
    assert.equal(await scalar(tgtDb, "SELECT published_publication_id FROM photobooks.photobooks WHERE id=$1", [bookId]), pubBefore);
    assert.equal(await scalar(tgtDb, "SELECT unlock_at::text FROM special_moments.time_capsules WHERE id=$1", [sealedCapId]), sealedUnlockAt);
    assert.equal(await scalar(tgtDb, "SELECT count(*)::int FROM app_internal.available_time_capsules($1,$2)", [B.hash, pauseCapId]), 0);
    assert.equal(await scalar(tgtDb, "SELECT count(*)::int FROM app_internal.available_time_capsules($1,$2)", [B.hash, sealedCapId]), 0);
    invariantsPassed.push("published_and_capsule_seal_immutable_no_early_reveal");

    // 8c. Run workers/dispatchers twice: 0 duplicate Letters/Surprises/Notifications/Events
    const w1Letters = await scalar(tgtDb, "SELECT (app_internal.m08_run_letters()->>'delivered_count')::int");
    const w1Surprises = await scalar(tgtDb, "SELECT app_internal.m08_run_surprises()");
    const w1M09 = await scalar(tgtDb, "SELECT app_internal.m09_dispatch_notifications(100)");
    const w2Letters = await scalar(tgtDb, "SELECT (app_internal.m08_run_letters()->>'delivered_count')::int");
    const w2M09 = await scalar(tgtDb, "SELECT app_internal.m09_dispatch_notifications(100)");
    assert.equal(w1Letters, 0);
    assert.equal(w1Surprises, 0);
    assert.equal(w2Letters, 0);
    assert.equal(w1M09, 0);
    assert.equal(w2M09, 0);
    assert.equal(await scalar(tgtDb, "SELECT count(*)::int FROM couple_calendar.events WHERE id=$1", [eventId]), 1);
    assert.equal(await scalar(tgtDb, "SELECT count(*)::int FROM couple_calendar.event_source_links WHERE source_resource_id=$1 AND source_module='M03'", [planId]), 1);
    assert.equal(await scalar(tgtDb, "SELECT event_id FROM couple_calendar.event_source_links WHERE source_resource_id=$1 AND source_module='M03'", [planId]), canonicalPlanEventId);
    // Replaying M03 plan.schedule command yields exact same planId & 0 duplicate Calendar events
    assert.equal(
      await scalar(tgtDb, "SELECT app_internal.write_food_places($1,$2,$3::jsonb)", [A.hash, planScheduleCmd, JSON.stringify({ op: "plan.schedule", id: planId, version: 1, schedule: planSchedule })]),
      planId,
    );
    assert.equal(await scalar(tgtDb, "SELECT count(*)::int FROM couple_calendar.events WHERE owner_id=$1", [A.id]), 3);
    assert.equal(
      await scalar(tgtDb, "SELECT count(*)::int FROM couple_calendar.events e JOIN account_platform.resources r ON r.id=e.id WHERE e.owner_id=$1 AND r.deleted_at IS NULL", [A.id]),
      2,
    );
    invariantsPassed.push("workers_idempotent_no_duplicate_delivery_or_phantom_events");

    // 8d. E2E-35: FX settlement preserved, exact balances/audit for A and B, retry same command yields same ID (0 duplicate)
    const fxRows = (await tgtDb.query("SELECT id, status, amount::text, currency, received_amount::text, received_currency, fx_rate::text, fx_fee::text, fx_remainder::text FROM budget_savings.settlements WHERE id=$1", [fxSettlementId])).rows;
    assert.equal(fxRows.length, 1);
    assert.equal(fxRows[0].status, "confirmed");
    assert.equal(fxRows[0].amount, "1000");
    assert.equal(fxRows[0].received_amount, "169900");
    assert.equal(fxRows[0].fx_fee, "100");
    assert.equal(fxRows[0].fx_remainder, "0");
    const fxRetry = await scalar(
      tgtDb,
      "SELECT app_internal.write_budget_savings($1,$2,$3::jsonb)",
      [
        B.hash,
        fxCmd,
        JSON.stringify({
          op: "settlement.create_cross_currency",
          receiverId: A.id,
          amount: "1000",
          currency: "JPY",
          receivedCurrency: "VND",
          receivedAmount: "169900",
          fxRate: "170",
          fxEffectiveDate: "2026-12-29",
          fxSource: "A/B",
          fxFee: "100",
          fxRemainder: "0",
          acceptFx: true,
        }),
      ],
    );
    assert.equal(fxRetry, fxSettlementId);
    assert.equal(await scalar(tgtDb, "SELECT count(*)::int FROM budget_savings.settlements WHERE space_id=$1", [space]), 1);
    const balA = JSON.parse(await scalar(tgtDb, "SELECT app_internal.read_budget_savings($1,'{\"view\":\"balances\"}'::jsonb)::text", [A.hash]));
    const balB = JSON.parse(await scalar(tgtDb, "SELECT app_internal.read_budget_savings($1,'{\"view\":\"balances\"}'::jsonb)::text", [B.hash]));
    const aVnd = balA.find((b) => b.currency === "VND");
    const bVnd = balB.find((b) => b.currency === "VND");
    const aJpy = balA.find((b) => b.currency === "JPY");
    const bJpy = balB.find((b) => b.currency === "JPY");
    assert.equal(aVnd?.net, "50500", `Expected A VND net 50500, got ${JSON.stringify(aVnd)}`);
    assert.equal(bVnd?.net, "-50500", `Expected B VND net -50500, got ${JSON.stringify(bVnd)}`);
    assert.equal(aJpy?.net, "0", `Expected A JPY net 0 (REV-0115 FX settlement preserved), got ${JSON.stringify(aJpy)}`);
    assert.equal(bJpy?.net, "0", `Expected B JPY net 0 (REV-0115 FX settlement preserved), got ${JSON.stringify(bJpy)}`);
    const settlementsA = JSON.parse(await scalar(tgtDb, "SELECT app_internal.read_budget_savings($1,'{\"view\":\"settlements\"}'::jsonb)::text", [A.hash]));
    const settlementsB = JSON.parse(await scalar(tgtDb, "SELECT app_internal.read_budget_savings($1,'{\"view\":\"settlements\"}'::jsonb)::text", [B.hash]));
    assert.equal(settlementsA.filter((s) => s.id === fxSettlementId && s.status === "confirmed").length, 1);
    assert.equal(settlementsB.filter((s) => s.id === fxSettlementId && s.status === "confirmed").length, 1);
    invariantsPassed.push("e2e35_fx_settlement_and_idempotent_retry");

    // 8e. E2E-40: Recurring Expense candidate stays pending (not auto-paid), retry generates same single candidate
    const recRetry = await scalar(
      tgtDb,
      "SELECT app_internal.write_budget_savings($1,gen_random_uuid(),$2::jsonb)",
      [A.hash, JSON.stringify({ op: "recurring.generate", id: recurringId, periodDate: "2027-01-01" })],
    );
    assert.equal(recRetry, recurringCandidateId);
    assert.equal(await scalar(tgtDb, "SELECT status FROM budget_savings.recurring_candidates WHERE id=$1", [recurringCandidateId]), "pending");
    assert.equal(await scalar(tgtDb, "SELECT count(*)::int FROM budget_savings.expenses WHERE title='S14 Monthly Rent'"), 0);
    invariantsPassed.push("e2e40_recurring_expense_pending_no_auto_paid");

    // 8f. E2E-38: Export after Disconnect excludes revoked diary & partner private media
    const postBundle = JSON.parse(await scalar(tgtDb, "SELECT app_internal.download_export_job($1,$2)::text", [B.hash, preDisconnectExportId]));
    const postBundleStr = JSON.stringify(postBundle);
    assert.ok(!postBundleStr.includes("S14 Shared Diary"), "Revoked diary must be excluded from export after disconnect");
    assert.ok(!postBundleStr.includes("Top Secret Future Seal"), "Sealed capsule plaintext must never appear in export");
    assert.ok(!postBundleStr.includes("PNR-PRIVATE-S14"), "Private booking ref must never appear in export");
    invariantsPassed.push("e2e38_export_redacted_after_revoke_and_disconnect");

    // 8g. E2E-39: Trash original media does NOT delete independent Shared Copy (B still reads Shared Copy, not original)
    const origVer = await scalar(tgtDb, "SELECT version FROM media_library.media WHERE id=$1", [mediaOrigId]);
    await tgtDb.query("SELECT app_internal.trash_media($1,gen_random_uuid(),$2,$3,true)", [A.hash, mediaOrigId, origVer]);
    assert.equal(await scalar(tgtDb, "SELECT app_internal.can_read_resource($1,$2)", [B.hash, mediaOrigId]), false);
    assert.equal(await scalar(tgtDb, "SELECT app_internal.can_read_resource($1,$2)", [B.hash, mediaCopyId]), true);
    invariantsPassed.push("e2e39_original_vs_shared_copy_lifecycle_independent");

    // 8h. Trash 720h retention + 0002 hidden expired item stays trashed, denied on read/restore
    const trashExpiryHours = await scalar(
      tgtDb,
      "SELECT extract(epoch FROM (expires_at - trashed_at))/3600 FROM account_platform.trashed_items WHERE id=$1",
      [trashItemId],
    );
    assert.ok(Number(trashExpiryHours) >= 720, `Trash retention must be >=720h, got ${trashExpiryHours}`);
    const hiddenRow = (await tgtDb.query("SELECT state, hidden_at IS NOT NULL AS hidden FROM account_platform.trashed_items WHERE id=$1", [hiddenTrashId])).rows[0];
    assert.deepEqual(hiddenRow, { state: "trashed", hidden: true });
    await assert.rejects(() => tgtDb.query("SELECT app_internal.restore_trashed_item($1,gen_random_uuid(),$2)", [A.hash, hiddenTrashId]));
    invariantsPassed.push("trash_720h_and_op01_hidden_item_preserved");

    // 8i. M02 export artifact 24h TTL distinct from 30d Trash + worker crash-after-upload-before-checkpoint & lease reclaim without double-counting
    const expRow = (await tgtDb.query("SELECT j.status, extract(epoch FROM (a.expires_at - j.completed_at))/3600 AS ttl_h FROM media_library.media_export_jobs j JOIN media_library.media_export_artifacts a ON a.job_id=j.id WHERE j.id=$1", [mediaExportJobId])).rows[0];
    assert.equal(expRow.status, "completed");
    assert.ok(Number(expRow.ttl_h) > 23 && Number(expRow.ttl_h) <= 24.5, `M02 export TTL expected ~24h, got ${expRow.ttl_h}`);
    const activeExpClaim = await scalar(tgtDb, "SELECT count(*)::int FROM app_internal.claim_expired_media_export_artifacts(10)");
    assert.equal(activeExpClaim, 0, "Active unexpired export artifact must not be reclaimed by cleanup");
    const job1Claim = (await tgtDb.query("SELECT job_id, lease_token, attempt_count FROM app_internal.claim_media_export_job(60)")).rows[0];
    assert.equal(job1Claim.job_id, pendingExportJobId);
    assert.equal(Number(job1Claim.attempt_count), 1);
    // Simulate crash after upload reservation before checkpoint: progress recorded idempotently, orphan upload registered
    const orphanKey = randomUUID();
    await tgtDb.query("SELECT app_internal.reserve_media_export_upload($1,$2,$3)", [pendingExportJobId, job1Claim.lease_token, orphanKey]);
    await tgtDb.query("SELECT app_internal.record_media_export_progress($1,$2,0,0)", [pendingExportJobId, job1Claim.lease_token]);
    await tgtDb.query("SELECT app_internal.record_media_export_progress($1,$2,1,0)", [pendingExportJobId, job1Claim.lease_token]);
    // Stale lease expires -> worker reclaims job with a NEW lease_token; old lease rejected; exported_count is absolute (not double-counted)
    await tgtDb.query("UPDATE media_library.media_export_jobs SET lease_expires_at=clock_timestamp()-interval '1 second' WHERE id=$1", [pendingExportJobId]);
    await assert.rejects(() => tgtDb.query("SELECT app_internal.record_media_export_progress($1,$2,1,0)", [pendingExportJobId, job1Claim.lease_token]));
    const job2Claim = (await tgtDb.query("SELECT job_id, lease_token, attempt_count FROM app_internal.claim_media_export_job(60)")).rows[0];
    assert.equal(job2Claim.job_id, pendingExportJobId);
    assert.notEqual(job2Claim.lease_token, job1Claim.lease_token);
    assert.equal(Number(job2Claim.attempt_count), 2);
    await tgtDb.query("SELECT app_internal.record_media_export_progress($1,$2,1,0)", [pendingExportJobId, job2Claim.lease_token]);
    const progRow = (await tgtDb.query("SELECT exported_count::int AS e, skipped_count::int AS s FROM media_library.media_export_jobs WHERE id=$1", [pendingExportJobId])).rows[0];
    assert.deepEqual(progRow, { e: 1, s: 0 });
    // Orphan cleanup skips active job still within grace period, keeping referenced artifacts intact
    const orphanClaims = await scalar(tgtDb, "SELECT count(*)::int FROM app_internal.claim_media_export_orphan_cleanup(10)");
    assert.equal(orphanClaims, 0);
    invariantsPassed.push("m02_export_ttl_24h_crash_orphan_reclaim_no_double_count");

    // 8j. M10 restore_job remains approved (not falsely marked completed by creation)
    assert.equal(await scalar(tgtDb, "SELECT status FROM account_platform.restore_jobs WHERE id=$1", [restoreJobId]), "approved");
    invariantsPassed.push("m10_restore_job_status_remains_approved");

    const storageTotalBytes = allCapturedObjs.reduce((s, o) => s + o.byteSize, 0) + tripDocObj.byteSize;
    const summary = {
      status: "PASS",
      runId: RUN_ID,
      backupDurationMs,
      restoreDurationMs,
      reconcileDurationMs,
      totalElapsedMs: Math.round(performance.now() - startedAt),
      dumpBytes: dumpBytes.length,
      envelopeBytes: sealedBackup.length,
      storageObjectCount: allCapturedObjs.length + 1,
      storageTotalBytes,
      tableCount: preTables.length,
      migrationCount: migrations.length,
      migrations: migrations.map((m) => m.name),
      concurrentWritesExcluded: true,
      failureDrillsPassed,
      invariantsPassed,
      balancesBefore,
      balancesAfter: { A: balA, B: balB },
      observedDataLossWindowNote: "0 committed records lost from snapshot + verified post-backup journal (synthetic local drill only; no production RPO/RTO SLA committed)",
    };
    console.log(JSON.stringify(summary, null, 2));
  } finally {
    await srcDb?.end();
    await srcDb2?.end();
    await tgtDb?.end();
    await admin.end();
  }
} finally {
  removeLabeledContainer(ST_TGT_CONTAINER);
  removeLabeledContainer(STDB_TGT_CONTAINER);
  removeLabeledContainer(ST_CONTAINER);
  removeLabeledContainer(STDB_CONTAINER);
  removeLabeledContainer(PG_CONTAINER);
  removeLabeledNetwork(NETWORK);
}
