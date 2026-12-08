"use client";

import Image from "next/image";
import { useEffect, useMemo, useState } from "react";
import styles from "./pdf-export.module.css";
import { parsePhotobookImageCrop, photobookImageCropStyle, photobookTypographyStyle, type PhotobookImageCrop } from "../typography";

type PdfImage = {
  id: string;
  type: "image";
  mediaId: string;
  variantId: string | null;
  crop?: PhotobookImageCrop;
};

type PdfText = { id: string; type: "text"; text: string; typography?: unknown };
type PdfSticker = { id: string; type: "sticker"; emoji: string };
type PdfShape = { id: string; type: "shape"; shape: "rectangle" | "ellipse"; fillColor: string; borderColor: string; borderWidth: number; opacity: number; rotation?: number; layout?: { x: number; y: number; width: number; height: number } };
type PdfElement = PdfImage | PdfText | PdfSticker | PdfShape;
type PdfPage = {
  id: string;
  pageOrder: number;
  title: string;
  content: { elements: unknown[]; background?: { type: "background"; color: string } };
};
type PdfBook = {
  id: string;
  title: string;
  description: string | null;
  orientation: "portrait" | "landscape";
  status: string;
  version: string;
  pages: PdfPage[];
};
function isPdfElement(value: unknown): value is PdfElement {
  if (!value || typeof value !== "object" || !("type" in value)) return false;
  if (!("id" in value) || typeof value.id !== "string") return false;
  if (value.type === "text") return "text" in value && typeof value.text === "string";
  if (value.type === "sticker") return "emoji" in value && typeof value.emoji === "string";
  if (value.type === "shape") return "shape" in value && (value.shape === "rectangle" || value.shape === "ellipse") &&
    "fillColor" in value && typeof value.fillColor === "string" && /^#[0-9a-fA-F]{6}$/.test(value.fillColor) &&
    "borderColor" in value && typeof value.borderColor === "string" && /^#[0-9a-fA-F]{6}$/.test(value.borderColor) &&
    "borderWidth" in value && typeof value.borderWidth === "number" && value.borderWidth >= 0 && value.borderWidth <= 24 &&
    "opacity" in value && typeof value.opacity === "number" && value.opacity >= 0 && value.opacity <= 1;
  return value.type === "image" && "mediaId" in value && typeof value.mediaId === "string" &&
    "variantId" in value && (value.variantId === null || typeof value.variantId === "string");
}

function pdfSource(image: PdfImage, attempt: number) {
  const path = image.variantId
    ? `/api/media/variants/${encodeURIComponent(image.variantId)}`
    : `/api/media/preview/${encodeURIComponent(image.mediaId)}`;
  return attempt > 0 ? `${path}?pdfAttempt=${attempt}` : path;
}

function samePrintableProjection(left: PdfBook, right: PdfBook) {
  return left.id === right.id && left.title === right.title &&
    left.description === right.description && left.orientation === right.orientation &&
    left.status === right.status && left.version === right.version &&
    JSON.stringify(left.pages.map((page) => ({
      id: page.id,
      pageOrder: page.pageOrder,
      title: page.title,
      content: page.content,
    }))) === JSON.stringify(right.pages.map((page) => ({
      id: page.id,
      pageOrder: page.pageOrder,
      title: page.title,
      content: page.content,
    })));
}

