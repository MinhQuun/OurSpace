export type CanvasLayout = { x: number; y: number; width: number; height: number };

export type CanvasSnapshot = {
  layout: CanvasLayout;
  rotation: number;
  layerOrder: number;
  hidden: boolean;
  locked: boolean;
};

export type CanvasHistoryKind = "layout" | "transform" | "state";

export type CanvasHistoryEntry = {
  elementId: string;
  kind: CanvasHistoryKind;
  before: CanvasSnapshot;
  after: CanvasSnapshot;
};

export function matchesCanvasHistoryTarget(
  current: CanvasSnapshot,
  entry: CanvasHistoryEntry,
  direction: "undo" | "redo",
) {
  const expected = direction === "undo" ? entry.after : entry.before;
  if (entry.kind === "layout") {
    return current.layout.x === expected.layout.x &&
      current.layout.y === expected.layout.y &&
      current.layout.width === expected.layout.width &&
      current.layout.height === expected.layout.height;
  }
  if (entry.kind === "transform") {
    return current.rotation === expected.rotation && current.layerOrder === expected.layerOrder;
  }
  return current.hidden === expected.hidden && current.locked === expected.locked;
}
