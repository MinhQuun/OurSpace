"use client";

import PhotobookReaderCanvas from "../reader/page-canvas";
import type { TemplateSlot } from "./template-slots";
import styles from "./simple-slots.module.css";

export default function SimpleSlots({
  slots,
  selectedId,
  disabled,
  elements,
  orientation,
  background,
  onSelect,
}: {
  slots: TemplateSlot[];
  selectedId: string | null;
  disabled: boolean;
  elements: unknown[];
  orientation: "portrait" | "landscape";
  background: unknown;
  onSelect: (id: string) => void;
}) {
  return (
    <div className={styles.layout}>
      <PhotobookReaderCanvas
        elements={elements}
        orientation={orientation}
        background={background}
        transition="simple"
      />
      <div className={styles.slots} role="group" aria-label="Các ô trong mẫu">
        <p className={styles.help}>
          Chọn ô để sửa. Các lớp ngoài mẫu chỉ hiển thị trong chế độ này.
        </p>
        {slots.length === 0 && (
          <p className={styles.help}>
            Trang này chưa có ô mẫu được xác nhận. Mở bố cục nâng cao để chỉnh
            sửa.
          </p>
        )}
        {slots.map((slot) => (
          <button
            className={styles.slot}
            type="button"
            key={slot.id}
            aria-pressed={selectedId === slot.id}
            disabled={disabled || slot.locked || slot.hidden}
            onClick={() => onSelect(slot.id)}
          >
            <strong>{slot.label}</strong>
            <span>
              {slot.hidden
                ? "Đang ẩn"
                : slot.locked
                  ? "Đã khóa"
                  : slot.kind === "text"
                    ? "Sửa chữ"
                    : slot.filled
                      ? "Thay ảnh"
                      : "Chọn ảnh"}
            </span>
          </button>
        ))}
      </div>
    </div>
  );
}
