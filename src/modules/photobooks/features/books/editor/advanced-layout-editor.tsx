"use client";

import Image from "next/image";
import { useRef, useState } from "react";
import styles from "./advanced-layout-editor.module.css";

type Layout = { x: number; y: number; width: number; height: number };
type LayoutElement = {
  id: string;
  type: "text" | "image" | "sticker";
  text?: string;
  emoji?: string;
  mediaId?: string;
  variantId?: string | null;
  layout?: Layout;
  rotation: number;
  layerOrder: number;
  hidden: boolean;
  locked: boolean;
  fallback: Layout;
};
const STICKERS = [
  { emoji: "❤️", label: "Trái tim" },
  { emoji: "✨", label: "Lấp lánh" },
  { emoji: "🌸", label: "Hoa" },
  { emoji: "🌙", label: "Trăng" },
  { emoji: "☀️", label: "Mặt trời" },
  { emoji: "🎈", label: "Bóng bay" },
  { emoji: "🌿", label: "Nhành lá" },
  { emoji: "⭐", label: "Ngôi sao" },
] as const;

type StickerCommand = {
  commandId: string;
  expectedVersion: number;
  elementId: string;
  emoji: string;
  confirmed: true;
};
type Command = {
  commandId: string;
  expectedVersion: number;
  layout: Layout;
  confirmed: true;
};
type TransformCommand = {
  commandId: string;
  expectedVersion: number;
  elementId: string;
  rotation: number;
  layerAction: "none" | "front" | "back" | "forward" | "backward";
  confirmed: true;
};
type ElementStateCommand = {
  commandId: string;
  expectedVersion: number;
  elementId: string;
  hidden: boolean;
  locked: boolean;
  confirmed: true;
};
type PointerDrag = {
  pointerId: number;
  elementId: string;
  mode: "move" | "resize";
  x: number;
  y: number;
  rect: DOMRect;
  layout: Layout;
  moved: boolean;
};

function isElement(value: unknown): value is Record<string, unknown> {
  return !!value && typeof value === "object" && !Array.isArray(value);
}

function isLayout(value: unknown): value is Layout {
  if (!isElement(value)) return false;
  return [value.x, value.y, value.width, value.height].every(
    (coordinate) => typeof coordinate === "number" && Number.isFinite(coordinate),
  );
}

function getElements(elements: unknown[]): LayoutElement[] {
  return elements.flatMap((value, index) => {
    if (!isElement(value) || typeof value.id !== "string") return [];
    if (value.type !== "text" && value.type !== "image" && value.type !== "sticker") return [];
    if (value.type === "text" && typeof value.text !== "string") return [];
    if (value.type === "sticker" && typeof value.emoji !== "string") return [];
    if (
      value.type === "image" &&
      (typeof value.mediaId !== "string" ||
        !(value.variantId === null || typeof value.variantId === "string"))
    ) return [];

    const layout = isLayout(value.layout) ? value.layout : undefined;
    const fallback: Layout = value.type === "text"
      ? { x: 0.08, y: 0.08 + Math.min(index, 3) * 0.16, width: 0.84, height: 0.16 }
      : value.type === "sticker"
        ? { x: 0.82, y: 0.03, width: 0.13, height: 0.13 }
        : { x: 0.1 + (index % 2) * 0.06, y: 0.32 + Math.min(index, 3) * 0.05, width: 0.78, height: 0.52 };
    return [{
      id: value.id,
      type: value.type,
      text: typeof value.text === "string" ? value.text : undefined,
      emoji: typeof value.emoji === "string" ? value.emoji : undefined,
      mediaId: typeof value.mediaId === "string" ? value.mediaId : undefined,
      variantId: typeof value.variantId === "string" ? value.variantId : null,
      layout,
      rotation: typeof value.rotation === "number" && Number.isFinite(value.rotation) && value.rotation >= -180 && value.rotation <= 180 ? value.rotation : 0,
      layerOrder: index,
      hidden: value.hidden === true,
      locked: value.locked === true,
      fallback,
    }];
  });
}

function validLayout(layout: Layout) {
  return Number.isFinite(layout.x) && Number.isFinite(layout.y) &&
    Number.isFinite(layout.width) && Number.isFinite(layout.height) &&
    layout.x >= -1 && layout.x <= 2 && layout.y >= -1 && layout.y <= 2 &&
    layout.width >= 0.02 && layout.width <= 2 &&
    layout.height >= 0.02 && layout.height <= 2;
}

