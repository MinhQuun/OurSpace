"use client";

import styles from "./template-library.module.css";
import {
  getPhotobookTemplates,
  templateFitsOrientation,
  type PhotobookTemplate,
  type PhotobookTemplateElement,
} from "./catalog";

type PhotobookTemplateLibraryProps = {
  orientation: "portrait" | "landscape";
  selectedTemplateId: string;
  busy: boolean;
  feedback: string;
  onSelect: (templateId: string) => void;
  onApply: (templateId: string) => void;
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
        <TemplatePreviewElement element={element} key={`${template.id}-${index}`} />
      ))}
      {template.elements.length === 0 ? <span className={styles.blankMark}>Our Space</span> : null}
    </div>
  );
}

function TemplatePreviewElement({ element }: { element: PhotobookTemplateElement }) {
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
  orientation,
  selectedTemplateId,
  busy,
  feedback,
  onSelect,
  onApply,
  onClose,
}: PhotobookTemplateLibraryProps) {
  const templates = getPhotobookTemplates();
  const selected = templates.find((template) => template.id === selectedTemplateId) ?? templates[0];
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
          <button aria-label="Đóng thư viện mẫu" className={styles.closeButton} onClick={onClose} type="button">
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
                  onClick={() => onSelect(template.id)}
                  type="button"
                >
                  <TemplatePreview template={template} />
                  <span className={styles.cardTitle}>{template.name}</span>
                  <span className={styles.cardMeta}>
                    {template.orientation === "either" ? "Dọc và ngang" : `Khổ ${template.orientation === "portrait" ? "dọc" : "ngang"}`}
                    {template.slots > 0 ? ` · ${template.slots} khung ảnh` : " · Trang trắng"}
                  </span>
                  {!compatible ? <span className={styles.incompatible}>Không hợp khổ sách hiện tại</span> : null}
                </button>
              );
            })}
          </div>

          <aside aria-label="Xem trước mẫu đã chọn" className={styles.selectedPreview}>
            <TemplatePreview template={selected} />
            <p className={styles.selectedName}>{selected.name}</p>
            <p>{selected.description}</p>
            {canApply ? (
              <p className={styles.guidance}>
                Khung ảnh là vùng trống. Chọn ảnh từ thư viện M02 sau khi thêm trang.
              </p>
            ) : (
              <p className={styles.incompatible}>
                Mẫu này dành cho khổ {selected.orientation === "portrait" ? "dọc" : "ngang"}. Đổi khổ sách hoặc chọn mẫu khác.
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
            <p aria-live="polite" className={styles.feedback}>{feedback}</p>
          </aside>
        </div>
      </section>
    </div>
  );
}
