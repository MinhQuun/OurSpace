import { createHash } from "node:crypto";
import { resolve } from "node:path";
import { pathToFileURL } from "node:url";

import { createDecoder, readVarString, readVarUint, readVarUint8Array } from "lib0/decoding";
import { Server } from "@hocuspocus/server";
import { Pool } from "pg";
import * as Y from "yjs";

const MAX_UPDATE_BYTES = 1024 * 1024;

export function parseDocumentName(documentName) {
  const match = /^photobook:([0-9a-f-]{36}):page:([0-9a-f-]{36})$/i.exec(documentName);
  if (!match) throw new Error("Invalid collaboration document name.");
  return { bookId: match[1], pageId: match[2] };
}

export function createCollaborationServer({ pool, port = 0, address = "127.0.0.1" }) {
  const authorize = async (token, bookId, pageId, requireWrite = false) => {
    if (typeof token !== "string" || !/^[A-Za-z0-9_-]{43}$/.test(token)) {
      throw new Error("Authentication required.");
    }
    const ticketHash = createHash("sha256").update(token).digest("hex");
    const result = await pool.query(
      "SELECT * FROM app_internal.resolve_photobook_collaboration_ticket($1,$2,$3)",
      [ticketHash, bookId, pageId],
    );
    const access = result.rows[0];
    if (!access?.can_read || (requireWrite && !access.can_write)) {
      throw new Error("Photobook collaboration access denied.");
    }
    return { tokenHash: access.session_hash, actorId: access.actor_id };
  };

  const server = new Server({
    address,
    port,
    quiet: true,
    debounce: 0,
    maxDebounce: 0,
    unloadImmediately: true,
    async onAuthenticate({ documentName, token }) {
      const { bookId, pageId } = parseDocumentName(documentName);
      const access = await authorize(token, bookId, pageId, true);
      return { ...access, sessionToken: token, bookId, pageId };
    },
    async onLoadDocument({ context, documentName }) {
      const { bookId, pageId } = parseDocumentName(documentName);
      const { tokenHash } = await authorize(context.sessionToken ?? context.token, bookId, pageId, true);
      const stored = await pool.query(
        "SELECT revision, update_bytes FROM app_internal.read_photobook_collaboration_updates($1,$2,$3)",
        [tokenHash, bookId, pageId],
      );
      const document = new Y.Doc();
      for (const row of stored.rows) Y.applyUpdate(document, row.update_bytes);
      return document;
    },
    async beforeHandleMessage({ context, documentName, update, connection }) {
      const { bookId, pageId } = parseDocumentName(documentName);
      const sessionToken = context.sessionToken ?? context.token;
      const { tokenHash } = await authorize(sessionToken, bookId, pageId, true);
      const decoder = createDecoder(update);
      if (readVarString(decoder) !== documentName || readVarUint(decoder) !== 0) return;
      const syncType = readVarUint(decoder);
      if (syncType !== 1 && syncType !== 2) return;
      const yUpdate = readVarUint8Array(decoder);
      const decodedUpdate = Y.decodeUpdate(yUpdate);
      if (decodedUpdate.structs.length === 0 && decodedUpdate.ds.clients.size === 0) return;
      if (yUpdate.byteLength === 0 || yUpdate.byteLength > MAX_UPDATE_BYTES) {
        throw new Error("Collaboration update exceeds the local POC transport bound.");
      }
      const updateHash = createHash("sha256").update(yUpdate).digest("hex");
      const saved = await pool.query(
        "SELECT * FROM app_internal.store_photobook_collaboration_update($1,$2,$3,$4,$5)",
        [tokenHash, bookId, pageId, updateHash, Buffer.from(yUpdate)],
      );
      // Hocuspocus applies and broadcasts the update only after this awaited hook returns.
      // The message confirms DB durability; it is not a general-purpose production save UI.
      connection.sendStateless(
        JSON.stringify({
          type: "durable-update",
          updateHash,
          revision: String(saved.rows[0].revision),
          inserted: saved.rows[0].inserted,
        }),
      );
    },
  });

  return server;
}

if (process.argv[1] && import.meta.url === pathToFileURL(resolve(process.argv[1])).href) {
  if (!process.env.DATABASE_URL) throw new Error("DATABASE_URL is required for the local POC.");
  const port = Number(process.env.PHOTOBOOK_COLLAB_POC_PORT ?? "1240");
  const pool = new Pool({ connectionString: process.env.DATABASE_URL, max: 8 });
  const server = createCollaborationServer({ pool, port });
  await server.listen();
  process.stdout.write(`Photobook collaboration POC listening on 127.0.0.1:${port}\n`);
  const shutdown = async () => {
    await server.destroy();
    await pool.end();
    process.exit(0);
  };
  process.once("SIGINT", shutdown);
  process.once("SIGTERM", shutdown);
}
