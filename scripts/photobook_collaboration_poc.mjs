import { createHash } from "node:crypto";
import { resolve } from "node:path";
import { pathToFileURL } from "node:url";

import { createDecoder, readVarString, readVarUint, readVarUint8Array } from "lib0/decoding";
import { Server } from "@hocuspocus/server";
import { handleCanvasText } from "./photobook_canvas_text.mjs";
import { Pool } from "pg";
import * as Y from "yjs";

const MAX_UPDATE_BYTES = 1024 * 1024;

export function parseDocumentName(documentName) {
  const match = /^photobook:([0-9a-f-]{36}):page:([0-9a-f-]{36})(?::generation:([1-9][0-9]{0,18}))?$/i.exec(documentName);
  if (!match) throw new Error("Invalid collaboration document name.");
  return { bookId: match[1], pageId: match[2], generation: match[3] ?? "1" };
}

export function parsePresenceDocumentName(documentName) {
  const match = /^photobook:([0-9a-f-]{36}):presence$/i.exec(documentName);
  if (!match) return null;
  return { bookId: match[1] };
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

  const authorizePresenceTicket = async (token, bookId) => {
    if (typeof token !== "string" || !/^[A-Za-z0-9_-]{43}$/.test(token)) {
      throw new Error("Authentication required.");
    }
    const ticketHash = createHash("sha256").update(token).digest("hex");
    const result = await pool.query(
      "SELECT * FROM app_internal.resolve_photobook_presence_ticket($1,$2)",
      [ticketHash, bookId],
    );
    const access = result.rows[0];
    if (!access?.session_hash || !access.actor_id) {
      throw new Error("Photobook presence access denied.");
    }
    return {
      sessionHash: access.session_hash,
      actorId: access.actor_id,
      bookId,
      presence: true,
      presenceTicketHash: ticketHash,
    };
  };

  const presenceConnections = new Map();
  const presenceBroadcastRevisions = new Map();
  const broadcastPresence = async (bookId) => {
    const broadcastRevision = (presenceBroadcastRevisions.get(bookId) ?? 0) + 1;
    presenceBroadcastRevisions.set(bookId, broadcastRevision);
    const documentName = `photobook:${bookId}:presence`;
    const document = server.hocuspocus.documents.get(documentName);
    if (!document) return;
    const recipients = document.getConnections();
    const allLive = recipients.map((connection) => ({
      socketId: connection.socketId,
      connection,
      state: presenceConnections.get(connection.socketId),
    })).filter((entry) => entry.state);
    const live = allLive.filter((entry) => entry.state.pageId);
    const disconnected = Array.from(presenceConnections.entries())
      .filter(([, state]) => state.bookId === bookId && !state.connected && state.pageId)
      .map(([socketId, state]) => ({ socketId, connection: null, state }));
    const participantsInBook = [...live, ...disconnected];
    if (recipients.length > 20) {
      for (const connection of recipients.slice(20)) connection.close({ code: 4429, reason: "Too many Photobook presence sessions." });
    }

    for (const { socketId: viewerSocketId, connection: recipient, state: viewer } of live) {
      try {
        const viewerCheck = await pool.query(
          "SELECT actor_id FROM app_internal.read_photobook_presence_projection($1,$1,$2,$3)",
          [viewer.sessionHash, bookId, viewer.pageId],
        );
        if (viewerCheck.rows[0]?.actor_id !== viewer.actorId) throw new Error("Presence authorization changed.");

        const participants = [];
        const tabNumbers = new Map();
        let viewerClosed = false;
        for (const { socketId: targetSocketId, connection: targetConnection, state: target } of participantsInBook) {
          try {
            const projection = await pool.query(
              "SELECT display_name,page_order,page_title,actor_id FROM app_internal.read_photobook_presence_projection($1,$2,$3,$4)",
              [viewer.sessionHash, target.sessionHash, bookId, target.pageId],
            );
            const row = projection.rows[0];
            if (!row || row.actor_id !== target.actorId) {
              const currentViewer = await pool.query(
                "SELECT actor_id FROM app_internal.read_photobook_presence_projection($1,$1,$2,$3)",
                [viewer.sessionHash, bookId, viewer.pageId],
              );
              if (currentViewer.rows[0]?.actor_id !== viewer.actorId) {
                recipient.close({ code: 4403, reason: "Photobook presence access changed." });
                viewerClosed = true;
                break;
              }
              let currentTarget;
              try {
                currentTarget = await pool.query(
                  "SELECT actor_id FROM app_internal.read_photobook_presence_projection($1,$1,$2,$3)",
                  [target.sessionHash, bookId, target.pageId],
                );
              } catch {
                continue;
              }
              if (currentTarget.rows[0]?.actor_id !== target.actorId) {
                if (targetConnection)
                  targetConnection.close({ code: 4403, reason: "Photobook presence access changed." });
                else
                  presenceConnections.delete(targetSocketId);
              }
              continue;
            }
            const tabNumber = (tabNumbers.get(target.actorId) ?? 0) + 1;
            tabNumbers.set(target.actorId, tabNumber);
            let selectedElementType = null;
            let selectedElementPosition = null;
            if (
              target.selectedElementId &&
              target.pageId === viewer.pageId &&
              row.page_order !== null
            ) {
              const selectedElement = await pool.query(
                "SELECT element_type,element_position FROM app_internal.read_photobook_presence_selection($1,$2,$3,$4)",
                [target.sessionHash, bookId, target.pageId, target.selectedElementId],
              );
              const elementType = selectedElement.rows[0]?.element_type;
              if (["image", "text", "shape", "sticker"].includes(elementType)) {
                selectedElementType = elementType;
                selectedElementPosition = selectedElement.rows[0].element_position;
              }
            }
            participants.push({
              displayName: row.display_name ?? null,
              pageOrder: row.page_order ?? null,
              pageTitle: row.page_title ?? null,
              sessionNumber: tabNumber,
              isSelf: targetSocketId === viewerSocketId,
              pendingChanges:
                target.pageId === viewer.pageId &&
                row.page_order !== null &&
                target.pendingChanges === true,
              connectionLost: target.connected !== true,
              selectedElementType,
              selectedElementPosition,
            });
          } catch {
            let currentViewer;
            try {
              currentViewer = await pool.query(
                "SELECT actor_id FROM app_internal.read_photobook_presence_projection($1,$1,$2,$3)",
                [viewer.sessionHash, bookId, viewer.pageId],
              );
            } catch {
              recipient.close({ code: 4403, reason: "Photobook presence access changed." });
              viewerClosed = true;
              break;
            }
            if (currentViewer.rows[0]?.actor_id !== viewer.actorId) {
              recipient.close({ code: 4403, reason: "Photobook presence access changed." });
              viewerClosed = true;
              break;
            }
            continue;
          }
        }
        let hasUnreportedSessions = false;
        const unreported = [
          ...allLive,
          ...Array.from(presenceConnections.entries())
            .filter(([, state]) => state.bookId === bookId && !state.connected && !state.pageId)
            .map(([socketId, state]) => ({ socketId, state })),
        ];
        for (const { socketId: targetSocketId, state: target } of unreported) {
          if (targetSocketId === viewerSocketId || target.pageId) continue;
          const pendingAccess = await pool.query(
            "SELECT can_write FROM app_internal.photobook_collaboration_access($1,$2,$3)",
            [target.sessionHash, bookId, viewer.pageId],
          );
          if (pendingAccess.rows[0]?.can_write === true) {
            hasUnreportedSessions = true;
            break;
          }
        }
        if (
          !viewerClosed &&
          presenceBroadcastRevisions.get(bookId) === broadcastRevision
        ) {
          recipient.sendStateless(JSON.stringify({
            type: "book-presence",
            participants,
            hasUnreportedSessions,
          }));
        }
      } catch {
        let currentViewer;
        try {
          currentViewer = await pool.query(
            "SELECT actor_id FROM app_internal.read_photobook_presence_projection($1,$1,$2,$3)",
            [viewer.sessionHash, bookId, viewer.pageId],
          );
        } catch {
          recipient.close({ code: 4403, reason: "Photobook presence access changed." });
          continue;
        }
        if (currentViewer.rows[0]?.actor_id !== viewer.actorId) {
          recipient.close({ code: 4403, reason: "Photobook presence access changed." });
          continue;
        }
        if (presenceBroadcastRevisions.get(bookId) === broadcastRevision)
          recipient.sendStateless(JSON.stringify({
            type: "book-presence",
            participants: [],
            hasUnreportedSessions: true,
          }));
      }
    }
  };
  const refreshPresenceWriteAccess = async (bookId) => {
    for (const [socketId, state] of presenceConnections) {
      if (state.bookId !== bookId) continue;
      if (!state.pageId) {
        if (!state.connected) continue;
        try {
          const result = await pool.query(
            "SELECT actor_id FROM app_internal.resolve_photobook_presence_ticket($1,$2)",
            [state.presenceTicketHash, bookId],
          );
          if (result.rows[0]?.actor_id !== state.actorId) {
            state.connection?.close({ code: 4403, reason: "Photobook presence access changed." });
            presenceConnections.delete(socketId);
          }
        } catch {
          state.connection?.close({ code: 4403, reason: "Photobook presence access changed." });
          presenceConnections.delete(socketId);
        }
        continue;
      }
      state.desiredPendingChanges = null;
      const intentRevision = ++state.intentRevision;
      try {
        const result = await pool.query(
          "SELECT can_write FROM app_internal.photobook_collaboration_access($1,$2,$3)",
          [state.sessionHash, bookId, state.pageId],
        );
        if (state.intentRevision !== intentRevision) continue;
        state.canWrite = result.rows[0]?.can_write === true;
        state.writeAccessKnown = true;
        state.writeAccessPageId = state.pageId;
        if (!state.canWrite) state.pendingChanges = false;
        if (!state.canWrite) {
          state.selectedElementId = null;
          state.selectedElementType = null;
          state.selectedElementPosition = null;
          state.desiredSelectedElementId = null;
        }
      } catch {
        // Preserve the last known pending state until access can be rechecked.
      }
    }
    await broadcastPresence(bookId);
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
        if (message.channel === "photobook_presence_access_changed") {
          for (const name of server.hocuspocus.documents.keys()) {
            const room = parsePresenceDocumentName(name);
            if (room) {
              void refreshPresenceWriteAccess(room.bookId).catch(() => {});
            }
          }
          return;
        }
        if (message.channel === "photobook_page_list_changed") {
          const bookId = message.payload;
          for (const name of server.hocuspocus.documents.keys()) {
            let room;
            try { room = parseDocumentName(name); } catch { continue; }
            if (room.bookId === bookId) void broadcastPageChange(room).catch(() => {});
          }
          void broadcastPresence(bookId).catch(() => {});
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
        void broadcastPresence(page.bookId).catch(() => {});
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
      await client.query("LISTEN photobook_presence_access_changed");
      // Notifications are not retained while LISTEN is disconnected. Revalidate each
      // active room and ask its authorized sessions to fetch the current Page.
      for (const name of server.hocuspocus.documents.keys()) {
        const presenceRoom = parsePresenceDocumentName(name);
        if (presenceRoom) {
          try { await broadcastPresence(presenceRoom.bookId); } catch { /* Other rooms still need a chance to refresh. */ }
          continue;
        }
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
    async onAuthenticate({ documentName, token, connectionConfig }) {
      const presenceRoom = parsePresenceDocumentName(documentName);
      if (presenceRoom) {
        connectionConfig.readOnly = true;
        return await authorizePresenceTicket(token, presenceRoom.bookId);
      }
      const { bookId, pageId, generation } = parseDocumentName(documentName);
      const access = await authorizeTicket(token, bookId, pageId);
      if (String(access.generation) !== generation) throw new Error("Photobook collaboration generation changed.");
      return { ...access, bookId, pageId };
    },
    async onLoadDocument({ context, documentName }) {
      if (context.presence === true && parsePresenceDocumentName(documentName)) return new Y.Doc();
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
      if (context.presence === true && parsePresenceDocumentName(documentName)) {
        const decoder = createDecoder(update);
        if (readVarString(decoder) !== documentName || readVarUint(decoder) !== 0) return;
        const syncType = readVarUint(decoder);
        if (syncType === 0) return;
        if (syncType !== 1 && syncType !== 2) throw new Error("Invalid Book-presence sync message.");
        const yUpdate = readVarUint8Array(decoder);
        const decodedUpdate = Y.decodeUpdate(yUpdate);
        if (decodedUpdate.structs.length > 0 || decodedUpdate.ds.clients.size > 0) {
          throw new Error("Book-presence documents are read-only.");
        }
        return;
      }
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
    async connected({ context, documentName, connection }) {
      const room = parsePresenceDocumentName(documentName);
      if (!room || context.presence !== true) return;
      presenceConnections.set(connection.socketId, {
        sessionHash: context.sessionHash,
        actorId: context.actorId,
        bookId: room.bookId,
        presenceTicketHash: context.presenceTicketHash,
        pageId: null,
        pendingChanges: false,
        canWrite: false,
        writeAccessKnown: false,
        writeAccessPageId: null,
        connected: true,
        clientInstanceId: null,
        desiredPageId: null,
        desiredPendingChanges: null,
        selectedElementId: null,
        selectedElementType: null,
        selectedElementPosition: null,
        desiredSelectedElementId: null,
        intentRevision: 0,
        connection,
      });
      await broadcastPresence(room.bookId);
    },
    async onStateless({ documentName, connection, payload }) {
      if (connection.context.presence !== true) {
        return handleCanvasText(pool, connection, payload);
      }
      const room = parsePresenceDocumentName(documentName);
      if (!room || connection.context.presence !== true) return;
      const state = presenceConnections.get(connection.socketId);
      if (!state || Buffer.byteLength(payload, "utf8") > 1024) {
        connection.close({ code: 4400, reason: "Invalid Photobook presence message." });
        return;
      }
      let message;
      try { message = JSON.parse(payload); } catch {
        connection.close({ code: 4400, reason: "Invalid Photobook presence message." });
        return;
      }
      if (
        !message ||
        message.type !== "presence-page" ||
        Object.keys(message).some(
          (key) => !["type", "pageId", "pendingChanges", "clientInstanceId", "selectedElementId"].includes(key),
        ) ||
        typeof message.pageId !== "string" ||
        !/^[0-9a-f-]{36}$/i.test(message.pageId) ||
        typeof message.pendingChanges !== "boolean" ||
        typeof message.clientInstanceId !== "string" ||
        !/^[0-9a-f-]{36}$/i.test(message.clientInstanceId) ||
        !("selectedElementId" in message) ||
        (message.selectedElementId !== null &&
          (typeof message.selectedElementId !== "string" ||
            !/^[0-9a-f-]{36}$/i.test(message.selectedElementId)))
      ) {
        connection.close({ code: 4400, reason: "Invalid Photobook presence message." });
        return;
      }
      if (state.clientInstanceId && state.clientInstanceId !== message.clientInstanceId) {
        connection.close({ code: 4400, reason: "Photobook presence client changed." });
        return;
      }
      const desiredPageId = state.desiredPageId ?? state.pageId;
      const desiredPendingChanges = state.desiredPendingChanges ?? state.pendingChanges;
      const pageChanged = message.pageId !== desiredPageId;
      const pendingChanged = message.pendingChanges !== desiredPendingChanges;
      const selectionChanged = message.selectedElementId !== state.desiredSelectedElementId;
      if (!pageChanged && !pendingChanged && !selectionChanged && state.clientInstanceId === message.clientInstanceId) return;
      state.clientInstanceId = message.clientInstanceId;
      state.desiredPageId = message.pageId;
      state.desiredPendingChanges = message.pendingChanges;
      state.desiredSelectedElementId = message.selectedElementId;
      const intentRevision = ++state.intentRevision;
      try {
        const projection = await pool.query(
          "SELECT actor_id FROM app_internal.read_photobook_presence_projection($1,$1,$2,$3)",
          [state.sessionHash, room.bookId, message.pageId],
        );
        if (projection.rows[0]?.actor_id !== state.actorId) throw new Error("Photobook presence access denied.");
        const writeAccess = await pool.query(
          "SELECT can_write FROM app_internal.photobook_collaboration_access($1,$2,$3)",
          [state.sessionHash, room.bookId, message.pageId],
        );
        const canWrite = writeAccess.rows[0]?.can_write === true;
        let selectedElementType = null;
        let selectedElementPosition = null;
        if (message.selectedElementId && canWrite) {
          const selectedElement = await pool.query(
            "SELECT element_type,element_position FROM app_internal.read_photobook_presence_selection($1,$2,$3,$4)",
            [state.sessionHash, room.bookId, message.pageId, message.selectedElementId],
          );
          const elementType = selectedElement.rows[0]?.element_type;
          if (["image", "text", "shape", "sticker"].includes(elementType)) {
            selectedElementType = elementType;
            selectedElementPosition = selectedElement.rows[0].element_position;
          }
        }
        if (!state.connected || state.intentRevision !== intentRevision) return;
        for (const [socketId, previous] of presenceConnections) {
          if (
            socketId !== connection.socketId &&
            previous.bookId === room.bookId &&
            previous.actorId === state.actorId &&
            previous.sessionHash === state.sessionHash &&
            previous.clientInstanceId === message.clientInstanceId &&
            !previous.connected
          )
            presenceConnections.delete(socketId);
        }
        state.pageId = message.pageId;
        state.canWrite = canWrite;
        state.writeAccessKnown = true;
        state.writeAccessPageId = message.pageId;
        state.pendingChanges = message.pendingChanges && canWrite;
        state.selectedElementId = selectedElementType ? message.selectedElementId : null;
        state.selectedElementType = selectedElementType;
        state.selectedElementPosition = selectedElementPosition;
        await broadcastPresence(room.bookId);
      } catch {
        connection.close({ code: 4403, reason: "Photobook presence access changed." });
      }
    },
    async onDisconnect({ context, documentName, socketId }) {
      const room = parsePresenceDocumentName(documentName);
      if (!room || context.presence !== true) return;
      const state = presenceConnections.get(socketId);
      const replacedByLiveConnection =
        typeof state?.clientInstanceId === "string" &&
        Array.from(presenceConnections.entries()).some(
          ([otherSocketId, other]) =>
            otherSocketId !== socketId &&
            other.bookId === room.bookId &&
            other.actorId === state.actorId &&
            other.sessionHash === state.sessionHash &&
            other.clientInstanceId === state.clientInstanceId &&
            other.connected,
        );
      if (state && replacedByLiveConnection) {
        presenceConnections.delete(socketId);
      } else if (state) {
        const desiredPendingPageId = state.desiredPageId;
        state.connected = false;
        state.connection = null;
        state.intentRevision += 1;
        state.selectedElementId = null;
        state.selectedElementType = null;
        state.selectedElementPosition = null;
        if (state.desiredPendingChanges === true && desiredPendingPageId) {
          state.pageId = desiredPendingPageId;
          try {
            const result = await pool.query(
              "SELECT can_write FROM app_internal.photobook_collaboration_access($1,$2,$3)",
              [state.sessionHash, room.bookId, desiredPendingPageId],
            );
            state.canWrite = result.rows[0]?.can_write === true;
            state.writeAccessKnown = true;
            state.writeAccessPageId = desiredPendingPageId;
            state.pendingChanges = state.canWrite;
          } catch {
            const alreadyKnownReadOnly = state.writeAccessKnown &&
              state.writeAccessPageId === desiredPendingPageId && !state.canWrite;
            state.pendingChanges = !alreadyKnownReadOnly;
          }
        } else if (!state.pageId) {
          presenceConnections.delete(socketId);
        }
      }
      await broadcastPresence(room.bookId);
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
        await client.query("UNLISTEN photobook_presence_access_changed");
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
