import { createHash } from "node:crypto";
import { resolve } from "node:path";
import { pathToFileURL } from "node:url";

import { createDecoder, readVarString, readVarUint, readVarUint8Array } from "lib0/decoding";
import { Server } from "@hocuspocus/server";
import { Pool } from "pg";
import * as Y from "yjs";

const MAX_UPDATE_BYTES = 1024 * 1024;

export function parseDocumentName(documentName) {
  const match = /^photobook:([0-9a-f-]{36}):page:([0-9a-f-]{36})(?::generation:([1-9][0-9]{0,18}))?$/i.exec(documentName);
  if (!match) throw new Error("Invalid collaboration document name.");
  return { bookId: match[1], pageId: match[2], generation: match[3] ?? "1" };
}

function seedDocument(document, pageId, baseline, generation) {
  const identity = generation === "1" ? pageId.replaceAll("-", "").slice(-8) :
    createHash("sha256").update(`${pageId}:${generation}`).digest("hex").slice(0, 8);
  const stableClientId = Number.parseInt(identity, 16) >>> 0;
  document.clientID = stableClientId || 1;
  document.getText("page-title").insert(0, baseline.base_title);
  document.getText("page-text").insert(0, baseline.base_text);
  return document;
}

async function loadDocumentState(client, tokenHash, bookId, pageId, generation) {
  const baseline = await client.query(
    "SELECT * FROM app_internal.read_photobook_collaboration_document($1,$2,$3)",
    [tokenHash, bookId, pageId],
  );
  const stored = await client.query(
    "SELECT revision, update_bytes FROM app_internal.read_photobook_collaboration_updates($1,$2,$3)",
    [tokenHash, bookId, pageId],
  );
  const document = seedDocument(new Y.Doc(), pageId, baseline.rows[0], String(generation));
  for (const row of stored.rows) Y.applyUpdate(document, row.update_bytes);
  return { document, baseline: baseline.rows[0] };
}

