import assert from "node:assert/strict";
import { createHash, randomBytes } from "node:crypto";

import { HocuspocusProvider, HocuspocusProviderWebsocket } from "@hocuspocus/provider";
import { Pool } from "pg";
import WebSocket from "ws";
import * as Y from "yjs";

import { createCollaborationServer } from "./photobook_collaboration_poc.mjs";

const { DATABASE_URL, BOOK_ID, PAGE_ID, OWNER_TOKEN, EDITOR_TOKEN, COLLABORATION_TEXT_ELEMENT_ID } = process.env;
if (!DATABASE_URL || !BOOK_ID || !PAGE_ID || !OWNER_TOKEN || !EDITOR_TOKEN || !COLLABORATION_TEXT_ELEMENT_ID) {
  throw new Error("The disposable two-account collaboration fixture is incomplete.");
}

const pool = new Pool({ connectionString: DATABASE_URL, max: 8 });
const documentName = `photobook:${BOOK_ID}:page:${PAGE_ID}`;
const docs = [];
const providers = [];
const websockets = [];

function makeProvider(token, name = documentName) {
  const document = new Y.Doc();
  const websocketProvider = new HocuspocusProviderWebsocket({
    url: "ws://127.0.0.1:1",
    WebSocketPolyfill: WebSocket,
    autoConnect: false,
    maxAttempts: 2,
    delay: 1000,
  });
  const provider = new HocuspocusProvider({
    name,
    document,
    websocketProvider,
    token,
  });
  provider.attach();
  docs.push(document);
  providers.push(provider);
  websockets.push(websocketProvider);
  return { document, provider, websocketProvider };
}