export default function PhotobookPdfExport({ book }: { book: PdfBook }) {
  const [attempt, setAttempt] = useState(0);
  const [loadedImages, setLoadedImages] = useState<string[]>([]);
  const [failedImages, setFailedImages] = useState<string[]>([]);
  const [preparing, setPreparing] = useState(false);
  const [prepared, setPrepared] = useState(false);
  const [layoutMeasured, setLayoutMeasured] = useState(false);
  const [overflowPages, setOverflowPages] = useState<number[]>([]);
  const [lowResolutionImageCount, setLowResolutionImageCount] = useState(0);
  const [message, setMessage] = useState("");
  const pages = useMemo(
    () => [...book.pages].sort((left, right) => left.pageOrder - right.pageOrder),
    [book.pages],
  );
  const images = useMemo(() => pages.flatMap((page) => page.content.elements
    .filter((element) => !(element && typeof element === "object" && "hidden" in element && element.hidden === true))
    .filter((element): element is PdfImage => isPdfElement(element) && element.type === "image")
    .map((image) => ({ key: `${page.id}:${image.id}`, image }))), [pages]);
  const unsupportedCount = pages.reduce((count, page) => count + page.content.elements
    .filter((element) => !(element && typeof element === "object" && "hidden" in element && element.hidden === true))
    .filter((element) => !isPdfElement(element)).length, 0);
  const allImagesLoaded = images.length === loadedImages.length;
  const ready = !preparing && prepared && layoutMeasured && allImagesLoaded && failedImages.length === 0 &&
    unsupportedCount === 0 && overflowPages.length === 0;

  useEffect(() => {
    if (!prepared || !allImagesLoaded || failedImages.length > 0 || layoutMeasured) return;
    const frame = window.requestAnimationFrame(() => {
      const pageNodes = Array.from(document.querySelectorAll<HTMLElement>("[data-pdf-page]"));
      const lowResolution = Array.from(document.querySelectorAll<HTMLImageElement>("[data-pdf-image]"))
        .filter((image) => image.naturalWidth < 1200 || image.naturalHeight < 900).length;
      const measuredNodes = pageNodes.map((page) => {
        const clone = page.cloneNode(true) as HTMLElement;
        clone.classList.add(styles.measurePage);
        clone.dataset.orientation = book.orientation;
        clone.setAttribute("aria-hidden", "true");
        document.body.append(clone);
        return clone;
      });
      const overflowing = measuredNodes.flatMap((page, index) => {
        const childHeight = Array.from(page.children).reduce((total, child) => {
          const position = window.getComputedStyle(child).position;
          return position === "absolute" || position === "fixed"
            ? total
            : total + child.getBoundingClientRect().height;
        }, 0);
        return page.scrollHeight > page.clientHeight + 2 || page.scrollWidth > page.clientWidth + 2 ||
          childHeight > page.clientHeight + 2 ? [index + 1] : [];
      });
      for (const page of measuredNodes) page.remove();
      setOverflowPages(overflowing);
      setLowResolutionImageCount(lowResolution);
      setLayoutMeasured(true);
    });
    return () => window.cancelAnimationFrame(frame);
  }, [allImagesLoaded, book.orientation, failedImages.length, layoutMeasured, prepared]);

  const prepare = async () => {
    if (preparing) return;
    setPreparing(true);
    setPrepared(false);
    setLayoutMeasured(false);
    setOverflowPages([]);
    setLowResolutionImageCount(0);
    setMessage("");
    try {
      const response = await fetch(`/api/photobooks/${encodeURIComponent(book.id)}`, {
        cache: "no-store",
        credentials: "same-origin",
      });
      if (!response.ok) {
        setMessage(response.status === 401 || response.status === 403 || response.status === 404
          ? "Quyền đọc sách đã thay đổi. Không thể tạo PDF từ nội dung này."
          : "Chưa thể kiểm tra quyền và nội dung. Hãy thử lại.");
        return;
      }
      const data = await response.json() as { book?: PdfBook };
      if (!data.book || !samePrintableProjection(book, data.book)) {
        setMessage("Sách hoặc quyền truy cập vừa thay đổi. Tải lại trang trước khi xuất PDF.");
        return;
      }
      setLoadedImages([]);
      setFailedImages([]);
      setAttempt((value) => value + 1);
      setPrepared(true);
      setMessage(images.length > 0
        ? "Đang kiểm tra các ảnh được phép đọc trước khi xuất."
        : "Nội dung được kiểm tra. Có thể lưu thành PDF.");
    } catch {
      setMessage("Mất kết nối khi kiểm tra quyền. Hãy thử lại.");
    } finally {
      setPreparing(false);
    }
  };

  const print = async () => {
    if (!ready) return;
    if (!window.confirm("PDF đã tải xuống là bản sao bên ngoài Our Space và không thể thu hồi khi quyền bị thay đổi. Tiếp tục?")) return;
    setMessage("");
    try {
      const response = await fetch(`/api/photobooks/${encodeURIComponent(book.id)}`, {
        cache: "no-store",
        credentials: "same-origin",
      });
      if (!response.ok) {
        setPrepared(false);
        setMessage("Quyền đọc sách đã thay đổi. Không thể tạo PDF từ nội dung này.");
        return;
      }
      const data = await response.json() as { book?: PdfBook };
      if (!data.book || !samePrintableProjection(book, data.book)) {
        setPrepared(false);
        setMessage("Sách hoặc quyền truy cập vừa thay đổi. Hãy chuẩn bị lại trước khi xuất PDF.");
        return;
      }
      const exportSection = document.querySelector<HTMLElement>("[data-pdf-export]");
      if (!exportSection) {
        setPrepared(false);
        setMessage("Không tìm thấy bản xem trước PDF. Hãy tải lại trang rồi thử lại.");
        return;
      }
      const returnScrollY = window.scrollY;
      const printPath = new Set<HTMLElement>();
      let current: HTMLElement | null = exportSection;
      while (current && current !== document.body) {
        current.classList.add(styles.printAncestor);
        printPath.add(current);
        const parentElement: HTMLElement | null = current.parentElement;
        if (!parentElement) break;
        for (const sibling of parentElement.children) {
          if (sibling instanceof HTMLElement && sibling !== current) {
            sibling.classList.add(styles.printHidden);
            printPath.add(sibling);
          }
        }
        current = parentElement;
      }
      const restorePrintLayout = () => {
        for (const element of printPath) {
          element.classList.remove(styles.printAncestor, styles.printHidden);
        }
        window.scrollTo(0, returnScrollY);
      };
      window.addEventListener("afterprint", restorePrintLayout, { once: true });
      window.scrollTo(0, 0);
      await new Promise<void>((resolve) => window.requestAnimationFrame(() => resolve()));
      window.print();
    } catch {
      setPrepared(false);
      setMessage("Mất kết nối khi xác minh quyền. Không mở tệp PDF; hãy thử lại.");
    }
  };

  return (
    <section className={styles.export} data-pdf-export data-layout-measured={layoutMeasured} data-overflow-pages={overflowPages.join(",")} aria-labelledby="photobook-pdf-heading">
      <div className={styles.controls}>
        <h2 id="photobook-pdf-heading">Lưu photobook thành PDF</h2>
        <p>
          Xuất {book.status === "draft" ? "bản nháp hiện tại bạn được phép sửa" : "ấn bản đã xuất bản bạn được phép đọc"}
          {" "}theo đúng thứ tự trang và khổ {book.orientation === "portrait" ? "dọc" : "ngang"}.
        </p>
        {layoutMeasured && lowResolutionImageCount > 0 && <p className={styles.warning} role="note">Đo được {lowResolutionImageCount} ảnh có kích thước nguồn dưới 1200 × 900 px; ảnh có thể kém sắc nét khi in khổ A4.</p>}
        {layoutMeasured && overflowPages.length > 0 && <p className={styles.warning} role="alert">Nội dung tràn khỏi vùng in trên trang {overflowPages.join(", ")}. Hãy rút gọn nội dung trước khi lưu để tránh mất phần bị cắt.</p>}
        <p role="note">PDF đã tải xuống là bản sao bên ngoài Our Space và không thể thu hồi khi quyền bị thay đổi.</p>
        {unsupportedCount > 0 && <p className={styles.warning} role="alert">Có {unsupportedCount} thành phần chưa được hỗ trợ trong bản xuất. PDF đang bị khóa để tránh âm thầm làm mất nội dung.</p>}
        {failedImages.length > 0 && <p className={styles.warning} role="alert">Không tải được {failedImages.length} ảnh theo quyền hiện tại. Kiểm tra kết nối/quyền rồi chuẩn bị lại; chưa có PDF nào được tạo.</p>}
        <div className={styles.actions}>
          <button type="button" onClick={() => void prepare()} disabled={preparing}>
            {preparing ? "Đang kiểm tra quyền…" : "Kiểm tra và chuẩn bị PDF"}
          </button>
          <button type="button" onClick={() => void print()} disabled={!ready}>
            In / lưu PDF
          </button>
        </div>
        {message && <p className={styles.feedback} role="status">{message}</p>}
        {ready && <p className={styles.feedback} role="status">Đã tải đủ nội dung được phép. Xác nhận lần cuối để mở hộp thoại in/lưu.</p>}
      </div>

      <div
        className={styles.document}
        data-orientation={book.orientation}
        aria-label="Bản xem trước PDF"
      >
        <style>{`@page { size: A4 ${book.orientation}; margin: 12mm; }`}</style>
        {pages.map((page, pageIndex) => (
          <article className={`${styles.page} ${pageIndex === pages.length - 1 ? styles.lastPage : ""}`} style={page.content.background ? { backgroundColor: page.content.background.color } : undefined} data-pdf-page={pageIndex + 1} aria-label={`Trang ${pageIndex + 1}: ${page.title}`} key={page.id}>
            <header className={styles.pageHeader}>
              <p>{book.title}</p>
              <p className={styles.pageTitle}>{page.title}</p>
            </header>
            {page.content.elements.map((raw, elementIndex) => {
              if (raw && typeof raw === "object" && "hidden" in raw && raw.hidden === true) return null;
              if (!isPdfElement(raw)) return null;
              if (raw.type === "text") {
                return <p className={styles.text} style={photobookTypographyStyle(raw.typography)} key={raw.id}>{raw.text}</p>;
              }
              if (raw.type === "sticker") {
                return <span className={styles.sticker} role="img" aria-label={`Sticker ${raw.emoji}`} key={raw.id}>{raw.emoji}</span>;
              }
              if (raw.type === "shape") return null;
              const key = `${page.id}:${raw.id}`;
              return (
                <figure className={styles.image} key={raw.id}>
                  <Image
                    src={pdfSource(raw, attempt)}
                    alt={`Ảnh ${elementIndex + 1} trên trang ${pageIndex + 1}`}
                    loading={prepared ? "eager" : "lazy"}
                    data-pdf-image={`${page.id}:${raw.id}`}
                    width={1200}
                    height={900}
                    unoptimized
                    style={photobookImageCropStyle(parsePhotobookImageCrop(raw.crop))}
                    onLoad={() => setLoadedImages((current) => current.includes(key) ? current : [...current, key])}
                    onError={() => setFailedImages((current) => current.includes(key) ? current : [...current, key])}
                  />
                </figure>
              );
            })}
            {page.content.elements.filter((value): value is PdfShape => isPdfElement(value) && value.type === "shape" && !("hidden" in value && value.hidden === true)).length > 0 && (
              <div className={styles.shapeCanvas} aria-label="Hình trên trang PDF">
                {page.content.elements.filter((value): value is PdfShape => isPdfElement(value) && value.type === "shape" && !("hidden" in value && value.hidden === true)).map((shape) => {
                  const layout = shape.layout ?? { x: 0.4, y: 0.4, width: 0.2, height: 0.2 };
                  return <span key={shape.id} data-pdf-shape={shape.id} style={{
                    left: `${layout.x * 100}%`, top: `${layout.y * 100}%`, width: `${layout.width * 100}%`, height: `${layout.height * 100}%`,
                    backgroundColor: shape.fillColor, border: `${shape.borderWidth}px solid ${shape.borderColor}`,
                    borderRadius: shape.shape === "ellipse" ? "50%" : "0.15rem", opacity: shape.opacity,
                    transform: `rotate(${shape.rotation ?? 0}deg)`,
                  }} />;
                })}
              </div>
            )}
            <footer>{pageIndex + 1} / {pages.length}</footer>
          </article>
        ))}
      </div>
    </section>
  );
}
