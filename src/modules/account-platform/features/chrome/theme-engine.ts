export type ThemePresetId =
  | "aqua"
  | "rosewood"
  | "sage"
  | "ocean"
  | "amber"
  | "plum"
  | "terracotta"
  | "ink";

export type DynamicThemeSource = "preset" | "custom" | "couple";

export type DynamicThemeConfig = {
  source: DynamicThemeSource;
  presetId: ThemePresetId;
  customHex: string;
  tintSurface: boolean;
};

export type ThemePresetMeta = {
  id: ThemePresetId;
  label: string;
  description: string;
  lightSwatch: string;
  darkSwatch: string;
  companion: string;
};

export const DYNAMIC_THEME_STORAGE_KEY = "ourspace:dynamic-theme:v1";

export const THEME_PRESETS: readonly ThemePresetMeta[] = [
  {
    id: "aqua",
    label: "Aqua",
    description: "Tươi mát, trong trẻo sắc xanh ngọc",
    lightSwatch: "#0e7480",
    darkSwatch: "#52d1dc",
    companion: "#a07439",
  },
  {
    id: "rosewood",
    label: "Gỗ hồng",
    description: "Ấm áp, cổ điển như bìa sách vải",
    lightSwatch: "#892e40",
    darkSwatch: "#f2a2b0",
    companion: "#a6743c",
  },
  {
    id: "sage",
    label: "Rêu rừng",
    description: "Tươi dịu, bình yên và gần gũi",
    lightSwatch: "#2f6b55",
    darkSwatch: "#8fd4b8",
    companion: "#9a7a3f",
  },
  {
    id: "ocean",
    label: "Biển đêm",
    description: "Trong trẻo, sâu lắng và thanh lịch",
    lightSwatch: "#245b7c",
    darkSwatch: "#8dc4e6",
    companion: "#b08448",
  },
  {
    id: "amber",
    label: "Hổ phách",
    description: "Ánh nắng chiều ấm vàng dịu mắt",
    lightSwatch: "#8d4914",
    darkSwatch: "#f0b87c",
    companion: "#966038",
  },
  {
    id: "plum",
    label: "Mận chín",
    description: "Trầm lắng, lãng mạn chiều muộn",
    lightSwatch: "#6b356b",
    darkSwatch: "#dfa6e0",
    companion: "#aa7a4c",
  },
  {
    id: "terracotta",
    label: "Đất nung",
    description: "Mộc mạc, nghệ thuật gốm thủ công",
    lightSwatch: "#963d29",
    darkSwatch: "#f2a996",
    companion: "#9d763c",
  },
  {
    id: "ink",
    label: "Mực cổ",
    description: "Tối giản, biên tập báo chí tinh gọn",
    lightSwatch: "#334155",
    darkSwatch: "#b6c4d9",
    companion: "#8a7356",
  },
] as const;

export const DEFAULT_DYNAMIC_THEME: DynamicThemeConfig = {
  source: "preset",
  presetId: "aqua",
  customHex: "#0e7480",
  tintSurface: false,
};

const HEX_REGEX = /^#[0-9a-fA-F]{6}$/;
const PRESET_IDS = new Set<string>(THEME_PRESETS.map((p) => p.id));

export function isValidHex(value: unknown): value is string {
  return typeof value === "string" && HEX_REGEX.test(value.trim());
}

export function normalizeHex(value: unknown, fallback = "#0e7480"): string {
  if (!isValidHex(value)) return fallback;
  return value.trim().toLowerCase();
}

export function parseDynamicThemeConfig(raw: string | null): DynamicThemeConfig {
  if (!raw) return DEFAULT_DYNAMIC_THEME;
  try {
    const parsed = JSON.parse(raw) as Record<string, unknown>;
    if (!parsed || typeof parsed !== "object" || Array.isArray(parsed)) {
      return DEFAULT_DYNAMIC_THEME;
    }
    const source: DynamicThemeSource =
      parsed.source === "custom" || parsed.source === "couple"
        ? parsed.source
        : "preset";
    const presetId: ThemePresetId =
      typeof parsed.presetId === "string" && PRESET_IDS.has(parsed.presetId)
        ? (parsed.presetId as ThemePresetId)
        : DEFAULT_DYNAMIC_THEME.presetId;
    const customHex = normalizeHex(
      parsed.customHex,
      DEFAULT_DYNAMIC_THEME.customHex,
    );
    const tintSurface = Boolean(parsed.tintSurface);
    return { source, presetId, customHex, tintSurface };
  } catch {
    return DEFAULT_DYNAMIC_THEME;
  }
}

type Rgb = { r: number; g: number; b: number };
type Hsl = { h: number; s: number; l: number };

export function hexToRgb(hex: string): Rgb {
  const clean = normalizeHex(hex).slice(1);
  return {
    r: Number.parseInt(clean.slice(0, 2), 16),
    g: Number.parseInt(clean.slice(2, 4), 16),
    b: Number.parseInt(clean.slice(4, 6), 16),
  };
}

