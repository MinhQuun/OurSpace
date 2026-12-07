import type { CSSProperties } from "react";

export const PHOTOBOOK_FONT_FAMILIES = ["Arial", "Georgia", "Trebuchet MS", "Courier New"] as const;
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
  if (!value || typeof value !== "object" || Array.isArray(value)) return DEFAULT_PHOTOBOOK_TYPOGRAPHY;
  const raw = value as Record<string, unknown>;
  return {
    fontFamily: PHOTOBOOK_FONT_FAMILIES.includes(raw.fontFamily as PhotobookFontFamily)
      ? raw.fontFamily as PhotobookFontFamily : DEFAULT_PHOTOBOOK_TYPOGRAPHY.fontFamily,
    fontSize: typeof raw.fontSize === "number" && Number.isInteger(raw.fontSize) && raw.fontSize >= 8 && raw.fontSize <= 96
      ? raw.fontSize : DEFAULT_PHOTOBOOK_TYPOGRAPHY.fontSize,
    color: typeof raw.color === "string" && /^#[0-9A-Fa-f]{6}$/.test(raw.color)
      ? raw.color.toUpperCase() : DEFAULT_PHOTOBOOK_TYPOGRAPHY.color,
    textAlign: ["left", "center", "right", "justify"].includes(String(raw.textAlign))
      ? raw.textAlign as PhotobookTextAlign : DEFAULT_PHOTOBOOK_TYPOGRAPHY.textAlign,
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
