/** Local-only restore drill. Targets and cleanup are constrained to this run. */
import assert from "node:assert/strict";
import { execFileSync } from "node:child_process";
import { createHmac, randomBytes } from "node:crypto";
import { readFileSync, writeFileSync } from "node:fs";
import { resolve } from "node:path";
import { Pool } from "pg";
import {
  artifactEntry,
  openRecoveryArtifact,
  sealRecoveryArtifact,
  sha256,
  validateRecoveryBindings,
} from "./local_recovery_artifact.mjs";

export async function runLocalRecovery({
  moduleName,
  files,
  seedFixture,
  verify,
  directory,
}) {
  assert.ok(
    moduleName === "m01" ||
      moduleName === "m08" ||
      moduleName === "m09" ||
      moduleName === "m10",
  );
  const prefix =
    moduleName === "m01"
      ? "ourspace_recovery"
      : moduleName === "m09"
        ? "ourspace_m09_recovery"
        : moduleName === "m10"
          ? "ourspace_m10_recovery"
          : "ourspace_m08_recovery";
  const scope = `synthetic-${moduleName}-system-recovery`;
  const runId = randomBytes(8).toString("hex");
  const source = `${prefix}_source_${runId}`;
  const target = `${prefix}_target_${runId}`;
  const bucket = `recovery-${runId}`;
  const createdDatabases = new Set();
  const storageKeys = [];
  const dbConfig = {
    host: "127.0.0.1",
    port: 55432,
    user: "ourspace_owner",
    password: readFileSync(".local/db-password", "utf8").trim(),
    max: 1,
  };
  const admin = new Pool({ ...dbConfig, database: "postgres" });
  const now = Math.floor(Date.now() / 1000);
  const jwtBody = [
    { alg: "HS256", typ: "JWT" },
    { role: "service_role", iat: now, exp: now + 3600 },
  ]
    .map((value) => Buffer.from(JSON.stringify(value)).toString("base64url"))
    .join(".");
  const jwt = `${jwtBody}.${createHmac("sha256", readFileSync(".local/storage-jwt-secret", "utf8").trim()).update(jwtBody).digest("base64url")}`;
  const key = randomBytes(32);
  const sourceCommit = execFileSync("git", ["rev-parse", "HEAD"], {
    encoding: "utf8",
    windowsHide: true,
  }).trim();
  const sourceFiles = Object.fromEntries(
    [
      "scripts/local_recovery_drill.mjs",
      "scripts/local_recovery_artifact.mjs",
      "scripts/local_recovery_artifact.test.mjs",
      "package.json",
      ".github/workflows/quality.yml",
      ...files,
    ].map((path) => [path, sha256(readFileSync(path))]),
  );

  async function storage(path, method = "GET", body) {
    const response = await fetch(`http://127.0.0.1:55435/${path}`, {
      method,
      redirect: "error",
      signal: AbortSignal.timeout(30000),
      headers: {
        Authorization: `Bearer ${jwt}`,
        "Content-Type": Buffer.isBuffer(body)
          ? "application/octet-stream"
          : "application/json",
        "x-upsert": "false",
      },
      body:
        body === undefined
          ? undefined
          : Buffer.isBuffer(body)
            ? body
            : JSON.stringify(body),
    });
    return response;
  }

  function docker(args, input) {
    return execFileSync(
      "docker",
      ["compose", "-f", "compose.yaml", "exec", "-T", "db", ...args],
      {
        input,
        maxBuffer: 64 * 1024 * 1024,
        timeout: 120000,
        windowsHide: true,
      },
    );
  }

  function allowedDatabase(database) {
    assert.ok(
      database === source || database === target,
      "Only this run's generated databases are allowed",
    );
  }

  async function createDatabase(database) {
    allowedDatabase(database);
    // CREATE, without IF NOT EXISTS or DROP, atomically rejects an existing target.
    await admin.query(`CREATE DATABASE ${database} TEMPLATE template0`);
    createdDatabases.add(database);
    await admin.query(
      `COMMENT ON DATABASE ${database} IS 'synthetic-${moduleName}-recovery:${runId}'`,
    );
  }

  async function dropDatabase(database) {
    allowedDatabase(database);
    if (!createdDatabases.has(database)) return;
    const marker = (
      await admin.query(
        "SELECT shobj_description(oid,'pg_database') AS marker FROM pg_database WHERE datname=$1",
        [database],
      )
    ).rows[0]?.marker;
    assert.equal(
      marker,
      `synthetic-${moduleName}-recovery:${runId}`,
      "Refuse cleanup of an unrecognized database",
    );
    await admin.query(`DROP DATABASE ${database}`);
    createdDatabases.delete(database);
  }

  async function tableEvidence(db) {
    const tables = (
      await db.query(`SELECT schemaname,tablename FROM pg_tables
    WHERE schemaname NOT IN ('pg_catalog','information_schema') ORDER BY schemaname,tablename`)
    ).rows;
    const result = [];
    for (const { schemaname, tablename } of tables) {
      assert.match(schemaname, /^[a-z_][a-z0-9_]*$/);
      assert.match(tablename, /^[a-z_][a-z0-9_]*$/);
      const value = (
        await db.query(`SELECT count(*)::integer AS rows,
      encode(sha256(convert_to(coalesce(string_agg(to_jsonb(t)::text,chr(10) ORDER BY to_jsonb(t)::text),''),'UTF8')),'hex') AS sha256
      FROM "${schemaname}"."${tablename}" t`)
      ).rows[0];
      result.push({ table: `${schemaname}.${tablename}`, ...value });
    }
    return result;
  }

  async function capture(db) {
    await db.query("BEGIN ISOLATION LEVEL REPEATABLE READ READ ONLY");
    try {
      const snapshot = (await db.query("SELECT pg_export_snapshot() AS id"))
        .rows[0].id;
      const dump = docker([
        "pg_dump",
        "-U",
        "ourspace_owner",
        "-d",
        source,
        "-Fc",
        `--snapshot=${snapshot}`,
      ]);
      const assets = [];
      for (const location of (
        await db.query(
          "SELECT bucket,object_key,byte_size,sha256 FROM app_internal.binary_objects ORDER BY bucket,object_key",
        )
      ).rows) {
        assert.equal(location.bucket, bucket);
        const response = await storage(
          `object/${location.bucket}/${location.object_key}`,
        );
        assert.equal(response.status, 200);
        const bytes = Buffer.from(await response.arrayBuffer());
        assert.equal(bytes.length, Number(location.byte_size));
        assert.equal(sha256(bytes), location.sha256);
        assets.push({
          bucket: location.bucket,
          objectKey: location.object_key,
          ...artifactEntry(bytes),
        });
      }
      const payload = {
        format: 1,
        scope,
        sourceDatabase: source,
        sourceCommit,
        sourceFiles,
        capturedAt: new Date().toISOString(),
        database: artifactEntry(dump),
        assets,
        migrations: (
          await db.query(
            "SELECT name,checksum FROM app_migrations.history ORDER BY name",
          )
        ).rows,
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
    assert.equal(payload.scope, scope);
    assert.equal(payload.sourceDatabase, source);
    assert.ok(
      payload.assets.every(
        (asset) =>
          asset.bucket === bucket && storageKeys.includes(asset.objectKey),
      ),
    );
    await createDatabase(target);
    docker(
      [
        "pg_restore",
        "-U",
        "ourspace_owner",
        "-d",
        target,
        "--single-transaction",
        "--exit-on-error",
        "--no-owner",
      ],
      Buffer.from(payload.database.data, "base64"),
    );
    const db = new Pool({ ...dbConfig, database: target });
    try {
      assert.deepEqual(await tableEvidence(db), payload.tables);
      validateRecoveryBindings(
        payload,
        (
          await db.query(
            "SELECT bucket,object_key,byte_size,sha256 FROM app_internal.binary_objects",
          )
        ).rows,
      );
      assert.deepEqual(
        (
          await db.query(
            "SELECT name,checksum FROM app_migrations.history ORDER BY name",
          )
        ).rows,
        payload.migrations,
      );
      for (const asset of payload.assets) {
        const bytes = Buffer.from(asset.data, "base64");
        assert.ok(
          (
            await storage(
              `object/${asset.bucket}/${asset.objectKey}`,
              "POST",
              bytes,
            )
          ).ok,
        );
        const restored = await storage(
          `object/${asset.bucket}/${asset.objectKey}`,
        );
        assert.equal(restored.status, 200);
        assert.equal(
          sha256(Buffer.from(await restored.arrayBuffer())),
          asset.sha256,
        );
      }
    } finally {
      await db.end();
    }
    return {
      tables: payload.tables.length,
      assets: payload.assets.length,
      migrations: payload.migrations.length,
    };
  }

  let bucketCreated = false;
  try {
    assert.ok(
      (
        await storage("bucket", "POST", {
          id: bucket,
          name: bucket,
          public: false,
        })
      ).ok,
    );
    bucketCreated = true;
    await createDatabase(source);
    execFileSync(
      "python",
      [
        "-c",
        "import sys; sys.path.insert(0,'scripts'); from migrate_db import migrate; from provision_runtime import provision; migrate(database=sys.argv[1]); provision(database=sys.argv[1])",
        source,
      ],
      { windowsHide: true, timeout: 120000, stdio: "pipe" },
    );
    const db = new Pool({ ...dbConfig, database: source });
    let fixture;
    let artifact;
    try {
      fixture = await seedFixture(db, { bucket, storage, storageKeys });
      artifact = await capture(db);
    } finally {
      await db.end();
    }
    if (directory) {
      writeFileSync(resolve(directory, "backup.enc"), artifact, {
        flag: "wx",
        mode: 0o600,
      });
      writeFileSync(resolve(directory, "backup.key"), key, {
        flag: "wx",
        mode: 0o600,
      });
    }
    const corrupt = Buffer.from(artifact);
    corrupt[corrupt.length - 1] ^= 1;
    await assert.rejects(restore(corrupt));
    assert.equal(
      (
        await admin.query("SELECT 1 FROM pg_database WHERE datname=$1", [
          target,
        ])
      ).rowCount,
      0,
    );
    // Simulate loss of both database and bytes, confined to fixtures created here.
    await dropDatabase(source);
    if (storageKeys.length) {
      assert.ok(
        (await storage(`object/${bucket}`, "DELETE", { prefixes: storageKeys }))
          .ok,
      );
      for (const objectKey of storageKeys)
        assert.notEqual(
          (await storage(`object/${bucket}/${objectKey}`)).status,
          200,
        );
    }
    const result = await restore(
      directory ? readFileSync(resolve(directory, "backup.enc")) : artifact,
    );
    await assert.rejects(restore(artifact), /already exists/);
    const recovered = new Pool({ ...dbConfig, database: target });
    try {
      await verify({
        db: recovered,
        fixture,
        target,
        storage,
        bucket,
        result,
        sourceCommit,
        sourceFiles,
        artifactSha256: sha256(artifact),
      });
    } finally {
      await recovered.end();
    }
    return result;
  } finally {
    await dropDatabase(source);
    await dropDatabase(target);
    await admin.end();
    if (bucketCreated) {
      if (storageKeys.length)
        assert.ok(
          (
            await storage(`object/${bucket}`, "DELETE", {
              prefixes: storageKeys,
            })
          ).ok,
        );
      assert.ok((await storage(`bucket/${bucket}`, "DELETE")).ok);
    }
  }
}
