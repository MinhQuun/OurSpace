"use client";

import Image from "next/image";
import { photobookImageFrameStyle } from "../image-style/image-style";
import { useEffect, useLayoutEffect, useRef, useState } from "react";
import {
  getPhotobookCanvasElements,
  photobookBackgroundStyle,
} from "../page-layout";
import {
  photobookImageCropStyle,
  photobookTypographyStyle,
} from "../typography";
import styles from "./page-canvas.module.css";

export default function PhotobookReaderCanvas({
  elements,
  orientation,
  background,
  transition,
  companion = false,
  thumbnail = false,
}: {
  elements: unknown[];
  orientation: "portrait" | "landscape";
  background?: unknown;
  transition: "flip-forward" | "flip-backward" | "simple";
  companion?: boolean;
  thumbnail?: boolean;
}) {
  const viewport = useRef<HTMLDivElement>(null);
  const [fitScale, setFitScale] = useState(1);
  const [zoom, setZoom] = useState(1);
  const [fullscreen, setFullscreen] = useState(false);
  const [fullscreenError, setFullscreenError] = useState("");
  const scale = thumbnail ? 0.15 : fitScale * zoom;
  const [failedImages, setFailedImages] = useState<string[]>([]);
  const width = 800;
  const height = orientation === "portrait" ? width / 0.707 : width * 0.707;
  const projected = getPhotobookCanvasElements(elements).filter(
    (element) => !element.hidden,
  );

  // Fit the selected Page before the first paint, including after a swipe.
  useLayoutEffect(() => {
    const node = viewport.current;
    if (!node || thumbnail) return;
    const resize = () => setFitScale(Math.min(1, node.clientWidth / width));
    resize();
    const observer = new ResizeObserver(resize);
    observer.observe(node);
    return () => observer.disconnect();
  }, [thumbnail]);

  useEffect(() => {
    if (thumbnail) return;
    const update = () =>
      setFullscreen(document.fullscreenElement === viewport.current);
    document.addEventListener("fullscreenchange", update);
    return () => document.removeEventListener("fullscreenchange", update);
  }, [thumbnail]);

  const toggleFullscreen = async () => {
    setFullscreenError("");
    try {
      if (document.fullscreenElement === viewport.current) {
        await document.exitFullscreen();
      } else if (viewport.current?.requestFullscreen) {
        await viewport.current.requestFullscreen();
      } else {
        setFullscreenError(
          "Trình duyệt này không hỗ trợ toàn màn hình cho Reader.",
        );
      }
    } catch {
      setFullscreenError(
        "Trình duyệt đã từ chối chế độ toàn màn hình. Bạn vẫn có thể dùng nút phóng to.",
      );
    }
  };

  return (
    <div
      ref={viewport}
      className={`${styles.viewport} ${
        thumbnail
          ? styles.thumbnailViewport
          : transition === "flip-forward"
            ? styles.flipForward
            : transition === "flip-backward"
              ? styles.flipBackward
              : styles.simple
      }`}
      data-reader-transition={thumbnail ? undefined : transition}
      data-reader-thumbnail={thumbnail || undefined}
      aria-hidden={thumbnail || undefined}
    >
      {!thumbnail && (
        <div
          className={styles.controls}
          role="group"
          aria-label="Thu phóng và toàn màn hình Reader"
        >
          <button
            type="button"
            onClick={() => setZoom((value) => Math.max(1, value - 0.25))}
            disabled={zoom <= 1}
            aria-label="Thu nhỏ trang"
          >
            −
          </button>
          <output aria-label="Mức phóng Reader">
            {Math.round(zoom * 100)}%
          </output>
          <button
            type="button"
            onClick={() => setZoom((value) => Math.min(2.5, value + 0.25))}
            disabled={zoom >= 2.5}
            aria-label="Phóng to trang"
          >
            +
          </button>
          <button
            type="button"
            onClick={() => setZoom(1)}
            disabled={zoom === 1}
          >
            Vừa khung
          </button>
          <button type="button" onClick={() => void toggleFullscreen()}>
            {fullscreen ? "Thoát toàn màn hình" : "Toàn màn hình"}
          </button>
        </div>
      )}
      {!thumbnail && fullscreenError && (
        <p role="alert" className={styles.help}>
          {fullscreenError}
        </p>
      )}
      <div style={{ width: width * scale, height: height * scale }}>
        <div
          className={styles.canvas}
          data-reader-canvas={companion || thumbnail ? undefined : true}
          data-reader-companion-canvas={(companion && !thumbnail) || undefined}
          data-orientation={orientation}
          style={{
            width,
            height,
            transform: `scale(${scale})`,
            ...photobookBackgroundStyle(background),
          }}
        >
          {projected.map((element) => {
            const layout = element.layout ?? element.fallback;
            return (
              <div
                key={element.id}
                className={styles.element}
                data-element-id={element.id}
                data-element-type={element.type}
                style={{
                  left: `${layout.x * 100}%`,
                  top: `${layout.y * 100}%`,
                  width: `${layout.width * 100}%`,
                  height: `${layout.height * 100}%`,
                  transform: `rotate(${element.rotation}deg)`,
                  zIndex: element.layerOrder + 1,
                }}
              >
                {element.type === "text" ? (
                  <p
                    className={styles.text}
                    style={photobookTypographyStyle(element.typography)}
                    tabIndex={thumbnail ? -1 : 0}
                    aria-label="Văn bản trên trang"
                  >
                    {element.text}
                  </p>
                ) : element.type === "sticker" ? (
                  <span
                    className={styles.sticker}
                    role="img"
                    aria-label={`Sticker ${element.emoji}`}
                  >
                    {element.emoji}
                  </span>
                ) : element.type === "shape" ? (
                  <span
                    className={styles.shape}
                    style={{
                      backgroundColor: element.fillColor,
                      borderColor: element.borderColor,
                      borderWidth: element.borderWidth,
                      borderRadius: element.shape === "ellipse" ? "50%" : 0,
                      opacity: element.opacity,
                    }}
                  />
                ) : (
                  <div
                    className={styles.image}
                    data-image-frame
                    style={photobookImageFrameStyle(
                      failedImages.includes(element.id) ? null : element,
                    )}
                  >
                    {failedImages.includes(element.id) ? (
                      <p role="status">
                        Ảnh không còn khả dụng hoặc quyền truy cập đã thay đổi.
                      </p>
                    ) : (
                      <Image
                        src={
                          element.variantId
                            ? `/api/media/variants/${encodeURIComponent(element.variantId)}`
                            : `/api/media/preview/${encodeURIComponent(element.mediaId ?? "")}`
                        }
                        alt={thumbnail ? "" : "Ảnh trong photobook"}
                        fill
                        unoptimized
                        draggable={false}
                        style={photobookImageCropStyle(element.crop)}
                        onError={() =>
                          setFailedImages((current) =>
                            current.includes(element.id)
                              ? current
                              : [...current, element.id],
                          )
                        }
                      />
                    )}
                  </div>
                )}
              </div>
            );
          })}
        </div>
      </div>
      {!thumbnail && (
        <p className={styles.help}>
          Văn bản dài có thể cuộn bên trong khung chữ để đọc đầy đủ.
        </p>
      )}
    </div>
  );
}
