"use client";

import Link from "next/link";
import Image from "next/image";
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

type DiaryCursor = { eventDate: string; id: string };
type DiaryMediaLink = {
  id: string;
  media_id: string;
  variant_id: string | null;
  media_title: string;
  mime_type: string;
};
type PickerVariant = { id: string; mimeType: string };
type PickerMedia = {
  id: string;
  title: string;
  mimeType: string;
  variants: PickerVariant[];
};

type SnapshotBook = {
  id: string;
  title: string;
  status: string;
  version: string;
};
type SnapshotPage = {
  id: string;
  pageOrder: number;
  title: string;
  version: number;
  accessMode?: "inherited" | "private";
  canManage?: boolean;
};
type SnapshotBookDetail = {
  id: string;
  title: string;
  status: string;
  version: string;
  can_edit: boolean;
  pages: SnapshotPage[];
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
  if (status === 401)
    return "Phiên đăng nhập đã hết hạn. Hãy đăng nhập lại để xem nhật ký riêng tư.";
  if (status === 403) return "Tài khoản này không có quyền thực hiện thao tác.";
  if (status === 429)
    return "Bạn thao tác hơi nhanh. Hãy chờ một chút rồi thử lại.";
  return "Không thể hoàn tất yêu cầu. Dữ liệu đang nhập vẫn được giữ lại.";
}

