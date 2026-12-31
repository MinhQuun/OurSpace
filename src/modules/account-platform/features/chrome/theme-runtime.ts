"use client";

import {
  DEFAULT_DYNAMIC_THEME,
  DYNAMIC_THEME_STORAGE_KEY,
  generateDynamicPaletteCss,
  isValidHex,
  parseDynamicThemeConfig,
  type DynamicThemeConfig,
} from "./theme-engine";

export const DYNAMIC_THEME_EVENT = "ourspace:dynamic-theme-changed";
const STYLE_TAG_ID = "ourspace-dynamic-theme";

export function loadDynamicTheme(): DynamicThemeConfig {
  if (typeof window === "undefined") return DEFAULT_DYNAMIC_THEME;
  try {
    return parseDynamicThemeConfig(
      window.localStorage.getItem(DYNAMIC_THEME_STORAGE_KEY),
    );
  } catch {
    return DEFAULT_DYNAMIC_THEME;
  }
}

export function saveDynamicTheme(config: DynamicThemeConfig): void {
  if (typeof window === "undefined") return;
  try {
    window.localStorage.setItem(
      DYNAMIC_THEME_STORAGE_KEY,
      JSON.stringify(config),
    );
  } catch {
    // Ignore storage quota or private browsing errors.
  }
}

function getOrCreateStyleTag(): HTMLStyleElement | null {
  if (typeof document === "undefined") return null;
  let tag = document.getElementById(STYLE_TAG_ID) as HTMLStyleElement | null;
  if (!tag) {
    tag = document.createElement("style");
    tag.id = STYLE_TAG_ID;
    document.head.appendChild(tag);
  }
  return tag;
}

function removeStyleTag(): void {
  if (typeof document === "undefined") return;
  const tag = document.getElementById(STYLE_TAG_ID);
  if (tag) tag.remove();
}

export function applyDynamicTheme(
  config: DynamicThemeConfig,
  coupleAccentHex?: string | null,
): void {
  if (typeof document === "undefined") return;
  const root = document.documentElement;
  root.dataset.surfaceTint = config.tintSurface ? "on" : "off";

  if (config.source === "custom" && isValidHex(config.customHex)) {
    root.dataset.palette = "custom";
    const tag = getOrCreateStyleTag();
    if (tag) {
      tag.textContent = generateDynamicPaletteCss(
        config.customHex,
        config.tintSurface,
      ).css;
    }
    return;
  }

  if (config.source === "couple" && isValidHex(coupleAccentHex)) {
    root.dataset.palette = "custom";
    const tag = getOrCreateStyleTag();
    if (tag) {
      tag.textContent = generateDynamicPaletteCss(
        coupleAccentHex,
        config.tintSurface,
      ).css;
    }
    return;
  }

  removeStyleTag();
  root.dataset.palette = config.presetId;
}

export function updateAndBroadcastDynamicTheme(
  config: DynamicThemeConfig,
  coupleAccentHex?: string | null,
): void {
  saveDynamicTheme(config);
  applyDynamicTheme(config, coupleAccentHex);
  if (typeof window !== "undefined") {
    window.dispatchEvent(new CustomEvent(DYNAMIC_THEME_EVENT));
  }
}

export async function fetchCoupleAccentHex(): Promise<string | null> {
  try {
    const response = await fetch("/api/home/dashboard", { cache: "no-store" });
    if (!response.ok) return null;
    const data = (await response.json()) as {
      dashboard?: { coupleSummary?: { accent?: string | null } | null };
    };
    const accent = data?.dashboard?.coupleSummary?.accent;
    return isValidHex(accent) ? accent : null;
  } catch {
    return null;
  }
}
