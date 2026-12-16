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
  return { provider, authenticated, clientInstanceId: crypto.randomUUID() };
}

function sendPresence(entry, pageId, pendingChanges, selectedElementId = null) {
  entry.provider.sendStateless(JSON.stringify({
    type: "presence-page",
    pageId,
    pendingChanges,
    clientInstanceId: entry.clientInstanceId,
    selectedElementId,
  }));
}

function createGate() {
  let release;
  let markStarted;
  return {
    promise: new Promise((resolve) => { release = resolve; }),
    started: new Promise((resolve) => { markStarted = resolve; }),
    markStarted: () => markStarted(),
    release: () => release(),
  };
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

function listenPresence(provider, predicate, timeoutMs = 5000) {
  return waitFor(provider, "stateless", ({ payload }) => {
    try {
      const message = JSON.parse(payload);
      return message.type === "book-presence" && predicate(message);
    } catch {
      return false;
    }
  }, timeoutMs).then(({ payload }) => JSON.parse(payload));
}

async function waitUntil(predicate, message, timeoutMs = 5000) {
  const started = Date.now();
  while (!predicate()) {
    if (Date.now() - started > timeoutMs) throw new Error(message);
    await new Promise((resolve) => setTimeout(resolve, 10));
  }
}

let activeGrantId = GRANT_ID;
let ownerSessionHash;
async function getOwnerSessionHash() {
  if (ownerSessionHash) return ownerSessionHash;
  const result = await pool.query(
    "SELECT token_hash FROM account_platform.sessions WHERE account_id=$1 AND revoked_at IS NULL AND expires_at>clock_timestamp() ORDER BY created_at DESC LIMIT 1",
    [OWNER_ID],
  );
  ownerSessionHash = result.rows[0]?.token_hash;
  assert.match(ownerSessionHash ?? "", /^[0-9a-f]{64}$/i, "the fixture has an active owner session");
  return ownerSessionHash;
}

async function revokeGrant(grantId) {
  const binding = await pool.query(
    "SELECT resource_id FROM account_platform.resource_grants WHERE id=$1",
    [grantId],
  );
  assert.equal(binding.rowCount, 1, "the synthetic grant exists");
  const resourceId = binding.rows[0].resource_id;
  const versionResult = await pool.query(
    "SELECT version FROM m10.resources WHERE id=$1",
    [resourceId],
  );
  await pool.query(
    "SELECT app_internal.revoke_resource_grant($1,$2,$3,$4,$5,true)",
    [await getOwnerSessionHash(), crypto.randomUUID(), resourceId, grantId, versionResult.rows[0].version],
  );
}

async function replaceGrantRole(role) {
  const source = await pool.query(
    "SELECT resource_id,space_id,grantee_id FROM account_platform.resource_grants WHERE id=$1",
    [GRANT_ID],
  );
  assert.equal(source.rowCount, 1, "the original synthetic grant exists");
  await revokeGrant(activeGrantId);
  const resourceId = source.rows[0].resource_id;
  const versionResult = await pool.query(
    "SELECT version FROM m10.resources WHERE id=$1",
    [resourceId],
  );
  const created = await pool.query(
    "SELECT app_internal.issue_resource_grant($1,$2,$3,$4,$5,$6,$7,true) AS id",
    [await getOwnerSessionHash(), crypto.randomUUID(), resourceId, source.rows[0].space_id,
      source.rows[0].grantee_id, role, versionResult.rows[0].version],
  );
  activeGrantId = created.rows[0].id;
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

  const selectedElementResult = await pool.query(
    "SELECT element.value->>'id' AS id FROM photobooks.pages page CROSS JOIN LATERAL jsonb_array_elements(coalesce(page.content->'elements','[]'::jsonb)) AS element(value) WHERE page.id=$1 AND element.value->>'type'='text' AND element.value->>'hidden' IS DISTINCT FROM 'true' LIMIT 1",
    [PAGE_ID],
  );
  const selectedElementId = selectedElementResult.rows[0]?.id;
  assert.match(selectedElementId ?? "", /^[0-9a-f-]{36}$/i, "the synthetic Page has a visible text element");
  const privatePageElementId = crypto.randomUUID();
  await pool.query(
    "UPDATE photobooks.pages SET content=jsonb_build_object('elements',jsonb_build_array(jsonb_build_object('id',$2,'type','text','role','canvas','text','private presence selection'))) WHERE id=$1",
    [PAGE2_ID, privatePageElementId],
  );

  const ownerRoster = listenRoster(owner.provider, (participants) => participants.length === 3 &&
    participants.filter((participant) => participant.displayName === "Owner presence name").length === 2);
  const editorRoster = listenRoster(editor.provider, (participants) => participants.length === 3 &&
    participants.filter((participant) => participant.displayName === "Owner presence name").length === 2);
  sendPresence(owner, PAGE_ID, false);
  sendPresence(ownerTab, PAGE_ID, false, selectedElementId);
  sendPresence(editor, PAGE_ID, false);
  const [ownerParticipants, editorParticipants] = await Promise.all([ownerRoster, editorRoster]);

  const ownerSessions = editorParticipants.filter((participant) => participant.displayName === "Owner presence name");
  assert.equal(ownerSessions.length, 2, "same-account tabs are represented as separate sessions");
  assert.deepEqual(ownerSessions.map((participant) => participant.sessionNumber).sort(), [1, 2]);
  assert(ownerParticipants.some((participant) =>
    participant.displayName === "Owner presence name" &&
    participant.selectedElementType === "text" &&
    participant.selectedElementPosition === 1),
  "another same-account tab exposes the validated selected text element position");
  assert(editorParticipants.some((participant) =>
    participant.displayName === "Owner presence name" &&
    participant.selectedElementType === "text" &&
    participant.selectedElementPosition === 1),
  "a cross-account collaborator sees the selected element position");
  assert(ownerParticipants.every((participant) => !("actorId" in participant) && !("sessionHash" in participant)));
  const serializedRoster = JSON.stringify(ownerParticipants);
  assert(!serializedRoster.includes(OWNER_ID));
  assert(!serializedRoster.includes(EDITOR_ID));
  assert(!serializedRoster.includes(PAGE_ID));
  assert(!serializedRoster.includes(selectedElementId));

  const deselectedRoster = listenRoster(owner.provider, (participants) =>
    participants.some((participant) =>
      participant.displayName === "Owner presence name" &&
      participant.selectedElementType === null &&
      participant.selectedElementPosition === null));
  sendPresence(ownerTab, PAGE_ID, false);
  await deselectedRoster;

  const selectedAgainRoster = listenRoster(owner.provider, (participants) =>
    participants.some((participant) =>
      participant.displayName === "Owner presence name" &&
      participant.selectedElementType === "text"));
  sendPresence(ownerTab, PAGE_ID, false, selectedElementId);
  await selectedAgainRoster;
  const pageChangedRoster = listenRoster(owner.provider, (participants) =>
    participants.some((participant) =>
      participant.displayName === "Owner presence name" &&
      participant.pageOrder === 2 &&
      participant.selectedElementType === null &&
      participant.selectedElementPosition === null));
  sendPresence(ownerTab, PAGE2_ID, false);
  await pageChangedRoster;

  const readOnlyAccessRefresh = listenRoster(owner.provider, (participants) =>
    participants.some((participant) => participant.displayName === "Editor presence name"));
  await replaceGrantRole("viewer");
  await readOnlyAccessRefresh;
  const readOnlyRoster = listenRoster(owner.provider, (participants) =>
    participants.some((participant) =>
      participant.displayName === "Editor presence name" && !participant.pendingChanges));
  sendPresence(editor, PAGE_ID, true);
  const readOnlyParticipants = await readOnlyRoster;
  assert(readOnlyParticipants.some((participant) =>
    participant.displayName === "Editor presence name" && !participant.pendingChanges),
  "a read-only Book collaborator cannot block Publish with an unsaved-change signal");
  const readOnlySelection = listenRoster(owner.provider, (participants) =>
    participants.some((participant) =>
      participant.displayName === "Editor presence name" &&
      participant.selectedElementType === null));
  sendPresence(editor, PAGE_ID, false, selectedElementId);
  await readOnlySelection;

  const restoredAccessRefresh = listenRoster(owner.provider, (participants) =>
    participants.some((participant) => participant.displayName === "Editor presence name"));
  await replaceGrantRole("editor");
  await restoredAccessRefresh;
  let delayNextWriteAccess = false;
  let nextWriteAccessGate = null;
  const originalQuery = pool.query.bind(pool);
  pool.query = (query, ...args) => {
    if (delayNextWriteAccess && String(query).includes("photobook_collaboration_access")) {
      delayNextWriteAccess = false;
      const gate = nextWriteAccessGate;
      nextWriteAccessGate = null;
      gate.markStarted();
      return gate.promise.then(() => originalQuery(query, ...args));
    }
    return originalQuery(query, ...args);
  };
  const rapidSaveGate = createGate();
  nextWriteAccessGate = rapidSaveGate;
  delayNextWriteAccess = true;
  sendPresence(editor, PAGE_ID, true);
  await rapidSaveGate.started;
  const rapidSaveRoster = listenRoster(owner.provider, (participants) =>
    participants.some((participant) =>
      participant.displayName === "Editor presence name" && !participant.pendingChanges));
  sendPresence(editor, PAGE_ID, false);
  rapidSaveGate.release();
  await rapidSaveRoster;

  const pendingRoster = listenRoster(owner.provider, (participants) =>
    participants.some(
      (participant) =>
        participant.displayName === "Editor presence name" &&
        participant.pendingChanges,
    ),
  );
  sendPresence(editor, PAGE_ID, true);
  const pendingParticipants = await pendingRoster;
  assert(pendingParticipants.some(
    (participant) => participant.displayName === "Editor presence name" &&
      participant.pendingChanges && !participant.isSelf,
  ), "authorized Book editors see that a collaborator has unsaved changes on their current Page");

  const savedRoster = listenRoster(owner.provider, (participants) =>
    participants.every((participant) => !participant.pendingChanges),
  );
  sendPresence(editor, PAGE_ID, false);
  await savedRoster;

  const interruptedEditor = makeProvider(EDITOR_PRESENCE_TICKET, url);
  await interruptedEditor.authenticated;
  const disconnectDuringAuthGate = createGate();
  nextWriteAccessGate = disconnectDuringAuthGate;
  delayNextWriteAccess = true;
  sendPresence(interruptedEditor, PAGE_ID, true);
  await disconnectDuringAuthGate.started;
  const interruptedPendingRoster = listenRoster(owner.provider, (participants) =>
    participants.some((participant) => participant.displayName === "Editor presence name" &&
      participant.connectionLost && participant.pendingChanges));
  interruptedEditor.provider.destroy();
  await interruptedPendingRoster;
  disconnectDuringAuthGate.release();
  await new Promise((resolve) => setImmediate(resolve));
  const afterInterruptedAuthRoster = listenRoster(owner.provider, (participants) =>
    participants.some((participant) => participant.connectionLost && participant.pendingChanges));
  sendPresence(owner, PAGE_ID, true);
  await afterInterruptedAuthRoster;

  const pageTwoSelectionRoster = listenRoster(owner.provider, (participants) =>
    participants.some((participant) => participant.pageOrder === 2 && participant.pageTitle === "Page 2" &&
      participant.selectedElementType === "text" && participant.selectedElementPosition === 1));
  sendPresence(editor, PAGE2_ID, false, privatePageElementId);
  await pageTwoSelectionRoster;

  const privatePageRoster = listenRoster(editor.provider, (participants) =>
    participants.some((participant) => participant.displayName === "Editor presence name" &&
      participant.pageOrder === null && participant.pageTitle === null && participant.selectedElementType === null));
  const ownerPrivatePageRoster = listenRoster(owner.provider, (participants) =>
    participants.some((participant) => participant.displayName === "Editor presence name" &&
      participant.pageOrder === null && participant.pageTitle === null &&
      participant.selectedElementType === null && participant.selectedElementPosition === null));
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
  const ownerPrivateParticipants = await ownerPrivatePageRoster;
  assert(privateParticipants.some((participant) => participant.displayName === "Editor presence name" &&
    participant.pageOrder === null && participant.pageTitle === null),
  `private Page metadata is hidden from the Book roster: ${JSON.stringify(privateParticipants)}`);
  assert(!JSON.stringify(privateParticipants).includes("Page 2"));
  assert(!JSON.stringify(privateParticipants).includes(PAGE2_ID));
  assert(privateParticipants.every((participant) =>
    participant.selectedElementType === null && participant.selectedElementPosition === null));
  assert(ownerPrivateParticipants.every((participant) =>
    participant.selectedElementType === null && participant.selectedElementPosition === null));

  const hiddenNameRoster = listenRoster(editor.provider, (participants) =>
    participants.some((participant) => participant.displayName === null && !participant.isSelf));
  await pool.query("UPDATE account_platform.profile_field_grants SET revoked_at=clock_timestamp() WHERE id=$1", [DISPLAY_NAME_GRANT_ID]);
  await hiddenNameRoster;

  const finalReadOnlyAccessRefresh = listenPresence(owner.provider, (message) =>
    message.hasUnreportedSessions === false);
  await replaceGrantRole("viewer");
  await finalReadOnlyAccessRefresh;
  const readOnlyUnreportedRoster = listenPresence(owner.provider, (message) =>
    message.hasUnreportedSessions === false);
  const readOnlyTab = makeProvider(EDITOR_PRESENCE_TICKET, url);
  await readOnlyTab.authenticated;
  const readOnlyUnreportedMessage = await readOnlyUnreportedRoster;
  assert.equal(readOnlyUnreportedMessage.hasUnreportedSessions, false,
    "a connected read-only session without a Page report does not block Publish");

  const editorClosed = waitFor(editor.provider, "close", undefined, 5000);
  const readOnlyTabClosed = waitFor(readOnlyTab.provider, "close", undefined, 5000);
  await revokeGrant(activeGrantId);
  await Promise.all([editorClosed, readOnlyTabClosed]);
  await waitUntil(
    () => (server.hocuspocus.documents.get(documentName)?.getConnectionsCount() ?? 0) === 2,
    `Revoking Book access did not remove only the affected realtime session (count=${server.hocuspocus.documents.get(documentName)?.getConnectionsCount() ?? "unloaded"}, closed=${[...closedProviders].join(",")}, rooms=${[...server.hocuspocus.documents.keys()].join(",")}).`,
  );

  const pendingTabRoster = listenRoster(owner.provider, (participants) =>
    participants.some((participant) => participant.displayName === "Owner presence name" &&
      participant.pendingChanges && !participant.isSelf));
  sendPresence(ownerTab, PAGE_ID, true);
  await pendingTabRoster;
  const disconnectedRoster = listenRoster(owner.provider, (participants) =>
    participants.some((participant) => participant.connectionLost && participant.pendingChanges && !participant.isSelf));
  ownerTab.provider.destroy();
  const remainingParticipants = await disconnectedRoster;
  assert(remainingParticipants.some((participant) => participant.connectionLost && participant.pendingChanges && !participant.isSelf),
    "disconnect keeps the tab visible as an unverified pending editor until it reconnects or loses access");
  const siblingUpdateRoster = listenRoster(owner.provider, (participants) =>
    participants.some((participant) => participant.connectionLost && participant.pendingChanges && !participant.isSelf));
  sendPresence(owner, PAGE_ID, false);
  await siblingUpdateRoster;
  const reconnect = makeProvider(OWNER_PRESENCE_TICKET_2, url);
  reconnect.clientInstanceId = ownerTab.clientInstanceId;
  await reconnect.authenticated;
  const reconnectedRoster = listenRoster(owner.provider, (participants) =>
    participants.every((participant) => !participant.connectionLost));
  sendPresence(reconnect, PAGE_ID, false);
  await reconnectedRoster;
  const cleanDisconnectRoster = listenRoster(owner.provider, (participants) =>
    participants.some((participant) => participant.connectionLost && !participant.pendingChanges && !participant.isSelf));
  reconnect.provider.destroy();
  await cleanDisconnectRoster;
  await waitUntil(
    () => (server.hocuspocus.documents.get(documentName)?.getConnectionsCount() ?? 0) === 1,
    "Disconnecting a tab did not clean up its Book-presence connection.",
  );

  process.stdout.write(JSON.stringify({ result: "passed", twoTabs: true, crossPage: true,
    privatePageHidden: true, revokedProfileHidden: true, revokedBookClosed: true,
    rapidSaveWon: true, siblingCannotClearPending: true, reconnectReconciles: true,
    cleanDisconnectRemainsSaved: true, disconnectDuringAuthorizationFailsClosed: true }) + "\n");
} finally {
  for (const provider of providers) provider.destroy();
  for (const socket of sockets) socket.destroy();
  for (const document of documents) document.destroy();
  await server.destroy();
  await pool.end();
}
