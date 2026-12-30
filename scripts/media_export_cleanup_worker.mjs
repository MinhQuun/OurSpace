import { Pool } from "pg";
import { createHmac } from "node:crypto";
import { readFileSync } from "node:fs";
import { join } from "node:path";

const bucketName = "media-exports";
const maximumBatchSize = 1000;
const uuidPattern = /^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i;

function requiredEnvironment(name) {
  const value = process.env[name]?.trim();
  if (!value || /[\r\n]/.test(value)) throw new Error(`${name} is required.`);
  return value;
}

function positiveInteger(value, name, maximum) {
  if (!/^[1-9]\d*$/.test(value)) throw new Error(`${name} must be a positive integer.`);
  const parsed = Number(value);
  if (!Number.isSafeInteger(parsed) || parsed > maximum) {
    throw new Error(`${name} is outside its supported range.`);
  }
  return parsed;
}

function storageBase(value) {
  const url = new URL(value);
  if (
    url.username ||
    url.password ||
    url.search ||
    url.hash ||
    !["", "/", "/storage/v1", "/storage/v1/"].includes(url.pathname) ||
    !(url.protocol === "https:" ||
      (url.protocol === "http:" && ["127.0.0.1", "localhost", "[::1]"].includes(url.hostname)))
  ) {
    throw new Error("SUPABASE_STORAGE_URL must be HTTPS or an approved local Storage endpoint.");
  }
  return url.href.replace(/\/$/, "");
}

function storageToken(base) {
  const configured = process.env.SUPABASE_STORAGE_SERVER_TOKEN?.trim();
  if (configured) {
    if (/[\r\n]/.test(configured)) throw new Error("SUPABASE_STORAGE_SERVER_TOKEN has an invalid format.");
    return configured;
  }

  const url = new URL(base);
  if (url.protocol !== "http:" || !["127.0.0.1", "localhost", "[::1]"].includes(url.hostname)) {
    throw new Error("SUPABASE_STORAGE_SERVER_TOKEN is required for remote Storage.");
  }
  let secret;
  try {
    secret = readFileSync(join(process.cwd(), ".local", "storage-jwt-secret"), "utf8").trim();
  } catch {
    throw new Error("SUPABASE_STORAGE_SERVER_TOKEN is required when local Storage signing secret is unavailable.");
  }
  if (!/^[A-Za-z0-9_-]{40,}$/.test(secret)) {
    throw new Error("Local Storage signing secret has an invalid format.");
  }
  const encode = (value) => Buffer.from(JSON.stringify(value)).toString("base64url");
  const issuedAt = Math.floor(Date.now() / 1000);
  const unsigned = `${encode({ alg: "HS256", typ: "JWT" })}.${encode({ role: "service_role", iat: issuedAt, exp: issuedAt + 900 })}`;
  const signature = createHmac("sha256", secret).update(unsigned).digest("base64url");
  return `${unsigned}.${signature}`;
}

function createPool(connectionString) {
  const url = new URL(connectionString);
  if (
    !["postgres:", "postgresql:"].includes(url.protocol) ||
    url.username !== "ourspace_runtime" ||
    !url.password ||
    url.search ||
    url.hash
  ) {
    throw new Error("DATABASE_URL must use the OurSpace runtime login without URL overrides.");
  }
  const loopback = ["127.0.0.1", "localhost", "[::1]"].includes(url.hostname);
  const pool = new Pool({
    connectionString,
    ssl: loopback ? false : { rejectUnauthorized: true },
    max: 2,
    connectionTimeoutMillis: 5000,
    idleTimeoutMillis: 30000,
    statement_timeout: 10000,
  });
  pool.on("error", () => console.error("Media export cleanup database connection failed."));
  return pool;
}

function objectKey(value) {
  if (typeof value !== "string" || !uuidPattern.test(value)) {
    throw new Error("Cleanup claim returned an invalid object key.");
  }
  return value;
}

function identifier(value) {
  if (typeof value !== "string" || !uuidPattern.test(value)) {
    throw new Error("Cleanup claim returned an invalid identifier.");
  }
  return value;
}

async function deletePrivateObject(base, token, bucket, key) {
  if (bucket !== bucketName) throw new Error("Cleanup claim returned an unexpected bucket.");
  const response = await fetch(`${base}/object/${bucketName}/${objectKey(key)}`, {
    method: "DELETE",
    headers: { Authorization: `Bearer ${token}` },
    cache: "no-store",
    redirect: "error",
    signal: AbortSignal.timeout(30000),
  });
  if (response.status === 200 || response.status === 204 || response.status === 404) {
    await response.body?.cancel();
    return;
  }
  if (response.status === 400) {
    let body;
    try {
      body = await response.json();
    } catch {
      throw new Error("Storage deletion failed.");
    }
    if (body && typeof body === "object" &&
      (body.code === "NoSuchKey" || body.statusCode === "404")) return;
  } else {
    await response.body?.cancel();
  }
  throw new Error("Storage deletion failed.");
}

async function claimRows(pool, functionName, limit) {
  const result = await pool.query(`SELECT * FROM app_internal.${functionName}($1)`, [limit]);
  return result.rows;
}

