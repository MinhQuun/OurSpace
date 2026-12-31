import { describe, expect, it } from "vitest";
import {
  DEFAULT_DYNAMIC_THEME,
  THEME_PRESETS,
  generateDynamicPaletteCss,
  isValidHex,
  parseDynamicThemeConfig,
} from "./theme-engine";

describe("dynamic theme engine", () => {
  it("keeps all curated presets unique and valid hex colors", () => {
    const ids = new Set(THEME_PRESETS.map((preset) => preset.id));
    expect(ids.size).toBe(THEME_PRESETS.length);
    for (const preset of THEME_PRESETS) {
      expect(isValidHex(preset.lightSwatch)).toBe(true);
      expect(isValidHex(preset.darkSwatch)).toBe(true);
      expect(isValidHex(preset.companion)).toBe(true);
    }
  });

  it("enforces WCAG AA contrast >= 4.5 for extreme custom colors in both light and dark modes", () => {
    const extremes = [
      "#ffff00",
      "#ffffff",
      "#000000",
      "#00ff00",
      "#0a1033",
      "#ff3399",
      "#892e40",
      "#facc15",
      "#00d4e6",
    ];
    for (const hex of extremes) {
      const result = generateDynamicPaletteCss(hex, true);
      expect(result.lightContrast, `${hex} light surface`).toBeGreaterThanOrEqual(4.5);
      expect(result.lightInkContrast, `${hex} light ink`).toBeGreaterThanOrEqual(4.5);
      expect(result.darkContrast, `${hex} dark surface`).toBeGreaterThanOrEqual(4.5);
      expect(result.darkInkContrast, `${hex} dark ink`).toBeGreaterThanOrEqual(4.5);
      expect(result.css).toContain(':root[data-palette="custom"]');
      expect(result.css).toContain(':root[data-palette="custom"][data-theme="dark"]');
      expect(result.css).toContain("--paper:");
    }
  });

  it("rejects malformed or unsafe config strings safely", () => {
    expect(parseDynamicThemeConfig(null)).toEqual(DEFAULT_DYNAMIC_THEME);
    expect(parseDynamicThemeConfig("{broken")).toEqual(DEFAULT_DYNAMIC_THEME);
    expect(
      parseDynamicThemeConfig(
        JSON.stringify({
          source: "custom",
          presetId: "not-a-preset",
          customHex: "javascript:alert(1)",
          tintSurface: "yes",
        }),
      ),
    ).toEqual({
      source: "custom",
      presetId: "aqua",
      customHex: "#0e7480",
      tintSurface: true,
    });
    expect(
      parseDynamicThemeConfig(
        JSON.stringify({
          source: "preset",
          presetId: "ocean",
          customHex: "#245b7c",
          tintSurface: false,
        }),
      ),
    ).toEqual({
      source: "preset",
      presetId: "ocean",
      customHex: "#245b7c",
      tintSurface: false,
    });
  });
});
