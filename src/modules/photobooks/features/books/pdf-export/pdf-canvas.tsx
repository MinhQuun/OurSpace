"use client";

import Image from "next/image";
import { photobookImageFrameStyle } from "../image-style/image-style";
import { useEffect, useRef, useState, type CSSProperties } from "react";
import {
  getPhotobookCanvasElements,
  photobookBackgroundStyle,
} from "../page-layout";
import {
  photobookImageCropStyle,
  photobookTypographyStyle,
} from "../typography";
import styles from "./pdf-export.module.css";

export default function PdfCanvas({
  pageId,
  elements,
  orientation,
  background,
  attempt,
  prepared,
  onLoad,
  onError,
}: {
  pageId: string;
  elements: unknown[];
  orientation: "portrait" | "landscape";
  background: unknown;
  attempt: number;
  prepared: boolean;
  onLoad: (key: string) => void;
  onError: (key: string) => void;
}) {
  const frame = useRef<HTMLDivElement>(null);
  const [scale, setScale] = useState(1);
  const height = orientation === "portrait" ? 800 / 0.707 : 800 * 0.707;
  const printWidth = ((orientation === "portrait" ? 186 : 273) * 96) / 25.4;
  const printHeight = ((orientation === "portrait" ? 267 : 180) * 96) / 25.4;
  const printScale = Math.min(printWidth / 800, printHeight / height);
  useEffect(() => {
    const node = frame.current;
    if (!node) return;
    const resize = () => setScale(Math.min(1, node.clientWidth / 800));
    resize();
    const observer = new ResizeObserver(resize);
    observer.observe(node);
    return () => observer.disconnect();
  }, []);
  return (
    <div
      ref={frame}
      className={styles.canvasFrame}
      style={
        {
          "--canvas-height": `${height}px`,
          "--screen-scale": scale,
          "--print-scale": printScale,
        } as CSSProperties
      }
    >
      <div className={styles.layoutCanvas} data-pdf-canvas style={{ height, ...photobookBackgroundStyle(background) }}>
        {getPhotobookCanvasElements(elements)
          .filter((element) => !element.hidden)
          .map((element) => {
            const layout = element.layout ?? element.fallback;
            const key = `${pageId}:${element.id}`;
            const source = element.variantId
              ? `/api/media/variants/${encodeURIComponent(element.variantId)}`
              : `/api/media/preview/${encodeURIComponent(element.mediaId ?? "")}`;
            return (
              <div
                className={styles.layoutElement}
                key={element.id}
                data-pdf-element={element.id}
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
                    className={styles.layoutText}
                    data-pdf-text
                    style={photobookTypographyStyle(element.typography)}
                  >
                    {element.text}
                  </p>
                ) : element.type === "sticker" ? (
                  <span
                    className={styles.layoutSticker}
                    role="img"
                    aria-label={`Sticker ${element.emoji}`}
                  >
                    {element.emoji}
                  </span>
                ) : element.type === "shape" ? (
                  <span
                    className={styles.layoutShape}
                    data-pdf-shape={element.id}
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
                    className={styles.layoutImage}
                    data-image-frame
                    style={photobookImageFrameStyle(element)}
                  >
                    <Image
                      src={attempt ? `${source}?pdfAttempt=${attempt}` : source}
                      alt="Ảnh trong bản xuất PDF"
                      fill
                      unoptimized
                      loading={prepared ? "eager" : "lazy"}
                      data-pdf-image={key}
                      style={photobookImageCropStyle(element.crop)}
                      onLoad={() => onLoad(key)}
                      onError={() => onError(key)}
                    />
                  </div>
                )}
              </div>
            );
          })}
      </div>
    </div>
  );
}
