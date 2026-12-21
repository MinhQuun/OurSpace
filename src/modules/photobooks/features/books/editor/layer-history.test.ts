import { describe, expect, it } from "vitest";

import {
  captureCreatedLayer,
  matchesLayerHistory,
  shouldRestore,
  type LayerEntry,
} from "./layer-history";

const layer = { id: "a", type: "text", text: "Hello" };
const peer = { id: "b", type: "sticker", emoji: "✨" };

describe("Canvas layer history", () => {
  it("never adopts a collaborator's later revision as the created layer", () => {
    const entry: LayerEntry = {
      kind: "create",
      elementId: layer.id,
      createdVersion: 5,
    };
    captureCreatedLayer(entry, [layer], 6);
    expect(entry.payload).toBeUndefined();
    expect(matchesLayerHistory(entry, "undo", [layer], 6)).toBe(false);
    expect(matchesLayerHistory(entry, "undo", [peer], 5)).toBe(false);
  });

  it("preserves unrelated edits and refuses a changed, moved or deleted layer", () => {
    const entry: LayerEntry = {
      kind: "create",
      elementId: layer.id,
      createdVersion: 5,
    };
    expect(matchesLayerHistory(entry, "undo", [layer], 5)).toBe(true);
    expect(matchesLayerHistory(entry, "undo", [layer, peer], 6)).toBe(true);
    expect(
      matchesLayerHistory(entry, "undo", [{ ...layer, text: "Peer" }], 7),
    ).toBe(false);
    expect(matchesLayerHistory(entry, "undo", [peer, layer], 8)).toBe(false);
    expect(matchesLayerHistory(entry, "undo", [peer], 9)).toBe(false);
  });

  it("requires a deletion receipt and an absent target before restoring", () => {
    for (const kind of ["create", "delete"] as const) {
      const entry: LayerEntry = { kind, elementId: layer.id };
      const direction = kind === "create" ? "redo" : "undo";
      expect(shouldRestore(entry, direction)).toBe(true);
      expect(matchesLayerHistory(entry, direction, [peer], 5)).toBe(false);
      entry.deleteCommandId = "receipt";
      expect(matchesLayerHistory(entry, direction, [peer], 5)).toBe(true);
      expect(matchesLayerHistory(entry, direction, [layer], 5)).toBe(false);
    }
  });

  it("deletes again only if the restored layer still matches the original", () => {
    const entry: LayerEntry = {
      kind: "delete",
      elementId: layer.id,
      index: 1,
      payload: layer,
    };
    expect(shouldRestore(entry, "delete")).toBe(false);
    expect(matchesLayerHistory(entry, "redo", [peer, layer], 6)).toBe(true);
    expect(
      matchesLayerHistory(entry, "redo", [peer, { ...layer, locked: true }], 7),
    ).toBe(false);
  });
});
