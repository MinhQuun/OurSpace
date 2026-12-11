import assert from "node:assert/strict";

import { HocuspocusProvider, HocuspocusProviderWebsocket } from "@hocuspocus/provider";
import { Pool } from "pg";
import WebSocket from "ws";
import * as Y from "yjs";

import { createCollaborationServer } from "./photobook_collaboration_poc.mjs";

const { DATABASE_URL, BOOK_ID, PAGE_ID, PAGE2_ID, OWNER_PRESENCE_TICKET, OWNER_PRESENCE_TICKET_2,
  EDITOR_PRESENCE_TICKET, OWNER_ID, EDITOR_ID, GRANT_ID, DISPLAY_NAME_GRANT_ID } = process.env;
if (!DATABASE_URL || !BOOK_ID || !PAGE_ID || !PAGE2_ID || !OWNER_PRESENCE_TICKET ||
    !OWNER_PRESENCE_TICKET_2 || !EDITOR_PRESENCE_TICKET || !OWNER_ID || !EDITOR_ID ||
    !GRANT_ID || !DISPLAY_NAME_GRANT_ID) {
  throw new Error("The disposable Photobook presence fixture is incomplete.");
}

const pool = new Pool({ connectionString: DATABASE_URL, max: 8 });
const documentName = `photobook:${BOOK_ID}:presence`;
const providers = [];
const sockets = [];
const documents = [];

function waitFor(emitter, event, predicate = () => true, timeoutMs = 5000) {
  return new Promise((resolve, reject) => {
    const timeout = setTimeout(() => {
      emitter.off(event, onEvent);
      reject(new Error(`Timed out waiting for ${event}.`));
    }, timeoutMs);
    const onEvent = (value) => {
      if (!predicate(value)) return;
      clearTimeout(timeout);
      emitter.off(event, onEvent);
      resolve(value);
    };
    emitter.on(event, onEvent);
  });
}

function makeProvider(token, url) {
  const document = new Y.Doc();
  const websocketProvider = new HocuspocusProviderWebsocket({
    url,
    WebSocketPolyfill: WebSocket,
    autoConnect: false,
    maxAttempts: 2,
    delay: 100,
    minDelay: 100,
  });
  const provider = new HocuspocusProvider({ name: documentName, document, websocketProvider, token });
  providers.push(provider);
  sockets.push(websocketProvider);
  documents.push(document);
  provider.attach();
  const authenticated = waitFor(provider, "authenticated");
  websocketProvider.connect();
  return { provider, authenticated };
}

function listenRoster(provider, predicate, timeoutMs = 5000) {
  return waitFor(provider, "stateless", ({ payload }) => {
    try {
      const message = JSON.parse(payload);
      return message.type === "book-presence" && predicate(message.participants);
    } catch {
      return false;
    }
  }, timeoutMs).then(({ payload }) => JSON.parse(payload).participants);
}

async function waitUntil(predicate, message, timeoutMs = 5000) {
  const started = Date.now();
  while (!predicate()) {
    if (Date.now() - started > timeoutMs) throw new Error(message);
    await new Promise((resolve) => setTimeout(resolve, 10));
  }
}