function clamp(value: number, min: number, max: number): number {
  return Math.min(max, Math.max(min, value));
}

export function rgbToHex({ r, g, b }: Rgb): string {
  const toByte = (v: number) =>
    clamp(Math.round(v), 0, 255).toString(16).padStart(2, "0");
  return `#${toByte(r)}${toByte(g)}${toByte(b)}`;
}

export function rgbToHsl({ r, g, b }: Rgb): Hsl {
  const rn = r / 255;
  const gn = g / 255;
  const bn = b / 255;
  const max = Math.max(rn, gn, bn);
  const min = Math.min(rn, gn, bn);
  const delta = max - min;
  const l = (max + min) / 2;
  if (delta === 0) return { h: 0, s: 0, l };
  const s = l > 0.5 ? delta / (2 - max - min) : delta / (max + min);
  let h = 0;
  if (max === rn) {
    h = (gn - bn) / delta + (gn < bn ? 6 : 0);
  } else if (max === gn) {
    h = (bn - rn) / delta + 2;
  } else {
    h = (rn - gn) / delta + 4;
  }
  return { h: h * 60, s, l };
}

export function hslToRgb({ h, s, l }: Hsl): Rgb {
  const hue = ((h % 360) + 360) % 360;
  const sat = clamp(s, 0, 1);
  const lit = clamp(l, 0, 1);
  if (sat === 0) {
    const v = lit * 255;
    return { r: v, g: v, b: v };
  }
  const q = lit < 0.5 ? lit * (1 + sat) : lit + sat - lit * sat;
  const p = 2 * lit - q;
  const hk = hue / 360;
  const channel = (t: number) => {
    let tc = t;
    if (tc < 0) tc += 1;
    if (tc > 1) tc -= 1;
    if (tc < 1 / 6) return p + (q - p) * 6 * tc;
    if (tc < 1 / 2) return q;
    if (tc < 2 / 3) return p + (q - p) * (2 / 3 - tc) * 6;
    return p;
  };
  return {
    r: channel(hk + 1 / 3) * 255,
    g: channel(hk) * 255,
    b: channel(hk - 1 / 3) * 255,
  };
}

function srgbToLinear(byte: number): number {
  const c = byte / 255;
  return c <= 0.03928 ? c / 12.92 : ((c + 0.055) / 1.055) ** 2.4;
}

export function relativeLuminance(hex: string): number {
  const { r, g, b } = hexToRgb(hex);
  return (
    0.2126 * srgbToLinear(r) +
    0.7152 * srgbToLinear(g) +
    0.0722 * srgbToLinear(b)
  );
}

export function contrastRatio(hexA: string, hexB: string): number {
  const lumA = relativeLuminance(hexA);
  const lumB = relativeLuminance(hexB);
  const lighter = Math.max(lumA, lumB);
  const darker = Math.min(lumA, lumB);
  return (lighter + 0.05) / (darker + 0.05);
}

function pickBestInk(bgHex: string, lightInk: string, darkInk: string): string {
  return contrastRatio(bgHex, lightInk) >= contrastRatio(bgHex, darkInk)
    ? lightInk
    : darkInk;
}

function toRgba(hex: string, alpha: number): string {
  const { r, g, b } = hexToRgb(hex);
  return `rgba(${r}, ${g}, ${b}, ${alpha})`;
}

export type DynamicPaletteResult = {
  css: string;
  sourceHex: string;
  lightAccent: string;
  lightAccentInk: string;
  lightContrast: number;
  lightInkContrast: number;
  darkAccent: string;
  darkAccentInk: string;
  darkContrast: number;
  darkInkContrast: number;
};

const LIGHT_SURFACE_BG = "#fbfefe";
const DARK_SURFACE_BG = "#152124";
const LIGHT_INK = "#fffdf8";
const DARK_INK = "#1a1414";

