import { createHash } from "node:crypto";
import * as Y from "yjs";

const uuid = /^[0-9a-f]{8}-(?:[0-9a-f]{4}-){3}[0-9a-f]{12}$/i;

export async function handleCanvasText(pool, connection, payload) {
  const { sessionHash, bookId, pageId, generation } = connection.context;
  if (Buffer.byteLength(payload) > 1_500_000) return;
  let request;
  try {
    request = JSON.parse(payload);
  } catch {
    return;
  }
  if (request?.type !== "canvas-text" || !uuid.test(request.elementId) ||
      !uuid.test(request.requestId)) return;
  const { elementId, requestId } = request;
  const response = { type: "canvas-text", elementId, requestId };
  const args = [sessionHash, bookId, pageId, generation, elementId];
  const document = new Y.Doc();
  let client;
  try {
    client = await pool.connect();
    await client.query("BEGIN");
    const { rows: [row] } = await client.query(
      "SELECT * FROM app_internal.open_canvas_text($1,$2,$3,$4,$5)", args,
    );
    if (!row) throw new Error("Unavailable");
    const text = document.getText(row.epoch);
    if (row.state_bytes) Y.applyUpdate(document, row.state_bytes);
    else {
      document.clientID = createHash("sha256").update(row.epoch).digest().readUInt32BE(0) || 1;
      text.insert(0, row.materialized);
    }
    let state = Buffer.from(Y.encodeStateAsUpdate(document));
    let revision = row.revision;
    if (request.update !== undefined) {
      if (request.epoch !== row.epoch || typeof request.update !== "string")
        throw new Error("Unavailable");
      const delta = Buffer.from(request.update, "base64");
      if (!delta.length || delta.length > 1024 * 1024) throw new Error("Invalid update");
      Y.applyUpdate(document, delta);
      if (document.share.size !== 1 || document.store.pendingStructs ||
          document.store.pendingDs || text.toDelta().some(
            (part) => typeof part.insert !== "string" || part.attributes,
          )) throw new Error("Invalid text");
      const next = Buffer.from(Y.encodeStateAsUpdate(document));
      if (!state.equals(next)) {
        const result = await client.query(
          "SELECT app_internal.save_canvas_text($1,$2,$3,$4,$5,$6,$7,$8,$9) AS revision",
          [...args, row.epoch, row.revision, next, text.toString()],
        );
        revision = result.rows[0].revision;
        state = next;
      }
    }
    await client.query("COMMIT");
    connection.sendStateless(JSON.stringify({
      ...response, epoch: row.epoch, revision, state: state.toString("base64"),
    }));
  } catch (error) {
    await client?.query("ROLLBACK").catch(() => {});
    connection.sendStateless(JSON.stringify({
      ...response,
      error: ["55P03", "40P01", "40001"].includes(error.code) ? "busy" : "unavailable",
    }));
  } finally {
    document.destroy();
    client?.release();
  }
}
