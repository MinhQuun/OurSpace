/** Isolated Stage 14 Playwright runner for e2e/cross-module and e2e/media-library.
 * Uses ONLY ephemeral Docker containers/network on dynamic loopback ports.
 * Never touches running ourspace-local-* containers, databases, or buckets.
 */
import assert from "node:assert/strict";
import { execFileSync, spawn } from "node:child_process";
import { createHmac, randomBytes } from "node:crypto";
import {
  cpSync,
  mkdirSync,
  readFileSync,
  readdirSync,
  rmSync,
  statSync,
  writeFileSync,
} from "node:fs";
import { createServer } from "node:net";
import { join, resolve } from "node:path";
import { Pool } from "pg";

const RUN_ID = randomBytes(6).toString("hex");
const LABEL_KEY = "ourspace.stage14.run";
const NETWORK = `ourspace-s14e2e-net-${RUN_ID}`;
const PG_CONTAINER = `ourspace-s14e2e-pg-${RUN_ID}`;
const STDB_CONTAINER = `ourspace-s14e2e-stdb-${RUN_ID}`;
const ST_CONTAINER = `ourspace-s14e2e-st-${RUN_ID}`;
const DB_NAME = `ourspace_s14e2e_${RUN_ID}`;
const PG_IMAGE = "postgres:17-alpine";
const ST_IMAGE = "supabase/storage-api:v1.81.0";

const pgPassword = randomBytes(18).toString("hex");
const runtimePassword = randomBytes(36).toString("base64url");
const stDbPassword = randomBytes(18).toString("hex");
const jwtSecret = randomBytes(32).toString("hex");

const mode = process.argv[2] ?? "all"; // "cross" | "media" | "all"
const tmpDir = resolve(".local", `stage14-e2e-${RUN_ID}`);