export function generateDynamicPaletteCss(
  rawHex: string,
  tintSurface: boolean,
): DynamicPaletteResult {
  const sourceHex = normalizeHex(rawHex);
  const baseHsl = rgbToHsl(hexToRgb(sourceHex));
  const hue = baseHsl.h;

  // Light mode: cap saturation slightly for editorial calm, darken until WCAG >= 4.6 on card surface.
  const lightSat = clamp(baseHsl.s, 0.14, 0.72);
  let lightL = clamp(baseHsl.l, 0.18, 0.5);
  let lightAccent = rgbToHex(hslToRgb({ h: hue, s: lightSat, l: lightL }));
  for (let step = 0; step < 30; step++) {
    if (contrastRatio(lightAccent, LIGHT_SURFACE_BG) >= 4.6) break;
    lightL = Math.max(0.12, lightL - 0.025);
    lightAccent = rgbToHex(hslToRgb({ h: hue, s: lightSat, l: lightL }));
  }
  const lightAccentHover = rgbToHex(
    hslToRgb({ h: hue, s: lightSat, l: Math.max(0.08, lightL - 0.07) }),
  );
  const lightAccentInk = pickBestInk(lightAccent, LIGHT_INK, DARK_INK);
  const lightTint = rgbToHex(
    hslToRgb({ h: hue, s: clamp(baseHsl.s * 0.45, 0.08, 0.34), l: 0.92 }),
  );
  const lightFocus = rgbToHex(
    hslToRgb({ h: hue, s: clamp(baseHsl.s, 0.2, 0.75), l: Math.min(0.48, lightL + 0.06) }),
  );
  const lightGold = rgbToHex(hslToRgb({ h: (hue + 38) % 360, s: 0.46, l: 0.38 }));

  // Dark mode: soften saturation so it never glows like neon, lighten until WCAG >= 4.6 on espresso surface.
  const darkSat = clamp(baseHsl.s * 0.85, 0.16, 0.66);
  let darkL = clamp(baseHsl.l, 0.62, 0.82);
  let darkAccent = rgbToHex(hslToRgb({ h: hue, s: darkSat, l: darkL }));
  for (let step = 0; step < 30; step++) {
    if (contrastRatio(darkAccent, DARK_SURFACE_BG) >= 4.6) break;
    darkL = Math.min(0.9, darkL + 0.025);
    darkAccent = rgbToHex(hslToRgb({ h: hue, s: darkSat, l: darkL }));
  }
  const darkAccentHover = rgbToHex(
    hslToRgb({ h: hue, s: darkSat, l: Math.min(0.92, darkL + 0.07) }),
  );
  const darkAccentInk = pickBestInk(darkAccent, LIGHT_INK, DARK_INK);
  const darkTint = rgbToHex(
    hslToRgb({ h: hue, s: clamp(baseHsl.s * 0.42, 0.08, 0.3), l: 0.2 }),
  );
  const darkFocus = rgbToHex(
    hslToRgb({ h: hue, s: clamp(darkSat + 0.08, 0.18, 0.72), l: Math.min(0.88, darkL + 0.05) }),
  );
  const darkGold = rgbToHex(hslToRgb({ h: (hue + 38) % 360, s: 0.52, l: 0.72 }));

  const lightSurfaceLines = tintSurface
    ? [
        `  --paper: ${rgbToHex(hslToRgb({ h: hue, s: clamp(baseHsl.s * 0.22, 0.04, 0.18), l: 0.965 }))};`,
        `  --surface-subtle: ${rgbToHex(hslToRgb({ h: hue, s: clamp(baseHsl.s * 0.22, 0.04, 0.18), l: 0.935 }))};`,
        `  --line: ${rgbToHex(hslToRgb({ h: hue, s: clamp(baseHsl.s * 0.18, 0.04, 0.14), l: 0.86 }))};`,
      ]
    : [];

  const darkSurfaceLines = tintSurface
    ? [
        `  --paper: ${rgbToHex(hslToRgb({ h: hue, s: clamp(baseHsl.s * 0.22, 0.04, 0.16), l: 0.085 }))};`,
        `  --surface: ${rgbToHex(hslToRgb({ h: hue, s: clamp(baseHsl.s * 0.2, 0.04, 0.14), l: 0.12 }))};`,
        `  --surface-subtle: ${rgbToHex(hslToRgb({ h: hue, s: clamp(baseHsl.s * 0.18, 0.04, 0.14), l: 0.1 }))};`,
        `  --line: ${rgbToHex(hslToRgb({ h: hue, s: clamp(baseHsl.s * 0.16, 0.04, 0.14), l: 0.23 }))};`,
      ]
    : [];

  const css = [
    `:root[data-palette="custom"] {`,
    `  --accent: ${lightAccent};`,
    `  --accent-hover: ${lightAccentHover};`,
    `  --accent-ink: ${lightAccentInk};`,
    `  --accent-soft: ${toRgba(lightAccent, 0.1)};`,
    `  --tint: ${lightTint};`,
    `  --gold: ${lightGold};`,
    `  --gold-soft: ${toRgba(lightGold, 0.12)};`,
    `  --focus: ${lightFocus};`,
    ...lightSurfaceLines,
    `}`,
    `:root[data-palette="custom"][data-theme="dark"] {`,
    `  --accent: ${darkAccent};`,
    `  --accent-hover: ${darkAccentHover};`,
    `  --accent-ink: ${darkAccentInk};`,
    `  --accent-soft: ${toRgba(darkAccent, 0.15)};`,
    `  --tint: ${darkTint};`,
    `  --gold: ${darkGold};`,
    `  --gold-soft: ${toRgba(darkGold, 0.15)};`,
    `  --focus: ${darkFocus};`,
    ...darkSurfaceLines,
    `}`,
  ].join("\n");

  return {
    css,
    sourceHex,
    lightAccent,
    lightAccentInk,
    lightContrast: contrastRatio(lightAccent, LIGHT_SURFACE_BG),
    lightInkContrast: contrastRatio(lightAccent, lightAccentInk),
    darkAccent,
    darkAccentInk,
    darkContrast: contrastRatio(darkAccent, DARK_SURFACE_BG),
    darkInkContrast: contrastRatio(darkAccent, darkAccentInk),
  };
}
