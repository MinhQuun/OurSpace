import { spawn, type ChildProcess } from "node:child_process";
import { randomBytes } from "node:crypto";
import { readFileSync } from "node:fs";
import { createConnection } from "node:net";

import { localStorageToken } from "../../e2e/support/local-storage";

const serverUrl = "http://127.0.0.1:3103";
const serverHealthUrl = `${serverUrl}/api/health`;

async function waitForExit(server: ChildProcess, timeoutMs: number): Promise<boolean> {
  if (server.exitCode !== null || server.signalCode !== null) return true;

  return new Promise((resolve) => {
    const timer = setTimeout(() => finish(false), timeoutMs);
    const finish = (exited: boolean) => {
      clearTimeout(timer);
      server.off("exit", onExit);
      resolve(exited);
    };
    const onExit = () => finish(true);
    server.once("exit", onExit);
  });
}

async function stopServer(server: ChildProcess): Promise<void> {
  if (server.exitCode !== null || server.signalCode !== null) return;

  server.kill();
  if (await waitForExit(server, 5_000)) return;

  server.kill("SIGKILL");
  if (!(await waitForExit(server, 5_000))) {
    throw new Error("A Photobook E2E server did not stop after SIGKILL.");
  }
}

async function waitForPort(server: ChildProcess, port: number): Promise<void> {
  const deadline = Date.now() + 30_000;
  while (Date.now() < deadline) {
    if (server.exitCode !== null || server.signalCode !== null)
      throw new Error(`Photobook collaboration server exited (exit ${server.exitCode}, signal ${server.signalCode}).`);
    const listening = await new Promise<boolean>((resolve) => {
      const socket = createConnection({ host: "127.0.0.1", port });
      socket.once("connect", () => { socket.destroy(); resolve(true); });
      socket.once("error", () => resolve(false));
    });
    if (listening) return;
    await new Promise((resolve) => setTimeout(resolve, 150));
  }
  throw new Error(`Photobook collaboration server did not listen on port ${port}.`);
}

export default async function globalSetup(): Promise<() => Promise<void>> {
  const databaseUrl = process.env.OURSPACE_E2E_DATABASE_URL ??
    `postgresql://ourspace_runtime:${readFileSync(".local/runtime-db-password", "utf8").trim()}@127.0.0.1:55432/${process.env.OURSPACE_E2E_DATABASE ?? "ourspace"}`;
  const collaborationPort = 1240;
  const collaborationServer = spawn(
    process.execPath,
    ["scripts/photobook_collaboration_poc.mjs"],
    {
      cwd: process.cwd(),
      env: {
        ...process.env,
        DATABASE_URL: databaseUrl,
        PHOTOBOOK_COLLAB_POC_PORT: String(collaborationPort),
      },
      stdio: "inherit",
      windowsHide: true,
    },
  );
  let server: ChildProcess | undefined;
  try {
    await waitForPort(collaborationServer, collaborationPort);
    const nextServer = spawn(
    process.execPath,
    ["node_modules/next/dist/bin/next", "start", "--hostname", "127.0.0.1", "--port", "3103"],
    {
      cwd: process.cwd(),
      env: {
        ...process.env,
        APP_ORIGIN: serverUrl,
        RECOVERY_COOKIE_KEY: randomBytes(32).toString("base64url"),
        SUPABASE_AUTH_URL: "http://127.0.0.1:55433",
        SUPABASE_STORAGE_URL: "http://127.0.0.1:55435",
        SUPABASE_STORAGE_SERVER_TOKEN: localStorageToken(2 * 60 * 60),
        MEDIA_MAX_UPLOAD_BYTES: "300000",
        MEDIA_MAX_IMAGE_PIXELS: "2000000",
        MEDIA_DECODE_TIMEOUT_SECONDS: "5",
        MEDIA_PREVIEW_MAX_EDGE: "8",
        MEDIA_VIEWER_MAX_EDGE: "64",
        DATABASE_URL: databaseUrl,
        PHOTOBOOK_COLLABORATION_WS_URL: `ws://127.0.0.1:${collaborationPort}`,
      },
      stdio: "inherit",
      windowsHide: true,
    },
  );
    server = nextServer;
    let spawnError: Error | undefined;
    nextServer.once("error", (error) => {
      spawnError = error;
    });

    const deadline = Date.now() + 60_000;
    while (Date.now() < deadline) {
      if (spawnError) throw spawnError;
      if (nextServer.exitCode !== null || nextServer.signalCode !== null) {
        throw new Error(`Next media test server exited before becoming healthy (exit ${nextServer.exitCode}, signal ${nextServer.signalCode}).`);
      }
      try {
        const response = await fetch(serverHealthUrl, { signal: AbortSignal.timeout(1_000) });
        if (response.ok) return async () => {
          await stopServer(nextServer);
          await stopServer(collaborationServer);
        };
      } catch {
        // The server is still starting; retry until it is ready or exits.
      }
      await new Promise((resolve) => setTimeout(resolve, 150));
    }
    throw new Error(`Next media test server was not healthy at ${serverHealthUrl} within 60 seconds.`);
  } catch (error) {
    if (server) await stopServer(server);
    await stopServer(collaborationServer);
    throw error;
  }
}