function waitFor(emitter, event, predicate = () => true, timeoutMs = 5_000) {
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

function listenForDurableUpdates(provider) {
  let resolve;
  let count = 0;
  const received = [];
  const wait = (target) => {
    if (received.length >= target) return Promise.resolve(received.slice());
    return new Promise((res, rej) => {
      const timeout = setTimeout(() => rej(new Error("Timed out waiting for durable database acknowledgments.")), 5_000);
      resolve = (ack) => {
        received.push(ack);
        if (received.length >= target) {
          clearTimeout(timeout);
          res(received.slice());
        }
      };
    });
  };
  provider.on("stateless", ({ payload }) => {
    let message;
    try {
      message = JSON.parse(payload);
    } catch {
      return;
    }
    if (message.type === "durable-update") {
      count++;
      resolve?.(message);
    }
  });
  return { wait, get count() { return count; }, received };
}

async function connect(client, url) {
  client.websocketProvider.configuration.url = url;
  const diagnostics = [];
  for (const event of ["status", "close", "authenticationFailed"]) {
    client.provider.on(event, (details) => diagnostics.push({ event, details }));
    client.websocketProvider.on(event, (details) => diagnostics.push({ websocket: event, details }));
  }
  client.websocketProvider.on("error", (error) => diagnostics.push({ websocket: "error", message: error.message }));
  const synced = waitFor(client.provider, "synced", (state) => state.state === true);
  const authenticated = waitFor(client.provider, "authenticated");
  client.websocketProvider.connect();
  try {
    await Promise.all([synced, authenticated]);
  } catch (error) {
    throw new Error(`${error.message} ${JSON.stringify(diagnostics)}`);
  }
}

async function waitUntil(predicate, message, timeoutMs = 5_000) {
  const started = Date.now();
  while (!predicate()) {
    if (Date.now() - started > timeoutMs) throw new Error(message);
    await new Promise((resolve) => setTimeout(resolve, 10));
  }
}

async function issueTicket(sessionToken, bookId, pageId) {
  const ticket = randomBytes(32).toString("base64url");
  await pool.query(
    "SELECT app_internal.issue_photobook_collaboration_ticket($1,$2,$3,$4)",
    [
      createHash("sha256").update(sessionToken).digest("hex"),
      bookId,
      pageId,
      createHash("sha256").update(ticket).digest("hex"),
    ],
  );
  return ticket;
}

let server = createCollaborationServer({ pool, port: 0 });
try {
  await server.listen();
  const url = server.webSocketURL;
  const ownerTicket = await issueTicket(OWNER_TOKEN, BOOK_ID, PAGE_ID);
  const editorTicket = await issueTicket(EDITOR_TOKEN, BOOK_ID, PAGE_ID);
  const owner = makeProvider(ownerTicket);
  const editor = makeProvider(editorTicket);
  const ownerAcks = listenForDurableUpdates(owner.provider);
  const editorAcks = listenForDurableUpdates(editor.provider);
  await Promise.all([connect(owner, url), connect(editor, url)]);
  const otherBookTicket = await issueTicket(OWNER_TOKEN, process.env.VIEWER_BOOK_ID, process.env.VIEWER_PAGE_ID);
  const otherBook = makeProvider(otherBookTicket, `photobook:${process.env.VIEWER_BOOK_ID}:page:${process.env.VIEWER_PAGE_ID}`);
  await connect(otherBook, url);
  let otherBookNotifications = 0;
  otherBook.provider.on("stateless", ({ payload }) => { if (JSON.parse(payload).type === "page-changed") otherBookNotifications++; });
  const ownerPageChanged = waitFor(owner.provider, "stateless", ({ payload }) => JSON.parse(payload).type === "page-changed");
  const editorPageChanged = waitFor(editor.provider, "stateless", ({ payload }) => JSON.parse(payload).type === "page-changed");
  const rollbackClient = await pool.connect();
  let rolledBackEvent = false;
  const watchRollback = ({ payload }) => { if (JSON.parse(payload).type === "page-changed") rolledBackEvent = true; };
  owner.provider.on("stateless", watchRollback);
  try {
    await rollbackClient.query("BEGIN");
    await rollbackClient.query("UPDATE photobooks.pages SET version=version+1,page_order=page_order+100 WHERE id=$1 AND book_id=$2", [PAGE_ID, BOOK_ID]);
    await rollbackClient.query("ROLLBACK");
  } finally {
    rollbackClient.release();
  }
  await new Promise((resolve) => setTimeout(resolve, 200));
  owner.provider.off("stateless", watchRollback);
  assert.equal(rolledBackEvent, false);
  await pool.query("UPDATE photobooks.pages SET version=version+1 WHERE id=$1 AND book_id=$2", [PAGE_ID, BOOK_ID]);
  await Promise.all([ownerPageChanged, editorPageChanged]);
  const listener = await pool.query("SELECT pid FROM pg_stat_activity WHERE application_name=$1 AND datname=current_database()", ["ourspace_photobook_page_listener"]);
  assert.equal(listener.rows.length, 1);
  const resynced = waitFor(owner.provider, "stateless", ({ payload }) => JSON.parse(payload).type === "page-changed", 8_000);
  await pool.query("SELECT pg_terminate_backend($1)", [listener.rows[0].pid]);
  await pool.query("UPDATE photobooks.pages SET version=version+1 WHERE id=$1 AND book_id=$2", [PAGE_ID, BOOK_ID]);
  await resynced;
  const replacementListener = await pool.query("SELECT pid FROM pg_stat_activity WHERE application_name=$1 AND datname=current_database()", ["ourspace_photobook_page_listener"]);
  assert.equal(replacementListener.rows.length, 1);
  assert.notEqual(replacementListener.rows[0].pid, listener.rows[0].pid);
  const afterReconnect = waitFor(editor.provider, "stateless", ({ payload }) => JSON.parse(payload).type === "page-changed", 8_000);
  await pool.query("UPDATE photobooks.pages SET version=version+1 WHERE id=$1 AND book_id=$2", [PAGE_ID, BOOK_ID]);
  await afterReconnect;
  await new Promise((resolve) => setTimeout(resolve, 200));
  otherBookNotifications = 0;
  const pageListChanged = waitFor(owner.provider, "stateless", ({ payload }) => JSON.parse(payload).type === "page-changed");
  await pool.query("UPDATE photobooks.pages SET page_order=page_order+100 WHERE id=$1 AND book_id=$2", [PAGE_ID, BOOK_ID]);
  await pageListChanged;
  await new Promise((resolve) => setTimeout(resolve, 200));
  assert.equal(otherBookNotifications, 0);
  const deniedSessions = [
    { token: OWNER_TOKEN, name: documentName },
    {
      token: ownerTicket,
      name: `photobook:${process.env.VIEWER_BOOK_ID}:page:${process.env.VIEWER_PAGE_ID}`,
    },
    {
      token: editorTicket,
      name: `photobook:${process.env.COMMENTER_BOOK_ID}:page:${process.env.COMMENTER_PAGE_ID}`,
    },
    { token: process.env.UNAUTHORIZED_TOKEN, name: documentName },
  ];
  for (const { token, name } of deniedSessions) {
    const denied = makeProvider(token, name);
    const rejected = waitFor(denied.provider, "close");
    denied.websocketProvider.connect().catch(() => {});
    await rejected;
    assert.equal(denied.document.getMap("objects").size, 0);
    assert.equal(denied.document.getText("page-title").length, 0);
  }

  const box = (await pool.query(
    "SELECT e->>'id' AS id,e->>'text' AS text FROM photobooks.pages p, jsonb_array_elements(p.content->'elements') e WHERE p.id=$1 AND e->>'role'='canvas'", [PAGE_ID],
  )).rows[0];
  async function exchange(peer, fields = {}) {
    const requestId = crypto.randomUUID();
    const reply = waitFor(peer.provider, "stateless", ({ payload }) => JSON.parse(payload).requestId === requestId);
    peer.provider.sendStateless(JSON.stringify({
      type: "canvas-text", elementId: box.id, requestId, ...fields,
    }));
    return JSON.parse((await reply).payload);
  }
  const [first, second] = await Promise.all([exchange(owner), exchange(editor)]);
  assert.ok(first.state && first.epoch);
  assert.equal(first.epoch, second.epoch);
  function replica(snapshot) {
    const doc = new Y.Doc();
    const value = doc.getText(snapshot.epoch);
    Y.applyUpdate(doc, Buffer.from(snapshot.state, "base64"));
    const undo = new Y.UndoManager(value);
    docs.push(doc);
    return { doc, value, undo };
  }
  const a = replica(first);
  const b = replica(second);
  const change = (target, edit) => {
    const vector = Y.encodeStateVector(target.doc);
    edit();
    return { epoch: first.epoch, update: Buffer.from(Y.encodeStateAsUpdate(target.doc, vector)).toString("base64") };
  };
  const start = change(a, () => a.value.insert(0, "A🌙"));
  const end = change(b, () => b.value.insert(b.value.length, "B"));
  const responses = await Promise.all([exchange(owner, start), exchange(editor, end)]);
  assert.deepEqual(responses.map(r => Number(r.revision)).sort(), [1, 2]);
  const duplicate = await exchange(owner, start);
  assert.equal(Number(duplicate.revision), 2);
  for (const peer of [a, b]) {
    Y.applyUpdate(peer.doc, Buffer.from(duplicate.state, "base64"), "remote");
    assert.equal(peer.value.toString(), "A🌙" + box.text + "B");
  }
  const undone = await exchange(owner, change(a, () => a.undo.undo()));
  assert.equal(replica(undone).value.toString(), box.text + "B");
  Y.applyUpdate(b.doc, Buffer.from(undone.state, "base64"), "remote");
  const restored = await exchange(editor, change(b, () => b.undo.undo()));
  assert.equal(replica(restored).value.toString(), box.text);
  assert.equal((await exchange(owner, { ...start, epoch: crypto.randomUUID() })).error, "unavailable");
  assert.equal((await exchange(editor, { elementId: COLLABORATION_TEXT_ELEMENT_ID })).state, undefined);
  const ownerText = owner.document.getText("page-title");
  const editorText = editor.document.getText("page-title");
  const ownerBody = owner.document.getText("page-text");
  const editorBody = editor.document.getText("page-text");
  const ownerObjects = owner.document.getMap("objects");
  const editorObjects = editor.document.getMap("objects");
  const ownerPages = owner.document.getArray("book-pages");
  const editorPages = editor.document.getArray("book-pages");
  const started = performance.now();
  owner.document.transact(() => {
    ownerText.insert(0, "Owner");
    ownerBody.insert(0, "Owner body ");
    ownerObjects.set("owner-object", { type: "sticker", emoji: "🌙" });
    ownerPages.insert(0, [{ id: "owner-page", order: 1 }]);
  }, "owner-local");
  editor.document.transact(() => {
    editorText.insert(0, "Editor");
    editorBody.insert(0, "Editor body ");
    editorObjects.set("editor-object", { type: "text", value: "kept" });
    editorPages.insert(0, [{ id: "editor-page", order: 1 }]);
  }, "editor-local");
  const [ownerSaved, editorSaved] = await Promise.all([ownerAcks.wait(1), editorAcks.wait(1)]);
  await waitUntil(
    () => ownerText.toString() === editorText.toString()
      && ownerBody.toString() === editorBody.toString()
      && ownerObjects.has("editor-object") && editorObjects.has("owner-object")
      && ownerPages.length === 2 && editorPages.length === 2,
    "The two clients did not converge on the concurrent Yjs changes.",
  );
  const propagationMs = performance.now() - started;
  assert.equal(ownerText.toString(), editorText.toString());
  assert.equal(ownerBody.toString(), editorBody.toString());
  assert.deepEqual([...ownerObjects.keys()].sort(), ["editor-object", "owner-object"]);
  assert.deepEqual([...editorObjects.keys()].sort(), ["editor-object", "owner-object"]);
  assert.deepEqual(editorPages.toJSON().sort((a, b) => a.id.localeCompare(b.id)), ownerPages.toJSON().sort((a, b) => a.id.localeCompare(b.id)));
  assert.ok(ownerSaved[0].revision && editorSaved[0].revision);
  assert.equal(owner.provider.hasUnsyncedChanges, false);
  assert.equal(editor.provider.hasUnsyncedChanges, false);

  const storedBeforeRestart = await pool.query(
    "SELECT count(*)::int AS count FROM photobooks.photobook_collaboration_updates WHERE book_id=$1 AND page_id=$2",
    [BOOK_ID, PAGE_ID],
  );
  assert.equal(storedBeforeRestart.rows[0].count, 2);
  const expectedText = ownerText.toString();
  const expectedBody = ownerBody.toString();

  for (const provider of providers.splice(0)) provider.destroy();
  for (const websocket of websockets.splice(0)) websocket.destroy();
  for (const document of docs.splice(0)) document.destroy();
  await server.destroy();
  const remainingListeners = await pool.query("SELECT count(*)::int AS count FROM pg_stat_activity WHERE application_name=$1 AND datname=current_database()", ["ourspace_photobook_page_listener"]);
  assert.equal(remainingListeners.rows[0].count, 0);

  server = createCollaborationServer({ pool, port: 0 });
  await server.listen();
  const reconnected = makeProvider(editorTicket);
  await connect(reconnected, server.webSocketURL);
  assert.equal(reconnected.document.getText("page-title").toString(), expectedText);
  assert.equal(reconnected.document.getText("page-text").toString(), expectedBody);
  assert.deepEqual([...reconnected.document.getMap("objects").keys()].sort(), ["editor-object", "owner-object"]);
  assert.deepEqual(reconnected.document.getArray("book-pages").toJSON().sort((a, b) => a.id.localeCompare(b.id)), [
    { id: "editor-page", order: 1 },
    { id: "owner-page", order: 1 },
  ]);

  const resumed = await exchange(reconnected);
  assert.equal(Number(resumed.revision), 4);
  assert.equal(replica(resumed).value.toString(), box.text);

  const pageContent = (await pool.query(
    "SELECT content FROM photobooks.pages WHERE id=$1", [PAGE_ID],
  )).rows[0].content;
  const canvasElement = pageContent.elements.find((element) => element.id === box.id);
  assert.ok(canvasElement);
  async function setCanvasElement(nextElement) {
    const current = (await pool.query(
      "SELECT content FROM photobooks.pages WHERE id=$1", [PAGE_ID],
    )).rows[0].content;
    let replaced = false;
    const elements = current.elements.flatMap((element) => {
      if (element.id !== box.id) return [element];
      replaced = true;
      return nextElement ? [nextElement] : [];
    });
    if (nextElement && !replaced) elements.push(nextElement);
    await pool.query(
      "UPDATE photobooks.pages SET content=$2::jsonb WHERE id=$1",
      [PAGE_ID, JSON.stringify({ ...current, elements })],
    );
  }

  await setCanvasElement({ ...canvasElement, locked: true });
  assert.equal((await exchange(reconnected)).error, "unavailable");
  await setCanvasElement(canvasElement);
  const unlocked = await exchange(reconnected);
  assert.ok(unlocked.state);
  assert.notEqual(unlocked.epoch, resumed.epoch);
  assert.equal(replica(unlocked).value.toString(), box.text);

  const oversized = replica(unlocked);
  const oversizedUpdate = change(oversized, () => oversized.value.insert(0, "x".repeat(10_001)));
  assert.equal((await exchange(reconnected, oversizedUpdate)).error, "unavailable");
  assert.equal((await exchange(reconnected)).state &&
    (await pool.query(
      "SELECT e->>'text' AS text FROM photobooks.pages p, jsonb_array_elements(p.content->'elements') e WHERE p.id=$1 AND e->>'id'=$2",
      [PAGE_ID, box.id],
    )).rows[0].text, box.text);

  await setCanvasElement(null);
  assert.equal((await exchange(reconnected)).error, "unavailable");
  await setCanvasElement(canvasElement);
  const restoredCanvas = await exchange(reconnected);
  assert.ok(restoredCanvas.state);
  assert.equal(replica(restoredCanvas).value.toString(), box.text);

  const actorHash = createHash("sha256").update(EDITOR_TOKEN).digest("hex");
  await pool.query(
    "UPDATE account_platform.resource_grants SET revoked_at=clock_timestamp() WHERE resource_id=$1 AND grantee_id=app_internal.session_actor($2) AND role='editor' AND revoked_at IS NULL",
    [BOOK_ID, actorHash],
  );
  const beforeDeniedUpdate = Number((await pool.query(
    "SELECT count(*)::int AS count FROM photobooks.photobook_collaboration_updates WHERE book_id=$1 AND page_id=$2",
    [BOOK_ID, PAGE_ID],
  )).rows[0].count);
  const revoked = waitFor(reconnected.provider, "close", undefined, 5_000);
  let revokedNotification = false;
  reconnected.provider.on("stateless", ({ payload }) => {
    if (JSON.parse(payload).type === "page-changed") revokedNotification = true;
  });
  await pool.query("UPDATE photobooks.pages SET version=version+1 WHERE id=$1 AND book_id=$2", [PAGE_ID, BOOK_ID]);
  await revoked;
  assert.equal(revokedNotification, false);
  reconnected.document.getText("page-title").insert(0, "revoked-write");
  assert.equal(reconnected.provider.hasUnsyncedChanges, true);
  await new Promise((resolve) => setTimeout(resolve, 150));
  const afterDeniedUpdate = Number((await pool.query(
    "SELECT count(*)::int AS count FROM photobooks.photobook_collaboration_updates WHERE book_id=$1 AND page_id=$2",
    [BOOK_ID, PAGE_ID],
  )).rows[0].count);
  assert.equal(afterDeniedUpdate, beforeDeniedUpdate);
  const canonical = await pool.query(
    "SELECT p.title,p.content FROM photobooks.pages p WHERE p.id=$1 AND p.book_id=$2",
    [PAGE_ID, BOOK_ID],
  );
  assert.equal(canonical.rows[0].title, expectedText);
  const elements = canonical.rows[0].content.elements;
  assert.equal(elements.find((element) => element.type === "sticker")?.emoji, "🌙");
  assert.equal(elements.find((element) => element.id === COLLABORATION_TEXT_ELEMENT_ID)?.text, expectedBody);
  assert.equal(Number((await pool.query(
    "SELECT version FROM photobooks.pages WHERE id=$1",
    [PAGE_ID],
  )).rows[0].version), 8 + 4);

  const priorGeneration = makeProvider(ownerTicket);
  await connect(priorGeneration, server.webSocketURL);
  const generationClosed = waitFor(priorGeneration.provider, "close", undefined, 5_000);
  await pool.query(
    "UPDATE photobooks.pages SET collaboration_generation=collaboration_generation+1,version=version+1 WHERE id=$1",
    [PAGE_ID],
  );
  await generationClosed;
  priorGeneration.document.getText("page-title").insert(0, "stale-generation-write");
  await new Promise(resolve => setTimeout(resolve, 150));
  assert.equal(Number((await pool.query(
    "SELECT count(*)::int AS count FROM photobooks.photobook_collaboration_updates WHERE page_id=$1", [PAGE_ID],
  )).rows[0].count), 0);
  assert.equal(Number((await pool.query(
    "SELECT jsonb_array_length(updates) AS count FROM photobooks.photobook_collaboration_archives WHERE page_id=$1 AND generation=1",
    [PAGE_ID],
  )).rows[0].count), beforeDeniedUpdate);
  assert.equal((await pool.query("SELECT title FROM photobooks.pages WHERE id=$1", [PAGE_ID])).rows[0].title, expectedText);

  process.stdout.write(JSON.stringify({
    result: "passed",
    clients: 2,
    viewerDenied: true,
    commenterDenied: true,
    unauthorizedDenied: true,
    persistedUpdates: storedBeforeRestart.rows[0].count,
    reconnectRestored: true,
    revokedWriteBlocked: true,
    staleGenerationBlocked: true,
    lockedCanvasTextDenied: true,
    deletedCanvasTextDenied: true,
    oversizedCanvasTextDenied: true,
    propagationMs: Number(propagationMs.toFixed(2)),
  }) + "\n");
} finally {
  for (const provider of providers) provider.destroy();
  for (const websocket of websockets) websocket.destroy();
  for (const document of docs) document.destroy();
  await server.destroy();
  await pool.end();
}