export default function PhotobookAdvancedLayoutEditor({
  bookId,
  pageId,
  pageVersion,
  orientation,
  elements,
  onSaved,
}: {
  bookId: string;
  pageId: string;
  pageVersion: number;
  orientation: "portrait" | "landscape";
  elements: unknown[];
  onSaved: () => Promise<void>;
}) {
  const canvasRef = useRef<HTMLDivElement>(null);
  const pointerDrag = useRef<PointerDrag | null>(null);
  const latestLayouts = useRef<Record<string, Layout>>({});
  const pendingRequest = useRef<Command | null>(null);
  const pendingTransformRequest = useRef<TransformCommand | null>(null);
  const pendingStateRequest = useRef<ElementStateCommand | null>(null);
  const pendingStickerRequest = useRef<StickerCommand | null>(null);
  const [selectedId, setSelectedId] = useState<string | null>(null);
  const [layouts, setLayouts] = useState<Record<string, Layout>>({});
  const [rotations, setRotations] = useState<Record<string, number>>({});
  const [pending, setPending] = useState(false);
  const [saving, setSaving] = useState(false);
  const [transformPending, setTransformPending] = useState(false);
  const [transformSaving, setTransformSaving] = useState(false);
  const [statePending, setStatePending] = useState(false);
  const [stateSaving, setStateSaving] = useState(false);
  const [stickerSaving, setStickerSaving] = useState(false);
  const [stickerPending, setStickerPending] = useState(false);
  const [feedback, setFeedback] = useState("");
  const canvasElements = getElements(elements);
  const visibleElements = canvasElements.filter((element) => !element.hidden);
  const selected = canvasElements.find((element) => element.id === selectedId);
  const selectedLayout = selected
    ? layouts[selected.id] ?? selected.layout ?? selected.fallback
    : null;
  const selectedRotation = selected
    ? rotations[selected.id] ?? selected.rotation
    : null;

  const submitLayout = async (element: LayoutElement, layout: Layout, retry = false) => {
    if (saving || pending || transformSaving || transformPending) return;
    const command = retry
      ? pendingRequest.current
      : {
          commandId: crypto.randomUUID(),
          expectedVersion: pageVersion,
          layout,
          confirmed: true as const,
        };
    if (!command) return;
    if (!retry) pendingRequest.current = command;
    setSaving(true);
    setFeedback("");
    try {
      const response = await fetch(
        `/api/photobooks/${encodeURIComponent(bookId)}/pages/${encodeURIComponent(pageId)}/elements/${encodeURIComponent(element.id)}/layout`,
        {
          method: "PATCH",
          credentials: "same-origin",
          headers: { "Content-Type": "application/json" },
          body: JSON.stringify(command),
        },
      );
      if (!response.ok) {
        if (response.status === 409) {
          pendingRequest.current = null;
          setPending(false);
          setFeedback("Trang đã được thay đổi ở nơi khác. Tải lại trước khi lưu bố cục này.");
        } else if (response.status === 403 || response.status === 404) {
          pendingRequest.current = null;
          setPending(false);
          setFeedback("Quyền sửa trang đã thay đổi. Tải lại trạng thái trang trước khi tiếp tục.");
        } else if (response.status === 400) {
          pendingRequest.current = null;
          setPending(false);
          setFeedback("Bố cục không hợp lệ. Hãy chỉnh lại vị trí hoặc kích thước.");
        } else {
          setPending(true);
          setFeedback("Chưa xác nhận được lần lưu. Thử lại đúng thao tác đã gửi để kiểm tra trạng thái.");
        }
        return;
      }
      pendingRequest.current = null;
      setPending(false);
      setFeedback("Đã lưu bố cục.");
      await onSaved();
    } catch {
      setPending(true);
      setFeedback("Kết nối bị gián đoạn. Có thể thử lại đúng thao tác đã gửi.");
    } finally {
      setSaving(false);
    }
  };

  const submitTransform = async (
    element: LayoutElement,
    rotation: number,
    layerAction: TransformCommand["layerAction"],
    retry = false,
  ) => {
    if (
      saving || transformSaving ||
      ((!retry) && (pending || transformPending))
    ) return;
    const command = retry
      ? pendingTransformRequest.current
      : {
          commandId: crypto.randomUUID(),
          expectedVersion: pageVersion,
          elementId: element.id,
          rotation,
          layerAction,
          confirmed: true as const,
        };
    if (!command) return;
    if (!retry) pendingTransformRequest.current = command;
    setTransformSaving(true);
    setFeedback("");
    try {
      const response = await fetch(
        `/api/photobooks/${encodeURIComponent(bookId)}/pages/${encodeURIComponent(pageId)}/elements/${encodeURIComponent(command.elementId)}/transform`,
        {
          method: "PATCH",
          credentials: "same-origin",
          headers: { "Content-Type": "application/json" },
          body: JSON.stringify(command),
        },
      );
      if (!response.ok) {
        if (response.status === 409) {
          pendingTransformRequest.current = null;
          setTransformPending(false);
          setFeedback("Trang đã được thay đổi ở nơi khác. Tải lại trước khi lưu xoay hoặc thứ tự lớp.");
        } else if (response.status === 403 || response.status === 404) {
          pendingTransformRequest.current = null;
          setTransformPending(false);
          setFeedback("Quyền sửa trang đã thay đổi. Tải lại trạng thái trang trước khi tiếp tục.");
        } else if (response.status === 400) {
          pendingTransformRequest.current = null;
          setTransformPending(false);
          setFeedback("Góc xoay hoặc thao tác lớp không hợp lệ.");
        } else {
          setTransformPending(true);
          setFeedback("Chưa xác nhận được thao tác. Thử lại đúng lệnh để kiểm tra trạng thái.");
        }
        return;
      }
      pendingTransformRequest.current = null;
      setTransformPending(false);
      setFeedback("Đã lưu xoay và thứ tự lớp.");
      await onSaved();
    } catch {
      setTransformPending(true);
      setFeedback("Kết nối bị gián đoạn. Có thể thử lại đúng lệnh xoay/thứ tự lớp.");
    } finally {
      setTransformSaving(false);
    }
  };

  const submitElementState = async (
    element: LayoutElement,
    hidden: boolean,
    locked: boolean,
    retry = false,
  ) => {
    if (saving || transformSaving || stateSaving || (!retry && (pending || transformPending || statePending))) return;
    const command = retry ? pendingStateRequest.current : {
      commandId: crypto.randomUUID(),
      expectedVersion: pageVersion,
      elementId: element.id,
      hidden,
      locked,
      confirmed: true as const,
    };
    if (!command) return;
    if (!retry) pendingStateRequest.current = command;
    setStateSaving(true);
    setFeedback("");
    try {
      const response = await fetch(
        `/api/photobooks/${encodeURIComponent(bookId)}/pages/${encodeURIComponent(pageId)}/elements/${encodeURIComponent(command.elementId)}/state`,
        {
          method: "PATCH",
          credentials: "same-origin",
          headers: { "Content-Type": "application/json" },
          body: JSON.stringify(command),
        },
      );
      if (!response.ok) {
        if (response.status === 409 || response.status === 403 || response.status === 404 || response.status === 400) {
          pendingStateRequest.current = null;
          setStatePending(false);
          setFeedback(response.status === 409
            ? "Trang đã thay đổi ở nơi khác. Tải lại trước khi đổi khóa hoặc ẩn lớp."
            : response.status === 403 || response.status === 404
              ? "Quyền sửa trang đã thay đổi. Tải lại trạng thái trang trước khi tiếp tục."
              : "Không thể cập nhật trạng thái lớp.");
        } else {
          setStatePending(true);
          setFeedback("Chưa xác nhận được thao tác. Thử lại đúng lệnh để kiểm tra trạng thái.");
        }
        return;
      }
      pendingStateRequest.current = null;
      setStatePending(false);
      setFeedback("Đã lưu trạng thái khóa và hiển thị của lớp.");
      await onSaved();
    } catch {
      setStatePending(true);
      setFeedback("Kết nối bị gián đoạn. Có thể thử lại đúng lệnh khóa/hiện lớp.");
    } finally {
      setStateSaving(false);
    }
  };

  const submitSticker = async (emoji: string, retry = false) => {
    if (saving || transformSaving || stateSaving || stickerSaving || (!retry && (pending || transformPending || statePending || stickerPending))) return;
    const command = retry ? pendingStickerRequest.current : {
      commandId: crypto.randomUUID(),
      expectedVersion: pageVersion,
      elementId: crypto.randomUUID(),
      emoji,
      confirmed: true as const,
    };
    if (!command) return;
    if (!retry) pendingStickerRequest.current = command;
    setStickerSaving(true);
    setFeedback("");
    try {
      const response = await fetch(
        `/api/photobooks/${encodeURIComponent(bookId)}/pages/${encodeURIComponent(pageId)}/stickers`,
        {
          method: "POST",
          credentials: "same-origin",
          headers: { "Content-Type": "application/json" },
          body: JSON.stringify(command),
        },
      );
      if (!response.ok) {
        if (response.status === 409 || response.status === 403 || response.status === 404 || response.status === 400) {
          pendingStickerRequest.current = null;
          setStickerPending(false);
          setFeedback(response.status === 409
            ? "Trang đã thay đổi ở nơi khác. Tải lại trước khi thêm sticker."
            : response.status === 403 || response.status === 404
              ? "Quyền sửa trang đã thay đổi. Tải lại trạng thái trang trước khi tiếp tục."
              : "Sticker không hợp lệ.");
        } else {
          setStickerPending(true);
          setFeedback("Chưa xác nhận được lần thêm sticker. Thử lại đúng thao tác đã gửi để kiểm tra trạng thái.");
        }
        return;
      }
      pendingStickerRequest.current = null;
      setStickerPending(false);
      setSelectedId(command.elementId);
      setFeedback("Đã thêm sticker vào trang.");
      await onSaved();
    } catch {
      setStickerPending(true);
      setFeedback("Kết nối bị gián đoạn. Có thể thử lại đúng lệnh thêm sticker.");
    } finally {
      setStickerSaving(false);
    }
  };

  const startPointer = (
    event: React.PointerEvent<HTMLElement>,
    element: LayoutElement,
    mode: PointerDrag["mode"],
  ) => {
    if (saving || pending || transformSaving || transformPending || stateSaving || statePending || element.locked || event.button !== 0) return;
    const canvas = canvasRef.current;
    if (!canvas) return;
    const layout = layouts[element.id] ?? element.layout ?? element.fallback;
    event.preventDefault();
    setSelectedId(element.id);
    pointerDrag.current = {
      pointerId: event.pointerId,
      elementId: element.id,
      mode,
      x: event.clientX,
      y: event.clientY,
      rect: canvas.getBoundingClientRect(),
      layout,
      moved: false,
    };
    event.currentTarget.setPointerCapture(event.pointerId);
  };

  const movePointer = (event: React.PointerEvent<HTMLDivElement>) => {
    const drag = pointerDrag.current;
    if (!drag || event.pointerId !== drag.pointerId) return;
    const deltaX = (event.clientX - drag.x) / drag.rect.width;
    const deltaY = (event.clientY - drag.y) / drag.rect.height;
    if (!drag.moved && Math.hypot(event.clientX - drag.x, event.clientY - drag.y) < 3) return;
    drag.moved = true;
    const next = drag.mode === "move"
      ? {
          ...drag.layout,
          x: Math.max(-1, Math.min(2, drag.layout.x + deltaX)),
          y: Math.max(-1, Math.min(2, drag.layout.y + deltaY)),
        }
      : {
          ...drag.layout,
          width: Math.max(0.02, Math.min(2, drag.layout.width + deltaX)),
          height: Math.max(0.02, Math.min(2, drag.layout.height + deltaY)),
        };
    latestLayouts.current = { ...latestLayouts.current, [drag.elementId]: next };
    setLayouts(latestLayouts.current);
  };

  const finishPointer = (event: React.PointerEvent<HTMLDivElement>) => {
    const drag = pointerDrag.current;
    if (!drag || event.pointerId !== drag.pointerId) return;
    pointerDrag.current = null;
    if (!drag.moved) return;
    const element = canvasElements.find((item) => item.id === drag.elementId);
    const layout = latestLayouts.current[drag.elementId] ?? drag.layout;
    if (element && validLayout(layout)) void submitLayout(element, layout);
  };

  const changeSelected = (field: keyof Layout, value: string) => {
    if (!selected || !selectedLayout) return;
    const numeric = Number(value);
    if (!Number.isFinite(numeric)) return;
    const next = {
      ...latestLayouts.current,
      [selected.id]: { ...selectedLayout, [field]: numeric / 100 },
    };
    latestLayouts.current = next;
    setLayouts(next);
  };

  return (
    <section className={styles.section} aria-labelledby={`advanced-layout-${pageId}`}>
      <h2 id={`advanced-layout-${pageId}`}>Bố cục nâng cao</h2>
      <p className={styles.help}>
        Chọn chữ, ảnh hoặc sticker để di chuyển bằng cách kéo. Kéo nút ở góc để đổi kích thước; vị trí có thể tràn khỏi mép trang.
      </p>
      <div className={styles.stickerLibrary} role="group" aria-label="Thư viện sticker cơ bản">
        <h3>Sticker cơ bản</h3>
        <div className={styles.stickerChoices}>
          {STICKERS.map((sticker) => (
            <button
              type="button"
              key={sticker.emoji}
              aria-label={`Thêm sticker ${sticker.label}`}
              onClick={() => void submitSticker(sticker.emoji)}
              disabled={saving || transformSaving || stateSaving || stickerSaving || pending || transformPending || statePending || stickerPending}
            >
              <span aria-hidden="true">{sticker.emoji}</span>
              <span>{sticker.label}</span>
            </button>
          ))}
        </div>
      </div>
      <div
        ref={canvasRef}
        className={`${styles.canvas} ${orientation === "landscape" ? styles.landscape : styles.portrait}`}
        aria-label="Canvas bố cục trang"
        onPointerMove={movePointer}
        onPointerUp={finishPointer}
        onPointerCancel={(event) => {
          if (pointerDrag.current?.pointerId === event.pointerId) pointerDrag.current = null;
        }}
      >
        {visibleElements.map((element) => {
          const layout = layouts[element.id] ?? element.layout ?? element.fallback;
          const active = selectedId === element.id;
          return (
            <div
              key={element.id}
              className={`${styles.element} ${active ? styles.selected : ""}`}
              style={{
                left: `${layout.x * 100}%`,
                top: `${layout.y * 100}%`,
                width: `${layout.width * 100}%`,
                height: `${layout.height * 100}%`,
                transform: `rotate(${rotations[element.id] ?? element.rotation}deg)`,
                transformOrigin: "center",
                zIndex: element.layerOrder + 1,
              }}
              data-element-id={element.id}
              data-element-type={element.type}
              aria-label={element.type === "text"
                ? `Văn bản: ${element.text}`
                : element.type === "sticker"
                  ? `Sticker: ${STICKERS.find((sticker) => sticker.emoji === element.emoji)?.label ?? element.emoji}`
                  : "Ảnh trong bố cục"}
              onFocus={() => setSelectedId(element.id)}
              onPointerDown={(event) => startPointer(event, element, "move")}
            >
              {element.type === "text" ? (
                <span className={styles.textElement}>{element.text}</span>
              ) : element.type === "sticker" ? (
                <span className={styles.sticker} role="img" aria-label={`Sticker ${element.emoji}`}>{element.emoji}</span>
              ) : (
                <Image
                  src={element.variantId
                    ? `/api/media/variants/${encodeURIComponent(element.variantId)}`
                    : `/api/media/preview/${encodeURIComponent(element.mediaId ?? "")}`}
                  alt=""
                  fill
                  unoptimized
                  draggable={false}
                />
              )}
              {active && (
                <button
                  type="button"
                  className={styles.resizeHandle}
                  aria-label="Đổi kích thước phần tử đã chọn"
                  onPointerDown={(event) => {
                    event.stopPropagation();
                    startPointer(event, element, "resize");
                  }}
                  onClick={(event) => event.stopPropagation()}
                />
              )}
            </div>
          );
        })}
      </div>
      <div className={styles.layers} role="group" aria-label="Các lớp trên trang">
        <h3>Các lớp trên trang</h3>
        {[...canvasElements].reverse().map((element) => (
          <div
            className={styles.layerRow}
            key={element.id}
            role="group"
            aria-label={`Lớp ${element.type === "text" ? "văn bản" : element.type === "sticker" ? "sticker" : "Ảnh"}`}
          >
            <button
              type="button"
              aria-pressed={selectedId === element.id}
              onClick={() => setSelectedId(element.id)}
              disabled={saving || transformSaving || stateSaving || statePending}
            >
              {element.type === "text"
                ? (element.text || "Văn bản")
                : element.type === "sticker"
                  ? `Sticker · ${STICKERS.find((sticker) => sticker.emoji === element.emoji)?.label ?? element.emoji}`
                  : "Ảnh"}
              {element.hidden ? " · Đang ẩn" : ""}
              {element.locked ? " · Đã khóa" : ""}
            </button>
            <div className={styles.layerActions}>
              <button
                type="button"
                aria-label={element.hidden ? "Hiện lớp" : "Ẩn lớp"}
                onClick={() => void submitElementState(element, !element.hidden, element.locked)}
                disabled={saving || transformSaving || stateSaving || statePending || pending || transformPending}
              >
                {element.hidden ? "Hiện" : "Ẩn"}
              </button>
              <button
                type="button"
                aria-label={element.locked ? "Mở khóa lớp" : "Khóa lớp"}
                onClick={() => void submitElementState(element, element.hidden, !element.locked)}
                disabled={saving || transformSaving || stateSaving || statePending || pending || transformPending}
              >
                {element.locked ? "Mở khóa" : "Khóa"}
              </button>
            </div>
          </div>
        ))}
      </div>
      {selected && selectedLayout && (
        <fieldset className={styles.controls} disabled={saving || pending || transformSaving || transformPending || stateSaving || statePending || selected.locked}>
          <legend>{selected.type === "text"
            ? "Vị trí và kích thước chữ"
            : selected.type === "sticker"
              ? "Vị trí và kích thước sticker"
              : "Vị trí và kích thước ảnh"}</legend>
          {(["x", "y", "width", "height"] as const).map((field) => (
            <label key={field}>
              {field === "x" ? "X" : field === "y" ? "Y" : field === "width" ? "Rộng" : "Cao"} (%)
              <input
                type="number"
                min={field === "width" || field === "height" ? 2 : -100}
                max={field === "width" || field === "height" ? 200 : 200}
                step={1}
                value={Math.round(selectedLayout[field] * 100)}
                onChange={(event) => changeSelected(field, event.target.value)}
              />
            </label>
          ))}
          <button
            type="button"
            onClick={() => void submitLayout(selected, selectedLayout)}
            disabled={saving || pending || transformSaving || transformPending || !validLayout(selectedLayout)}
          >
            {saving ? "Đang lưu…" : "Lưu bố cục"}
          </button>
        </fieldset>
      )}
      {selected && selectedRotation !== null && (
        <fieldset className={styles.controls} disabled={saving || pending || transformSaving || transformPending || stateSaving || statePending || selected.locked}>
          <legend>Góc xoay và thứ tự lớp</legend>
          <label>
            Góc xoay (°)
            <input
              type="number"
              min={-180}
              max={180}
              step={1}
              value={selectedRotation}
              onChange={(event) => {
                const rotation = Number(event.target.value);
                if (Number.isFinite(rotation)) setRotations((current) => ({ ...current, [selected.id]: rotation }));
              }}
            />
          </label>
          <button
            type="button"
            onClick={() => void submitTransform(selected, selectedRotation, "none")}
            disabled={saving || pending || transformSaving || transformPending || selectedRotation < -180 || selectedRotation > 180}
          >
            {transformSaving ? "Đang lưu…" : "Lưu xoay"}
          </button>
          <button type="button" onClick={() => void submitTransform(selected, selectedRotation, "front")} disabled={selected.layerOrder >= elements.length - 1 || saving || pending || transformSaving || transformPending}>Đưa lên đầu lớp</button>
          <button type="button" onClick={() => void submitTransform(selected, selectedRotation, "forward")} disabled={selected.layerOrder >= elements.length - 1 || saving || pending || transformSaving || transformPending}>Đưa lên một lớp</button>
          <button type="button" onClick={() => void submitTransform(selected, selectedRotation, "backward")} disabled={selected.layerOrder <= 0 || saving || pending || transformSaving || transformPending}>Đưa xuống một lớp</button>
          <button type="button" onClick={() => void submitTransform(selected, selectedRotation, "back")} disabled={selected.layerOrder <= 0 || saving || pending || transformSaving || transformPending}>Đưa ra sau cùng</button>
        </fieldset>
      )}
      {pending && selected && (
        <button type="button" onClick={() => void submitLayout(selected, selectedLayout ?? selected.fallback, true)} disabled={saving || transformSaving}>
          Thử lại lần lưu bố cục
        </button>
      )}
      {transformPending && selected && (
        <button type="button" onClick={() => void submitTransform(selected, pendingTransformRequest.current?.rotation ?? selectedRotation ?? selected.rotation, "none", true)} disabled={saving || transformSaving}>
          Thử lại lần lưu xoay/lớp
        </button>
      )}
      {statePending && selected && (
        <button type="button" onClick={() => void submitElementState(selected, pendingStateRequest.current?.hidden ?? selected.hidden, pendingStateRequest.current?.locked ?? selected.locked, true)} disabled={saving || transformSaving || stateSaving}>
          Thử lại lần lưu khóa/hiển thị
        </button>
      )}
      {stickerPending && (
        <button type="button" onClick={() => void submitSticker(pendingStickerRequest.current?.emoji ?? "", true)} disabled={stickerSaving}>
          Thử lại lần thêm sticker
        </button>
      )}
      {feedback && <p role="status" className={styles.feedback}>{feedback}</p>}
    </section>
  );
}