function docker(args, opts = {}) {
  return execFileSync("docker", args, {
    maxBuffer: 64 * 1024 * 1024,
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

function freePort() {
  return new Promise((res, rej) => {
    const srv = createServer();
    srv.listen(0, "127.0.0.1", () => {
      const addr = srv.address();
      srv.close(() => res(addr.port));
    });
    srv.on("error", rej);
  });
}

function makeJwt(role = "service_role") {
  const now = Math.floor(Date.now() / 1000);
  const body = [
    { alg: "HS256", typ: "JWT" },
    { role, iat: now, exp: now + 7200 },
  ]
    .map((p) => Buffer.from(JSON.stringify(p)).toString("base64url"))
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
    await new Promise((r) => setTimeout(r, 400));
  }
  throw new Error(`Timed out waiting for ${label}: ${lastErr?.message ?? "not ready"}`);
}

function removeLabeledContainer(name) {
  try {
    const label = docker(["inspect", "-f", `{{index .Config.Labels "${LABEL_KEY}"}}`, name], { encoding: "utf8" }).trim();
    if (label === RUN_ID) docker(["rm", "-f", "-v", name]);
  } catch {
    // Already removed.
  }
}

function removeLabeledNetwork(name) {
  try {
    const label = docker(["network", "inspect", "-f", `{{index .Labels "${LABEL_KEY}"}}`, name], { encoding: "utf8" }).trim();
    if (label === RUN_ID) docker(["network", "rm", name]);
  } catch {
    // Already removed.
  }
}

function walkFiles(dir) {
  const out = [];
  for (const entry of readdirSync(dir)) {
    const full = join(dir, entry);
    if (statSync(full).isDirectory()) out.push(...walkFiles(full));
    else out.push(full);
  }
  return out;
}

function rewriteForTempMedia({ pgPort, appPort, stPort, jwt }) {
  const dstE2e = join(tmpDir, "e2e");
  const pwFile = join(tmpDir, "pg-password");
  const jwtFile = join(tmpDir, "storage-jwt");
  mkdirSync(dstE2e, { recursive: true });
  writeFileSync(pwFile, pgPassword, { mode: 0o600 });
  writeFileSync(jwtFile, jwtSecret, { mode: 0o600 });
  cpSync("e2e/media-library", join(dstE2e, "media-library"), { recursive: true });
  cpSync("e2e/support", join(dstE2e, "support"), { recursive: true });

  const pwEsc = pwFile.replace(/\\/g, "/");
  const jwtEsc = jwtFile.replace(/\\/g, "/");
  for (const file of walkFiles(dstE2e)) {
    if (!/\.(ts|js|mjs)$/.test(file)) continue;
    let src = readFileSync(file, "utf8");
    src = src.replaceAll("55432", String(pgPort));
    src = src.replaceAll("55435", String(stPort));
    src = src.replaceAll("http://127.0.0.1:3103", `http://127.0.0.1:${appPort}`);
    src = src.replaceAll("127.0.0.1:3103", `127.0.0.1:${appPort}`);
    src = src.replaceAll(".local/db-password", pwEsc);
    src = src.replaceAll(".local/storage-jwt-secret", jwtEsc);
    writeFileSync(file, src, "utf8");
  }
  const cfgPath = join(tmpDir, "media.config.mjs");
  const mediaMatches = [
    "media-library/albums/library.spec.ts",
    "media-library/gallery/acceptance.spec.ts",
    "media-library/albums/sharing.spec.ts",
    "media-library/albums/reorder.spec.ts",
    "media-library/albums/trash-bulk.spec.ts",
    "media-library/gallery/smart-collection.spec.ts",
    "media-library/gallery/capture-filter.spec.ts",
    "media-library/gallery/bulk-selection.spec.ts",
    "media-library/gallery/select-all-pagination.spec.ts",
    "media-library/viewer/original-name.spec.ts",
    "media-library/viewer/image-editor.spec.ts",
    "media-library/viewer/video-viewer.spec.ts",
    "media-library/storage/dashboard.spec.ts",
    "media-library/exports/album-metadata-export.spec.ts",
    "media-library/exports/export-jobs.spec.ts",
  ];
  const apiMatches = [
    "media-library/api/media.spec.ts",
    "media-library/api/picker.spec.ts",
    "media-library/api/album-metadata-export.spec.ts",
  ];
  writeFileSync(
    cfgPath,
    `import { defineConfig, devices } from ${JSON.stringify(resolve("node_modules/@playwright/test/index.mjs").replace(/\\/g, "/"))};
export default defineConfig({
  testDir: ${JSON.stringify(dstE2e.replace(/\\/g, "/"))},
  expect: { timeout: 15_000 },
  workers: 1,
  retries: 0,
  projects: [
    { name: "http", testMatch: ${JSON.stringify(apiMatches)} },
    { name: "desktop", testMatch: ${JSON.stringify(mediaMatches)}, use: { ...devices["Desktop Chrome"] } },
    { name: "mobile", testMatch: ${JSON.stringify(mediaMatches)}, use: { ...devices["Pixel 7"] } },
  ],
  use: { baseURL: "http://127.0.0.1:${appPort}", trace: "off" },
});
`,
    "utf8",
  );
  void jwt;
  return cfgPath;
}

let nextProc;
try {
  docker(["network", "create", "--label", `${LABEL_KEY}=${RUN_ID}`, NETWORK]);
  docker([
    "run", "-d", "--name", PG_CONTAINER,
    "--network", NETWORK,
    "--label", `${LABEL_KEY}=${RUN_ID}`,
    "-e", `POSTGRES_DB=${DB_NAME}`,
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
  const pgPort = mappedPort(PG_CONTAINER, 5432);
  await waitFor("ephemeral PostgreSQL", async () => {
    const p = new Pool({ host: "127.0.0.1", port: pgPort, database: DB_NAME, user: "ourspace_owner", password: pgPassword, max: 1 });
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
    "-e", `STORAGE_S3_BUCKET=s14e2e-${RUN_ID}`,
    "-e", `TENANT_ID=s14e2e-${RUN_ID}`,
    "-e", "REGION=local",
    "-e", "UPLOAD_FILE_SIZE_LIMIT=524288000",
    "-e", "IMAGE_TRANSFORMATION_ENABLED=false",
    "-e", "S3_PROTOCOL_ENABLED=false",
    "-e", "EXPOSE_DOCS=false",
    "-e", "LOG_LEVEL=error",
    "-p", "127.0.0.1:0:5000",
    ST_IMAGE,
  ]);
  const stPort = mappedPort(ST_CONTAINER, 5000);
  const jwt = makeJwt("service_role");
  await waitFor("ephemeral Storage API", async () => (await fetch(`http://127.0.0.1:${stPort}/status`)).ok);

  for (const bucket of ["media", "media-exports"]) {
    const res = await fetch(`http://127.0.0.1:${stPort}/bucket`, {
      method: "POST",
      headers: { Authorization: `Bearer ${jwt}`, "Content-Type": "application/json" },
      body: JSON.stringify({ id: bucket, name: bucket, public: false }),
    });
    assert.ok(res.ok, `Bucket create failed: ${bucket} ${res.status}`);
  }

  // Migrate 0000..0003, seed, and provision runtime role strictly inside ephemeral PG.
  const runner = `
import subprocess, sys
from pathlib import Path
sys.path.insert(0, str(Path.cwd() / 'scripts'))
container, password, db, rt_pw = sys.argv[1], sys.argv[2], sys.argv[3], sys.argv[4]
import local_db, migrate_db, provision_runtime, seed_local

def docker_compose(*args, **kwargs):
    parts = list(args)
    if parts[:3] == ['exec', '-T', 'db']:
        return subprocess.run(['docker', 'exec', '-i', '-e', f'PGPASSWORD={password}', container, *parts[3:]], check=True, **kwargs)
    raise RuntimeError(parts)

def docker_sql(statement, database=db):
    target_db = db if database == 'ourspace' else database
    res = subprocess.run(
        ['docker', 'exec', '-i', '-e', f'PGPASSWORD={password}', container,
         'psql', '-X', '-q', '-A', '-t', '-v', 'ON_ERROR_STOP=1', '-U', 'ourspace_owner', '-d', target_db],
        input=statement, text=True, encoding='utf-8', check=True, capture_output=True
    )
    return res.stdout.strip()

local_db.compose = docker_compose; local_db.sql = docker_sql
migrate_db.compose = docker_compose; migrate_db.sql = docker_sql
provision_runtime.sql = docker_sql; seed_local.sql = docker_sql
migrate_db.migrate(database=db)
seed_local.seed(db)
provision_runtime.provision(database=db)
# Override runtime login password inside ephemeral container ONLY (never touches .local).
docker_sql(f"ALTER ROLE ourspace_runtime PASSWORD '{rt_pw}';", db)
`;
  execFileSync("python", ["-c", runner, PG_CONTAINER, pgPassword, DB_NAME, runtimePassword], {
    windowsHide: true,
    timeout: 180_000,
    stdio: "pipe",
  });

  const appPort = await freePort();
  const appUrl = `http://127.0.0.1:${appPort}`;
  nextProc = spawn(
    process.execPath,
    ["node_modules/next/dist/bin/next", "start", "--hostname", "127.0.0.1", "--port", String(appPort)],
    {
      cwd: process.cwd(),
      env: {
        ...process.env,
        APP_ORIGIN: appUrl,
        RECOVERY_COOKIE_KEY: randomBytes(32).toString("base64url"),
        SUPABASE_AUTH_URL: "http://127.0.0.1:9",
        SUPABASE_STORAGE_URL: `http://127.0.0.1:${stPort}`,
        SUPABASE_STORAGE_SERVER_TOKEN: jwt,
        MEDIA_EXPORT_WORKER_TOKEN: randomBytes(32).toString("base64url"),
        MEDIA_MAX_UPLOAD_BYTES: "300000",
        MEDIA_MAX_IMAGE_PIXELS: "2000000",
        MEDIA_DECODE_TIMEOUT_SECONDS: "5",
        MEDIA_PREVIEW_MAX_EDGE: "8",
        MEDIA_VIEWER_MAX_EDGE: "64",
        DATABASE_URL: `postgresql://ourspace_runtime:${runtimePassword}@127.0.0.1:${pgPort}/${DB_NAME}`,
      },
      stdio: "pipe",
      windowsHide: true,
    },
  );
  await waitFor("isolated Next.js server", async () => {
    const res = await fetch(`${appUrl}/api/health`, { signal: AbortSignal.timeout(1000) });
    return res.ok;
  });

  const sharedEnv = {
    ...process.env,
    STAGE14_APP_URL: appUrl,
    STAGE14_PG_PORT: String(pgPort),
    STAGE14_PG_PASSWORD: pgPassword,
    STAGE14_PG_DB: DB_NAME,
    STAGE14_STORAGE_URL: `http://127.0.0.1:${stPort}`,
    STAGE14_STORAGE_TOKEN: jwt,
    OURSPACE_E2E_DATABASE: DB_NAME,
  };

  if (mode === "cross" || mode === "all") {
    console.log("=== RUNNING STAGE 14 CROSS-MODULE HARDENING/A11Y/E2E-31/34 ===");
    execFileSync(
      process.execPath,
      ["node_modules/@playwright/test/cli.js", "test", "--config", "config/playwright/stage14.config.ts"],
      { env: sharedEnv, stdio: "inherit", windowsHide: true, timeout: 600_000 },
    );
  }
  if (mode === "media-editor") {
    const cfgPath = rewriteForTempMedia({ pgPort, appPort, stPort, jwt });
    execFileSync(
      process.execPath,
      ["node_modules/@playwright/test/cli.js", "test", "--config", cfgPath, "media-library/viewer/image-editor.spec.ts"],
      { env: sharedEnv, stdio: "inherit", windowsHide: true, timeout: 180_000 },
    );
  }
  if (mode === "media" || mode === "all") {
    console.log("=== RUNNING M02 MEDIA-LIBRARY PLAYWRIGHT SUITE (ISOLATED) ===");
    const cfgPath = rewriteForTempMedia({ pgPort, appPort, stPort, jwt });
    execFileSync(
      process.execPath,
      ["node_modules/@playwright/test/cli.js", "test", "--config", cfgPath],
      { env: sharedEnv, stdio: "inherit", windowsHide: true, timeout: 900_000 },
    );
  }
} finally {
  if (nextProc && nextProc.exitCode === null) {
    nextProc.kill();
    await new Promise((r) => setTimeout(r, 800));
    if (nextProc.exitCode === null) nextProc.kill("SIGKILL");
  }
  rmSync(tmpDir, { recursive: true, force: true });
  removeLabeledContainer(ST_CONTAINER);
  removeLabeledContainer(STDB_CONTAINER);
  removeLabeledContainer(PG_CONTAINER);
  removeLabeledNetwork(NETWORK);
}
