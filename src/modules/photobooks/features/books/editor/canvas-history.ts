import type { PhotobookImageStyle } from "../image-style/image-style";

export type CanvasLayout = {
  x: number;
  y: number;
  width: number;
  height: number;
};
export type CanvasImageCrop = { zoom: number; x: number; y: number };

export type CanvasSnapshot = {
  layout: CanvasLayout;
  rotation: number;
  layerOrder: number;
  hidden: boolean;
  locked: boolean;
  crop?: CanvasImageCrop;
  imageStyle?: PhotobookImageStyle;
};

export type CanvasHistoryKind =
  | "layout"
  | "transform"
  | "state"
  | "crop"
  | "delete"
  | "image-style"
  | "copy";

export type CanvasHistoryEntry = {
  elementId: string;
  kind: CanvasHistoryKind;
  before: CanvasSnapshot;
  after: CanvasSnapshot;
  elementPayload?: unknown;
  deleteCommandId?: string;
  copyCommandId?: string;
  copyHistoryVersion?: number;
};

export function matchesCanvasHistoryTarget(
  current: CanvasSnapshot,
  entry: CanvasHistoryEntry,
  direction: "undo" | "redo",
) {
  const expected = direction === "undo" ? entry.after : entry.before;
  if (entry.kind === "layout") {
    return (
      current.layout.x === expected.layout.x &&
      current.layout.y === expected.layout.y &&
      current.layout.width === expected.layout.width &&
      current.layout.height === expected.layout.height
    );
  }
  if (entry.kind === "transform") {
    return (
      current.rotation === expected.rotation &&
      current.layerOrder === expected.layerOrder
    );
  }
  if (entry.kind === "crop") {
    return (
      current.crop?.zoom === expected.crop?.zoom &&
      current.crop?.x === expected.crop?.x &&
      current.crop?.y === expected.crop?.y
    );
  }
  if (entry.kind === "image-style") {
    return (
      !!current.imageStyle &&
      !!expected.imageStyle &&
      current.imageStyle.opacity === expected.imageStyle.opacity &&
      current.imageStyle.borderColor === expected.imageStyle.borderColor &&
      current.imageStyle.borderWidth === expected.imageStyle.borderWidth
    );
  }
  if (entry.kind === "delete" || entry.kind === "copy") return false;
  return (
    current.hidden === expected.hidden && current.locked === expected.locked
  );
}
