import type { CanvasLayout } from "./editor/canvas-history";
import {
  parsePhotobookTypography,
  parsePhotobookImageCrop,
  type PhotobookTypography,
  type PhotobookImageCrop,
} from "./typography";
type Layout = CanvasLayout;
type PhotobookShape = "rectangle" | "ellipse";
export type LayoutElement = {
  id: string;
  type: "text" | "image" | "sticker" | "shape";
  text?: string;
  typography: PhotobookTypography;
  shape?: PhotobookShape;
  fillColor?: string;
  borderColor?: string;
  borderWidth?: number;
  opacity?: number;
  emoji?: string;
  mediaId?: string;
  variantId?: string | null;
  crop: PhotobookImageCrop;
  layout?: Layout;
  rotation: number;
  layerOrder: number;
  hidden: boolean;
  locked: boolean;
  fallback: Layout;
};
function isElement(value: unknown): value is Record<string, unknown> {
  return !!value && typeof value === "object" && !Array.isArray(value);
}

function isLayout(value: unknown): value is Layout {
  if (!isElement(value)) return false;
  return [value.x, value.y, value.width, value.height].every(
    (coordinate) =>
      typeof coordinate === "number" && Number.isFinite(coordinate),
  );
}

export function getPhotobookCanvasElements(
  elements: unknown[],
): LayoutElement[] {
  return elements.flatMap((value, index) => {
    if (!isElement(value) || typeof value.id !== "string") return [];
    if (
      value.type !== "text" &&
      value.type !== "image" &&
      value.type !== "sticker" &&
      value.type !== "shape"
    )
      return [];
    if (value.type === "text" && typeof value.text !== "string") return [];
    if (value.type === "sticker" && typeof value.emoji !== "string") return [];
    if (
      value.type === "shape" &&
      ((value.shape !== "rectangle" && value.shape !== "ellipse") ||
        typeof value.fillColor !== "string" ||
        !/^#[0-9a-fA-F]{6}$/.test(value.fillColor) ||
        typeof value.borderColor !== "string" ||
        !/^#[0-9a-fA-F]{6}$/.test(value.borderColor) ||
        !Number.isInteger(value.borderWidth) ||
        Number(value.borderWidth) < 0 ||
        Number(value.borderWidth) > 24 ||
        typeof value.opacity !== "number" ||
        !Number.isFinite(value.opacity) ||
        value.opacity < 0 ||
        value.opacity > 1)
    )
      return [];
    if (
      value.type === "image" &&
      (typeof value.mediaId !== "string" ||
        !(value.variantId === null || typeof value.variantId === "string"))
    )
      return [];

    const layout = isLayout(value.layout) ? value.layout : undefined;
    const fallback: Layout =
      value.type === "text"
        ? {
            x: 0.08,
            y: 0.08 + Math.min(index, 3) * 0.16,
            width: 0.84,
            height: 0.16,
          }
        : value.type === "sticker"
          ? { x: 0.82, y: 0.03, width: 0.13, height: 0.13 }
          : value.type === "shape"
            ? { x: 0.32, y: 0.34, width: 0.36, height: 0.24 }
            : {
                x: 0.1 + (index % 2) * 0.06,
                y: 0.32 + Math.min(index, 3) * 0.05,
                width: 0.78,
                height: 0.52,
              };
    return [
      {
        id: value.id,
        type: value.type,
        text: typeof value.text === "string" ? value.text : undefined,
        typography: parsePhotobookTypography(value.typography),
        shape:
          value.shape === "rectangle" || value.shape === "ellipse"
            ? value.shape
            : undefined,
        fillColor:
          typeof value.fillColor === "string" ? value.fillColor : undefined,
        borderColor:
          typeof value.borderColor === "string" ? value.borderColor : undefined,
        borderWidth:
          typeof value.borderWidth === "number" ? value.borderWidth : undefined,
        opacity: typeof value.opacity === "number" ? value.opacity : undefined,
        emoji: typeof value.emoji === "string" ? value.emoji : undefined,
        mediaId: typeof value.mediaId === "string" ? value.mediaId : undefined,
        variantId: typeof value.variantId === "string" ? value.variantId : null,
        crop: parsePhotobookImageCrop(value.crop),
        layout,
        rotation:
          typeof value.rotation === "number" &&
          Number.isFinite(value.rotation) &&
          value.rotation >= -180 &&
          value.rotation <= 180
            ? value.rotation
            : 0,
        layerOrder: index,
        hidden: value.hidden === true,
        locked: value.locked === true,
        fallback,
      },
    ];
  });
}
