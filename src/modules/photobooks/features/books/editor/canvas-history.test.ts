import { describe, expect, it } from "vitest";

import {
  matchesCanvasHistoryTarget,
  type CanvasHistoryEntry,
  type CanvasSnapshot,
} from "./canvas-history";

const before: CanvasSnapshot = {
  layout: { x: 0.1, y: 0.2, width: 0.4, height: 0.3 },
  rotation: 0,
  layerOrder: 0,
  hidden: false,
  locked: false,
};

describe("Advanced Canvas safe per-session history", () => {
  it("undoes image appearance without rejecting peer geometry and rejects peer appearance changes", () => {
    const original = {
      ...before,
      imageStyle: { opacity: 1, borderColor: "#000000", borderWidth: 0 },
    };
    const after = {
      ...original,
      imageStyle: { opacity: 0, borderColor: "#ABCDEF", borderWidth: 12 },
    };
    const entry: CanvasHistoryEntry = {
      elementId: "image-1",
      kind: "image-style",
      before: original,
      after,
    };
    const peer = {
      ...after,
      layout: { ...before.layout, width: 0.8 },
      rotation: 35,
      crop: { zoom: 1.5, x: 0.2, y: -0.1 },
    };
    expect(matchesCanvasHistoryTarget(peer, entry, "undo")).toBe(true);
    expect(matchesCanvasHistoryTarget(original, entry, "redo")).toBe(true);
    for (const imageStyle of [
      { ...after.imageStyle, opacity: 0.5 },
      { ...after.imageStyle, borderColor: "#112233" },
      { ...after.imageStyle, borderWidth: 4 },
      undefined,
    ])
      expect(
        matchesCanvasHistoryTarget({ ...peer, imageStyle }, entry, "undo"),
      ).toBe(false);
  });
  it.each([
    [
      "layout",
      { ...before, layout: { ...before.layout, x: 0.35 } },
      { ...before, layout: { ...before.layout, x: 0.7 } },
    ],
    [
      "transform",
      { ...before, rotation: 45, layerOrder: 2 },
      { ...before, rotation: 90, layerOrder: 2 },
    ],
    [
      "state",
      { ...before, hidden: true, locked: true },
      { ...before, hidden: true, locked: false },
    ],
  ] as const)(
    "matches the saved target state for %s and refuses a later edit",
    (kind, after, changed) => {
      const entry: CanvasHistoryEntry = {
        elementId: "layer-1",
        kind,
        before,
        after,
      };
      expect(matchesCanvasHistoryTarget(after, entry, "undo")).toBe(true);
      expect(matchesCanvasHistoryTarget(before, entry, "redo")).toBe(true);
      expect(matchesCanvasHistoryTarget(changed, entry, "undo")).toBe(false);
    },
  );

  it("checks only fields changed by the local command so independent target changes survive", () => {
    const entry: CanvasHistoryEntry = {
      elementId: "layer-1",
      kind: "layout",
      before,
      after: { ...before, layout: { ...before.layout, x: 0.35 } },
    };
    const current = {
      ...entry.after,
      hidden: true,
      locked: true,
      rotation: 90,
    };
    expect(matchesCanvasHistoryTarget(current, entry, "undo")).toBe(true);
    expect(
      matchesCanvasHistoryTarget(
        { ...current, layout: { ...current.layout, x: 0.7 } },
        entry,
        "undo",
      ),
    ).toBe(false);
  });
});
