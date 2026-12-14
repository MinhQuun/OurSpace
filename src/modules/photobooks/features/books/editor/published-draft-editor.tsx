"use client";

import { useState } from "react";

import styles from "../photobook-shared.module.css";

export default function PhotobookPublishedDraftEditor({
  bookId,
  pageId,
  version,
  title,
  text,
  elementId,
  onSaved,
}: {
  bookId: string;
  pageId: string;
  version: number;
  title: string;
  text: string;
  elementId?: string;
  onSaved: () => Promise<void>;
}) {
  const [pageTitle, setPageTitle] = useState(title);
  const [pageText, setPageText] = useState(text);
  const [saving, setSaving] = useState(false);
  const [error, setError] = useState("");

  const createDraft = async () => {
    if (saving) return;
    setSaving(true);
    setError("");
    try {
      const response = await fetch(
        `/api/photobooks/${encodeURIComponent(bookId)}/pages/${encodeURIComponent(pageId)}`,
        {
          method: "PATCH",
          credentials: "same-origin",
          headers: { "Content-Type": "application/json" },
          body: JSON.stringify({
            commandId: crypto.randomUUID(),
            expectedVersion: version,
            elementId: elementId ?? crypto.randomUUID(),
            title: pageTitle,
            text: pageText,
            confirmed: true,
          }),
        },
      );
      if (!response.ok) {
        setError(
          response.status === 403
            ? "Tài khoản này không có quyền tạo bản nháp."
            : "Chưa thể tạo bản nháp. Hãy tải lại rồi thử lại.",
        );
        return;
      }
      await onSaved();
    } catch {
      setError("Kết nối bị gián đoạn. Tải lại trạng thái trước khi thử lại.");
    } finally {
      setSaving(false);
    }
  };

  return (
    <section className={styles.form} aria-label="Tạo bản nháp từ ấn bản">
      <p className={styles.help}>
        Lưu thay đổi để tạo bản nháp mới; ấn bản đã xuất bản vẫn được giữ
        nguyên.
      </p>
      <label className={styles.field}>
        Tên trang
        <input
          value={pageTitle}
          onChange={(event) => setPageTitle(event.target.value)}
        />
      </label>
      <label className={styles.field}>
        Nội dung chữ
        <textarea
          rows={5}
          value={pageText}
          onChange={(event) => setPageText(event.target.value)}
        />
      </label>
      <button
        className={styles.primaryButton}
        type="button"
        onClick={() => void createDraft()}
        disabled={saving}
      >
        {saving ? "Đang tạo bản nháp…" : "Tạo bản nháp để lưu"}
      </button>
      {error && (
        <p role="alert" className={styles.error}>
          {error}
        </p>
      )}
    </section>
  );
}