export function createCollaborationServer({ pool, port = 0, address = "127.0.0.1" }) {
  const authorizeTicket = async (token, bookId, pageId) => {
    if (typeof token !== "string" || !/^[A-Za-z0-9_-]{43}$/.test(token)) {
      throw new Error("Authentication required.");
    }
    const ticketHash = createHash("sha256").update(token).digest("hex");
    const result = await pool.query(
      "SELECT * FROM app_internal.resolve_photobook_ticket_generation($1,$2,$3)",
      [ticketHash, bookId, pageId],
    );
    const access = result.rows[0];
    if (!access?.can_read || !access.can_write) {
      throw new Error("Photobook collaboration access denied.");
    }
    return { sessionHash: access.session_hash, actorId: access.actor_id, generation: access.generation };
  };

  const authorizeSession = async (sessionHash, bookId, pageId, generation) => {
    const result = await pool.query(
      "SELECT * FROM app_internal.photobook_collaboration_access($1,$2,$3)",
      [sessionHash, bookId, pageId],
    );
    const access = result.rows[0];
    if (!access?.can_read || !access.can_write) {
      throw new Error("Photobook collaboration access denied.");
    }
    const current = await pool.query(
      "SELECT app_internal.read_photobook_collaboration_generation($1,$2,$3)::text AS generation",
      [sessionHash, bookId, pageId],
    );
    if (String(generation) !== current.rows[0]?.generation) {
      throw new Error("Photobook collaboration generation changed.");
    }
    return access;
  };

  let listenerClient;
  let listenerRetry;
  let listenerStopped = false;
  let listenerGeneration = 0;
  const releaseListener = (client, error) => {
    client?.removeAllListeners("notification");
    client?.removeAllListeners("error");
    client?.removeAllListeners("end");
    if (listenerClient === client) listenerClient = undefined;
    client?.release(error);
  };
  const scheduleListenerReconnect = () => {
    if (listenerStopped || listenerRetry) return;
    listenerRetry = setTimeout(() => {
      listenerRetry = undefined;
      void connectListener().catch(() => {});
    }, 1000);
    listenerRetry.unref?.();
  };
  const broadcastPageChange = async ({ bookId, pageId }) => {
    for (const [documentName, document] of server.hocuspocus.documents.entries()) {
      let room;
      try { room = parseDocumentName(documentName); } catch { continue; }
      if (room.bookId !== bookId || room.pageId !== pageId) continue;
      const recipients = document.getConnections();
      const access = await Promise.all(recipients.map(async (recipient) => {
        const sessionHash = recipient.context.sessionHash;
        if (typeof sessionHash !== "string") return { recipient, authorized: false };
        try {
          await authorizeSession(sessionHash, bookId, pageId, recipient.context.generation);
          return { recipient, authorized: true };
        } catch {
          return { recipient, authorized: false };
        }
      }));
      const authorized = new Set();
      for (const entry of access) {
        if (entry.authorized) authorized.add(entry.recipient);
        else entry.recipient.close({ code: 4403, reason: "Photobook collaboration access or generation changed." });
      }
      if (authorized.size > 0) {
        document.broadcastStateless(JSON.stringify({ type: "page-changed" }), (connection) => authorized.has(connection));
      }
    }
  };
  const connectListener = async () => {
    if (listenerStopped || listenerClient) return;
    const generation = ++listenerGeneration;
    let client;
    try {
      client = await pool.connect();
      if (listenerStopped || generation !== listenerGeneration) {
        client.release();
        return;
      }
      listenerClient = client;
      client.on("notification", (message) => {
        if (!message.payload) return;
        if (message.channel === "photobook_page_list_changed") {
          const bookId = message.payload;
          for (const name of server.hocuspocus.documents.keys()) {
            let room;
            try { room = parseDocumentName(name); } catch { continue; }
            if (room.bookId === bookId) void broadcastPageChange(room).catch(() => {});
          }
          return;
        }
        if (message.channel !== "photobook_page_changed") return;
        let page;
        try {
          page = JSON.parse(message.payload);
        } catch {
          return;
        }
        if (typeof page.bookId !== "string" || typeof page.pageId !== "string") return;
        void broadcastPageChange(page).catch(() => {
          // A later committed Page update can deliver another invalidation.
        });
      });
      client.on("error", (error) => {
        releaseListener(client, error);
        scheduleListenerReconnect();
      });
      client.on("end", () => {
        releaseListener(client, new Error("Photobook Page notification connection ended."));
        scheduleListenerReconnect();
      });
      await client.query("SET application_name = 'ourspace_photobook_page_listener'");
      await client.query("LISTEN photobook_page_changed");
      await client.query("LISTEN photobook_page_list_changed");
      // Notifications are not retained while LISTEN is disconnected. Revalidate each
      // active room and ask its authorized sessions to fetch the current Page.
      for (const name of server.hocuspocus.documents.keys()) {
        try {
          await broadcastPageChange(parseDocumentName(name));
        } catch {
          // Other rooms still need a chance to refresh after reconnect.
        }
      }
    } catch (error) {
      if (listenerClient === client) releaseListener(client, error);
      if (generation === listenerGeneration) scheduleListenerReconnect();
      throw error;
    }
  };

  const server = new Server({
    address,
    port,
    quiet: true,
    debounce: 0,
    maxDebounce: 0,
    unloadImmediately: true,
    async onAuthenticate({ documentName, token }) {
      const { bookId, pageId, generation } = parseDocumentName(documentName);
      const access = await authorizeTicket(token, bookId, pageId);
      if (String(access.generation) !== generation) throw new Error("Photobook collaboration generation changed.");
      return { ...access, bookId, pageId };
    },
    async onLoadDocument({ context, documentName }) {
      const { bookId, pageId } = parseDocumentName(documentName);
      const sessionHash = context.sessionHash;
      await authorizeSession(sessionHash, bookId, pageId, context.generation);
      const client = await pool.connect();
      let document;
      let keepDocument = false;
      try {
        await client.query("BEGIN");
        ({ document } = await loadDocumentState(client, sessionHash, bookId, pageId));
        await client.query("COMMIT");
        keepDocument = true;
        return document;
      } catch (error) {
        await client.query("ROLLBACK");
        throw error;
      } finally {
        if (!keepDocument) document?.destroy();
        client.release();
      }
    },
    async beforeHandleMessage({ context, document: sharedDocument, documentName, update, connection }) {
      const { bookId, pageId } = parseDocumentName(documentName);
      const sessionHash = context.sessionHash;
      await authorizeSession(sessionHash, bookId, pageId, context.generation);
      const recipients = sharedDocument.getConnections();
      const recipientAccess = await Promise.all(recipients.map(async (recipient) => {
        const recipientSession = recipient.context.sessionHash;
        if (typeof recipientSession !== "string") return { recipient, authorized: false };
        try {
          await authorizeSession(recipientSession, bookId, pageId, recipient.context.generation);
          return { recipient, authorized: true };
        } catch {
          return { recipient, authorized: false };
        }
      }));
      for (const { recipient, authorized } of recipientAccess) {
        if (!authorized) {
          recipient.close({ code: 4403, reason: "Photobook collaboration access revoked." });
        }
      }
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
      const client = await pool.connect();
      let saved;
      let document;
      try {
        await client.query("BEGIN");
        ({ document } = await loadDocumentState(client, sessionHash, bookId, pageId));
        Y.applyUpdate(document, yUpdate);
        const title = document.getText("page-title").toString();
        const text = document.getText("page-text").toString();
        saved = await client.query(
          "SELECT * FROM app_internal.apply_photobook_collaboration_generation($1,$2,$3,$4,$5,$6,$7,$8)",
          [sessionHash, bookId, pageId, updateHash, Buffer.from(yUpdate), title, text, context.generation],
        );
        await client.query("COMMIT");
      } catch (error) {
        await client.query("ROLLBACK");
        throw error;
      } finally {
        document?.destroy();
        client.release();
      }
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

  const originalListen = server.listen.bind(server);
  server.listen = async (...args) => {
    await connectListener();
    return originalListen(...args);
  };
  const originalDestroy = server.destroy.bind(server);
  server.destroy = async (...args) => {
    listenerStopped = true;
    listenerGeneration += 1;
    if (listenerRetry) clearTimeout(listenerRetry);
    listenerRetry = undefined;
    if (listenerClient) {
      const client = listenerClient;
      listenerClient = undefined;
      try {
        await client.query("UNLISTEN photobook_page_changed");
        await client.query("UNLISTEN photobook_page_list_changed");
        await client.query("RESET application_name");
      } finally {
        releaseListener(client);
      }
    }
    return originalDestroy(...args);
  };

  return server;
}

if (process.argv[1] && import.meta.url === pathToFileURL(resolve(process.argv[1])).href) {
  if (!process.env.DATABASE_URL) throw new Error("DATABASE_URL is required for the local POC.");
  const port = Number(process.env.PHOTOBOOK_COLLAB_POC_PORT ?? "1240");
  const address = process.env.PHOTOBOOK_COLLAB_POC_ADDRESS ?? "127.0.0.1";
  const pool = new Pool({ connectionString: process.env.DATABASE_URL, max: 8 });
  const server = createCollaborationServer({ pool, port, address });
  await server.listen();
  process.stdout.write(`Photobook collaboration POC listening on ${address}:${port}\n`);
  const shutdown = async () => {
    await server.destroy();
    await pool.end();
    process.exit(0);
  };
  process.once("SIGINT", shutdown);
  process.once("SIGTERM", shutdown);
}
