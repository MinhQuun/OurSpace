/** M01 AC-70: destructive recovery of newly generated synthetic fixtures only.
 * No existing database, bucket, remote URL or production credentials are accepted.
 * Run after the local DB/Storage and the production test build are ready.
 */
import assert from "node:assert/strict";
import { execFileSync } from "node:child_process";
import { createHmac, randomBytes, randomUUID } from "node:crypto";
import { mkdirSync, mkdtempSync, readFileSync, writeFileSync } from "node:fs";
import { resolve } from "node:path";
import { Pool } from "pg";
import sharp from "sharp";
import { artifactEntry, openRecoveryArtifact, sealRecoveryArtifact, sha256, validateRecoveryBindings } from "./local_recovery_artifact.mjs";

const runId = randomBytes(8).toString("hex");
const source = `ourspace_recovery_source_${runId}`;
const target = `ourspace_recovery_target_${runId}`;
const bucket = `recovery-${runId}`;
const createdDatabases = new Set();
const storageKeys = [];
const dbConfig = {
  host: "127.0.0.1", port: 55432, user: "ourspace_owner",
  password: readFileSync(".local/db-password", "utf8").trim(), max: 1,
};
const admin = new Pool({ ...dbConfig, database: "postgres" });
const now = Math.floor(Date.now() / 1000);
const jwtBody = [{ alg: "HS256", typ: "JWT" }, { role: "service_role", iat: now, exp: now + 3600 }]
  .map(value => Buffer.from(JSON.stringify(value)).toString("base64url")).join(".");
const jwt = `${jwtBody}.${createHmac("sha256", readFileSync(".local/storage-jwt-secret", "utf8").trim()).update(jwtBody).digest("base64url")}`;
mkdirSync(".local", { recursive: true });
const directory = mkdtempSync(resolve(".local", "m01-recovery-"));
const key = randomBytes(32);
const sourceCommit = execFileSync("git", ["rev-parse", "HEAD"], { encoding: "utf8", windowsHide: true }).trim();

const sourceFiles = Object.fromEntries([
  "scripts/local_recovery_artifact.mjs", "scripts/photobook_recovery_drill.mjs",
  "playwright.recovery.config.ts", "playwright.media.global-setup.ts",
  "e2e/photobooks/recovery/backup.spec.ts", "scripts/local_recovery_artifact.test.mjs",
  "src/modules/photobooks/service.server.ts", "src/modules/photobooks/service.test.ts",
  "package.json", ".github/workflows/quality.yml",
].map(path => [path, sha256(readFileSync(path))]));

async function storage(path, method = "GET", body) {
  const response = await fetch(`http://127.0.0.1:55435/${path}`, {
    method, redirect: "error", signal: AbortSignal.timeout(30000),
    headers: { Authorization: `Bearer ${jwt}`, "Content-Type": Buffer.isBuffer(body) ? "application/octet-stream" : "application/json", "x-upsert": "false" },
    body: body === undefined ? undefined : Buffer.isBuffer(body) ? body : JSON.stringify(body),
  });
  return response;
}

function docker(args, input) {
  return execFileSync("docker", ["compose", "-f", "compose.yaml", "exec", "-T", "db", ...args], {
    input, maxBuffer: 64 * 1024 * 1024, timeout: 120000, windowsHide: true,
  });
}

function allowedDatabase(database) {
  assert.ok(database === source || database === target, "Only this run's generated databases are allowed");
}

async function createDatabase(database) {
  allowedDatabase(database);
  // CREATE, without IF NOT EXISTS or DROP, atomically rejects an existing target.
  await admin.query(`CREATE DATABASE ${database} TEMPLATE template0`);
  createdDatabases.add(database);
  await admin.query(`COMMENT ON DATABASE ${database} IS 'synthetic-m01-recovery:${runId}'`);
}

