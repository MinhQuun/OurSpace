"use client";

import { useEffect, useState, useSyncExternalStore } from "react";
import { OsIcon } from "./icons";
import {
  DEFAULT_DYNAMIC_THEME,
  DYNAMIC_THEME_STORAGE_KEY,
  THEME_PRESETS,
  generateDynamicPaletteCss,
  parseDynamicThemeConfig,
  type DynamicThemeConfig,
  type ThemePresetId,
} from "./theme-engine";
import {
  DYNAMIC_THEME_EVENT,
  fetchCoupleAccentHex,
  updateAndBroadcastDynamicTheme,
} from "./theme-runtime";
import styles from "./theme-studio.module.css";

const DEFAULT_SNAPSHOT = JSON.stringify(DEFAULT_DYNAMIC_THEME);

function subscribeThemeStore(callback: () => void): () => void {
  if (typeof window === "undefined") return () => {};
  const onStorage = (event: StorageEvent) => {
    if (!event.key || event.key === DYNAMIC_THEME_STORAGE_KEY) callback();
  };
  window.addEventListener("storage", onStorage);
  window.addEventListener(DYNAMIC_THEME_EVENT, callback);
  return () => {
    window.removeEventListener("storage", onStorage);
    window.removeEventListener(DYNAMIC_THEME_EVENT, callback);
  };
}

function getThemeSnapshot(): string {
  if (typeof window === "undefined") return DEFAULT_SNAPSHOT;
  try {
    return window.localStorage.getItem(DYNAMIC_THEME_STORAGE_KEY) ?? DEFAULT_SNAPSHOT;
  } catch {
    return DEFAULT_SNAPSHOT;
  }
}

function getThemeServerSnapshot(): string {
  return DEFAULT_SNAPSHOT;
}

export function useDynamicThemeConfig(): DynamicThemeConfig {
  const raw = useSyncExternalStore(
    subscribeThemeStore,
    getThemeSnapshot,
    getThemeServerSnapshot,
  );
  return parseDynamicThemeConfig(raw);
}

