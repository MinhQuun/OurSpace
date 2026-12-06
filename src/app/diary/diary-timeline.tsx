"use client";

import Link from "next/link";
import { useCallback, useEffect, useRef, useState } from "react";
import styles from "./diary-timeline.module.css";

type DiaryEntry = {
  id: string;
  event_date: string;
  title: string | null;
  body: string;
  status: "draft" | "published" | "archived" | "trashed";
  published_at: string | null;
  created_at: string;
  updated_at: string;
  version: number;
};

type Draft = {
  eventDate: string;
  title: string;
  body: string;
  version: number | null;
  status: DiaryEntry["status"];
};

type RetryCommand = { key: string; commandId: string };

const emptyDraft = (): Draft => ({
  eventDate: "",
  title: "",
  body: "",
  version: null,
  status: "draft",
});

function dateLabel(value: string) {
  const date = new Date(value.slice(0, 10) + "T00:00:00.000Z");
  return new Intl.DateTimeFormat("vi-VN", {
    day: "numeric",
    month: "long",
    year: "numeric",
    timeZone: "UTC",
  }).format(date);
}

function todayInputValue() {
  const now = new Date();
  return [
    now.getFullYear(),
    String(now.getMonth() + 1).padStart(2, "0"),
    String(now.getDate()).padStart(2, "0"),
  ].join("-");
}

function requestError(status: number) {
  if (status === 401) return "Phiên đăng nhập đã hết hạn. Hãy đăng nhập lại để xem nhật ký riêng tư.";
  if (status === 403) return "Tài khoản này không có quyền thực hiện thao tác.";
  if (status === 429) return "Bạn thao tác hơi nhanh. Hãy chờ một chút rồi thử lại.";
  return "Không thể hoàn tất yêu cầu. Dữ liệu đang nhập vẫn được giữ lại.";
}

