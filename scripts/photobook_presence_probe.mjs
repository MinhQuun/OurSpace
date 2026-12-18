import assert from "node:assert/strict";
import { createHash } from "node:crypto";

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
  const callsite = new Error().stack;
  let lastValue;
  return new Promise((resolve, reject) => {
    const timeout = setTimeout(() => {
      emitter.off(event, onEvent);
      reject(new Error(`Timed out waiting for ${event}. Last event: ${JSON.stringify(lastValue)}. Providers: ${JSON.stringify(providers.map((entry) => ({ status: entry.status, authenticated: entry.authenticatedState, authFailure: entry.authFailure, closed: entry.closed, closeEvents: entry.closeEvents })))}. Created at:\n${callsite}`));
    }, timeoutMs);
    const onEvent = (value) => {
      lastValue = value;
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
  sockets.push(websocketProvider);
  documents.push(document);
  const entry = { provider, clientInstanceId: crypto.randomUUID(), closed: false, status: "initializing", authenticatedState: false, authFailure: null, closeEvents: [] };
  provider.on("status", ({ status }) => { entry.status = status; });
  provider.on("authenticated", () => { entry.authenticatedState = true; });
  provider.on("authenticationFailed", (event) => { entry.authFailure = event?.reason ?? "unknown"; });
  provider.on("close", (event) => {
    entry.closed = true;
    const close = event?.event ?? event;
    entry.closeEvents.push({ source: "provider", code: close?.code ?? null, reason: String(close?.reason ?? "") });
  });
  websocketProvider.on("close", (event) => entry.closeEvents.push({
    source: "websocket",
    code: event?.code ?? null,
    reason: String(event?.reason ?? ""),
  }));
  providers.push(entry);
  provider.attach();
  const authenticated = waitFor(provider, "authenticated");
  entry.authenticated = authenticated;
  websocketProvider.connect();
  return entry;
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
    "SELECT version FROM account_platform.resources WHERE id=$1",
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
    "SELECT version FROM account_platform.resources WHERE id=$1",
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
  let editor = makeProvider(EDITOR_PRESENCE_TICKET, url);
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
  const validatedSelection = await pool.query(
    "SELECT element_type,element_position FROM app_internal.read_photobook_presence_selection($1,$2,$3,$4)",
    [await getOwnerSessionHash(), BOOK_ID, PAGE_ID, selectedElementId],
  );
  assert.equal(validatedSelection.rows[0]?.element_type, "text", "the selected element is authorized and visible");
  assert.equal(validatedSelection.rows[0]?.element_position, 1, "the selected element position is derived from the Page");
  const privatePageElementId = crypto.randomUUID();
  await pool.query(
    "UPDATE photobooks.pages SET content=jsonb_build_object('elements',jsonb_build_array(jsonb_build_object('id',$2::uuid,'type','text','role','canvas','text','private presence selection'))) WHERE id=$1",
    [PAGE2_ID, privatePageElementId],
  );

  const ownerRoster = listenRoster(owner.provider, (participants) => participants.length === 3 &&
    participants.filter((participant) => participant.displayName === "Owner presence name").length === 2);
  const editorRoster = listenRoster(editor.provider, (participants) => participants.length === 3 &&
    participants.filter((participant) => participant.displayName === "Owner presence name").length === 2);
  sendPresence(owner, PAGE_ID, false);
  sendPresence(ownerTab, PAGE_ID, false, selectedElementId);
  sendPresence(editor, PAGE_ID, false);
  const [ownerParticipants, editorParticipants] = await Promise.all([ownerRoster, editorRoster]).catch((error) => {
    throw new Error(`${error instanceof Error ? error.message : "presence roster failed"} Connections: ${JSON.stringify({
      owner: { closed: owner.closed, status: owner.status, authenticated: owner.authenticatedState, authFailure: owner.authFailure, closeEvents: owner.closeEvents },
      ownerTab: { closed: ownerTab.closed, status: ownerTab.status, authenticated: ownerTab.authenticatedState, authFailure: ownerTab.authFailure, closeEvents: ownerTab.closeEvents },
      editor: { closed: editor.closed, status: editor.status, authenticated: editor.authenticatedState, authFailure: editor.authFailure, closeEvents: editor.closeEvents },
    })}`);
  });

  const ownerSessions = editorParticipants.filter((participant) => participant.displayName === "Owner presence name");
  assert.equal(ownerSessions.length, 2, "same-account tabs are represented as separate sessions");
  assert.deepEqual(ownerSessions.map((participant) => participant.sessionNumber).sort(), [1, 2]);
  assert(ownerParticipants.some((participant) =>
    participant.displayName === "Owner presence name" &&
    participant.selectedElementType === "text" &&
    participant.selectedElementPosition === 1),
  `another same-account tab exposes the validated selected text element position: ${JSON.stringify({
    participants: ownerParticipants,
    ownerTab: { closed: ownerTab.closed, status: ownerTab.status, authenticated: ownerTab.authenticatedState, authFailure: ownerTab.authFailure, closeEvents: ownerTab.closeEvents },
  })}`);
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

  await replaceGrantRole("viewer");
  const readOnlyEditor = makeProvider(EDITOR_PRESENCE_TICKET, url);
  await readOnlyEditor.authenticated;
  const readOnlyRoster = listenRoster(owner.provider, (participants) =>
    participants.some((participant) =>
      participant.displayName === "Editor presence name" && !participant.pendingChanges));
  sendPresence(readOnlyEditor, PAGE_ID, true);
  const readOnlyParticipants = await readOnlyRoster;
  assert(readOnlyParticipants.some((participant) =>
    participant.displayName === "Editor presence name" && !participant.pendingChanges),
  "a read-only Book collaborator cannot block Publish with an unsaved-change signal");
  const readOnlySelection = listenRoster(owner.provider, (participants) =>
    participants.some((participant) =>
      participant.displayName === "Editor presence name" &&
      participant.selectedElementType === null));
  sendPresence(readOnlyEditor, PAGE_ID, false, selectedElementId);
  await readOnlySelection;

  await replaceGrantRole("editor");
  editor = makeProvider(EDITOR_PRESENCE_TICKET, url);
  await editor.authenticated;
  const restoredAccessRefresh = listenRoster(owner.provider, (participants) =>
    participants.some((participant) => participant.displayName === "Editor presence name"));
  sendPresence(editor, PAGE_ID, false);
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

  const pageTwoSelectionRoster = listenRoster(ownerTab.provider, (participants) =>
    participants.some((participant) => participant.pageOrder === 2 && participant.pageTitle === "Page 2" &&
      participant.selectedElementType === "text" && participant.selectedElementPosition === 1));
  sendPresence(editor, PAGE2_ID, false, privatePageElementId);
  await pageTwoSelectionRoster;

  const accessListener = await pool.connect();
  try {
    await accessListener.query("LISTEN photobook_presence_access_changed");
    const accessChanged = waitFor(accessListener, "notification", (notification) =>
      notification.channel === "photobook_presence_access_changed" && notification.payload === "refresh");
    const pageVersion = await pool.query("SELECT version FROM photobooks.pages WHERE id=$1", [PAGE2_ID]);
    await pool.query(
      "SELECT app_internal.set_photobook_page_access_mode($1,$2,$3,$4,$5,'private',true)",
      [await getOwnerSessionHash(), crypto.randomUUID(), BOOK_ID, PAGE2_ID, pageVersion.rows[0].version],
    );
    const editorTicketHash = createHash("sha256").update(EDITOR_PRESENCE_TICKET).digest("hex");
    const editorSession = await pool.query(
      "SELECT session_hash FROM app_internal.resolve_photobook_presence_ticket($1,$2)",
      [editorTicketHash, BOOK_ID],
    );
    const editorProjection = await pool.query(
      "SELECT page_order,page_title FROM app_internal.read_photobook_presence_projection($1,$2,$3,$4)",
      [editorSession.rows[0]?.session_hash, await getOwnerSessionHash(), BOOK_ID, PAGE2_ID],
    );
    assert.equal(editorProjection.rows[0]?.page_order, null, "an Editor cannot read a newly private Page");
    assert.equal(editorProjection.rows[0]?.page_title, null, "a private Page title is hidden from an Editor");
    await accessChanged;
  } finally {
    accessListener.release();
  }
  const privatePageRoster = listenRoster(editor.provider, (participants) =>
    participants.some((participant) => participant.displayName === "Editor presence name" &&
      participant.pageOrder === null && participant.pageTitle === null && participant.selectedElementType === null));
  const ownerPrivatePageRoster = listenRoster(owner.provider, (participants) =>
    participants.some((participant) => participant.displayName === "Editor presence name" &&
      participant.pageOrder === 2 && participant.pageTitle === "Page 2" &&
      participant.selectedElementType === null && participant.selectedElementPosition === null));
  sendPresence(owner, PAGE_ID, false);
  const privateParticipants = await privatePageRoster;
  const ownerPrivateParticipants = await ownerPrivatePageRoster;
  assert(privateParticipants.some((participant) => participant.displayName === "Editor presence name" &&
    participant.pageOrder === null && participant.pageTitle === null),
  `private Page metadata is hidden from the Book roster: ${JSON.stringify(privateParticipants)}`);
  assert(!JSON.stringify(privateParticipants).includes("Page 2"), JSON.stringify(privateParticipants));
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
  const editorSelectionBeforeDowngrade = listenRoster(owner.provider, (participants) =>
    participants.some((participant) => !participant.isSelf &&
      participant.selectedElementType === "text" && participant.selectedElementPosition === 1));
  sendPresence(editor, PAGE_ID, false, selectedElementId);
  await editorSelectionBeforeDowngrade;
  const downgradedSelectionRoster = listenRoster(owner.provider, (participants) =>
    participants.some((participant) => !participant.isSelf && participant.pageOrder === 1 &&
      participant.selectedElementType === null && participant.selectedElementPosition === null));
  await replaceGrantRole("viewer");
  await finalReadOnlyAccessRefresh;
  sendPresence(owner, PAGE_ID, false);
  await downgradedSelectionRoster;
  const readOnlyTab = makeProvider(EDITOR_PRESENCE_TICKET, url);
  await readOnlyTab.authenticated;
  const readOnlyUnreportedRoster = listenPresence(owner.provider, (message) =>
    message.hasUnreportedSessions === false);
  sendPresence(owner, PAGE_ID, true);
  const readOnlyUnreportedMessage = await readOnlyUnreportedRoster;
  assert.equal(readOnlyUnreportedMessage.hasUnreportedSessions, false,
    "a connected read-only session without a Page report does not block Publish");

  const readOnlyPageReport = listenPresence(owner.provider, (message) =>
    message.hasUnreportedSessions === false);
  sendPresence(readOnlyTab, PAGE_ID, false);
  await readOnlyPageReport;
  const revocationEditorUnreported = listenPresence(owner.provider, (message) =>
    message.hasUnreportedSessions === true);
  await replaceGrantRole("editor");
  const revocationEditor = makeProvider(EDITOR_PRESENCE_TICKET, url);
  await revocationEditor.authenticated;
  await revocationEditorUnreported;
  const selectionBeforeRevocation = listenRoster(owner.provider, (participants) =>
    participants.some((participant) => !participant.isSelf && participant.pageOrder === 1 &&
      participant.selectedElementType === "text" && participant.selectedElementPosition === 1));
  sendPresence(revocationEditor, PAGE_ID, false, selectedElementId);
  await selectionBeforeRevocation;

  const ownerSessionForProjectionFailure = await getOwnerSessionHash();
  const queryBeforeProjectionFailure = pool.query.bind(pool);
  let projectionFailureInjected = false;
  pool.query = (query, ...args) => {
    const values = Array.isArray(args[0]) ? args[0] : [];
    if (
      !projectionFailureInjected &&
      String(query).includes("read_photobook_presence_projection") &&
      values[0] === ownerSessionForProjectionFailure &&
      values.length === 3
    ) {
      projectionFailureInjected = true;
      return Promise.reject(new Error("Synthetic Photobook presence projection failure."));
    }
    return queryBeforeProjectionFailure(query, ...args);
  };
  const failedProjectionFallback = (provider) =>
    listenPresence(provider, (message) =>
      message.participants?.length === 0 && message.hasUnreportedSessions === true)
      .then((message) => message)
      .catch(() => null);
  const failedProjectionRoster = Promise.race([
    failedProjectionFallback(owner.provider),
    failedProjectionFallback(ownerTab.provider),
  ]);
  let failedProjectionFallbackMessage;
  try {
    sendPresence(revocationEditor, PAGE_ID, true, selectedElementId);
    failedProjectionFallbackMessage = await failedProjectionRoster;
  } finally {
    pool.query = queryBeforeProjectionFailure;
  }
  assert(projectionFailureInjected, "the test injected a viewer projection failure");
  assert(failedProjectionFallbackMessage, "an authorized owner tab received the cleared fail-closed roster");
  const recoveredProjectionRoster = listenPresence(owner.provider, (message) =>
    message.hasUnreportedSessions === false &&
    message.participants.some((participant) =>
      participant.displayName === "Editor presence name" &&
      participant.selectedElementType === "text" &&
      participant.selectedElementPosition === 1));
  sendPresence(revocationEditor, PAGE_ID, false, selectedElementId);
  await recoveredProjectionRoster;

  const revokedSelectionRoster = listenRoster(owner.provider, (participants) =>
    participants.every((participant) => participant.displayName !== "Editor presence name" ||
      (participant.selectedElementType === null && participant.selectedElementPosition === null)));
  await revokeGrant(activeGrantId);
  const revokedParticipants = await revokedSelectionRoster;
  assert(revokedParticipants.every((participant) => participant.displayName !== "Editor presence name" ||
    (participant.selectedElementType === null && participant.selectedElementPosition === null)),
  "revoking the Book grant removes or clears the Editor's selected element from authorized presence");
  await waitUntil(
    () => (server.hocuspocus.documents.get(documentName)?.getConnectionsCount() ?? 0) === 2,
    `Revoking Book access did not remove only the affected realtime session (count=${server.hocuspocus.documents.get(documentName)?.getConnectionsCount() ?? "unloaded"}, closed=${[...closedProviders].join(",")}, rooms=${[...server.hocuspocus.documents.keys()].join(",")}).`,
  );

  const pendingTabRoster = listenRoster(owner.provider, (participants) =>
    participants.some((participant) => participant.displayName === "Owner presence name" &&
      participant.pendingChanges && !participant.isSelf));
  sendPresence(ownerTab, PAGE_ID, true, selectedElementId);
  await pendingTabRoster;
  const disconnectedRoster = listenRoster(owner.provider, (participants) =>
    participants.some((participant) => participant.connectionLost && participant.pendingChanges &&
      participant.selectedElementType === null && participant.selectedElementPosition === null && !participant.isSelf));
  ownerTab.provider.destroy();
  const remainingParticipants = await disconnectedRoster;
  assert(remainingParticipants.some((participant) => participant.connectionLost && participant.pendingChanges &&
    participant.selectedElementType === null && participant.selectedElementPosition === null && !participant.isSelf),
    "disconnect clears selection but keeps the tab visible as an unverified pending editor");
  const ownerSavedRoster = listenRoster(owner.provider, (participants) =>
    participants.some((participant) => participant.isSelf && !participant.pendingChanges));
  sendPresence(owner, PAGE_ID, false);
  await ownerSavedRoster;
  const ownerPendingRoster = listenRoster(owner.provider, (participants) =>
    participants.some((participant) => participant.isSelf && participant.pendingChanges));
  sendPresence(owner, PAGE_ID, true);
  await ownerPendingRoster;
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

  const reconnectClientInstanceId = crypto.randomUUID();
  const reconnectOld = makeProvider(OWNER_PRESENCE_TICKET_2, url);
  reconnectOld.clientInstanceId = reconnectClientInstanceId;
  await reconnectOld.authenticated;
  const oldPendingRoster = listenRoster(owner.provider, (participants) =>
    participants.some((participant) => !participant.isSelf && participant.pendingChanges && !participant.connectionLost));
  sendPresence(reconnectOld, PAGE_ID, true);
  await oldPendingRoster;

  const reconnectNew = makeProvider(OWNER_PRESENCE_TICKET_2, url);
  reconnectNew.clientInstanceId = reconnectClientInstanceId;
  await reconnectNew.authenticated;
  const oldAndNewRoster = listenRoster(owner.provider, (participants) =>
    participants.some((participant) => !participant.isSelf && participant.pendingChanges && !participant.connectionLost) &&
    participants.some((participant) => !participant.isSelf && !participant.pendingChanges && !participant.connectionLost));
  sendPresence(reconnectNew, PAGE_ID, false);
  await oldAndNewRoster;

  const replacedSessionRoster = listenRoster(owner.provider, (participants) =>
    participants.filter((participant) => !participant.isSelf).length === 2 &&
    participants.every((participant) => !participant.pendingChanges));
  reconnectOld.provider.destroy();
  await replacedSessionRoster;
  reconnectNew.provider.destroy();
  await waitUntil(
    () => (server.hocuspocus.documents.get(documentName)?.getConnectionsCount() ?? 0) === 1,
    "A reloaded tab left a stale disconnected presence session.",
  );

  process.stdout.write(JSON.stringify({ result: "passed", twoTabs: true, crossPage: true,
    privatePageHidden: true, revokedProfileHidden: true, revokedBookClosed: true,
    disconnectSelectionClears: true, revokeSelectionClears: true,
    rapidSaveWon: true, siblingCannotClearPending: true, reconnectReconciles: true,
    cleanDisconnectRemainsSaved: true, disconnectDuringAuthorizationFailsClosed: true }) + "\n");
} finally {
  for (const entry of providers) entry.provider.destroy();
  for (const socket of sockets) socket.destroy();
  for (const document of documents) document.destroy();
  await server.destroy();
  await pool.end();
}