async function releaseExpiredArtifact(pool, row) {
  try {
    await pool.query(
      "SELECT app_internal.release_expired_media_export_artifact_cleanup($1,$2,$3)",
      [row.job_id, row.part_number, row.cleanup_token],
    );
  } catch {
    // The database lease expires automatically if release also fails.
  }
}

async function releaseOrphanPart(pool, row) {
  try {
    await pool.query(
      "SELECT app_internal.release_media_export_orphan_cleanup($1,$2,$3)",
      [row.job_id, row.object_key, row.cleanup_token],
    );
  } catch {
    // The database lease expires automatically if release also fails.
  }
}

async function cleanupExpiredArtifacts(pool, storage, token, limit) {
  const rows = await claimRows(pool, "claim_expired_media_export_artifacts", limit);
  let removed = 0;
  let failed = 0;
  for (const row of rows) {
    identifier(row.job_id);
    identifier(row.cleanup_token);
    if (!Number.isSafeInteger(row.part_number) || row.part_number < 0) {
      throw new Error("Cleanup claim returned an invalid artifact part.");
    }
    try {
      await deletePrivateObject(storage, token, row.bucket, row.object_key);
    } catch {
      await releaseExpiredArtifact(pool, row);
      failed += 1;
      continue;
    }
    const result = await pool.query(
      "SELECT app_internal.finish_expired_media_export_artifact_cleanup($1,$2,$3) AS finished",
      [row.job_id, row.part_number, row.cleanup_token],
    );
    if (result.rows[0]?.finished === true) removed += 1;
    else failed += 1;
  }
  return { claimed: rows.length, removed, failed };
}

async function cleanupOrphanParts(pool, storage, token, limit) {
  const rows = await claimRows(pool, "claim_media_export_orphan_cleanup", limit);
  let removed = 0;
  let failed = 0;
  for (const row of rows) {
    identifier(row.job_id);
    identifier(row.cleanup_token);
    const key = objectKey(row.object_key);
    try {
      await deletePrivateObject(storage, token, bucketName, key);
    } catch {
      await releaseOrphanPart(pool, row);
      failed += 1;
      continue;
    }
    const result = await pool.query(
      "SELECT app_internal.finish_media_export_orphan_cleanup($1,$2,$3) AS finished",
      [row.job_id, key, row.cleanup_token],
    );
    if (result.rows[0]?.finished === true) removed += 1;
    else failed += 1;
  }
  return { claimed: rows.length, removed, failed };
}

async function runPass(pool, storage, token, limit) {
  const expired = await cleanupExpiredArtifacts(pool, storage, token, limit);
  const remaining = limit - expired.claimed;
  const orphanParts = remaining > 0
    ? await cleanupOrphanParts(pool, storage, token, remaining)
    : { claimed: 0, removed: 0, failed: 0 };
  const summary = {
    expiredArtifacts: expired,
    orphanParts,
    retryableFailures: expired.failed + orphanParts.failed,
  };
  console.log(`Media export cleanup: ${JSON.stringify(summary)}`);
  return summary;
}

function parseOptions(args) {
  const options = { limit: process.env.MEDIA_EXPORT_CLEANUP_BATCH_SIZE ?? "100" };
  for (let index = 0; index < args.length; index += 1) {
    const name = args[index];
    if (name !== "--limit" && name !== "--interval-seconds") {
      throw new Error("Supported options are --limit and --interval-seconds.");
    }
    const value = args[index + 1];
    if (!value || value.startsWith("--")) throw new Error(`${name} requires a value.`);
    options[name === "--limit" ? "limit" : "intervalSeconds"] = value;
    index += 1;
  }
  return {
    limit: positiveInteger(options.limit, "MEDIA_EXPORT_CLEANUP_BATCH_SIZE", maximumBatchSize),
    intervalSeconds: options.intervalSeconds
      ? positiveInteger(options.intervalSeconds, "--interval-seconds", 86400)
      : undefined,
  };
}

async function main() {
  const options = parseOptions(process.argv.slice(2));
  const databaseUrl = requiredEnvironment("DATABASE_URL");
  const storage = storageBase(requiredEnvironment("SUPABASE_STORAGE_URL"));
  const storageServerToken = storageToken(storage);
  const pool = createPool(databaseUrl);
  let stopping = false;
  let wake;
  const stop = () => {
    stopping = true;
    wake?.();
  };
  if (options.intervalSeconds) {
    process.once("SIGINT", stop);
    process.once("SIGTERM", stop);
  }
  try {
    do {
      const summary = await runPass(pool, storage, storageServerToken, options.limit);
      if (!options.intervalSeconds) {
        if (summary.retryableFailures > 0) process.exitCode = 2;
        break;
      }
      if (!stopping) {
        await new Promise((resolve) => {
          const timer = setTimeout(resolve, options.intervalSeconds * 1000);
          wake = () => {
            clearTimeout(timer);
            resolve();
          };
        });
        wake = undefined;
      }
    } while (!stopping);
  } finally {
    await pool.end();
  }
}

main().catch(() => {
  console.error("Media export cleanup failed; the next scheduled pass can retry.");
  process.exitCode = 1;
});
