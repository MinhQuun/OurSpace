"use client";

import { useState } from "react";
import styles from "./template-library.module.css";
import {
  getPhotobookTemplates,
  templateFitsOrientation,
  type PhotobookTemplate,
  type PhotobookTemplateElement,
} from "./catalog";

type PhotobookTemplateLibraryProps = {
  currentPage: {
    id: string;
    pageOrder: number;
    title: string;
    version: number;
    content: { elements: unknown[] };
  } | null;
  orientation: "portrait" | "landscape";
  selectedTemplateId: string;
  busy: boolean;
  feedback: string;
  onSelect: (templateId: string) => void;
  onApply: (templateId: string) => void;
  onReplaceCurrent: (templateId: string, expectedPageVersion: number) => void;
  onClose: () => void;
};

function TemplatePreview({ template }: { template: PhotobookTemplate }) {
  return (
    <div
      aria-label={`Bản xem trước mẫu ${template.name}`}
      className={`${styles.preview} ${template.orientation === "landscape" ? styles.previewLandscape : ""}`}
      data-testid={`template-preview-${template.id}`}
    >
      {template.elements.map((element, index) => (
        <TemplatePreviewElement
          element={element}
          key={`${template.id}-${index}`}
        />
      ))}
      {template.elements.length === 0 ? (
        <span className={styles.blankMark}>Our Space</span>
      ) : null}
    </div>
  );
}

function TemplatePreviewElement({
  element,
}: {
  element: PhotobookTemplateElement;
}) {
  const layoutStyle = {
    left: `${element.layout.x * 100}%`,
    top: `${element.layout.y * 100}%`,
    width: `${element.layout.width * 100}%`,
    height: `${element.layout.height * 100}%`,
  };

  if (element.type === "shape") {
    return (
      <span
        aria-hidden="true"
        className={styles.shape}
        style={{
          ...layoutStyle,
          backgroundColor: element.fillColor,
          borderColor: element.borderColor,
          borderWidth: `${element.borderWidth ?? 0}px`,
          borderRadius: element.shape === "ellipse" ? "50%" : "0.25rem",
        }}
      />
    );
  }

  return (
    <span
      aria-hidden="true"
      className={styles.text}
      style={{
        ...layoutStyle,
        color: element.typography?.color,
        fontFamily: element.typography?.fontFamily,
        fontSize: `${Math.max(7, (element.typography?.fontSize ?? 16) * 0.42)}px`,
        textAlign: element.typography?.textAlign,
      }}
    >
      {element.text}
    </span>
  );
}

