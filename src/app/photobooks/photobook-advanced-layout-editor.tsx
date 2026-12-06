"use client";

import Image from "next/image";
import { useRef, useState } from "react";
import styles from "./photobook-advanced-layout-editor.module.css";

type Layout = { x: number; y: number; width: number; height: number };
type LayoutElement = {
  id: string;
  type: "text" | "image";
  text?: string;
  mediaId?: string;
  variantId?: string | null;
  layout?: Layout;
  fallback: Layout;
};
type Command = {
  commandId: string;
  expectedVersion: number;
  layout: Layout;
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
    if (value.type !== "text" && value.type !== "image") return [];
    if (value.type === "text" && typeof value.text !== "string") return [];
    if (
      value.type === "image" &&
      (typeof value.mediaId !== "string" ||
        !(value.variantId === null || typeof value.variantId === "string"))
    ) return [];

    const layout = isLayout(value.layout) ? value.layout : undefined;
    const fallback: Layout = value.type === "text"
      ? { x: 0.08, y: 0.08 + Math.min(index, 3) * 0.16, width: 0.84, height: 0.16 }
      : { x: 0.1 + (index % 2) * 0.06, y: 0.32 + Math.min(index, 3) * 0.05, width: 0.78, height: 0.52 };
    return [{
      id: value.id,
      type: value.type,
      text: typeof value.text === "string" ? value.text : undefined,
      mediaId: typeof value.mediaId === "string" ? value.mediaId : undefined,
      variantId: typeof value.variantId === "string" ? value.variantId : null,
      layout,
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
  const [selectedId, setSelectedId] = useState<string | null>(null);
  const [layouts, setLayouts] = useState<Record<string, Layout>>({});
  const [pending, setPending] = useState(false);
  const [saving, setSaving] = useState(false);
  const [feedback, setFeedback] = useState("");
  const canvasElements = getElements(elements);
  const selected = canvasElements.find((element) => element.id === selectedId);
  const selectedLayout = selected
    ? layouts[selected.id] ?? selected.layout ?? selected.fallback
    : null;

  const submitLayout = async (element: LayoutElement, layout: Layout, retry = false) => {
    if (saving || pending) return;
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

  const startPointer = (
    event: React.PointerEvent<HTMLElement>,
    element: LayoutElement,
    mode: PointerDrag["mode"],
  ) => {
    if (saving || pending || event.button !== 0) return;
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

  if (!canvasElements.length) return null;

  return (
    <section className={styles.section} aria-labelledby={`advanced-layout-${pageId}`}>
      <h2 id={`advanced-layout-${pageId}`}>Bố cục nâng cao</h2>
      <p className={styles.help}>
        Chọn chữ hoặc ảnh để di chuyển bằng cách kéo. Kéo nút ở góc để đổi kích thước; vị trí có thể tràn khỏi mép trang.
      </p>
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
        {canvasElements.map((element) => {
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
              }}
              data-element-id={element.id}
              data-element-type={element.type}
              aria-label={element.type === "text" ? `Văn bản: ${element.text}` : "Ảnh trong bố cục"}
              onFocus={() => setSelectedId(element.id)}
              onPointerDown={(event) => startPointer(event, element, "move")}
            >
              {element.type === "text" ? (
                <span className={styles.textElement}>{element.text}</span>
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
      {selected && selectedLayout && (
        <fieldset className={styles.controls} disabled={saving || pending}>
          <legend>{selected.type === "text" ? "Vị trí và kích thước chữ" : "Vị trí và kích thước ảnh"}</legend>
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
            disabled={saving || pending || !validLayout(selectedLayout)}
          >
            {saving ? "Đang lưu…" : "Lưu bố cục"}
          </button>
        </fieldset>
      )}
      {pending && selected && (
        <button type="button" onClick={() => void submitLayout(selected, selectedLayout ?? selected.fallback, true)} disabled={saving}>
          Thử lại lần lưu
        </button>
      )}
      {feedback && <p role="status" className={styles.feedback}>{feedback}</p>}
    </section>
  );
}