export default function DiaryTimeline() {
  const [entries, setEntries] = useState<DiaryEntry[]>([]);
  const [selectedId, setSelectedId] = useState<string | null>(null);
  const [draft, setDraft] = useState<Draft>(emptyDraft);
  const [dirty, setDirty] = useState(false);
  const [loading, setLoading] = useState(true);
  const [saving, setSaving] = useState(false);
  const [publishing, setPublishing] = useState(false);
  const [error, setError] = useState("");
  const [message, setMessage] = useState("");
  const [conflict, setConflict] = useState(false);
  const createRetry = useRef<RetryCommand>({ key: "", commandId: "" });
  const updateRetry = useRef<RetryCommand>({ key: "", commandId: "" });

  const refresh = useCallback(async (preferId?: string) => {
    setLoading(true);
    setError("");
    try {
      const response = await fetch("/api/diary", {
        cache: "no-store",
        credentials: "same-origin",
      });
      if (!response.ok) {
        setEntries([]);
        setSelectedId(null);
        setDraft(emptyDraft());
        setError(requestError(response.status));
        return;
      }
      const data: { entries?: DiaryEntry[] } = await response.json();
      const rows = Array.isArray(data.entries) ? data.entries : [];
      setEntries(rows);
      const nextId = preferId ?? selectedId ?? rows[0]?.id ?? null;
      const selected = rows.find((entry) => entry.id === nextId);
      setSelectedId(selected?.id ?? null);
      if (selected) {
        setDraft({
          eventDate: selected.event_date.slice(0, 10),
          title: selected.title ?? "",
          body: selected.body,
          version: selected.version,
          status: selected.status,
        });
        setDirty(false);
        setConflict(false);
      } else if (!nextId) {
        setDraft(emptyDraft());
        setDirty(false);
      }
    } catch {
      setError("Không kết nối được với nhật ký. Vui lòng kiểm tra mạng và thử lại.");
    } finally {
      setLoading(false);
    }
  }, [selectedId]);

  useEffect(() => {
    let active = true;
    void fetch("/api/diary", { cache: "no-store", credentials: "same-origin" })
      .then(async (response) => {
        if (!active) return;
        if (!response.ok) {
          setError(requestError(response.status));
          setEntries([]);
          return;
        }
        const data: { entries?: DiaryEntry[] } = await response.json();
        if (!active) return;
        const rows = Array.isArray(data.entries) ? data.entries : [];
        setEntries(rows);
        const first = rows[0];
        if (first) {
          setSelectedId(first.id);
          setDraft({
            eventDate: first.event_date.slice(0, 10),
            title: first.title ?? "",
            body: first.body,
            version: first.version,
            status: first.status,
          });
        }
      })
      .catch(() => {
        if (active) setError("Không kết nối được với nhật ký. Vui lòng thử tải lại.");
      })
      .finally(() => {
        if (active) setLoading(false);
      });
    return () => {
      active = false;
    };
  }, []);

  function startNewEntry() {
    if (dirty && !window.confirm("Bỏ các thay đổi chưa lưu để viết nhật ký mới?")) return;
    setSelectedId(null);
    setDraft({ ...emptyDraft(), eventDate: todayInputValue() });
    setDirty(false);
    setConflict(false);
    setError("");
    setMessage("");
  }

  function chooseEntry(entry: DiaryEntry) {
    if (entry.id === selectedId) return;
    if (dirty && !window.confirm("Bỏ các thay đổi chưa lưu và mở bài nhật ký khác?")) return;
    setSelectedId(entry.id);
    setDraft({
      eventDate: entry.event_date.slice(0, 10),
      title: entry.title ?? "",
      body: entry.body,
      version: entry.version,
      status: entry.status,
    });
    setDirty(false);
    setConflict(false);
    setError("");
    setMessage("");
  }

  function changeDraft<Key extends keyof Draft>(key: Key, value: Draft[Key]) {
    setDraft((current) => ({ ...current, [key]: value }));
    setDirty(true);
    setMessage("");
    setError("");
  }

  async function persistDraft(): Promise<{ id: string; version: number } | null> {
    if (!draft.eventDate) {
      setError("Chọn ngày sự kiện để lưu nhật ký.");
      return null;
    }
    const payload = {
      eventDate: draft.eventDate,
      title: draft.title.trim() || null,
      body: draft.body,
    };
    const key = JSON.stringify({ id: selectedId, payload, version: draft.version });
    setSaving(true);
    setError("");
    setMessage("");
    try {
      if (!selectedId) {
        if (createRetry.current.key !== key) {
          createRetry.current = { key, commandId: crypto.randomUUID() };
        }
        const response = await fetch("/api/diary", {
          method: "POST",
          credentials: "same-origin",
          headers: { "Content-Type": "application/json" },
          body: JSON.stringify({ ...payload, commandId: createRetry.current.commandId }),
        });
        if (!response.ok) {
          setError(requestError(response.status));
          return null;
        }
        const created: { id: string } = await response.json();
        createRetry.current = { key: "", commandId: "" };
        setSelectedId(created.id);
        setDraft((current) => ({ ...current, version: 1, status: "draft" }));
        setDirty(false);
        await refresh(created.id);
        setMessage("Đã lưu bản nháp riêng tư.");
        return { id: created.id, version: 1 };
      }

      if (updateRetry.current.key !== key) {
        updateRetry.current = { key, commandId: crypto.randomUUID() };
      }
      const response = await fetch("/api/diary/" + encodeURIComponent(selectedId), {
        method: "PATCH",
        credentials: "same-origin",
        headers: { "Content-Type": "application/json" },
        body: JSON.stringify({
          ...payload,
          commandId: updateRetry.current.commandId,
          expectedVersion: draft.version,
        }),
      });
      if (response.status === 409) {
        setConflict(true);
        setError("Nhật ký đã được thay đổi ở phiên khác. Bản bạn đang nhập vẫn được giữ nguyên.");
        return null;
      }
      if (!response.ok) {
        setError(requestError(response.status));
        return null;
      }
      const updated: { version: number } = await response.json();
      setDraft((current) => ({ ...current, version: updated.version }));
      setDirty(false);
      setConflict(false);
      await refresh(selectedId);
      setMessage("Đã lưu nhật ký.");
      return { id: selectedId, version: updated.version };
    } catch {
      setError("Kết nối bị gián đoạn. Bạn có thể thử lại; lệnh lưu sẽ được gửi lại an toàn.");
      return null;
    } finally {
      setSaving(false);
    }
  }

  async function publishEntry() {
    if (!draft.body.trim()) {
      setError("Thêm nội dung chữ trước khi xuất bản nhật ký.");
      return;
    }
    const saved = dirty
      ? await persistDraft()
      : selectedId && draft.version
        ? { id: selectedId, version: draft.version }
        : await persistDraft();
    if (!saved) return;
    setPublishing(true);
    setError("");
    setMessage("");
    try {
      const response = await fetch("/api/diary/" + encodeURIComponent(saved.id) + "/publish", {
        method: "POST",
        credentials: "same-origin",
        headers: { "Content-Type": "application/json" },
        body: JSON.stringify({
          commandId: crypto.randomUUID(),
          expectedVersion: saved.version,
        }),
      });
      if (response.status === 409) {
        setConflict(true);
        setError("Nhật ký đã thay đổi ở phiên khác. Bản bạn đang nhập vẫn được giữ nguyên.");
        return;
      }
      if (!response.ok) {
        setError(response.status === 400
          ? "Nhật ký cần có nội dung hợp lệ trước khi xuất bản."
          : requestError(response.status));
        return;
      }
      const published: { version: number } = await response.json();
      setDraft((current) => ({ ...current, status: "published", version: published.version }));
      setDirty(false);
      await refresh(saved.id);
      setMessage("Nhật ký đã được xuất bản.");
    } catch {
      setError("Kết nối bị gián đoạn. Hãy tải lại trạng thái trước khi xuất bản lại.");
    } finally {
      setPublishing(false);
    }
  }

  async function reloadAfterConflict() {
    if (!selectedId) return;
    if (!window.confirm("Tải nội dung mới từ máy chủ và bỏ phần sửa chưa lưu ở thiết bị này?")) return;
    setLoading(true);
    setError("");
    try {
      const response = await fetch("/api/diary/" + encodeURIComponent(selectedId), {
        cache: "no-store",
        credentials: "same-origin",
      });
      if (!response.ok) {
        setError(requestError(response.status));
        return;
      }
      const data: { entry: DiaryEntry } = await response.json();
      const entry = data.entry;
      setEntries((current) => current.map((item) => item.id === entry.id ? entry : item));
      setDraft({
        eventDate: entry.event_date.slice(0, 10),
        title: entry.title ?? "",
        body: entry.body,
        version: entry.version,
        status: entry.status,
      });
      setDirty(false);
      setConflict(false);
      setMessage("Đã tải nội dung mới từ máy chủ.");
    } catch {
      setError("Không thể tải phiên bản mới. Bản bạn đang nhập vẫn được giữ nguyên.");
    } finally {
      setLoading(false);
    }
  }

  const selected = entries.find((entry) => entry.id === selectedId);

  return (
    <div className={styles.shell}>
      <header className={styles.hero}>
        <p className={styles.eyebrow}>OUR SPACE · M01</p>
        <div className={styles.heroRow}>
          <div>
            <h1>Nhật ký của chúng mình</h1>
            <p className={styles.lede}>Ghi lại câu chuyện theo ngày nó đã xảy ra. Mỗi bài bắt đầu ở chế độ riêng tư.</p>
          </div>
          <span className={styles.privacy}><span aria-hidden="true">🔒</span> Riêng tư</span>
        </div>
        <nav className={styles.navLinks} aria-label="Điều hướng M01">
          <Link href="/photobooks">Photobook</Link>
          <Link href="/">Trang chủ</Link>
        </nav>
      </header>

      <div className={styles.workspace}>
        <section className={styles.timeline} aria-labelledby="timeline-title" aria-busy={loading}>
          <div className={styles.timelineHeading}>
            <div>
              <p className={styles.kicker}>NHỮNG NGÀY ĐÁNG NHỚ</p>
              <h2 id="timeline-title">Dòng thời gian</h2>
            </div>
            <button className={styles.newButton} type="button" onClick={startNewEntry}>
              <span aria-hidden="true">＋</span> Viết bài mới
            </button>
          </div>
          {loading && entries.length === 0 ? (
            <p className={styles.empty} role="status">Đang tải nhật ký…</p>
          ) : error.startsWith("Phiên đăng nhập") && entries.length === 0 ? (
            <div className={styles.empty} role="alert">
              <h3>Nhật ký này chỉ dành cho bạn</h3>
              <p>{error}</p>
              <Link href="/account">Đăng nhập hoặc kiểm tra tài khoản</Link>
            </div>
          ) : entries.length === 0 ? (
            <div className={styles.empty}>
              <span className={styles.emptyIcon} aria-hidden="true">✳</span>
              <h3>Chưa có câu chuyện nào</h3>
              <p>Chọn ngày kỷ niệm để bắt đầu bài viết đầu tiên của bạn.</p>
              <button type="button" onClick={startNewEntry}>Viết nhật ký đầu tiên</button>
            </div>
          ) : (
            <ol className={styles.entryList}>
              {entries.map((entry) => (
                <li key={entry.id}>
                  <button
                    type="button"
                    className={entry.id === selectedId ? styles.activeEntry : styles.entryButton}
                    aria-current={entry.id === selectedId ? "true" : undefined}
                    onClick={() => chooseEntry(entry)}
                  >
                    <span className={styles.dateMark} aria-hidden="true">✳</span>
                    <span className={styles.entryCopy}>
                      <span className={styles.entryDate}>{dateLabel(entry.event_date)}</span>
                      <span className={styles.entryTitle}>{entry.title || "Nhật ký không tiêu đề"}</span>
                      <span className={styles.entryPreview}>{entry.body.trim() || "Bản nháp chưa có nội dung"}</span>
                    </span>
                    <span className={styles.entryStatus}>{entry.status === "published" ? "Đã xuất bản" : "Bản nháp"}</span>
                  </button>
                </li>
              ))}
            </ol>
          )}
        </section>

        <section className={styles.editor} aria-labelledby="editor-title" aria-busy={saving || publishing}>
          <div className={styles.editorHeading}>
            <div>
              <p className={styles.kicker}>{selected ? "CÂU CHUYỆN CỦA BẠN" : "BẮT ĐẦU TỪ MỘT NGÀY"}</p>
              <h2 id="editor-title">{selected ? "Chỉnh sửa nhật ký" : "Viết nhật ký"}</h2>
            </div>
            {selected && <span className={styles.version}>Phiên bản {selected.version}</span>}
          </div>

          <form onSubmit={(event) => { event.preventDefault(); void persistDraft(); }}>
            <label className={styles.field} htmlFor="diary-event-date">
              Ngày sự kiện <span aria-hidden="true">*</span>
              <input
                id="diary-event-date"
                type="date"
                required
                value={draft.eventDate}
                onChange={(event) => changeDraft("eventDate", event.target.value)}
              />
              <small>Đây là ngày kỷ niệm xảy ra, độc lập với ngày bạn viết bài.</small>
            </label>
            <label className={styles.field} htmlFor="diary-title">
              Tiêu đề <span className={styles.optional}>(không bắt buộc)</span>
              <input
                id="diary-title"
                type="text"
                maxLength={300}
                value={draft.title}
                onChange={(event) => changeDraft("title", event.target.value)}
                placeholder="Một ngày thật đặc biệt"
              />
            </label>
            <label className={styles.field} htmlFor="diary-body">
              Câu chuyện <span className={styles.optional}>(bắt buộc để xuất bản)</span>
              <textarea
                id="diary-body"
                rows={12}
                maxLength={20_000}
                value={draft.body}
                onChange={(event) => changeDraft("body", event.target.value)}
                placeholder="Viết điều bạn muốn nhớ về ngày này…"
              />
              <small>{draft.body.length.toLocaleString("vi-VN")} / 20.000 ký tự</small>
            </label>

            <div className={styles.formFooter}>
              <p className={styles.privacyNote}>🔒 Chỉ bạn có thể đọc bài này.</p>
              <div className={styles.actions}>
                <button className={styles.saveButton} type="submit" disabled={saving || publishing || conflict || (!dirty && Boolean(selected))}>
                  {saving ? "Đang lưu…" : dirty || !selected ? "Lưu bản nháp" : "Đã lưu"}
                </button>
                {draft.status !== "published" && (
                  <button
                    className={styles.publishButton}
                    type="button"
                    disabled={saving || publishing || conflict || !draft.body.trim()}
                    onClick={() => void publishEntry()}
                  >
                    {publishing ? "Đang xuất bản…" : "Xuất bản"}
                  </button>
                )}
              </div>
            </div>
          </form>

          {error && (
            <div className={styles.error} role="alert">
              <p>{error}</p>
              {conflict && selectedId ? (
                <button type="button" onClick={() => void reloadAfterConflict()}>
                  Tải phiên bản mới từ máy chủ
                </button>
              ) : (
                <button type="button" onClick={() => void refresh(selectedId ?? undefined)}>Tải lại nhật ký</button>
              )}
            </div>
          )}
          {message && <p className={styles.success} role="status">{message}</p>}
        </section>
      </div>
    </div>
  );
}
