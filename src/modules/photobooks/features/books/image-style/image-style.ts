import type { CSSProperties } from "react";

export type PhotobookImageStyle = {
  opacity: number;
  borderColor: string;
  borderWidth: number;
};

export const DEFAULT_PHOTOBOOK_IMAGE_STYLE: PhotobookImageStyle = {
  opacity: 1,
  borderColor: "#000000",
  borderWidth: 0,
};

export function parsePhotobookImageStyle(value: unknown): PhotobookImageStyle {
  const raw =
    value && typeof value === "object" && !Array.isArray(value)
      ? (value as Record<string, unknown>)
      : {};
  return {
    opacity:
      typeof raw.opacity === "number" &&
      Number.isFinite(raw.opacity) &&
      raw.opacity >= 0 &&
      raw.opacity <= 1
        ? raw.opacity
        : DEFAULT_PHOTOBOOK_IMAGE_STYLE.opacity,
    borderColor:
      typeof raw.borderColor === "string" &&
      /^#[0-9a-fA-F]{6}$/.test(raw.borderColor)
        ? raw.borderColor.toUpperCase()
        : DEFAULT_PHOTOBOOK_IMAGE_STYLE.borderColor,
    borderWidth:
      typeof raw.borderWidth === "number" &&
      Number.isInteger(raw.borderWidth) &&
      raw.borderWidth >= 0 &&
      raw.borderWidth <= 24
        ? raw.borderWidth
        : DEFAULT_PHOTOBOOK_IMAGE_STYLE.borderWidth,
  };
}

// Apply to the inner image frame, never the selectable element or resize controls.
// Crop transforms belong to the image inside this frame, so the border stays fixed.
export function photobookImageFrameStyle(value: unknown): CSSProperties {
  const style = parsePhotobookImageStyle(value);
  return {
    position: "absolute",
    inset: 0,
    boxSizing: "border-box",
    overflow: "hidden",
    opacity: style.opacity,
    border: `${style.borderWidth}px solid ${style.borderColor}`,
  };
}