async function dropDatabase(database) {
  allowedDatabase(database);
  if (!createdDatabases.has(database)) return;
  const marker = (await admin.query("SELECT shobj_description(oid,'pg_database') AS marker FROM pg_database WHERE datname=$1", [database])).rows[0]?.marker;
  assert.equal(marker, `synthetic-m01-recovery:${runId}`, "Refuse cleanup of an unrecognized database");
  await admin.query(`DROP DATABASE ${database}`);
  createdDatabases.delete(database);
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

async function seedFixture(db) {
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
  return { actors, expired, samples };
}

async function capture(db) {
  await db.query("BEGIN ISOLATION LEVEL REPEATABLE READ READ ONLY");
  try {
    const snapshot = (await db.query("SELECT pg_export_snapshot() AS id")).rows[0].id;
    const dump = docker(["pg_dump", "-U", "ourspace_owner", "-d", source, "-Fc", `--snapshot=${snapshot}`]);
    const assets = [];
    for (const location of (await db.query("SELECT bucket,object_key,byte_size,sha256 FROM app_internal.binary_objects ORDER BY bucket,object_key")).rows) {
      assert.equal(location.bucket, bucket);
      const response = await storage(`object/${location.bucket}/${location.object_key}`);
      assert.equal(response.status, 200);
      const bytes = Buffer.from(await response.arrayBuffer());
      assert.equal(bytes.length, Number(location.byte_size));
      assert.equal(sha256(bytes), location.sha256);
      assets.push({ bucket: location.bucket, objectKey: location.object_key, ...artifactEntry(bytes) });
    }
    const payload = {
      format: 1, scope: "synthetic-m01-system-recovery", sourceDatabase: source, sourceCommit, sourceFiles,
      capturedAt: new Date().toISOString(), database: artifactEntry(dump), assets,
      migrations: (await db.query("SELECT name,checksum FROM app_migrations.history ORDER BY name")).rows,
      tables: await tableEvidence(db),
    };
    await db.query("COMMIT");
    return sealRecoveryArtifact(payload, key);
  } catch (error) {
    await db.query("ROLLBACK");
    throw error;
  }
}

async function restore(artifact) {
  const payload = openRecoveryArtifact(artifact, key); // Authenticate everything before any target mutation.
  assert.equal(payload.sourceDatabase, source);
  assert.ok(payload.assets.every(asset => asset.bucket === bucket && storageKeys.includes(asset.objectKey)));
  await createDatabase(target);
  docker(["pg_restore", "-U", "ourspace_owner", "-d", target, "--single-transaction", "--exit-on-error", "--no-owner"], Buffer.from(payload.database.data, "base64"));
  const db = new Pool({ ...dbConfig, database: target });
  try {
    assert.deepEqual(await tableEvidence(db), payload.tables);
    validateRecoveryBindings(payload, (await db.query("SELECT bucket,object_key,byte_size,sha256 FROM app_internal.binary_objects")).rows);
    assert.deepEqual((await db.query("SELECT name,checksum FROM app_migrations.history ORDER BY name")).rows, payload.migrations);
    for (const asset of payload.assets) {
      const bytes = Buffer.from(asset.data, "base64");
      assert.ok((await storage(`object/${asset.bucket}/${asset.objectKey}`, "POST", bytes)).ok);
      const restored = await storage(`object/${asset.bucket}/${asset.objectKey}`);
      assert.equal(restored.status, 200);
      assert.equal(sha256(Buffer.from(await restored.arrayBuffer())), asset.sha256);
    }
  } finally {
    await db.end();
  }
  return { tables: payload.tables.length, assets: payload.assets.length, migrations: payload.migrations.length };
}

let bucketCreated = false;
try {
  assert.ok((await storage("bucket", "POST", { id: bucket, name: bucket, public: false })).ok);
  bucketCreated = true;
  await createDatabase(source);
  execFileSync("python", ["-c", "import sys; sys.path.insert(0,'scripts'); from migrate_db import migrate; from provision_runtime import provision; migrate(database=sys.argv[1]); provision(database=sys.argv[1])", source], { windowsHide: true, timeout: 120000, stdio: "pipe" });
  const db = new Pool({ ...dbConfig, database: source });
  let fixture;
  let artifact;
  try {
    fixture = await seedFixture(db);
    artifact = await capture(db);
  } finally {
    await db.end();
  }
  writeFileSync(resolve(directory, "backup.enc"), artifact, { flag: "wx", mode: 0o600 });
  writeFileSync(resolve(directory, "backup.key"), key, { flag: "wx", mode: 0o600 });
  const corrupt = Buffer.from(artifact);
  corrupt[corrupt.length - 1] ^= 1;
  await assert.rejects(restore(corrupt));
  assert.equal((await admin.query("SELECT 1 FROM pg_database WHERE datname=$1", [target])).rowCount, 0);
  // Simulate loss of both database and bytes, confined to fixtures created here.
  await dropDatabase(source);
  assert.ok((await storage(`object/${bucket}`, "DELETE", { prefixes: storageKeys })).ok);
  for (const objectKey of storageKeys) assert.notEqual((await storage(`object/${bucket}/${objectKey}`)).status, 200);
  const result = await restore(readFileSync(resolve(directory, "backup.enc")));
  await assert.rejects(restore(artifact), /already exists/);
  const fixturePath = resolve(directory, "browser-fixture.json");
  writeFileSync(fixturePath, JSON.stringify({ ...fixture, database: target }), { flag: "wx", mode: 0o600 });
  const browserEnv = { ...process.env, OURSPACE_E2E_DATABASE: target, OURSPACE_RECOVERY_FIXTURE: fixturePath };
  delete browserEnv.OURSPACE_E2E_DATABASE_URL;
  execFileSync(process.execPath, ["node_modules/@playwright/test/cli.js", "test", "--config", "playwright.recovery.config.ts"], {
    windowsHide: true, stdio: "inherit", timeout: 240000,
    env: browserEnv,
  });
  writeFileSync(resolve(directory, "result.json"), JSON.stringify({ sourceCommit, sourceFiles, artifactSha256: sha256(artifact), ...result, corruptRejected: true, replayRejected: true, browser: "desktop/mobile passed" }, null, 2), { flag: "wx", mode: 0o600 });
  console.log(`M01 recovery drill PASS: ${JSON.stringify(result)}; evidence ${directory}`);
} finally {
  await dropDatabase(source);
  await dropDatabase(target);
  await admin.end();
  if (bucketCreated) {
    if (storageKeys.length) assert.ok((await storage(`object/${bucket}`, "DELETE", { prefixes: storageKeys })).ok);
    assert.ok((await storage(`bucket/${bucket}`, "DELETE")).ok);
  }
}
