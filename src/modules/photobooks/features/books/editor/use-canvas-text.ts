import type { HocuspocusProvider } from "@hocuspocus/provider";
import { useEffect, useRef, useState } from "react";
import * as Y from "yjs";

import { replaceText } from "./collaboration-editor";
import { PAGE_EDIT_ORIGIN } from "./collaboration-undo";

type Change = { requestId: string; update: string };
type Layer = {
  epoch: string;
  doc: Y.Doc;
  text: Y.Text;
  history: Y.UndoManager;
  pending: Change[];
  revision: bigint;
  failed: boolean;
  timer?: ReturnType<typeof setTimeout>;
};

function encode(bytes: Uint8Array) {
  let raw = "";
  for (let i = 0; i < bytes.length; i += 8192)
    raw += String.fromCharCode(...bytes.subarray(i, i + 8192));
  return btoa(raw);
}

function dispose(layer: Layer) {
  clearTimeout(layer.timer);
  layer.history.destroy();
  layer.doc.destroy();
}

function createSession(provider: HocuspocusProvider, render: () => void) {
  const layers = new Map<string, Layer>();
  const reads = new Map<string, string>();
  const denied = new Set<string>();
  let selected: string | null = null;
  let online = provider.synced;
  function send(elementId: string, layer: Layer) {
    const head = layer.pending[0];
    if (!online || !head || layer.failed) return;
    clearTimeout(layer.timer);
    layer.timer = setTimeout(() => {
      layer.failed = true;
      render();
    }, 10000);
    provider.sendStateless(JSON.stringify({
      type: "canvas-text", elementId, epoch: layer.epoch, ...head,
    }));
  }
  function read(elementId: string) {
    if (!online) return;
    const requestId = crypto.randomUUID();
    reads.set(elementId, requestId);
    provider.sendStateless(JSON.stringify({ type: "canvas-text", elementId, requestId }));
  }
  function open(elementId: string, epoch: string) {
    const doc = new Y.Doc();
    const text = doc.getText(epoch);
    const history = new Y.UndoManager(text, {
      captureTimeout: 600, trackedOrigins: new Set([PAGE_EDIT_ORIGIN]),
    });
    const layer: Layer = { epoch, doc, text, history, pending: [], revision: BigInt(-1), failed: false };
    layers.set(elementId, layer);
    doc.on("update", (delta, origin) => {
      if (origin !== PAGE_EDIT_ORIGIN && origin !== history) return;
      layer.pending.push({ requestId: crypto.randomUUID(), update: encode(delta) });
      if (layer.pending.length === 1) send(elementId, layer);
      render();
    });
    return layer;
  }
  function receive({ payload }: { payload: string }) {
    const message = JSON.parse(payload);
    if (message.type === "page-changed" && selected) read(selected);
    if (message.type !== "canvas-text") return;
    const { elementId, requestId, epoch, state, revision } = message;
    let layer = layers.get(elementId);
    const ack = layer && layer.pending[0]?.requestId === requestId;
    if (!ack && reads.get(elementId) !== requestId) return;
    if (!ack) reads.delete(elementId);
    if (message.error || (layer && layer.epoch !== epoch && layer.pending.length)) {
      if (layer?.pending.length) {
        clearTimeout(layer.timer);
        layer.failed = true;
      } else {
        if (layer) dispose(layer);
        layers.delete(elementId);
        denied.add(elementId);
      }
      render();
      return;
    }
    denied.delete(elementId);
    if (!layer || layer.epoch !== epoch) {
      if (layer) dispose(layer);
      layer = open(elementId, epoch);
    }
    if (BigInt(revision) > layer.revision) {
      Y.applyUpdate(layer.doc, Uint8Array.from(atob(state), c => c.charCodeAt(0)), provider);
      layer.revision = BigInt(revision);
    }
    if (ack) {
      clearTimeout(layer.timer);
      layer.failed = false;
      layer.pending.shift();
      send(elementId, layer);
    }
    render();
  }
  function disconnect() {
    online = false;
    reads.clear();
    render();
  }
  function sync({ state }: { state: boolean }) {
    online = state;
    if (state) {
      if (selected) read(selected);
      for (const [id, layer] of layers) send(id, layer);
    }
    render();
  }
  provider.on("stateless", receive);
  provider.on("close", disconnect);
  provider.on("authenticationFailed", disconnect);
  provider.on("synced", sync);
  return {
    select(id: string | null) {
      selected = id;
      if (id) read(id);
      render();
    },
    snapshot(id: string | null) {
      const layer = id && selected === id ? layers.get(id) : undefined;
      const waiting = [...layers].filter(([, item]) => item.pending.length);
      return {
        value: layer?.text.toString(),
        ready: !!layer && online && !layer.failed && !reads.has(id ?? ""),
        denied: !!id && denied.has(id),
        offline: !online,
        saving: waiting.some(([, item]) => !item.failed),
        failed: waiting.filter(([, item]) => item.failed).map(([key, item]) => ({
          key, draft: item.text.toString(),
          retry() {
            item.failed = false;
            send(key, item);
            render();
          },
          discard() {
            dispose(item);
            layers.delete(key);
            if (selected === key) read(key);
            render();
          },
        })),
        change(value: string) { if (layer) replaceText(layer.text, value); },
        history: layer?.history,
      };
    },
    destroy() {
      provider.off("stateless", receive);
      provider.off("close", disconnect);
      provider.off("authenticationFailed", disconnect);
      provider.off("synced", sync);
      layers.forEach(dispose);
    },
  };
}

export function useCanvasText(provider: HocuspocusProvider | null, id: string | null) {
  const [session, setSession] = useState<ReturnType<typeof createSession>>();
  const tick = useRef(0);
  const [, redraw] = useState(0);
  useEffect(() => {
    if (!provider) return;
    const current = createSession(provider, () => redraw(++tick.current));
    setSession(current);
    return () => current.destroy();
  }, [provider]);
  useEffect(() => { session?.select(id); }, [session, id]);
  return provider ? session?.snapshot(id) : undefined;
}
