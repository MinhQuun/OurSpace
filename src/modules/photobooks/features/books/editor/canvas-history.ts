export type CanvasLayout = { x: number; y: number; width: number; height: number };
export type CanvasImageCrop = { zoom: number; x: number; y: number };

export type CanvasSnapshot = {
  layout: CanvasLayout;
  rotation: number;
  layerOrder: number;
  hidden: boolean;
  locked: boolean;
  crop?: CanvasImageCrop;
};

export type CanvasHistoryKind = "layout" | "transform" | "state" | "crop" | "delete";

export type CanvasHistoryEntry = {
  elementId: string;
  kind: CanvasHistoryKind;
  before: CanvasSnapshot;
  after: CanvasSnapshot;
  elementPayload?: unknown;
  deleteCommandId?: string;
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
  if (entry.kind === "crop") {
    return current.crop?.zoom === expected.crop?.zoom && current.crop?.x === expected.crop?.x &&
      current.crop?.y === expected.crop?.y;
  }
  if (entry.kind === "delete") return false;
  return current.hidden === expected.hidden && current.locked === expected.locked;
}