export default function PhotobookTemplateLibrary({
  currentPage,
  orientation,
  selectedTemplateId,
  busy,
  feedback,
  onSelect,
  onApply,
  onReplaceCurrent,
  onClose,
}: PhotobookTemplateLibraryProps) {
  const templates = getPhotobookTemplates();
  const selected =
    templates.find((template) => template.id === selectedTemplateId) ??
    templates[0];
  const [showCurrentPageComparison, setShowCurrentPageComparison] =
    useState(false);
  const [confirmCurrentPageReplacement, setConfirmCurrentPageReplacement] =
    useState(false);
  const currentElements = currentPage?.content.elements ?? [];
  const currentText = currentElements
    .map((element) => element as { type?: unknown; text?: unknown })
    .find(
      (element) => element.type === "text" && typeof element.text === "string",
    )?.text;
  const currentMediaCount = currentElements.filter(
    (element) =>
      typeof element === "object" &&
      element !== null &&
      ["image", "media"].includes(String((element as { type?: unknown }).type)),
  ).length;
  const canApply = templateFitsOrientation(selected, orientation);
  const orientationLabel = orientation === "portrait" ? "dọc" : "ngang";

  return (
    <div className={styles.backdrop}>
      <section
        aria-labelledby="photobook-template-title"
        aria-modal="true"
        className={styles.dialog}
        role="dialog"
      >
        <header className={styles.header}>
          <div>
            <h2 id="photobook-template-title">Thư viện mẫu trang</h2>
            <p>Chọn bố cục phù hợp với khổ sách {orientationLabel}.</p>
          </div>
          <button
            aria-label="Đóng thư viện mẫu"
            className={styles.closeButton}
            onClick={onClose}
            type="button"
          >
            Đóng
          </button>
        </header>

        <div className={styles.content}>
          <div aria-label="Các mẫu trang" className={styles.catalog}>
            {templates.map((template) => {
              const compatible = templateFitsOrientation(template, orientation);
              return (
                <button
                  aria-pressed={selectedTemplateId === template.id}
                  className={`${styles.card} ${selectedTemplateId === template.id ? styles.cardSelected : ""}`}
                  key={template.id}
                  onClick={() => {
                    onSelect(template.id);
                    setShowCurrentPageComparison(false);
                    setConfirmCurrentPageReplacement(false);
                  }}
                  type="button"
                >
                  <TemplatePreview template={template} />
                  <span className={styles.cardTitle}>{template.name}</span>
                  <span className={styles.cardMeta}>
                    {template.orientation === "either"
                      ? "Dọc và ngang"
                      : `Khổ ${template.orientation === "portrait" ? "dọc" : "ngang"}`}
                    {template.slots > 0
                      ? ` · ${template.slots} khung ảnh`
                      : " · Trang trắng"}
                  </span>
                  {!compatible ? (
                    <span className={styles.incompatible}>
                      Không hợp khổ sách hiện tại
                    </span>
                  ) : null}
                </button>
              );
            })}
          </div>

          <aside
            aria-label="Xem trước mẫu đã chọn"
            className={styles.selectedPreview}
          >
            <TemplatePreview template={selected} />
            <p className={styles.selectedName}>{selected.name}</p>
            <p>{selected.description}</p>
            {currentPage ? (
              <button
                aria-expanded={showCurrentPageComparison}
                className={styles.previewCurrentButton}
                onClick={() => setShowCurrentPageComparison((shown) => !shown)}
                type="button"
              >
                {showCurrentPageComparison
                  ? "Ẩn so sánh với trang hiện tại"
                  : "Xem trước thay đổi trên trang hiện tại"}
              </button>
            ) : null}
            {showCurrentPageComparison && currentPage ? (
              <section
                aria-label="So sánh mẫu với trang hiện tại"
                className={styles.comparison}
              >
                <div className={styles.comparisonCard}>
                  <p className={styles.comparisonLabel}>
                    Xem trước Trang {currentPage.pageOrder} sau khi thay
                    template
                  </p>
                  <TemplatePreview template={selected} />
                  <strong>{selected.name}</strong>
                  <p>
                    {selected.slots} khung ảnh trống ·{" "}
                    {
                      selected.elements.filter(
                        (element) => element.type === "text",
                      ).length
                    }{" "}
                    vùng chữ mẫu
                  </p>
                </div>
                <div className={styles.comparisonCard}>
                  <p className={styles.comparisonLabel}>
                    Nội dung hiện có sẽ được lưu để khôi phục
                  </p>
                  <strong>{currentPage.title || "Chưa đặt tên"}</strong>
                  <p>
                    {currentElements.length} lớp ·{" "}
                    {
                      currentElements.filter((element) => {
                        if (!element || typeof element !== "object")
                          return false;
                        return (element as { type?: unknown }).type === "text";
                      }).length
                    }{" "}
                    lớp chữ · {currentMediaCount} ảnh/video
                  </p>
                  <p>
                    {typeof currentText === "string" && currentText.length > 0
                      ? currentText
                      : "Trang hiện tại chưa có lớp chữ."}
                  </p>
                </div>
                <p className={styles.comparisonNotice}>
                  Thay template sẽ gỡ các lớp hiện tại khỏi trang và thu hồi
                  liên kết ảnh trong Photobook. Tệp gốc M02 không bị xóa. Có thể
                  khôi phục toàn bộ nội dung trong 30 ngày nếu quyền truy cập
                  ảnh vẫn còn.
                  {currentMediaCount > selected.slots
                    ? " Template có ít khung ảnh hơn số ảnh hiện tại; các ảnh vượt số khung sẽ nằm trong bản khôi phục."
                    : " Các ảnh hiện tại sẽ nằm trong bản khôi phục; khung ảnh của template bắt đầu trống."}
                </p>
                <label className={styles.replacementConfirm}>
                  <input
                    type="checkbox"
                    checked={confirmCurrentPageReplacement}
                    onChange={(event) =>
                      setConfirmCurrentPageReplacement(event.target.checked)
                    }
                    disabled={busy || !canApply}
                  />
                  Tôi xác nhận thay nội dung trang hiện tại bằng bản xem trước
                  và hiểu rằng nội dung cũ sẽ được lưu để khôi phục trong 30
                  ngày.
                </label>
                <button
                  className={styles.applyButton}
                  type="button"
                  disabled={!canApply || busy || !confirmCurrentPageReplacement}
                  onClick={() =>
                    onReplaceCurrent(selected.id, currentPage.version)
                  }
                >
                  {busy
                    ? "Đang thay template…"
                    : "Thay template trên trang hiện tại"}
                </button>
                <button
                  className={styles.previewCurrentButton}
                  type="button"
                  disabled={busy}
                  onClick={() => {
                    setShowCurrentPageComparison(false);
                    setConfirmCurrentPageReplacement(false);
                  }}
                >
                  Hủy xem trước
                </button>
              </section>
            ) : null}
            {canApply ? (
              <p className={styles.guidance}>
                Khung ảnh là vùng trống. Chọn ảnh từ thư viện M02 sau khi thêm
                trang.
              </p>
            ) : (
              <p className={styles.incompatible}>
                Mẫu này dành cho khổ{" "}
                {selected.orientation === "portrait" ? "dọc" : "ngang"}. Đổi khổ
                sách hoặc chọn mẫu khác.
              </p>
            )}
            <button
              className={styles.applyButton}
              disabled={!canApply || busy}
              onClick={() => onApply(selected.id)}
              type="button"
            >
              {busy ? "Đang thêm trang…" : "Thêm trang mới từ mẫu"}
            </button>
            <p aria-live="polite" className={styles.feedback}>
              {feedback}
            </p>
          </aside>
        </div>
      </section>
    </div>
  );
}