export default function DiaryTimeline() {
  const [entries, setEntries] = useState<DiaryEntry[]>([]);
  const [nextCursor, setNextCursor] = useState<DiaryCursor | null>(null);
  const [loadingMoreEntries, setLoadingMoreEntries] = useState(false);
  const [selectedId, setSelectedId] = useState<string | null>(null);
  const [draft, setDraft] = useState<Draft>(emptyDraft);
  const [dirty, setDirty] = useState(false);
  const [loading, setLoading] = useState(true);
  const [saving, setSaving] = useState(false);
  const [publishing, setPublishing] = useState(false);
  const [mediaLinks, setMediaLinks] = useState<DiaryMediaLink[]>([]);
  const [mediaEntryId, setMediaEntryId] = useState<string | null>(null);
  const [media, setMedia] = useState<PickerMedia[]>([]);
  const [mediaQuery, setMediaQuery] = useState("");
  const [mediaCursor, setMediaCursor] = useState<string | null>(null);
  const [mediaLoaded, setMediaLoaded] = useState(false);
  const [mediaLoading, setMediaLoading] = useState(false);
  const [mediaBusy, setMediaBusy] = useState(false);
  const [mediaError, setMediaError] = useState("");
  const [unavailableMedia, setUnavailableMedia] = useState<string[]>([]);
  const mediaRetry = useRef<{ key: string; commandId: string }>({
    key: "",
    commandId: "",
  });
  const unlinkRetry = useRef<{ key: string; commandId: string }>({
    key: "",
    commandId: "",
  });
  const [error, setError] = useState("");
  const [message, setMessage] = useState("");
  const [conflict, setConflict] = useState(false);
  const createRetry = useRef<RetryCommand>({ key: "", commandId: "" });
  const updateRetry = useRef<RetryCommand>({ key: "", commandId: "" });
  const [snapshotTarget, setSnapshotTarget] = useState<{
    bookId: string;
    pageId: string;
  } | null>(null);

  const [snapshotOpen, setSnapshotOpen] = useState(false);
  const [snapshotBooks, setSnapshotBooks] = useState<SnapshotBook[]>([]);
  const [snapshotBookId, setSnapshotBookId] = useState("");
  const [snapshotBook, setSnapshotBook] = useState<SnapshotBookDetail | null>(
    null,
  );
  const [snapshotPageId, setSnapshotPageId] = useState("");
  const [snapshotMediaIds, setSnapshotMediaIds] = useState<string[]>([]);
  const [snapshotConfirmed, setSnapshotConfirmed] = useState(false);
  const [snapshotLoading, setSnapshotLoading] = useState(false);
  const [snapshotBusy, setSnapshotBusy] = useState(false);
  const [snapshotMessage, setSnapshotMessage] = useState("");
  const snapshotRetry = useRef<RetryCommand>({ key: "", commandId: "" });

  async function loadDiaryMedia(entryId: string) {
    try {
      const response = await fetch(
        `/api/diary/${encodeURIComponent(entryId)}/media`,
        {
          cache: "no-store",
          credentials: "same-origin",
        },
      );
      if (!response.ok) {
        setMediaLinks([]);
        setMediaError(
          response.status === 403
            ? "Quyền đọc ảnh đã thay đổi. Hãy tải lại nhật ký."
            : "Chưa thể tải ảnh đính kèm của nhật ký.",
        );
        return;
      }
      const data = (await response.json()) as { media?: DiaryMediaLink[] };
      setMediaLinks(Array.isArray(data.media) ? data.media : []);
      setMediaEntryId(entryId);
      setMediaError("");
    } catch {
      setMediaLinks([]);
      setMediaError("Kết nối bị gián đoạn khi tải ảnh đính kèm.");
    }
  }

  const refresh = useCallback(
    async (preferId?: string) => {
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
        const data: {
          entries?: DiaryEntry[];
          nextCursor?: DiaryCursor | null;
        } = await response.json();
        const rows = Array.isArray(data.entries) ? data.entries : [];
        setEntries(rows);
        setNextCursor(data.nextCursor ?? null);
        const nextId = preferId ?? selectedId ?? rows[0]?.id ?? null;
        const selected = rows.find((entry) => entry.id === nextId);
        setSelectedId(selected?.id ?? null);
        if (selected) {
          await loadDiaryMedia(selected.id);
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
        setError(
          "Không kết nối được với nhật ký. Vui lòng kiểm tra mạng và thử lại.",
        );
      } finally {
        setLoading(false);
      }
    },
    [selectedId],
  );

  async function loadMoreEntries() {
    const cursor = nextCursor;
    if (!cursor || loadingMoreEntries) return;
    setLoadingMoreEntries(true);
    setError("");
    try {
      const params = new URLSearchParams({
        beforeEventDate: cursor.eventDate,
        beforeId: cursor.id,
      });
      const response = await fetch(`/api/diary?${params}`, {
        cache: "no-store",
        credentials: "same-origin",
      });
      if (!response.ok) {
        setError(requestError(response.status));
        return;
      }
      const data: { entries?: DiaryEntry[]; nextCursor?: DiaryCursor | null } =
        await response.json();
      const rows = Array.isArray(data.entries) ? data.entries : [];
      setEntries((current) => {
        const known = new Set(current.map((entry) => entry.id));
        return [...current, ...rows.filter((entry) => !known.has(entry.id))];
      });
      setNextCursor(data.nextCursor ?? null);
    } catch {
      setError(
        "Không kết nối được để tải thêm nhật ký. Các mục đang xem vẫn được giữ lại.",
      );
    } finally {
      setLoadingMoreEntries(false);
    }
  }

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
        const data: {
          entries?: DiaryEntry[];
          nextCursor?: DiaryCursor | null;
        } = await response.json();
        if (!active) return;
        const rows = Array.isArray(data.entries) ? data.entries : [];
        setEntries(rows);
        setNextCursor(data.nextCursor ?? null);
        const first = rows[0];
        if (first) {
          setSelectedId(first.id);
          void loadDiaryMedia(first.id);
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
        if (active)
          setError("Không kết nối được với nhật ký. Vui lòng thử tải lại.");
      })
      .finally(() => {
        if (active) setLoading(false);
      });
    return () => {
      active = false;
    };
  }, []);

  function startNewEntry() {
    if (
      dirty &&
      !window.confirm("Bỏ các thay đổi chưa lưu để viết nhật ký mới?")
    )
      return;
    setSelectedId(null);
    setDraft({ ...emptyDraft(), eventDate: todayInputValue() });
    setDirty(false);
    setConflict(false);
    setError("");
    setMessage("");
  }

  function chooseEntry(entry: DiaryEntry) {
    if (entry.id === selectedId) return;
    if (
      dirty &&
      !window.confirm("Bỏ các thay đổi chưa lưu và mở bài nhật ký khác?")
    )
      return;
    setSelectedId(entry.id);
    setSnapshotOpen(false);
    setSnapshotConfirmed(false);
    setSnapshotMediaIds([]);
    setSnapshotTarget(null);
    void loadDiaryMedia(entry.id);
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

  async function persistDraft(): Promise<{
    id: string;
    version: number;
  } | null> {
    if (!draft.eventDate) {
      setError("Chọn ngày sự kiện để lưu nhật ký.");
      return null;
    }
    const payload = {
      eventDate: draft.eventDate,
      title: draft.title.trim() || null,
      body: draft.body,
    };
    const key = JSON.stringify({
      id: selectedId,
      payload,
      version: draft.version,
    });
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
          body: JSON.stringify({
            ...payload,
            commandId: createRetry.current.commandId,
          }),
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
      const response = await fetch(
        "/api/diary/" + encodeURIComponent(selectedId),
        {
          method: "PATCH",
          credentials: "same-origin",
          headers: { "Content-Type": "application/json" },
          body: JSON.stringify({
            ...payload,
            commandId: updateRetry.current.commandId,
            expectedVersion: draft.version,
          }),
        },
      );
      if (response.status === 409) {
        setConflict(true);
        setError(
          "Nhật ký đã được thay đổi ở phiên khác. Bản bạn đang nhập vẫn được giữ nguyên.",
        );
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
      setError(
        "Kết nối bị gián đoạn. Bạn có thể thử lại; lệnh lưu sẽ được gửi lại an toàn.",
      );
      return null;
    } finally {
      setSaving(false);
    }
  }

  async function publishEntry() {
    if (!draft.body.trim() && currentMediaLinks.length === 0) {
      setError(
        "Thêm nội dung chữ hoặc ảnh từ thư viện trước khi xuất bản nhật ký.",
      );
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
      const response = await fetch(
        "/api/diary/" + encodeURIComponent(saved.id) + "/publish",
        {
          method: "POST",
          credentials: "same-origin",
          headers: { "Content-Type": "application/json" },
          body: JSON.stringify({
            commandId: crypto.randomUUID(),
            expectedVersion: saved.version,
          }),
        },
      );
      if (response.status === 409) {
        setConflict(true);
        setError(
          "Nhật ký đã thay đổi ở phiên khác. Bản bạn đang nhập vẫn được giữ nguyên.",
        );
        return;
      }
      if (!response.ok) {
        setError(
          response.status === 400
            ? "Nhật ký cần có nội dung hợp lệ trước khi xuất bản."
            : requestError(response.status),
        );
        return;
      }
      const published: { version: number } = await response.json();
      setDraft((current) => ({
        ...current,
        status: "published",
        version: published.version,
      }));
      setDirty(false);
      await refresh(saved.id);
      setMessage("Nhật ký đã được xuất bản.");
    } catch {
      setError(
        "Kết nối bị gián đoạn. Hãy tải lại trạng thái trước khi xuất bản lại.",
      );
    } finally {
      setPublishing(false);
    }
  }

  async function reloadAfterConflict() {
    if (!selectedId) return;
    if (
      !window.confirm(
        "Tải nội dung mới từ máy chủ và bỏ phần sửa chưa lưu ở thiết bị này?",
      )
    )
      return;
    setLoading(true);
    setError("");
    try {
      const response = await fetch(
        "/api/diary/" + encodeURIComponent(selectedId),
        {
          cache: "no-store",
          credentials: "same-origin",
        },
      );
      if (!response.ok) {
        setError(requestError(response.status));
        return;
      }
      const data: { entry: DiaryEntry } = await response.json();
      const entry = data.entry;
      setEntries((current) =>
        current.map((item) => (item.id === entry.id ? entry : item)),
      );
      await loadDiaryMedia(entry.id);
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
      setError(
        "Không thể tải phiên bản mới. Bản bạn đang nhập vẫn được giữ nguyên.",
      );
    } finally {
      setLoading(false);
    }
  }

  const selected = entries.find((entry) => entry.id === selectedId);
  const currentMediaLinks = mediaEntryId === selectedId ? mediaLinks : [];

  async function loadSnapshotBooks() {
    setSnapshotLoading(true);
    setSnapshotMessage("");
    try {
      const response = await fetch("/api/photobooks", {
        cache: "no-store",
        credentials: "same-origin",
      });
      if (!response.ok) throw new Error("books");
      const data = (await response.json()) as { books?: SnapshotBook[] };
      setSnapshotBooks(Array.isArray(data.books) ? data.books : []);
      setSnapshotBookId("");
      setSnapshotBook(null);
      setSnapshotPageId("");
      setSnapshotTarget(null);
      setSnapshotConfirmed(false);
      setSnapshotMediaIds([]);
      setSnapshotOpen(true);
    } catch {
      setSnapshotMessage("Chưa thể tải danh sách photobook. Hãy thử tải lại.");
    } finally {
      setSnapshotLoading(false);
    }
  }

  async function loadSnapshotBook(bookId: string) {
    setSnapshotBookId(bookId);
    setSnapshotBook(null);
    setSnapshotPageId("");
    setSnapshotTarget(null);
    setSnapshotConfirmed(false);
    setSnapshotMessage("");
    if (!bookId) return;
    setSnapshotLoading(true);
    try {
      const response = await fetch(
        `/api/photobooks/${encodeURIComponent(bookId)}`,
        { cache: "no-store", credentials: "same-origin" },
      );
      if (!response.ok) throw new Error("book");
      const data = (await response.json()) as { book?: SnapshotBookDetail };
      const book = data.book;
      if (!book?.can_edit) {
        setSnapshotMessage(
          "Photobook này không cho phép chỉnh sửa từ tài khoản hiện tại.",
        );
        return;
      }
      const editablePages = book.pages.filter(
        (page) => page.canManage === true,
      );
      setSnapshotBook({ ...book, pages: editablePages });
      setSnapshotPageId(editablePages[0]?.id ?? "");
      if (editablePages.length === 0)
        setSnapshotMessage(
          "Không có trang mà tài khoản này được phép chỉnh sửa.",
        );
    } catch {
      setSnapshotMessage(
        "Chưa thể tải các trang có quyền chỉnh sửa của photobook.",
      );
    } finally {
      setSnapshotLoading(false);
    }
  }

  async function createDiarySnapshot() {
    if (
      !selected ||
      dirty ||
      conflict ||
      !snapshotBook ||
      !snapshotPageId ||
      !snapshotConfirmed ||
      snapshotBusy
    )
      return;
    const page = snapshotBook.pages.find((item) => item.id === snapshotPageId);
    if (!page) return;
    const mediaUsageIds = snapshotMediaIds
      .filter((id) => currentMediaLinks.some((item) => item.id === id))
      .sort();
    const key = [
      selected.id,
      selected.version,
      snapshotBook.id,
      page.id,
      page.version,
      ...mediaUsageIds,
    ].join(":");
    const commandId =
      snapshotRetry.current.key === key
        ? snapshotRetry.current.commandId
        : crypto.randomUUID();
    snapshotRetry.current = { key, commandId };
    setSnapshotBusy(true);
    setSnapshotMessage("");
    try {
      const response = await fetch(
        `/api/diary/${encodeURIComponent(selected.id)}/snapshot`,
        {
          method: "POST",
          credentials: "same-origin",
          headers: { "Content-Type": "application/json" },
          body: JSON.stringify({
            commandId,
            expectedEntryVersion: selected.version,
            bookId: snapshotBook.id,
            pageId: page.id,
            expectedPageVersion: page.version,
            mediaUsageIds,
            confirmedSharedSnapshot: true,
          }),
        },
      );
      if (!response.ok) {
        setSnapshotMessage(
          response.status === 409
            ? "Nhật ký hoặc trang đã thay đổi. Tải lại cả hai trước khi chèn snapshot."
            : response.status === 403
              ? "Không thể chèn snapshot: kiểm tra quyền sửa trang và quyền đọc các ảnh đã chọn."
              : "Chưa thể chèn snapshot. Nội dung nhật ký và trang vẫn được giữ nguyên.",
        );
        return;
      }
      const result = (await response.json()) as {
        snapshotId: string;
        pageVersion: number;
      };
      setSnapshotTarget({ bookId: snapshotBook.id, pageId: page.id });
      setSnapshotMessage(
        `Đã chèn bản sao độc lập vào trang (phiên bản ${result.pageVersion}). Nhật ký gốc vẫn riêng tư.`,
      );
      setSnapshotBook((current) =>
        current
          ? {
              ...current,
              pages: current.pages.map((item) =>
                item.id === page.id
                  ? { ...item, version: result.pageVersion }
                  : item,
              ),
            }
          : current,
      );
      snapshotRetry.current = { key: "", commandId: "" };
      setSnapshotConfirmed(false);
    } catch {
      setSnapshotMessage(
        "Kết nối bị gián đoạn. Thử lại bằng cùng yêu cầu để xác nhận trạng thái đã lưu.",
      );
    } finally {
      setSnapshotBusy(false);
    }
  }

  async function loadPicker(next = false) {
    if (mediaLoading) return;
    setMediaLoading(true);
    setMediaError("");
    try {
      const params = new URLSearchParams();
      if (mediaQuery.trim()) params.set("q", mediaQuery.trim());
      if (next && mediaCursor) params.set("after", mediaCursor);
      const response = await fetch(`/api/media/picker?${params}`, {
        cache: "no-store",
        credentials: "same-origin",
      });
      if (!response.ok) {
        setMediaError(
          response.status === 401 || response.status === 403
            ? "Phiên đăng nhập hoặc quyền đọc thư viện đã thay đổi."
            : "Chưa thể tải thư viện ảnh. Hãy thử lại.",
        );
        return;
      }
      const data = (await response.json()) as {
        media?: PickerMedia[];
        nextCursor?: string | null;
      };
      setMedia((current) =>
        next ? [...current, ...(data.media ?? [])] : (data.media ?? []),
      );
      setMediaCursor(data.nextCursor ?? null);
      setMediaLoaded(true);
    } catch {
      setMediaError("Kết nối bị gián đoạn khi tải thư viện ảnh.");
    } finally {
      setMediaLoading(false);
    }
  }

  async function attachDiaryMedia(
    item: PickerMedia,
    variant: PickerVariant | null,
  ) {
    if (mediaBusy) return;
    let entryId = selectedId;
    let version = draft.version;
    if (!entryId || dirty) {
      const saved = await persistDraft();
      if (!saved) return;
      entryId = saved.id;
      version = saved.version;
    }
    if (!entryId || !version) return;
    const key = JSON.stringify({
      entryId,
      version,
      mediaId: item.id,
      variantId: variant?.id ?? null,
    });
    if (mediaRetry.current.key !== key)
      mediaRetry.current = { key, commandId: crypto.randomUUID() };
    setMediaBusy(true);
    setMediaError("");
    try {
      const response = await fetch(
        `/api/diary/${encodeURIComponent(entryId)}/media`,
        {
          method: "POST",
          credentials: "same-origin",
          headers: { "Content-Type": "application/json" },
          body: JSON.stringify({
            commandId: mediaRetry.current.commandId,
            expectedVersion: version,
            mediaId: item.id,
            variantId: variant?.id ?? null,
          }),
        },
      );
      if (!response.ok) {
        if (response.status === 409) {
          setConflict(true);
          setError(
            "Nhật ký đã thay đổi ở phiên khác. Bản bạn đang nhập vẫn được giữ nguyên.",
          );
        } else {
          setMediaError(
            response.status === 403
              ? "Bạn không còn quyền đọc ảnh này."
              : "Chưa thể đính kèm ảnh. Hãy thử lại.",
          );
        }
        return;
      }
      const result = (await response.json()) as { version: number };
      mediaRetry.current = { key: "", commandId: "" };
      setSelectedId(entryId);
      setDraft((current) => ({
        ...current,
        version: result.version,
        status: current.status,
      }));
      setEntries((current) =>
        current.map((entry) =>
          entry.id === entryId ? { ...entry, version: result.version } : entry,
        ),
      );
      await loadDiaryMedia(entryId);
      setMediaError("Đã đính kèm ảnh vào nhật ký.");
    } catch {
      setMediaError(
        "Kết nối gián đoạn. Thử lại cùng thao tác để gửi lệnh an toàn.",
      );
    } finally {
      setMediaBusy(false);
    }
  }

  async function unlinkDiaryMedia(link: DiaryMediaLink) {
    if (!selectedId || !draft.version || mediaBusy) return;
    if (
      !window.confirm(
        "Gỡ ảnh khỏi bài nhật ký? Ảnh và tệp gốc trong thư viện sẽ được giữ lại.",
      )
    )
      return;
    const entryId = selectedId;
    let version = draft.version;
    if (dirty) {
      const saved = await persistDraft();
      if (!saved) return;
      version = saved.version;
    }
    const key = JSON.stringify({ entryId, version, usageId: link.id });
    if (unlinkRetry.current.key !== key)
      unlinkRetry.current = { key, commandId: crypto.randomUUID() };
    setMediaBusy(true);
    setMediaError("");
    try {
      const response = await fetch(
        `/api/diary/${encodeURIComponent(entryId)}/media`,
        {
          method: "DELETE",
          credentials: "same-origin",
          headers: { "Content-Type": "application/json" },
          body: JSON.stringify({
            commandId: unlinkRetry.current.commandId,
            expectedVersion: version,
            usageId: link.id,
          }),
        },
      );
      if (!response.ok) {
        if (response.status === 409) {
          setConflict(true);
          setError(
            "Nhật ký đã thay đổi ở phiên khác. Bản bạn đang nhập vẫn được giữ nguyên.",
          );
        } else {
          setMediaError(
            response.status === 403
              ? "Bạn không còn quyền gỡ ảnh khỏi nhật ký."
              : "Chưa thể gỡ ảnh. Hãy tải lại trạng thái rồi thử lại.",
          );
        }
        return;
      }
      const result = (await response.json()) as { version: number };
      unlinkRetry.current = { key: "", commandId: "" };
      setDraft((current) => ({ ...current, version: result.version }));
      setEntries((current) =>
        current.map((entry) =>
          entry.id === entryId ? { ...entry, version: result.version } : entry,
        ),
      );
      await loadDiaryMedia(entryId);
      setMediaError("Đã gỡ liên kết; ảnh gốc vẫn ở thư viện.");
    } catch {
      setMediaError(
        "Kết nối gián đoạn. Tải lại trạng thái nhật ký trước khi thử lại.",
      );
    } finally {
      setMediaBusy(false);
    }
  }

  return (
    <div className={styles.shell}>
      <header className={styles.hero}>
        <p className={styles.eyebrow}>OUR SPACE · M01</p>
        <div className={styles.heroRow}>
          <div>
            <h1>Nhật ký của chúng mình</h1>
            <p className={styles.lede}>
              Ghi lại câu chuyện theo ngày nó đã xảy ra. Mỗi bài bắt đầu ở chế
              độ riêng tư.
            </p>
          </div>
          <span className={styles.privacy}>
            <span aria-hidden="true">🔒</span> Riêng tư
          </span>
        </div>
        <nav className={styles.navLinks} aria-label="Điều hướng M01">
          <Link href="/photobooks">Photobook</Link>
          <Link href="/">Trang chủ</Link>
        </nav>
      </header>

      <div className={styles.workspace}>
        <section
          className={styles.timeline}
          aria-labelledby="timeline-title"
          aria-busy={loading}
        >
          <div className={styles.timelineHeading}>
            <div>
              <p className={styles.kicker}>NHỮNG NGÀY ĐÁNG NHỚ</p>
              <h2 id="timeline-title">Dòng thời gian</h2>
            </div>
            <button
              className={styles.newButton}
              type="button"
              onClick={startNewEntry}
            >
              <span aria-hidden="true">＋</span> Viết bài mới
            </button>
          </div>
          {loading && entries.length === 0 ? (
            <p className={styles.empty} role="status">
              Đang tải nhật ký…
            </p>
          ) : error.startsWith("Phiên đăng nhập") && entries.length === 0 ? (
            <div className={styles.empty} role="alert">
              <h3>Nhật ký này chỉ dành cho bạn</h3>
              <p>{error}</p>
              <Link href="/account">Đăng nhập hoặc kiểm tra tài khoản</Link>
            </div>
          ) : entries.length === 0 ? (
            <div className={styles.empty}>
              <span className={styles.emptyIcon} aria-hidden="true">
                ✳
              </span>
              <h3>Chưa có câu chuyện nào</h3>
              <p>Chọn ngày kỷ niệm để bắt đầu bài viết đầu tiên của bạn.</p>
              <button type="button" onClick={startNewEntry}>
                Viết nhật ký đầu tiên
              </button>
            </div>
          ) : (
            <ol className={styles.entryList}>
              {entries.map((entry) => (
                <li key={entry.id}>
                  <button
                    type="button"
                    className={
                      entry.id === selectedId
                        ? styles.activeEntry
                        : styles.entryButton
                    }
                    aria-current={entry.id === selectedId ? "true" : undefined}
                    onClick={() => chooseEntry(entry)}
                  >
                    <span className={styles.dateMark} aria-hidden="true">
                      ✳
                    </span>
                    <span className={styles.entryCopy}>
                      <span className={styles.entryDate}>
                        {dateLabel(entry.event_date)}
                      </span>
                      <span className={styles.entryTitle}>
                        {entry.title || "Nhật ký không tiêu đề"}
                      </span>
                      <span className={styles.entryPreview}>
                        {entry.body.trim() || "Bản nháp chưa có nội dung"}
                      </span>
                    </span>
                    <span className={styles.entryStatus}>
                      {entry.status === "published"
                        ? "Đã xuất bản"
                        : "Bản nháp"}
                    </span>
                  </button>
                </li>
              ))}
            </ol>
          )}
          {nextCursor && (
            <button
              type="button"
              onClick={() => void loadMoreEntries()}
              disabled={loadingMoreEntries || loading}
            >
              {loadingMoreEntries ? "Đang tải thêm…" : "Tải nhật ký cũ hơn"}
            </button>
          )}
        </section>

        <section
          className={styles.editor}
          aria-labelledby="editor-title"
          aria-busy={saving || publishing}
        >
          <div className={styles.editorHeading}>
            <div>
              <p className={styles.kicker}>
                {selected ? "CÂU CHUYỆN CỦA BẠN" : "BẮT ĐẦU TỪ MỘT NGÀY"}
              </p>
              <h2 id="editor-title">
                {selected ? "Chỉnh sửa nhật ký" : "Viết nhật ký"}
              </h2>
            </div>
            {selected && (
              <span className={styles.version}>
                Phiên bản {selected.version}
              </span>
            )}
          </div>

          <form
            onSubmit={(event) => {
              event.preventDefault();
              void persistDraft();
            }}
          >
            <label className={styles.field} htmlFor="diary-event-date">
              Ngày sự kiện <span aria-hidden="true">*</span>
              <input
                id="diary-event-date"
                type="date"
                required
                value={draft.eventDate}
                onChange={(event) =>
                  changeDraft("eventDate", event.target.value)
                }
              />
              <small>
                Đây là ngày kỷ niệm xảy ra, độc lập với ngày bạn viết bài.
              </small>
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
              Câu chuyện{" "}
              <span className={styles.optional}>
                (có thể xuất bản cùng ảnh)
              </span>
              <textarea
                id="diary-body"
                rows={12}
                maxLength={20_000}
                value={draft.body}
                onChange={(event) => changeDraft("body", event.target.value)}
                placeholder="Viết điều bạn muốn nhớ về ngày này…"
              />
              <small>
                {draft.body.length.toLocaleString("vi-VN")} / 20.000 ký tự
              </small>
            </label>

            <section
              className={styles.mediaSection}
              aria-label="Ảnh trong nhật ký"
            >
              <div className={styles.mediaHeading}>
                <div>
                  <h3>Ảnh đính kèm</h3>
                  <p>
                    Ảnh vẫn được bảo vệ theo quyền truy cập hiện tại của thư
                    viện.
                  </p>
                </div>
              </div>
              {selectedId && currentMediaLinks.length > 0 && (
                <ul className={styles.diaryMediaGrid}>
                  {currentMediaLinks.map((link) => {
                    const unavailable = unavailableMedia.includes(link.id);
                    const src = link.variant_id
                      ? `/api/media/variants/${encodeURIComponent(link.variant_id)}`
                      : `/api/media/preview/${encodeURIComponent(link.media_id)}`;
                    return (
                      <li key={link.id}>
                        {unavailable ? (
                          <p role="status">
                            Ảnh không còn khả dụng hoặc quyền đọc đã thay đổi.
                          </p>
                        ) : (
                          <Image
                            src={src}
                            alt={link.media_title || "Ảnh trong nhật ký"}
                            fill
                            unoptimized
                            loading="lazy"
                            onError={() =>
                              setUnavailableMedia((current) =>
                                current.includes(link.id)
                                  ? current
                                  : [...current, link.id],
                              )
                            }
                          />
                        )}
                        {selected?.status === "published" &&
                        !draft.body.trim() &&
                        currentMediaLinks.length === 1 ? (
                          <span className={styles.keepMedia}>
                            Ảnh cần thiết để giữ bài đã xuất bản
                          </span>
                        ) : (
                          <button
                            type="button"
                            onClick={() => void unlinkDiaryMedia(link)}
                            disabled={mediaBusy || conflict}
                          >
                            {mediaBusy ? "Đang gỡ…" : "Gỡ ảnh"}
                          </button>
                        )}
                      </li>
                    );
                  })}
                </ul>
              )}
              {mediaError && (
                <p
                  className={
                    mediaError.startsWith("Đã ")
                      ? styles.success
                      : styles.mediaError
                  }
                  role="status"
                >
                  {mediaError}
                </p>
              )}
              {selectedId ? (
                <details
                  className={styles.mediaPicker}
                  onToggle={(event) => {
                    if (
                      event.currentTarget.open &&
                      !mediaLoaded &&
                      !mediaLoading
                    )
                      void loadPicker();
                  }}
                >
                  <summary>Chọn ảnh từ thư viện</summary>
                  <p>
                    Chỉ ảnh bạn hiện có quyền đọc mới xuất hiện. Đính kèm không
                    tạo bản sao; gỡ ảnh chỉ bỏ liên kết khỏi nhật ký.
                  </p>
                  <div className={styles.mediaSearch}>
                    <label htmlFor="diary-media-search">
                      Tìm trong thư viện
                    </label>
                    <input
                      id="diary-media-search"
                      value={mediaQuery}
                      maxLength={120}
                      onChange={(event) => setMediaQuery(event.target.value)}
                    />
                    <button
                      type="button"
                      onClick={() => {
                        setMediaCursor(null);
                        setMedia([]);
                        void loadPicker();
                      }}
                      disabled={mediaLoading}
                      aria-busy={mediaLoading}
                    >
                      Tìm ảnh
                    </button>
                  </div>
                  {mediaLoaded && media.length === 0 && (
                    <p>Không có ảnh phù hợp.</p>
                  )}
                  <ul className={styles.pickerGrid}>
                    {media.map((item) => {
                      const variant =
                        item.variants.find((candidate) =>
                          candidate.mimeType.startsWith("image/"),
                        ) ?? null;
                      const isImage = item.mimeType.startsWith("image/");
                      return (
                        <li key={item.id}>
                          {isImage ? (
                            <div className={styles.pickerPreview}>
                              <Image
                                src={
                                  variant
                                    ? `/api/media/variants/${encodeURIComponent(variant.id)}`
                                    : `/api/media/preview/${encodeURIComponent(item.id)}`
                                }
                                alt=""
                                fill
                                unoptimized
                                loading="lazy"
                              />
                            </div>
                          ) : (
                            <div className={styles.pickerPreview}>
                              Định dạng không hỗ trợ đính kèm
                            </div>
                          )}
                          <strong>{item.title || "Ảnh chưa đặt tên"}</strong>
                          <small>{item.mimeType}</small>
                          <button
                            type="button"
                            onClick={() =>
                              isImage && void attachDiaryMedia(item, variant)
                            }
                            disabled={!isImage || mediaBusy || conflict}
                          >
                            {mediaBusy ? "Đang đính kèm…" : "Đính kèm ảnh"}
                          </button>
                        </li>
                      );
                    })}
                  </ul>
                  {mediaCursor && (
                    <button
                      type="button"
                      onClick={() => void loadPicker(true)}
                      disabled={mediaLoading}
                    >
                      {mediaLoading ? "Đang tải…" : "Tải thêm ảnh"}
                    </button>
                  )}
                </details>
              ) : (
                <p>Lưu bản nháp trước để đính kèm ảnh từ thư viện.</p>
              )}
            </section>

            <div className={styles.formFooter}>
              <p className={styles.privacyNote}>
                🔒 Chỉ bạn có thể đọc bài này.
              </p>
              <div className={styles.actions}>
                <button
                  className={styles.saveButton}
                  type="submit"
                  disabled={
                    saving ||
                    publishing ||
                    conflict ||
                    (!dirty && Boolean(selected))
                  }
                >
                  {saving
                    ? "Đang lưu…"
                    : dirty || !selected
                      ? "Lưu bản nháp"
                      : "Đã lưu"}
                </button>
                {draft.status !== "published" && (
                  <button
                    className={styles.publishButton}
                    type="button"
                    disabled={
                      saving ||
                      publishing ||
                      conflict ||
                      (!draft.body.trim() && currentMediaLinks.length === 0)
                    }
                    onClick={() => void publishEntry()}
                  >
                    {publishing ? "Đang xuất bản…" : "Xuất bản"}
                  </button>
                )}
              </div>
            </div>
          </form>

          {selected && (
            <section
              className={styles.mediaSection}
              aria-labelledby="diary-snapshot-title"
            >
              <div className={styles.mediaHeading}>
                <div>
                  <h3 id="diary-snapshot-title">Đưa nhật ký vào photobook</h3>
                  <p>
                    Chèn bản sao độc lập. Sửa hoặc xóa nhật ký gốc sẽ không làm
                    đổi nội dung trong sách.
                  </p>
                </div>
              </div>
              {!snapshotOpen ? (
                <button
                  type="button"
                  onClick={() => void loadSnapshotBooks()}
                  disabled={snapshotLoading || dirty || conflict}
                >
                  {snapshotLoading
                    ? "Đang tải photobook…"
                    : "Thêm vào photobook"}
                </button>
              ) : (
                <div className={styles.mediaPicker}>
                  {dirty && (
                    <p role="alert">
                      Lưu thay đổi nhật ký trước khi tạo snapshot để không bỏ
                      sót nội dung mới.
                    </p>
                  )}
                  <label className={styles.field} htmlFor="diary-snapshot-book">
                    Photobook
                    <select
                      id="diary-snapshot-book"
                      value={snapshotBookId}
                      onChange={(event) =>
                        void loadSnapshotBook(event.target.value)
                      }
                      disabled={snapshotLoading || snapshotBusy}
                    >
                      <option value="">Chọn photobook</option>
                      {snapshotBooks.map((book) => (
                        <option key={book.id} value={book.id}>
                          {book.title} · {book.status}
                        </option>
                      ))}
                    </select>
                  </label>
                  {snapshotBook && (
                    <>
                      <label
                        className={styles.field}
                        htmlFor="diary-snapshot-page"
                      >
                        Trang có quyền chỉnh sửa
                        <select
                          id="diary-snapshot-page"
                          value={snapshotPageId}
                          onChange={(event) => {
                            setSnapshotPageId(event.target.value);
                            setSnapshotTarget(null);
                            setSnapshotConfirmed(false);
                          }}
                          disabled={snapshotBusy}
                        >
                          {snapshotBook.pages.map((page) => (
                            <option key={page.id} value={page.id}>
                              Trang {page.pageOrder}:{" "}
                              {page.title || "Chưa đặt tên"}
                              {page.accessMode === "private"
                                ? " · Riêng tư"
                                : ""}
                            </option>
                          ))}
                        </select>
                      </label>
                      {currentMediaLinks.length > 0 && (
                        <fieldset className={styles.orientation}>
                          <legend>
                            Ảnh sẽ được chèn cùng snapshot (tùy chọn)
                          </legend>
                          {currentMediaLinks.map((link) => (
                            <label key={link.id}>
                              <input
                                type="checkbox"
                                checked={snapshotMediaIds.includes(link.id)}
                                onChange={(event) => {
                                  setSnapshotMediaIds((current) =>
                                    event.target.checked
                                      ? [...new Set([...current, link.id])]
                                      : current.filter((id) => id !== link.id),
                                  );
                                  setSnapshotConfirmed(false);
                                }}
                                disabled={snapshotBusy}
                              />
                              {link.media_title || "Ảnh không tên"}
                            </label>
                          ))}
                          <p>
                            Ảnh chỉ được chèn nếu người đọc trang đích hiện cũng
                            có quyền đọc ảnh trong M02.
                          </p>
                        </fieldset>
                      )}
                      <label className={styles.field}>
                        <span>
                          <input
                            type="checkbox"
                            checked={snapshotConfirmed}
                            onChange={(event) =>
                              setSnapshotConfirmed(event.target.checked)
                            }
                            disabled={snapshotBusy}
                          />{" "}
                          Tôi xác nhận chỉ bản sao đã chọn có thể được nhìn thấy
                          theo quyền trang/photobook; nhật ký gốc và quyền riêng
                          tư của nó không thay đổi.
                        </span>
                      </label>
                      <button
                        type="button"
                        onClick={() => void createDiarySnapshot()}
                        disabled={
                          snapshotBusy ||
                          snapshotLoading ||
                          dirty ||
                          conflict ||
                          !snapshotPageId ||
                          !snapshotConfirmed
                        }
                      >
                        {snapshotBusy
                          ? "Đang chèn snapshot…"
                          : "Xác nhận chèn bản sao"}
                      </button>
                    </>
                  )}
                  {snapshotLoading && (
                    <p role="status">
                      Đang tải các photobook có thể chỉnh sửa…
                    </p>
                  )}
                  {snapshotMessage && <p role="status">{snapshotMessage}</p>}
                  {snapshotTarget && (
                    <Link
                      href={`/photobooks/${encodeURIComponent(snapshotTarget.bookId)}`}
                    >
                      Mở photobook đã nhận snapshot
                    </Link>
                  )}
                </div>
              )}
            </section>
          )}

          {error && (
            <div className={styles.error} role="alert">
              <p>{error}</p>
              {conflict && selectedId ? (
                <button
                  type="button"
                  onClick={() => void reloadAfterConflict()}
                >
                  Tải phiên bản mới từ máy chủ
                </button>
              ) : (
                <button
                  type="button"
                  onClick={() => void refresh(selectedId ?? undefined)}
                >
                  Tải lại nhật ký
                </button>
              )}
            </div>
          )}
          {message && (
            <p className={styles.success} role="status">
              {message}
            </p>
          )}
        </section>
      </div>
    </div>
  );
}
