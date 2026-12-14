import type { CSSProperties } from "react";

export const PHOTOBOOK_FONT_FAMILIES = [
  "Arial",
  "Georgia",
  "Trebuchet MS",
  "Courier New",
] as const;
export type PhotobookFontFamily = (typeof PHOTOBOOK_FONT_FAMILIES)[number];
export type PhotobookTextAlign = "left" | "center" | "right" | "justify";
export type PhotobookTypography = {
  fontFamily: PhotobookFontFamily;
  fontSize: number;
  color: string;
  textAlign: PhotobookTextAlign;
};

export const DEFAULT_PHOTOBOOK_TYPOGRAPHY: PhotobookTypography = {
  fontFamily: "Arial",
  fontSize: 18,
  color: "#2D2520",
  textAlign: "left",
};

export function parsePhotobookTypography(value: unknown): PhotobookTypography {
  if (!value || typeof value !== "object" || Array.isArray(value))
    return DEFAULT_PHOTOBOOK_TYPOGRAPHY;
  const raw = value as Record<string, unknown>;
  return {
    fontFamily: PHOTOBOOK_FONT_FAMILIES.includes(
      raw.fontFamily as PhotobookFontFamily,
    )
      ? (raw.fontFamily as PhotobookFontFamily)
      : DEFAULT_PHOTOBOOK_TYPOGRAPHY.fontFamily,
    fontSize:
      typeof raw.fontSize === "number" &&
      Number.isInteger(raw.fontSize) &&
      raw.fontSize >= 8 &&
      raw.fontSize <= 96
        ? raw.fontSize
        : DEFAULT_PHOTOBOOK_TYPOGRAPHY.fontSize,
    color:
      typeof raw.color === "string" && /^#[0-9A-Fa-f]{6}$/.test(raw.color)
        ? raw.color.toUpperCase()
        : DEFAULT_PHOTOBOOK_TYPOGRAPHY.color,
    textAlign: ["left", "center", "right", "justify"].includes(
      String(raw.textAlign),
    )
      ? (raw.textAlign as PhotobookTextAlign)
      : DEFAULT_PHOTOBOOK_TYPOGRAPHY.textAlign,
  };
}

export function photobookTypographyStyle(value: unknown): CSSProperties {
  const typography = parsePhotobookTypography(value);
  return {
    fontFamily: typography.fontFamily,
    fontSize: `${typography.fontSize}px`,
    color: typography.color,
    textAlign: typography.textAlign,
  };
}

export type PhotobookImageCrop = { zoom: number; x: number; y: number };

export const DEFAULT_PHOTOBOOK_IMAGE_CROP: PhotobookImageCrop = {
  zoom: 1,
  x: 0,
  y: 0,
};

export function parsePhotobookImageCrop(value: unknown): PhotobookImageCrop {
  if (!value || typeof value !== "object" || Array.isArray(value))
    return DEFAULT_PHOTOBOOK_IMAGE_CROP;
  const crop = value as Record<string, unknown>;
  if (
    typeof crop.zoom !== "number" ||
    !Number.isFinite(crop.zoom) ||
    crop.zoom < 1 ||
    crop.zoom > 3 ||
    typeof crop.x !== "number" ||
    !Number.isFinite(crop.x) ||
    crop.x < -1 ||
    crop.x > 1 ||
    typeof crop.y !== "number" ||
    !Number.isFinite(crop.y) ||
    crop.y < -1 ||
    crop.y > 1
  )
    return DEFAULT_PHOTOBOOK_IMAGE_CROP;
  return { zoom: crop.zoom, x: crop.x, y: crop.y };
}

export function photobookImageCropStyle(crop: PhotobookImageCrop) {
  const shiftX = Number((crop.x * (crop.zoom - 1) * 50).toFixed(4));
  const shiftY = Number((crop.y * (crop.zoom - 1) * 50).toFixed(4));
  return {
    objectFit: "cover" as const,
    transform: `translate(${shiftX}%, ${shiftY}%) scale(${crop.zoom})`,
    transformOrigin: "center",
  };
}