let server = createCollaborationServer({ pool, port: 0 });
try {
  await server.listen();
  const url = server.webSocketURL;
  const owner = makeProvider(OWNER_PRESENCE_TICKET, url);
  const ownerTab = makeProvider(OWNER_PRESENCE_TICKET_2, url);
  const editor = makeProvider(EDITOR_PRESENCE_TICKET, url);
  const closedProviders = new Set();
  for (const [label, entry] of [["owner", owner], ["ownerTab", ownerTab], ["editor", editor]]) {
    entry.provider.on("close", () => closedProviders.add(label));
  }
  await Promise.all([owner.authenticated, ownerTab.authenticated, editor.authenticated]);

  const ownerRoster = listenRoster(owner.provider, (participants) => participants.length === 3 &&
    participants.filter((participant) => participant.displayName === "Owner presence name").length === 2);
  const editorRoster = listenRoster(editor.provider, (participants) => participants.length === 3 &&
    participants.filter((participant) => participant.displayName === "Owner presence name").length === 2);
  owner.provider.sendStateless(JSON.stringify({ type: "presence-page", pageId: PAGE_ID }));
  ownerTab.provider.sendStateless(JSON.stringify({ type: "presence-page", pageId: PAGE_ID }));
  editor.provider.sendStateless(JSON.stringify({ type: "presence-page", pageId: PAGE_ID }));
  const [ownerParticipants, editorParticipants] = await Promise.all([ownerRoster, editorRoster]);

  const ownerSessions = editorParticipants.filter((participant) => participant.displayName === "Owner presence name");
  assert.equal(ownerSessions.length, 2, "same-account tabs are represented as separate sessions");
  assert.deepEqual(ownerSessions.map((participant) => participant.sessionNumber).sort(), [1, 2]);
  assert(ownerParticipants.every((participant) => !("actorId" in participant) && !("sessionHash" in participant)));
  const serializedRoster = JSON.stringify(ownerParticipants);
  assert(!serializedRoster.includes(OWNER_ID));
  assert(!serializedRoster.includes(EDITOR_ID));
  assert(!serializedRoster.includes(PAGE_ID));

  const pageTwoRoster = listenRoster(owner.provider, (participants) =>
    participants.some((participant) => participant.pageOrder === 2 && participant.pageTitle === "Page 2"));
  editor.provider.sendStateless(JSON.stringify({ type: "presence-page", pageId: PAGE2_ID }));
  await pageTwoRoster;

  const privatePageRoster = listenRoster(editor.provider, (participants) =>
    participants.some((participant) => participant.displayName === "Editor presence name" &&
      participant.pageOrder === null && participant.pageTitle === null));
  const accessListener = await pool.connect();
  try {
    await accessListener.query("LISTEN photobook_presence_access_changed");
    const accessChanged = waitFor(accessListener, "notification", (notification) =>
      notification.channel === "photobook_presence_access_changed" && notification.payload === "refresh");
    await pool.query("UPDATE photobooks.pages SET access_mode='private' WHERE id=$1", [PAGE2_ID]);
    await accessChanged;
  } finally {
    accessListener.release();
  }
  const privateParticipants = await privatePageRoster;
  assert(privateParticipants.some((participant) => participant.displayName === "Editor presence name" &&
    participant.pageOrder === null && participant.pageTitle === null),
  `private Page metadata is hidden from the Book roster: ${JSON.stringify(privateParticipants)}`);
  assert(!JSON.stringify(privateParticipants).includes("Page 2"));
  assert(!JSON.stringify(privateParticipants).includes(PAGE2_ID));

  const hiddenNameRoster = listenRoster(editor.provider, (participants) =>
    participants.some((participant) => participant.displayName === null && !participant.isSelf));
  await pool.query("UPDATE account_platform.profile_field_grants SET revoked_at=clock_timestamp() WHERE id=$1", [DISPLAY_NAME_GRANT_ID]);
  await hiddenNameRoster;

  const editorClosed = waitFor(editor.provider, "close", undefined, 5000);
  await pool.query("UPDATE account_platform.resource_grants SET revoked_at=clock_timestamp() WHERE id=$1", [GRANT_ID]);
  await editorClosed;
  await waitUntil(
    () => (server.hocuspocus.documents.get(documentName)?.getConnectionsCount() ?? 0) === 2,
    `Revoking Book access did not remove only the affected realtime session (count=${server.hocuspocus.documents.get(documentName)?.getConnectionsCount() ?? "unloaded"}, closed=${[...closedProviders].join(",")}, rooms=${[...server.hocuspocus.documents.keys()].join(",")}).`,
  );

  const disconnectedRoster = listenRoster(owner.provider, (participants) => participants.length === 1);
  ownerTab.provider.destroy();
  const remainingParticipants = await disconnectedRoster;
  assert.equal(remainingParticipants.length, 1, "disconnect removes the tab from the ephemeral roster");
  await waitUntil(
    () => (server.hocuspocus.documents.get(documentName)?.getConnectionsCount() ?? 0) === 1,
    "Disconnecting a tab did not clean up its Book-presence connection.",
  );

  process.stdout.write(JSON.stringify({ result: "passed", twoTabs: true, crossPage: true,
    privatePageHidden: true, revokedProfileHidden: true, revokedBookClosed: true,
    disconnectCleanup: true }) + "\n");
} finally {
  for (const provider of providers) provider.destroy();
  for (const socket of sockets) socket.destroy();
  for (const document of documents) document.destroy();
  await server.destroy();
  await pool.end();
}