export function ThemeStudio({ compact = false }: { compact?: boolean }) {
  const config = useDynamicThemeConfig();
  const [status, setStatus] = useState("");
  const [loadingCouple, setLoadingCouple] = useState(false);

  const computed = generateDynamicPaletteCss(
    config.customHex,
    config.tintSurface,
  );

  function selectPreset(presetId: ThemePresetId) {
    setStatus("");
    updateAndBroadcastDynamicTheme({
      ...config,
      source: "preset",
      presetId,
    });
  }

  function selectCustomColor(hex: string) {
    setStatus("");
    updateAndBroadcastDynamicTheme({
      ...config,
      source: "custom",
      customHex: hex,
    });
  }

  function toggleSurfaceTint(checked: boolean) {
    const next: DynamicThemeConfig = { ...config, tintSurface: checked };
    if (next.source === "couple") {
      void fetchCoupleAccentHex().then((accent) =>
        updateAndBroadcastDynamicTheme(next, accent),
      );
      return;
    }
    updateAndBroadcastDynamicTheme(next);
  }

  async function applyCoupleAccent() {
    setLoadingCouple(true);
    setStatus("");
    try {
      const accent = await fetchCoupleAccentHex();
      if (!accent) {
        setStatus(
          "Chưa tìm thấy màu nhấn chung (cần đăng nhập và bật màu nhấn trong Hồ sơ chung).",
        );
        return;
      }
      updateAndBroadcastDynamicTheme(
        {
          ...config,
          source: "couple",
          customHex: accent,
        },
        accent,
      );
      setStatus(`Đã đồng bộ màu nhấn chung ${accent.toUpperCase()}.`);
    } finally {
      setLoadingCouple(false);
    }
  }

  function resetDefault() {
    setStatus("Đã khôi phục bảng màu Aqua mặc định.");
    updateAndBroadcastDynamicTheme(DEFAULT_DYNAMIC_THEME);
  }

  return (
    <div className={styles.studio}>
      <div className={styles.presetGrid} role="group" aria-label="Bảng màu có sẵn">
        {THEME_PRESETS.map((preset) => {
          const active =
            config.source === "preset" && config.presetId === preset.id;
          return (
            <button
              key={preset.id}
              type="button"
              className={[
                styles.presetBtn,
                active ? styles.presetBtnActive : "",
              ]
                .filter(Boolean)
                .join(" ")}
              aria-pressed={active}
              title={preset.description}
              onClick={() => selectPreset(preset.id)}
            >
              <span className={styles.swatch} aria-hidden="true">
                <span
                  className={styles.swatchLight}
                  style={{ background: preset.lightSwatch }}
                />
                <span
                  className={styles.swatchDark}
                  style={{ background: preset.darkSwatch }}
                />
              </span>
              <span className={styles.presetMeta}>
                <span className={styles.presetLabel}>{preset.label}</span>
              </span>
              {active && (
                <OsIcon name="check" size={16} className={styles.presetCheck} />
              )}
            </button>
          );
        })}
      </div>

      <div className={styles.customRow}>
        <label className={styles.colorPickerLabel}>
          <input
            type="color"
            className={styles.colorInput}
            aria-label="Chọn màu chủ đạo tùy chỉnh"
            value={config.customHex}
            onChange={(event) => selectCustomColor(event.target.value)}
          />
          <span>Màu tùy chỉnh</span>
        </label>
        <span className={styles.hexBadge}>{config.customHex.toUpperCase()}</span>
        <span className={styles.contrastBadge}>
          Tương phản tốt · AA ({computed.lightContrast.toFixed(1)}:1 /{" "}
          {computed.darkContrast.toFixed(1)}:1)
        </span>
      </div>

      <label className={styles.tintLabel}>
        <input
          type="checkbox"
          checked={config.tintSurface}
          onChange={(event) => toggleSurfaceTint(event.target.checked)}
        />
        <span>Nhuộm nhẹ nền giấy theo tông màu đã chọn</span>
      </label>

      <div className={styles.actions}>
        <button
          type="button"
          className={styles.actionBtn}
          disabled={loadingCouple}
          onClick={() => void applyCoupleAccent()}
        >
          <OsIcon name="heart" size={16} />
          <span>
            {loadingCouple
              ? "Đang lấy màu..."
              : "Dùng màu nhấn từ Hồ sơ chung"}
          </span>
        </button>
        <button
          type="button"
          className={styles.actionBtn}
          onClick={resetDefault}
        >
          <OsIcon name="reset" size={16} />
          <span>Khôi phục mặc định</span>
        </button>
      </div>

      {status && (
        <p className={styles.statusMsg} role="status">
          {status}
        </p>
      )}

      {!compact && (
        <div className={styles.preview} aria-label="Xem trước bảng màu">
          <div className={styles.previewRow}>
            <span className={styles.previewPrimary}>Nút chính</span>
            <span className={styles.previewSoft}>Nhãn nhấn</span>
            <span className={styles.previewGold}>Điểm kỷ niệm</span>
          </div>
          <div className={styles.previewBar} aria-hidden="true">
            <div className={styles.previewBarFill} />
          </div>
        </div>
      )}

      <p className={styles.note}>
        Bảng màu tùy chỉnh được lưu trên thiết bị này (Cách 1), tự cân bằng độ
        tương phản riêng cho cả giao diện Sáng và Tối.
      </p>
    </div>
  );
}

export function ThemePopoverButton({
  pill = false,
  showLabel = false,
}: {
  pill?: boolean;
  showLabel?: boolean;
}) {
  const [open, setOpen] = useState(false);

  useEffect(() => {
    if (!open) return;
    const onKeyDown = (event: KeyboardEvent) => {
      if (event.key === "Escape") setOpen(false);
    };
    window.addEventListener("keydown", onKeyDown);
    return () => window.removeEventListener("keydown", onKeyDown);
  }, [open]);

  return (
    <>
      <button
        type="button"
        className={[styles.triggerBtn, pill ? styles.triggerBtnPill : ""]
          .filter(Boolean)
          .join(" ")}
        aria-label="Tùy chỉnh bảng màu"
        title="Tùy chỉnh bảng màu"
        aria-expanded={open}
        onClick={() => setOpen(true)}
      >
        <span className={styles.triggerDot} aria-hidden="true" />
        <OsIcon name="palette" size={17} />
        {showLabel && <span>Màu sắc</span>}
      </button>

      {open && (
        <div
          className={styles.modalRoot}
          role="dialog"
          aria-modal="true"
          aria-label="Bảng màu giao diện"
        >
          <div
            className={styles.backdrop}
            aria-hidden="true"
            onClick={() => setOpen(false)}
          />
          <div className={styles.modalCard}>
            <div className={styles.modalHeader}>
              <h2 className={styles.modalTitle}>Bảng màu giao diện</h2>
              <button
                type="button"
                className={styles.closeBtn}
                aria-label="Đóng bảng màu"
                onClick={() => setOpen(false)}
              >
                <OsIcon name="close" size={18} />
              </button>
            </div>
            <ThemeStudio compact />
          </div>
        </div>
      )}
    </>
  );
}
