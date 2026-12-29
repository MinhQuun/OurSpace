"use client";

import { useEffect, useRef, useState, type FormEvent } from "react";
import { normalizeCommentBody } from "../../sanitize";
import type { InteractionSourceModule, MentionCandidate } from "../../types";
import styles from "./interaction-panel.module.css";

function draftStorageKey(
  viewerAccountId: string | undefined,
  sourceModule: InteractionSourceModule,
  targetType: string,
  targetId: string,
  replyToCommentId: string | null,
) {
  return `m09_draft:${viewerAccountId ?? "anon"}:${sourceModule}:${targetType}:${targetId}:${replyToCommentId ?? "root"}`;
}

export default function CommentComposer({
  viewerAccountId,
  sourceModule,
  targetType,
  targetId,
  replyToCommentId = null,
  replyToAuthorLabel = null,
  initialBody = "",
  submitLabel = "Gửi bình luận",
  canMention = true,
  onSubmit,
  onCancel,
}: {
  viewerAccountId?: string;
  sourceModule: InteractionSourceModule;
  targetType: string;
  targetId: string;
  replyToCommentId?: string | null;
  replyToAuthorLabel?: string | null;
  initialBody?: string;
  submitLabel?: string;
  canMention?: boolean;
  onSubmit: (payload: {
    body: string;
    mentionedAccountIds: string[];
    commandId: string;
  }) => Promise<"ok" | "conflict" | "denied" | "network">;
  onCancel?: () => void;
}) {
  const storageKey = draftStorageKey(
    viewerAccountId,
    sourceModule,
    targetType,
    targetId,
    replyToCommentId,
  );
  const [text, setText] = useState(() => {
    if (initialBody) return initialBody;
    if (typeof window === "undefined") return "";
    try {
      return window.sessionStorage.getItem(storageKey) ?? "";
    } catch {
      return "";
    }
  });
  const [candidates, setCandidates] = useState<MentionCandidate[]>([]);
  const [mentions, setMentions] = useState<string[]>([]);
  const [showMentions, setShowMentions] = useState(false);
  const [busy, setBusy] = useState(false);
  const [error, setError] = useState("");
  const [notice, setNotice] = useState("");
  const retryRef = useRef<{ payload: string; commandId: string }>({
    payload: "",
    commandId: "",
  });

  useEffect(() => {
    if (!initialBody && typeof window !== "undefined") {
      try {
        if (text.length > 0) {
          window.sessionStorage.setItem(storageKey, text);
        } else {
          window.sessionStorage.removeItem(storageKey);
        }
      } catch {
        // Ignore storage quota / privacy errors.
      }
    }
  }, [initialBody, storageKey, text]);

  async function loadMentions() {
    if (!canMention) return;
    try {
      const qs = new URLSearchParams({
        sourceModule,
        targetType,
        targetId,
      });
      const response = await fetch(
        `/api/couple-interaction/mentions?${qs.toString()}`,
        { cache: "no-store" },
      );
      if (!response.ok) return;
      const data = await response.json();
      setCandidates(Array.isArray(data.candidates) ? data.candidates : []);
      setShowMentions(true);
    } catch {
      setCandidates([]);
    }
  }

  function handleChange(next: string) {
    setText(next);
    setError("");
    setNotice("");
    if (canMention && /(^|\s)@[^\s]*$/.test(next) && !showMentions) {
      void loadMentions();
    }
  }

  function insertMention(candidate: MentionCandidate) {
    const label = `@${candidate.displayName}`;
    setText((prev) =>
      /(^|\s)@[^\s]*$/.test(prev)
        ? prev.replace(/(^|\s)@[^\s]*$/, `$1${label} `)
        : `${prev}${prev.endsWith(" ") || prev === "" ? "" : " "}${label} `,
    );
    setMentions((prev) =>
      prev.includes(candidate.accountId)
        ? prev
        : [...prev, candidate.accountId],
    );
    setShowMentions(false);
  }

  async function handleSubmit(event: FormEvent<HTMLFormElement>) {
    event.preventDefault();
    if (busy) return;
    const normalized = normalizeCommentBody(text);
    if (!normalized) {
      setError("Bình luận không được để trống hoặc chỉ có khoảng trắng.");
      return;
    }
    const payloadKey = JSON.stringify({
      normalized,
      mentions: [...mentions].sort(),
      replyToCommentId,
    });
    if (retryRef.current.payload !== payloadKey) {
      retryRef.current = {
        payload: payloadKey,
        commandId: crypto.randomUUID(),
      };
    }

    setBusy(true);
    setError("");
    setNotice("Đang gửi…");
    try {
      const outcome = await onSubmit({
        body: normalized,
        mentionedAccountIds: mentions,
        commandId: retryRef.current.commandId,
      });
      if (outcome === "ok") {
        setText("");
        setMentions([]);
        setShowMentions(false);
        retryRef.current = { payload: "", commandId: "" };
        if (typeof window !== "undefined") {
          try {
            window.sessionStorage.removeItem(storageKey);
          } catch {
            // ignore
          }
        }
        setNotice("Đã lưu bình luận.");
      } else if (outcome === "conflict") {
        setNotice("");
        setError(
          "Bình luận đã thay đổi hoặc đã bị xóa ở phiên khác. Vui lòng tải lại.",
        );
      } else if (outcome === "denied") {
        setNotice("");
        setError("Bạn không còn quyền bình luận trên nội dung này.");
        if (typeof window !== "undefined") {
          try {
            window.sessionStorage.removeItem(storageKey);
          } catch {
            // ignore
          }
        }
      } else {
        setNotice("");
        setError(
          "Chưa xác nhận lưu được do lỗi mạng. Nội dung nháp vẫn được giữ lại — bấm Gửi lại để thử an toàn (không tạo trùng).",
        );
      }
    } finally {
      setBusy(false);
    }
  }

  return (
    <form className={styles.composer} onSubmit={handleSubmit}>
      {replyToAuthorLabel && (
        <p className={styles.status}>Đang trả lời {replyToAuthorLabel}</p>
      )}
      <label className="sr-only" htmlFor={`m09-body-${storageKey}`}>
        Nội dung bình luận
      </label>
      <textarea
        id={`m09-body-${storageKey}`}
        className={styles.textarea}
        value={text}
        onChange={(event) => handleChange(event.target.value)}
        placeholder={
          replyToCommentId
            ? "Viết phản hồi…"
            : "Viết bình luận (hỗ trợ emoji, nhiều dòng, liên kết https://)…"
        }
        disabled={busy}
        maxLength={10000}
      />
      {showMentions && (
        <div className={styles.mentionBox} role="listbox" aria-label="Gợi ý nhắc tên">
          {candidates.length === 0 ? (
            <span className={styles.status}>
              Không có người dùng nào đủ quyền xem để nhắc tên.
            </span>
          ) : (
            candidates.map((candidate) => (
              <button
                key={candidate.accountId}
                type="button"
                className={styles.mentionChip}
                role="option"
                aria-selected={mentions.includes(candidate.accountId)}
                onClick={() => insertMention(candidate)}
              >
                @{candidate.displayName}
              </button>
            ))
          )}
        </div>
      )}
      {error && (
        <p className={styles.error} role="alert">
          {error}
        </p>
      )}
      {notice && (
        <p className={styles.status} role="status">
          {notice}
        </p>
      )}
      <div className={styles.actionsRow}>
        <button
          type="submit"
          className={`${styles.button} ${styles.buttonPrimary}`}
          disabled={busy}
        >
          {busy ? "Đang gửi…" : submitLabel}
        </button>
        {canMention && (
          <button
            type="button"
            className={styles.button}
            disabled={busy}
            onClick={() => {
              if (showMentions) {
                setShowMentions(false);
              } else {
                void loadMentions();
              }
            }}
          >
            @ Nhắc tên
          </button>
        )}
        {onCancel && (
          <button
            type="button"
            className={styles.button}
            disabled={busy}
            onClick={onCancel}
          >
            Hủy
          </button>
        )}
      </div>
    </form>
  );
}
