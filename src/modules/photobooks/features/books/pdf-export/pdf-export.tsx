"use client";

import PdfCanvas from "./pdf-canvas";
import { useEffect, useMemo, useRef, useState } from "react";
import styles from "./pdf-export.module.css";
import type { PhotobookImageCrop } from "../typography";

type PdfImage = {
  id: string;
  type: "image";
  mediaId: string;
  variantId: string | null;
  crop?: PhotobookImageCrop;
};

type PdfText = { id: string; type: "text"; text: string; typography?: unknown };
type PdfSticker = { id: string; type: "sticker"; emoji: string };
type PdfShape = {
  id: string;
  type: "shape";
  shape: "rectangle" | "ellipse";
  fillColor: string;
  borderColor: string;
  borderWidth: number;
  opacity: number;
  rotation?: number;
  layout?: { x: number; y: number; width: number; height: number };
};
type PdfElement = PdfImage | PdfText | PdfSticker | PdfShape;
type PdfPage = {
  id: string;
  pageOrder: number;
  title: string;
  content: {
    elements: unknown[];
    background?: { type: "background"; color: string };
  };
};
type PdfBook = {
  id: string;
  title: string;
  description: string | null;
  orientation: "portrait" | "landscape";
  status: string;
  version: string;
  source: "draft" | "published";
  publicationId: string | null;
  sourceOptions: { draft: boolean; published: boolean };
  pages: PdfPage[];
};
function isPdfElement(value: unknown): value is PdfElement {
  if (!value || typeof value !== "object" || !("type" in value)) return false;
  if (!("id" in value) || typeof value.id !== "string") return false;
  if (value.type === "text")
    return "text" in value && typeof value.text === "string";
  if (value.type === "sticker")
    return "emoji" in value && typeof value.emoji === "string";
  if (value.type === "shape")
    return (
      "shape" in value &&
      (value.shape === "rectangle" || value.shape === "ellipse") &&
      "fillColor" in value &&
      typeof value.fillColor === "string" &&
      /^#[0-9a-fA-F]{6}$/.test(value.fillColor) &&
      "borderColor" in value &&
      typeof value.borderColor === "string" &&
      /^#[0-9a-fA-F]{6}$/.test(value.borderColor) &&
      "borderWidth" in value &&
      typeof value.borderWidth === "number" &&
      value.borderWidth >= 0 &&
      value.borderWidth <= 24 &&
      "opacity" in value &&
      typeof value.opacity === "number" &&
      value.opacity >= 0 &&
      value.opacity <= 1
    );
  return (
    value.type === "image" &&
    "mediaId" in value &&
    typeof value.mediaId === "string" &&
    "variantId" in value &&
    (value.variantId === null || typeof value.variantId === "string")
  );
}

