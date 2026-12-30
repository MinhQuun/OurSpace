"use client";

import { useEffect, useRef, useState } from "react";
import type { MediaDetail } from "./metadata-editor";
import styles from "./image-editor.module.css";

type Crop = { left: number; top: number; width: number; height: number };
type Recipe = {
  version: 1;
  crop?: Crop;
  rotate: 0 | 90 | 180 | 270;
  flipHorizontal: boolean;
  flipVertical: boolean;
  brightness: number;
  contrast: number;
  saturation: number;
};
type Variant = {
  id: string;
  sourceVariantId: string | null;
  recipe: Recipe;
  mimeType: string;
  byteSize: number;
  createdAt: string;
};
const initialRecipe = (): Recipe => ({
  version: 1,
  rotate: 0,
  flipHorizontal: false,
  flipVertical: false,
  brightness: 1,
  contrast: 1,
  saturation: 1,
});
const uuid = () => crypto.randomUUID();

export default function ImageEditor({
  detail,
  source,
  denied,
  dirtyChanged,
  selectedVariant,
}: {
  detail: MediaDetail;
  source: string;
  denied: () => void;
  dirtyChanged: (dirty: boolean) => void;
  selectedVariant: (source: string | null) => void;
}) {
  const [editing, setEditing] = useState(false);
  const [recipe, setRecipe] = useState<Recipe>(initialRecipe);
  const [dimensions, setDimensions] = useState<{
    width: number;
    height: number;
  } | null>(null);
  const [variants, setVariants] = useState<Variant[]>([]);
  const [error, setError] = useState("");
  const [message, setMessage] = useState("");
  const [busy, setBusy] = useState(false);
  const [aspect, setAspect] = useState("free");
  const [pending, setPending] = useState<{
    commandId: string;
    recipe: Recipe;
  } | null>(null);
  const canvas = useRef<HTMLCanvasElement>(null);
  const variantObjectUrl = useRef("");
  const variantRequestId = useRef(0);
  const variantAbort = useRef<AbortController | null>(null);
  const dirty =
    Boolean(
      editing && JSON.stringify(recipe) !== JSON.stringify(initialRecipe()),
    ) ||
    !!pending ||
    busy;

  useEffect(() => {
    dirtyChanged(dirty);
    return () => dirtyChanged(false);
  }, [dirty, dirtyChanged]);

  useEffect(() => {
    const controller = new AbortController();
    void (async () => {
      try {
        const response = await fetch(
          `/api/media/variants?mediaId=${detail.id}`,
          {
            cache: "no-store",
            credentials: "same-origin",
            signal: controller.signal,
          },
        );
        if ([401, 403, 404].includes(response.status)) {
          denied();
          return;
        }
        if (!response.ok) throw new Error();
        const data = (await response.json()) as { variants: Variant[] };
        if (!controller.signal.aborted) setVariants(data.variants);
      } catch {
        if (!controller.signal.aborted)
          setError("Không tải được danh sách phiên bản ảnh.");
      }
      if (!detail.edit || !editing) return;
      try {
        const response = await fetch(
          `/api/media/variants/source?mediaId=${detail.id}`,
          {
            cache: "no-store",
            credentials: "same-origin",
            signal: controller.signal,
          },
        );
        if ([401, 403, 404].includes(response.status)) {
          denied();
          return;
        }
        if (!response.ok) throw new Error();
        const data = (await response.json()) as {
          width: number;
          height: number;
        };
        if (
          Number.isSafeInteger(data.width) &&
          data.width > 0 &&
          Number.isSafeInteger(data.height) &&
          data.height > 0 &&
          !controller.signal.aborted
        )
          setDimensions(data);
        else throw new Error();
      } catch {
        if (!controller.signal.aborted)
          setError("Không đọc được kích thước ảnh gốc để chỉnh sửa an toàn.");
      }
    })();
    return () => controller.abort();
  }, [detail.id, detail.edit, denied, editing]);

  useEffect(() => {
    const node = canvas.current;
    if (!node || !editing || !source || !dimensions) return;
    let cancelled = false;
    const image = new Image();
    image.onload = () => {
      if (cancelled) return;
      const crop = recipe.crop ?? {
        left: 0,
        top: 0,
        width: dimensions.width,
        height: dimensions.height,
      };
      const sx = image.naturalWidth / dimensions.width;
      const sy = image.naturalHeight / dimensions.height;
      const cutWidth = Math.max(
        1,
        Math.min(image.naturalWidth - crop.left * sx, crop.width * sx),
      );
      const cutHeight = Math.max(
        1,
        Math.min(image.naturalHeight - crop.top * sy, crop.height * sy),
      );
      const intermediate = document.createElement("canvas");
      intermediate.width = Math.max(1, Math.round(cutWidth));
      intermediate.height = Math.max(1, Math.round(cutHeight));
      const base = intermediate.getContext("2d");
      if (!base) return;
      base.drawImage(
        image,
        crop.left * sx,
        crop.top * sy,
        cutWidth,
        cutHeight,
        0,
        0,
        intermediate.width,
        intermediate.height,
      );
      const quarterTurn = recipe.rotate === 90 || recipe.rotate === 270;
      node.width = quarterTurn ? intermediate.height : intermediate.width;
      node.height = quarterTurn ? intermediate.width : intermediate.height;
      const context = node.getContext("2d");
      if (!context) return;
      context.clearRect(0, 0, node.width, node.height);
      context.filter = `brightness(${recipe.brightness}) contrast(${recipe.contrast}) saturate(${recipe.saturation})`;
      context.translate(node.width / 2, node.height / 2);
      context.rotate((recipe.rotate * Math.PI) / 180);
      context.scale(
        recipe.flipHorizontal ? -1 : 1,
        recipe.flipVertical ? -1 : 1,
      );
      context.drawImage(
        intermediate,
        -intermediate.width / 2,
        -intermediate.height / 2,
      );
    };
    image.src = source;
    return () => {
      cancelled = true;
      image.src = "";
    };
  }, [editing, source, dimensions, recipe]);

  useEffect(
    () => () => {
      variantRequestId.current += 1;
      variantAbort.current?.abort();
      variantAbort.current = null;
      if (variantObjectUrl.current)
        URL.revokeObjectURL(variantObjectUrl.current);
      selectedVariant(null);
    },
    [selectedVariant],
  );

  const showOriginal = () => {
    variantRequestId.current += 1;
    variantAbort.current?.abort();
    variantAbort.current = null;
    if (variantObjectUrl.current) URL.revokeObjectURL(variantObjectUrl.current);
    variantObjectUrl.current = "";
    selectedVariant(null);
  };

  const loadVariant = async (variantId: string | null) => {
    setError("");
    if (!variantId) {
      showOriginal();
      return;
    }
    const requestId = ++variantRequestId.current;
    variantAbort.current?.abort();
    const controller = new AbortController();
    variantAbort.current = controller;
    try {
      const response = await fetch(`/api/media/variants/${variantId}`, {
        cache: "no-store",
        credentials: "same-origin",
        signal: controller.signal,
      });
      if (requestId !== variantRequestId.current) return;
      if ([401, 403, 404].includes(response.status)) {
        denied();
        return;
      }
      if (!response.ok) throw new Error();
      const blob = await response.blob();
      if (requestId !== variantRequestId.current) return;
      if (variantObjectUrl.current)
        URL.revokeObjectURL(variantObjectUrl.current);
      variantObjectUrl.current = URL.createObjectURL(blob);
      selectedVariant(variantObjectUrl.current);
    } catch {
      if (controller.signal.aborted || requestId !== variantRequestId.current) {
        return;
      }
      setError(
        "Không thể mở phiên bản này. Hãy tải lại danh sách rồi thử lại.",
      );
    } finally {
      if (variantAbort.current === controller) {
        variantAbort.current = null;
      }
    }
  };

  const setCrop = (field: keyof Crop, value: number) => {
    if (!dimensions) return;
    setRecipe((current) => {
      const crop = current.crop ?? {
        left: 0,
        top: 0,
        width: dimensions.width,
        height: dimensions.height,
      };
      const next = { ...crop, [field]: value };
      next.left = Math.min(next.left, dimensions.width - 1);
      next.top = Math.min(next.top, dimensions.height - 1);
      next.width = Math.max(
        1,
        Math.min(next.width, dimensions.width - next.left),
      );
      next.height = Math.max(
        1,
        Math.min(next.height, dimensions.height - next.top),
      );
      if (field === "left")
        next.width = Math.min(crop.width, dimensions.width - next.left);
      if (field === "top")
        next.height = Math.min(crop.height, dimensions.height - next.top);
      return { ...current, crop: next };
    });
  };

  const setAspectRatio = (value: string) => {
    setAspect(value);
    if (!dimensions || value === "free") return;
    const ratio = value === "1:1" ? 1 : value === "4:3" ? 4 / 3 : 16 / 9;
    let width = dimensions.width,
      height = Math.round(width / ratio);
    if (height > dimensions.height) {
      height = dimensions.height;
      width = Math.round(height * ratio);
    }
    setRecipe((current) => ({
      ...current,
      crop: {
        left: Math.floor((dimensions.width - width) / 2),
        top: Math.floor((dimensions.height - height) / 2),
        width,
        height,
      },
    }));
  };

  const saveVersion = async () => {
    if (!dimensions || busy) return;
    const command = pending ?? { commandId: uuid(), recipe };
    setPending(command);
    setBusy(true);
    setError("");
    setMessage("");
    try {
      const response = await fetch("/api/media/variants", {
        method: "POST",
        credentials: "same-origin",
        cache: "no-store",
        headers: { "Content-Type": "application/json" },
        body: JSON.stringify({
          commandId: command.commandId,
          mediaId: detail.id,
          expectedMediaVersion: detail.version,
          recipe: command.recipe,
        }),
      });
      if ([401, 403, 404].includes(response.status)) {
        denied();
        return;
      }
      if (response.status === 409) {
        setMessage(
          "Ảnh đã thay đổi trong lúc chỉnh sửa. Đóng rồi mở lại để lấy phiên bản mới nhất.",
        );
        return;
      }
      if (!response.ok) throw new Error();
      const saved = (await response.json()) as { variantId: string };
      const listing = await fetch(`/api/media/variants?mediaId=${detail.id}`, {
        cache: "no-store",
        credentials: "same-origin",
      });
      if (!listing.ok) throw new Error();
      const data = (await listing.json()) as { variants: Variant[] };
      setVariants(data.variants);
      await loadVariant(saved.variantId);
      setPending(null);
      setRecipe(initialRecipe());
      setMessage("Đã lưu phiên bản mới; ảnh gốc vẫn được giữ nguyên.");
    } catch {
      setMessage(
        "Chưa xác minh được kết quả lưu. Thử lại để tiếp tục cùng yêu cầu an toàn.",
      );
    } finally {
      setBusy(false);
    }
  };

  const locked = busy || !!pending;

  if (
    detail.mimeType !== "image/jpeg" &&
    detail.mimeType !== "image/png" &&
    detail.mimeType !== "image/webp" &&
    detail.mimeType !== "image/heic"
  )
    return null;
  return (
    <section className={styles.editor} aria-label="Phiên bản ảnh">
      <h3>Phiên bản ảnh</h3>
      <div className={styles.row}>
        <button type="button" onClick={() => void loadVariant(null)}>
          Xem bản gốc
        </button>
        <label>
          Bản đã lưu
          <select
            aria-label="Chọn phiên bản ảnh"
            value=""
            onChange={(event) => void loadVariant(event.target.value || null)}
          >
            <option value="">Chọn phiên bản</option>
            {variants.map((variant) => (
              <option key={variant.id} value={variant.id}>
                {new Date(variant.createdAt).toLocaleString("vi-VN")} ·{" "}
                {variant.mimeType}
              </option>
            ))}
          </select>
        </label>
      </div>
      {detail.edit && (
        <>
          {!editing ? (
            <button
              type="button"
              onClick={() => {
                setError("");
                setRecipe(initialRecipe());
                setEditing(true);
              }}
            >
              Chỉnh sửa ảnh
            </button>
          ) : (
            <div className={styles.tools}>
              <h4>Chỉnh sửa không làm đổi ảnh gốc</h4>
              {!dimensions && (
                <p role="status">Đang kiểm tra kích thước ảnh…</p>
              )}
              <label>
                Khung hình
                <select
                  aria-label="Tỷ lệ khung hình"
                  value={aspect}
                  disabled={locked}
                  onChange={(event) => setAspectRatio(event.target.value)}
                >
                  <option value="free">Tự do</option>
                  <option value="1:1">Vuông 1:1</option>
                  <option value="4:3">4:3</option>
                  <option value="16:9">16:9</option>
                </select>
              </label>
              {dimensions && (
                <fieldset>
                  <legend>
                    Cắt ảnh · {dimensions.width} × {dimensions.height} px gốc
                  </legend>
                  {(["left", "top", "width", "height"] as const).map(
                    (field) => {
                      const crop = recipe.crop ?? {
                        left: 0,
                        top: 0,
                        width: dimensions.width,
                        height: dimensions.height,
                      };
                      const max =
                        field === "left"
                          ? dimensions.width - 1
                          : field === "top"
                            ? dimensions.height - 1
                            : field === "width"
                              ? dimensions.width - crop.left
                              : dimensions.height - crop.top;
                      return (
                        <label className={styles.slider} key={field}>
                          {field === "left"
                            ? "Trái"
                            : field === "top"
                              ? "Trên"
                              : field === "width"
                                ? "Rộng"
                                : "Cao"}
                          : {crop[field]} px
                          <input
                            type="range"
                            disabled={locked}
                            min={
                              field === "width" || field === "height" ? 1 : 0
                            }
                            max={Math.max(1, max)}
                            value={crop[field]}
                            onChange={(event) =>
                              setCrop(field, Number(event.target.value))
                            }
                          />
                        </label>
                      );
                    },
                  )}
                </fieldset>
              )}
              <div className={styles.row}>
                <button
                  type="button"
                  disabled={locked}
                  onClick={() =>
                    setRecipe((current) => ({
                      ...current,
                      rotate: ((current.rotate + 90) % 360) as Recipe["rotate"],
                    }))
                  }
                >
                  Xoay 90°
                </button>
                <label>
                  <input
                    type="checkbox"
                    disabled={locked}
                    checked={recipe.flipHorizontal}
                    onChange={(event) =>
                      setRecipe((current) => ({
                        ...current,
                        flipHorizontal: event.target.checked,
                      }))
                    }
                  />{" "}
                  Lật ngang
                </label>
                <label>
                  <input
                    type="checkbox"
                    disabled={locked}
                    checked={recipe.flipVertical}
                    onChange={(event) =>
                      setRecipe((current) => ({
                        ...current,
                        flipVertical: event.target.checked,
                      }))
                    }
                  />{" "}
                  Lật dọc
                </label>
              </div>
              {(["brightness", "contrast", "saturation"] as const).map(
                (field) => (
                  <label className={styles.slider} key={field}>
                    {field === "brightness"
                      ? "Độ sáng"
                      : field === "contrast"
                        ? "Độ tương phản"
                        : "Độ bão hòa"}
                    : {recipe[field].toFixed(2)}
                    <input
                      type="range"
                      disabled={locked}
                      min={field === "saturation" ? 0 : 0.5}
                      max={field === "saturation" ? 2 : 1.5}
                      step={0.05}
                      value={recipe[field]}
                      onChange={(event) =>
                        setRecipe((current) => ({
                          ...current,
                          [field]: Number(event.target.value),
                        }))
                      }
                    />
                  </label>
                ),
              )}
              <div className={styles.preview}>
                <canvas ref={canvas} aria-label="Bản xem trước chỉnh sửa" />
              </div>
              <div className={styles.row}>
                <button
                  type="button"
                  disabled={locked}
                  onClick={() => {
                    setRecipe(initialRecipe());
                    setAspect("free");
                    setMessage("Đã đặt lại về ảnh gốc.");
                  }}
                >
                  Đặt lại
                </button>
                <button
                  type="button"
                  disabled={busy || !dimensions}
                  onClick={() => void saveVersion()}
                >
                  {busy
                    ? "Đang lưu…"
                    : pending
                      ? "Thử lại Save Version"
                      : "Save Version"}
                </button>
                <button
                  type="button"
                  disabled={locked}
                  onClick={() => {
                    setEditing(false);
                    setRecipe(initialRecipe());
                  }}
                >
                  Đóng công cụ
                </button>
              </div>
            </div>
          )}
        </>
      )}
      {error && <p role="alert">{error}</p>}
      {message && <p role="status">{message}</p>}
    </section>
  );
}