function samePrintableProjection(left: PdfBook, right: PdfBook) {
  return (
    left.id === right.id &&
    left.title === right.title &&
    left.description === right.description &&
    left.orientation === right.orientation &&
    left.status === right.status &&
    left.version === right.version &&
    left.source === right.source &&
    left.publicationId === right.publicationId &&
    JSON.stringify(
      left.pages.map((page) => ({
        id: page.id,
        pageOrder: page.pageOrder,
        title: page.title,
        content: page.content,
      })),
    ) ===
      JSON.stringify(
        right.pages.map((page) => ({
          id: page.id,
          pageOrder: page.pageOrder,
          title: page.title,
          content: page.content,
        })),
      )
  );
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
  const [sourceBook, setSourceBook] = useState(book);
  const [selectedSource, setSelectedSource] = useState(book.source);
  const [printing, setPrinting] = useState(false);
  const [exportStatus, setExportStatus] = useState<"idle" | "preparing" | "ready" | "processing" | "completed" | "failed">("idle");
  const sourceGeneration = useRef(0);
  const sourceBookRef = useRef(book);
  const selectedSourceRef = useRef(book.source);

  useEffect(
    () => () => {
      sourceGeneration.current += 1;
    },
    [],
  );
  const pages = useMemo(
    () =>
      [...sourceBook.pages].sort(
        (left, right) => left.pageOrder - right.pageOrder,
      ),
    [sourceBook.pages],
  );
  const images = useMemo(
    () =>
      pages.flatMap((page) =>
        page.content.elements
          .filter(
            (element) =>
              !(
                element &&
                typeof element === "object" &&
                "hidden" in element &&
                element.hidden === true
              ),
          )
          .filter(
            (element): element is PdfImage =>
              isPdfElement(element) && element.type === "image",
          )
          .map((image) => ({ key: `${page.id}:${image.id}`, image })),
      ),
    [pages],
  );
  const unsupportedCount = pages.reduce(
    (count, page) =>
      count +
      page.content.elements
        .filter(
          (element) =>
            !(
              element &&
              typeof element === "object" &&
              "hidden" in element &&
              element.hidden === true
            ),
        )
        .filter((element) => !isPdfElement(element)).length,
    0,
  );
  const allImagesLoaded = images.length === loadedImages.length;
  const ready =
    !preparing &&
    prepared &&
    layoutMeasured &&
    allImagesLoaded &&
    failedImages.length === 0 &&
    unsupportedCount === 0 &&
    overflowPages.length === 0;

  const validationFailed = prepared && (
    failedImages.length > 0 ||
    (layoutMeasured && (unsupportedCount > 0 || overflowPages.length > 0))
  );
  const displayStatus = validationFailed
    ? "failed"
    : ready && exportStatus === "preparing"
      ? "ready"
      : exportStatus;
  const displayMessage = validationFailed
    ? "Không thể hoàn tất PDF. Khắc phục ảnh lỗi, nội dung chưa hỗ trợ hoặc phần bị tràn rồi chuẩn bị lại."
    : displayStatus === "ready"
      ? "Đã kiểm tra quyền và tải đủ nội dung được phép."
      : message;

  useEffect(() => {
    if (
      !prepared ||
      !allImagesLoaded ||
      failedImages.length > 0 ||
      layoutMeasured
    )
      return;
    const frame = window.requestAnimationFrame(() => {
      const pageNodes = Array.from(
        document.querySelectorAll<HTMLElement>("[data-pdf-page]"),
      );
      const lowResolution = Array.from(
        document.querySelectorAll<HTMLImageElement>("[data-pdf-image]"),
      ).filter(
        (image) => image.naturalWidth < 1200 || image.naturalHeight < 900,
      ).length;
      const measuredNodes = pageNodes.map((page) => {
        const clone = page.cloneNode(true) as HTMLElement;
        clone.classList.add(styles.measurePage);
        clone.dataset.orientation = sourceBook.orientation;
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
        const textOverflow = Array.from(
          page.querySelectorAll<HTMLElement>("[data-pdf-text]"),
        ).some(
          (text) =>
            text.scrollHeight > text.clientHeight + 2 ||
            text.scrollWidth > text.clientWidth + 2,
        );
        const canvas = page.querySelector<HTMLElement>("[data-pdf-canvas]");
        const canvasBounds = canvas?.getBoundingClientRect();
        const layerOverflow =
          canvasBounds &&
          Array.from(
            page.querySelectorAll<HTMLElement>("[data-pdf-element]"),
          ).some((element) => {
            const bounds = element.getBoundingClientRect();
            return (
              bounds.left < canvasBounds.left - 2 ||
              bounds.top < canvasBounds.top - 2 ||
              bounds.right > canvasBounds.right + 2 ||
              bounds.bottom > canvasBounds.bottom + 2
            );
          });
        return textOverflow ||
          layerOverflow ||
          page.scrollHeight > page.clientHeight + 2 ||
          page.scrollWidth > page.clientWidth + 2 ||
          childHeight > page.clientHeight + 2
          ? [index + 1]
          : [];
      });
      for (const page of measuredNodes) page.remove();
      setOverflowPages(overflowing);
      setLowResolutionImageCount(lowResolution);
      setLayoutMeasured(true);
    });
    return () => window.cancelAnimationFrame(frame);
  }, [
    allImagesLoaded,
    sourceBook.orientation,
    failedImages.length,
    layoutMeasured,
    prepared,
  ]);

  const chooseSource = async (nextSource: "draft" | "published") => {
    if (nextSource === selectedSourceRef.current || preparing || printing)
      return;
    const generation = ++sourceGeneration.current;
    selectedSourceRef.current = nextSource;
    setSelectedSource(nextSource);
    setPreparing(true);
    setPrepared(false);
    setLayoutMeasured(false);
    setLoadedImages([]);
    setFailedImages([]);
    setOverflowPages([]);
    setExportStatus("preparing");
    setMessage("");
    try {
      const response = await fetch(
        `/api/photobooks/${encodeURIComponent(book.id)}?source=${nextSource}`,
        { cache: "no-store", credentials: "same-origin" },
      );
      if (!response.ok) {
        if (generation !== sourceGeneration.current) return;
        setExportStatus("failed");
        selectedSourceRef.current = sourceBookRef.current.source;
        setSelectedSource(sourceBookRef.current.source);
        setMessage(
          response.status === 401 ||
            response.status === 403 ||
            response.status === 404
            ? "Ấn bản này không còn được phép đọc."
            : "Chưa thể tải ấn bản đã chọn. Hãy thử lại.",
        );
        return;
      }
      const data = (await response.json()) as { book?: PdfBook };
      if (generation !== sourceGeneration.current) return;
      if (!data.book || data.book.source !== nextSource) {
        setExportStatus("failed");
        selectedSourceRef.current = sourceBookRef.current.source;
        setSelectedSource(sourceBookRef.current.source);
        setMessage("Không thể xác minh ấn bản đã chọn. Hãy tải lại photobook.");
        return;
      }
      sourceBookRef.current = data.book;
      setSourceBook(data.book);
      setExportStatus("idle");
      setAttempt((value) => value + 1);
      setMessage(
        nextSource === "draft"
          ? "Đang xem trước bản nháp hiện tại."
          : "Đang xem trước ấn bản đã xuất bản.",
      );
    } catch {
      if (generation !== sourceGeneration.current) return;
      setExportStatus("failed");
      selectedSourceRef.current = sourceBookRef.current.source;
      setSelectedSource(sourceBookRef.current.source);
      setMessage("Mất kết nối khi tải ấn bản. Hãy thử lại.");
    } finally {
      if (generation === sourceGeneration.current) setPreparing(false);
    }
  };
  const prepare = async () => {
    if (preparing || printing) return;
    const generation = sourceGeneration.current;
    const sourceAtStart = selectedSourceRef.current;
    const bookAtStart = sourceBookRef.current;
    setPreparing(true);
    setExportStatus("preparing");
    setPrepared(false);
    setLayoutMeasured(false);
    setOverflowPages([]);
    setLowResolutionImageCount(0);
    setMessage("Đang kiểm tra quyền và chuẩn bị nguồn PDF đã chọn.");
    try {
      const response = await fetch(
        `/api/photobooks/${encodeURIComponent(bookAtStart.id)}?source=${sourceAtStart}`,
        {
          cache: "no-store",
          credentials: "same-origin",
        },
      );
      if (!response.ok) {
        if (generation !== sourceGeneration.current) return;
        setExportStatus("failed");
        setMessage(
          response.status === 401 ||
            response.status === 403 ||
            response.status === 404
            ? "Quyền đọc sách đã thay đổi. Không thể tạo PDF từ nội dung này."
            : "Chưa thể kiểm tra quyền và nội dung. Hãy thử lại.",
        );
        return;
      }
      const data = (await response.json()) as { book?: PdfBook };
      if (generation !== sourceGeneration.current) return;
      if (!data.book || !samePrintableProjection(bookAtStart, data.book)) {
        setExportStatus("failed");
        setMessage(
          "Sách hoặc quyền truy cập vừa thay đổi. Tải lại trang trước khi xuất PDF.",
        );
        return;
      }
      setLoadedImages([]);
      setFailedImages([]);
      setAttempt((value) => value + 1);
      setPrepared(true);
      setMessage(
        images.length > 0
          ? "Đang kiểm tra các ảnh được phép đọc trước khi xuất."
          : "Nội dung được kiểm tra. Có thể lưu thành PDF.",
      );
    } catch {
      if (generation === sourceGeneration.current) {
        setExportStatus("failed");
        setMessage("Mất kết nối khi kiểm tra quyền. Hãy thử lại.");
      }
    } finally {
      if (generation === sourceGeneration.current) setPreparing(false);
    }
  };

  const print = async () => {
    if (!ready || printing) return;
    if (
      !window.confirm(
        "PDF đã tải xuống là bản sao bên ngoài Our Space và không thể thu hồi khi quyền bị thay đổi. Tiếp tục?",
      )
    )
      return;
    const generation = sourceGeneration.current;
    const sourceAtStart = selectedSourceRef.current;
    const bookAtStart = sourceBookRef.current;
    const sectionAtStart =
      document.querySelector<HTMLElement>("[data-pdf-export]");
    if (!sectionAtStart) {
      setExportStatus("failed");
      setPrepared(false);
      setMessage(
        "Không tìm thấy bản xem trước PDF. Hãy tải lại trang rồi thử lại.",
      );
      return;
    }
    setPrinting(true);
    setExportStatus("processing");
    setMessage("Đang xử lý PDF và mở hộp thoại in/lưu.");
    try {
      const response = await fetch(
        `/api/photobooks/${encodeURIComponent(bookAtStart.id)}?source=${sourceAtStart}`,
        {
          cache: "no-store",
          credentials: "same-origin",
        },
      );
      if (!response.ok) {
        if (generation !== sourceGeneration.current) return;
        setExportStatus("failed");
        setPrepared(false);
        setMessage(
          response.status === 401 ||
            response.status === 403 ||
            response.status === 404
            ? "Quyền đọc sách đã thay đổi. Không thể tạo PDF từ nội dung này."
            : response.status === 429
              ? "Đã gửi quá nhiều yêu cầu. Vui lòng chờ rồi chuẩn bị PDF lại."
              : "Chưa thể kiểm tra quyền và nội dung. Hãy chuẩn bị PDF lại.",
        );
        return;
      }
      const data = (await response.json()) as { book?: PdfBook };
      if (generation !== sourceGeneration.current) return;
      if (!data.book || !samePrintableProjection(bookAtStart, data.book)) {
        setExportStatus("failed");
        setPrepared(false);
        setMessage(
          "Sách hoặc quyền truy cập vừa thay đổi. Hãy chuẩn bị lại trước khi xuất PDF.",
        );
        return;
      }
      const exportSection =
        document.querySelector<HTMLElement>("[data-pdf-export]");
      if (
        generation !== sourceGeneration.current ||
        selectedSourceRef.current !== sourceAtStart ||
        sourceBookRef.current !== bookAtStart ||
        exportSection !== sectionAtStart ||
        exportSection?.dataset.source !== sourceAtStart ||
        exportSection?.dataset.publicationId !==
          (bookAtStart.publicationId ?? "")
      ) {
        if (generation === sourceGeneration.current) {
          setExportStatus("failed");
          setPrepared(false);
          setMessage(
            "Nguồn nội dung đã đổi trong lúc xác minh. Hãy chuẩn bị lại PDF.",
          );
        }
        return;
      }
      if (!exportSection) {
        setExportStatus("failed");
        setPrepared(false);
        setMessage(
          "Không tìm thấy bản xem trước PDF. Hãy tải lại trang rồi thử lại.",
        );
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
      await new Promise<void>((resolve) =>
        window.requestAnimationFrame(() => resolve()),
      );
      const finalExportSection =
        document.querySelector<HTMLElement>("[data-pdf-export]");
      if (
        generation !== sourceGeneration.current ||
        selectedSourceRef.current !== sourceAtStart ||
        sourceBookRef.current !== bookAtStart ||
        finalExportSection !== sectionAtStart ||
        finalExportSection?.dataset.source !== sourceAtStart ||
        finalExportSection?.dataset.publicationId !==
          (bookAtStart.publicationId ?? "")
      ) {
        window.removeEventListener("afterprint", restorePrintLayout);
        restorePrintLayout();
        if (generation === sourceGeneration.current) {
          setExportStatus("failed");
          setPrepared(false);
          setMessage(
            "Nguồn nội dung đã đổi trước khi mở hộp thoại in. Hãy chuẩn bị lại PDF.",
          );
        }
        return;
      }
      window.print();
      setExportStatus("completed");
      setMessage("Đã hoàn tất PDF và gửi nội dung đã chọn đến hộp thoại in/lưu.");
    } catch {
      if (generation === sourceGeneration.current) {
        setExportStatus("failed");
        setPrepared(false);
        setMessage(
          "Mất kết nối khi xác minh quyền. Không mở tệp PDF; hãy thử lại.",
        );
      }
    } finally {
      if (generation === sourceGeneration.current) setPrinting(false);
    }
  };

  return (
    <section
      className={styles.export}
      data-pdf-export
      data-source={sourceBook.source}
      data-publication-id={sourceBook.publicationId ?? ""}
      data-layout-measured={layoutMeasured}
      data-overflow-pages={overflowPages.join(",")}
      aria-labelledby="photobook-pdf-heading"
    >
      <div className={styles.controls}>
        <h2 id="photobook-pdf-heading">Lưu photobook thành PDF</h2>
        {book.sourceOptions.draft && book.sourceOptions.published && (
          <label>
            Nguồn nội dung PDF
            <select
              aria-label="Chọn nguồn nội dung PDF"
              value={selectedSource}
              onChange={(event) =>
                void chooseSource(
                  event.currentTarget.value as "draft" | "published",
                )
              }
              disabled={preparing || printing}
            >
              <option value="draft">Bản nháp hiện tại</option>
              <option value="published">Ấn bản đã xuất bản</option>
            </select>
          </label>
        )}
        <p>
          Xuất{" "}
          {sourceBook.source === "draft"
            ? "bản nháp hiện tại bạn được phép sửa"
            : "ấn bản đã xuất bản bạn được phép đọc"}{" "}
          theo đúng thứ tự trang và khổ{" "}
          {sourceBook.orientation === "portrait" ? "dọc" : "ngang"}.
        </p>
        <p role="note">PDF chỉ bao gồm các trang và ảnh bạn có quyền truy cập.</p>
        {layoutMeasured && lowResolutionImageCount > 0 && (
          <p className={styles.warning} role="note">
            Đo được {lowResolutionImageCount} ảnh có kích thước nguồn dưới 1200
            × 900 px; ảnh có thể kém sắc nét khi in khổ A4.
          </p>
        )}
        {layoutMeasured && overflowPages.length > 0 && (
          <p className={styles.warning} role="alert">
            Nội dung tràn khỏi vùng in trên trang {overflowPages.join(", ")}.
            Hãy rút gọn nội dung trước khi lưu để tránh mất phần bị cắt.
          </p>
        )}
        <p role="note">
          PDF đã tải xuống là bản sao bên ngoài Our Space và không thể thu hồi
          khi quyền bị thay đổi.
        </p>
        {unsupportedCount > 0 && (
          <p className={styles.warning} role="alert">
            Có {unsupportedCount} thành phần chưa được hỗ trợ trong bản xuất.
            PDF đang bị khóa để tránh âm thầm làm mất nội dung.
          </p>
        )}
        {failedImages.length > 0 && (
          <p className={styles.warning} role="alert">
            Không tải được {failedImages.length} ảnh theo quyền hiện tại. Kiểm
            tra kết nối/quyền rồi chuẩn bị lại; chưa có PDF nào được tạo.
          </p>
        )}
        <div className={styles.actions}>
          <button
            type="button"
            onClick={() => void prepare()}
            disabled={preparing || printing}
          >
            {preparing ? "Đang kiểm tra quyền…" : "Kiểm tra và chuẩn bị PDF"}
          </button>
          <button type="button" onClick={() => void print()} disabled={!ready || printing}>
            In / lưu PDF
          </button>
        </div>
        {displayMessage && (
          <p className={styles.feedback} role="status" data-export-status={displayStatus}>
            {displayMessage}
          </p>
        )}
        {displayStatus === "ready" && (
          <p className={styles.feedback} role="status" data-export-status="ready">
            PDF đã sẵn sàng. Xác nhận lần cuối để mở hộp thoại in/lưu.
          </p>
        )}
      </div>

      <div
        className={styles.document}
        data-orientation={sourceBook.orientation}
        aria-label="Bản xem trước PDF"
      >
        <style>{`@page { size: A4 ${sourceBook.orientation}; margin: 12mm; }`}</style>
        {pages.map((page, pageIndex) => (
          <article
            className={`${styles.page} ${pageIndex === pages.length - 1 ? styles.lastPage : ""}`}
            style={
              page.content.background
                ? { backgroundColor: page.content.background.color }
                : undefined
            }
            data-pdf-page={pageIndex + 1}
            aria-label={`Trang ${pageIndex + 1}: ${page.title}`}
            key={page.id}
          >
            <header className={styles.pageHeader}>
              <p>{sourceBook.title}</p>
              <p className={styles.pageTitle}>{page.title}</p>
            </header>
            <PdfCanvas
              pageId={page.id}
              elements={page.content.elements}
              orientation={sourceBook.orientation}
              attempt={attempt}
              prepared={prepared}
              onLoad={(key) =>
                setLoadedImages((current) =>
                  current.includes(key) ? current : [...current, key],
                )
              }
              onError={(key) =>
                setFailedImages((current) =>
                  current.includes(key) ? current : [...current, key],
                )
              }
            />
            <footer>
              {pageIndex + 1} / {pages.length}
            </footer>
          </article>
        ))}
      </div>
    </section>
  );
}
