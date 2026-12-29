"use client";

import Link from "next/link";
import { useSearchParams } from "next/navigation";
import { useCallback, useEffect, useRef, useState, type FormEvent } from "react";
import { isSafeInternalHref, parseTargetRef } from "../../sanitize";
import type {
  ActivityFeedItem,
  BackupSnapshotItem,
  CommentRevisionItem,
  ExportJobItem,
  HistoryEventItem,
  SearchCommentItem,
  TrashCommentItem,
} from "../../types";
import InteractionPanel from "../panel/interaction-panel";
import styles from "./interactions-hub.module.css";

type HubTab = "feed" | "search" | "history" | "trash" | "portability";

const MODULE_OPTIONS = ["M01", "M02", "M03", "M04", "M05", "M06", "M07", "M08"];

const eventLabel = (eventType: string) => {
  switch (eventType) {
    case "comment.created":
      return "đã bình luận";
    case "reply.created":
      return "đã trả lời bình luận";
    case "comment.edited":
      return "đã chỉnh sửa bình luận";
    case "comment.deleted":
      return "đã xóa mềm bình luận";
    case "comment.restored":
      return "đã khôi phục bình luận";
    case "reaction.set":
      return "đã thả cảm xúc";
    case "reaction.removed":
      return "đã gỡ cảm xúc";
    default:
      return eventType;
  }
};

export default function InteractionsHub() {
  const params = useSearchParams();
  const deepTarget = parseTargetRef(
    params.get("sourceModule"),
    params.get("targetType"),
    params.get("targetId"),
  );
  const [tab, setTab] = useState<HubTab>("feed");
  const [busy, setBusy] = useState(false);
  const [error, setError] = useState("");
  const [notice, setNotice] = useState("");

  // Feed (CI-08)
  const [feedItems, setFeedItems] = useState<ActivityFeedItem[]>([]);
  const [feedCursor, setFeedCursor] = useState<{
    occurredAt: string;
    id: string;
  } | null>(null);
  const [feedModule, setFeedModule] = useState("");

  // Search (CI-11)
  const [searchQuery, setSearchQuery] = useState("");
  const [searchModule, setSearchModule] = useState("");
  const [searchItems, setSearchItems] = useState<SearchCommentItem[]>([]);
  const [searchTotal, setSearchTotal] = useState<number | null>(null);
  const [searchFacets, setSearchFacets] = useState<Record<string, number>>({});

  // History (CI-12)
  const [historyEvents, setHistoryEvents] = useState<HistoryEventItem[]>([]);
  const [historyRevisions, setHistoryRevisions] = useState<
    CommentRevisionItem[]
  >([]);

  // Trash (CI-14)
  const [trashItems, setTrashItems] = useState<TrashCommentItem[]>([]);

  // Export & Backup
  const [exports, setExports] = useState<ExportJobItem[]>([]);
  const [backups, setBackups] = useState<BackupSnapshotItem[]>([]);
  const loadSeqRef = useRef(0);

  const loadFeed = useCallback(
    async (cursor?: { occurredAt: string; id: string } | null) => {
      const seq = ++loadSeqRef.current;
      setBusy(true);
      setError("");
      try {
        const qs = new URLSearchParams({ limit: "20" });
        if (feedModule) qs.set("sourceModule", feedModule);
        if (cursor) {
          qs.set("cursorOccurredAt", cursor.occurredAt);
          qs.set("cursorId", cursor.id);
        }
        const response = await fetch(
          `/api/couple-interaction/feed?${qs.toString()}`,
          { cache: "no-store" },
        );
        if (seq !== loadSeqRef.current) return;
        if (!response.ok) {
          setError("Không thể tải dòng hoạt động.");
          return;
        }
        const data = await response.json();
        if (seq !== loadSeqRef.current) return;
        const items: ActivityFeedItem[] = Array.isArray(data.items)
          ? data.items
          : [];
        setFeedItems((prev) =>
          cursor
            ? [...prev, ...items.filter((i) => !prev.some((p) => p.id === i.id))]
            : items,
        );
        setFeedCursor(data.nextCursor ?? null);
      } finally {
        if (seq === loadSeqRef.current) setBusy(false);
      }
    },
    [feedModule],
  );

  const runSearch = useCallback(
    async (event?: FormEvent<HTMLFormElement>) => {
      if (event) event.preventDefault();
      setBusy(true);
      setError("");
      try {
        const qs = new URLSearchParams({ q: searchQuery, limit: "20" });
        if (searchModule) qs.set("sourceModule", searchModule);
        const response = await fetch(
          `/api/couple-interaction/search?${qs.toString()}`,
          { cache: "no-store" },
        );
        if (!response.ok) {
          setError("Không thể tìm kiếm bình luận.");
          return;
        }
        const data = await response.json();
        setSearchItems(Array.isArray(data.items) ? data.items : []);
        setSearchTotal(typeof data.total === "number" ? data.total : 0);
        setSearchFacets(data.facets ?? {});
      } finally {
        setBusy(false);
      }
    },
    [searchQuery, searchModule],
  );

  const loadHistory = useCallback(async () => {
    const seq = ++loadSeqRef.current;
    setBusy(true);
    setError("");
    try {
      const response = await fetch("/api/couple-interaction/history", {
        cache: "no-store",
      });
      if (seq !== loadSeqRef.current) return;
      if (!response.ok) {
        setError("Không thể tải lịch sử tương tác.");
        return;
      }
      const data = await response.json();
      if (seq !== loadSeqRef.current) return;
      setHistoryEvents(Array.isArray(data.events) ? data.events : []);
      setHistoryRevisions(Array.isArray(data.revisions) ? data.revisions : []);
    } finally {
      if (seq === loadSeqRef.current) setBusy(false);
    }
  }, []);

  const loadTrash = useCallback(async () => {
    const seq = ++loadSeqRef.current;
    setBusy(true);
    setError("");
    try {
      const response = await fetch("/api/couple-interaction/trash", {
        cache: "no-store",
      });
      if (seq !== loadSeqRef.current) return;
      if (!response.ok) {
        setError("Không thể tải thùng rác bình luận.");
        return;
      }
      const data = await response.json();
      if (seq !== loadSeqRef.current) return;
      setTrashItems(Array.isArray(data.items) ? data.items : []);
    } finally {
      if (seq === loadSeqRef.current) setBusy(false);
    }
  }, []);

  const loadPortability = useCallback(async () => {
    const seq = ++loadSeqRef.current;
    setBusy(true);
    setError("");
    try {
      const [expRes, bakRes] = await Promise.all([
        fetch("/api/couple-interaction/export", { cache: "no-store" }),
        fetch("/api/couple-interaction/backup", { cache: "no-store" }),
      ]);
      if (seq !== loadSeqRef.current) return;
      if (expRes.ok) {
        const data = await expRes.json();
        if (seq !== loadSeqRef.current) return;
        setExports(Array.isArray(data.jobs) ? data.jobs : []);
      }
      if (bakRes.ok) {
        const data = await bakRes.json();
        if (seq !== loadSeqRef.current) return;
        setBackups(Array.isArray(data.snapshots) ? data.snapshots : []);
      }
    } finally {
      if (seq === loadSeqRef.current) setBusy(false);
    }
  }, []);

  useEffect(() => {
    let active = true;
    const run = async () => {
      if (tab === "feed") {
        await loadFeed(null);
      } else if (tab === "history") {
        await loadHistory();
      } else if (tab === "trash") {
        await loadTrash();
      } else if (tab === "portability") {
        await loadPortability();
      }
      if (!active) return;
    };
    void run();
    return () => {
      active = false;
    };
  }, [tab, loadFeed, loadHistory, loadTrash, loadPortability]);

  async function restoreTrashItem(trashId: string) {
    setBusy(true);
    setError("");
    setNotice("");
    try {
      const response = await fetch("/api/couple-interaction/trash", {
        method: "POST",
        headers: {
          "Content-Type": "application/json",
          Origin: window.location.origin,
        },
        body: JSON.stringify({ commandId: crypto.randomUUID(), trashId }),
      });
      if (!response.ok) {
        setError("Không thể khôi phục bình luận (nguồn có thể đã mất quyền hoặc hết hạn 30 ngày).");
        return;
      }
      setNotice("Đã khôi phục bình luận (không gửi lại thông báo mới).");
      await loadTrash();
    } finally {
      setBusy(false);
    }
  }

  async function createExport() {
    setBusy(true);
    setError("");
    setNotice("");
    try {
      const response = await fetch("/api/couple-interaction/export", {
        method: "POST",
        headers: {
          "Content-Type": "application/json",
          Origin: window.location.origin,
        },
        body: JSON.stringify({ commandId: crypto.randomUUID() }),
      });
      if (!response.ok) {
        setError("Không thể tạo bản xuất.");
        return;
      }
      setNotice("Đã tạo bản xuất dữ liệu được phép.");
      await loadPortability();
    } finally {
      setBusy(false);
    }
  }

  async function createBackup() {
    setBusy(true);
    setError("");
    setNotice("");
    try {
      const response = await fetch("/api/couple-interaction/backup", {
        method: "POST",
        headers: {
          "Content-Type": "application/json",
          Origin: window.location.origin,
        },
        body: JSON.stringify({ commandId: crypto.randomUUID() }),
      });
      if (!response.ok) {
        setError("Không thể tạo bản sao lưu chỉ mục.");
        return;
      }
      setNotice("Đã tạo bản sao lưu chỉ mục tương tác.");
      await loadPortability();
    } finally {
      setBusy(false);
    }
  }

  async function restoreBackup(snapshotId: string) {
    setBusy(true);
    setError("");
    setNotice("");
    try {
      const response = await fetch("/api/couple-interaction/backup", {
        method: "POST",
        headers: {
          "Content-Type": "application/json",
          Origin: window.location.origin,
        },
        body: JSON.stringify({
          action: "restore",
          commandId: crypto.randomUUID(),
          snapshotId,
        }),
      });
      if (!response.ok) {
        setError("Không thể khôi phục từ bản sao lưu này.");
        return;
      }
      const data = await response.json();
      setNotice(
        `Đã đối chiếu sao lưu: khôi phục ${data.restored?.restoredCount ?? 0} mục, bỏ qua ${data.restored?.skippedCount ?? 0} mục.`,
      );
    } finally {
      setBusy(false);
    }
  }

  return (
    <main className={styles.page}>
      <header className={styles.header}>
        <p className="eyebrow">M09 · OUR INTERACTIONS</p>
        <h1>Tương tác của chúng mình</h1>
        <p className={styles.status}>
          Dòng hoạt động, tìm kiếm bình luận, lịch sử, thùng rác 30 ngày và xuất
          dữ liệu theo quyền hiện tại. Không có hộp thư chat độc lập.{" "}
          <Link href="/account/notifications" className={styles.link}>
            Mở Trung tâm thông báo &amp; tùy chọn chung (M10)
          </Link>
          .
        </p>
      </header>

      {deepTarget && (
        <section className={styles.card} aria-label="Mục tiêu trực tiếp">
          <h2 style={{ margin: 0, fontSize: "1.05rem" }}>
            Đích tương tác: {deepTarget.sourceModule} / {deepTarget.targetType}
          </h2>
          <InteractionPanel
            sourceModule={deepTarget.sourceModule}
            targetType={deepTarget.targetType}
            targetId={deepTarget.targetId}
            defaultExpanded
          />
        </section>
      )}

      <nav className={styles.tabs} role="tablist" aria-label="Mục tương tác">
        {(
          [
            ["feed", "Hoạt động"],
            ["search", "Tìm kiếm"],
            ["history", "Lịch sử"],
            ["trash", "Đã xóa & Khôi phục"],
            ["portability", "Xuất & Sao lưu"],
          ] as [HubTab, string][]
        ).map(([id, label]) => (
          <button
            key={id}
            type="button"
            role="tab"
            aria-selected={tab === id}
            className={`${styles.tabButton} ${tab === id ? styles.tabActive : ""}`}
            onClick={() => {
              setNotice("");
              setTab(id);
            }}
          >
            {label}
          </button>
        ))}
      </nav>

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

      {tab === "feed" && (
        <section className={styles.card} aria-label="Dòng hoạt động">
          <div className={styles.row}>
            <label htmlFor="m09-feed-module">Phân hệ</label>
            <select
              id="m09-feed-module"
              className={styles.select}
              value={feedModule}
              onChange={(event) => setFeedModule(event.target.value)}
            >
              <option value="">Tất cả phân hệ được phép</option>
              {MODULE_OPTIONS.map((mod) => (
                <option key={mod} value={mod}>
                  {mod}
                </option>
              ))}
            </select>
            <button
              type="button"
              className={styles.button}
              disabled={busy}
              onClick={() => void loadFeed(null)}
            >
              Tải lại
            </button>
          </div>
          {feedItems.length === 0 ? (
            <p className={styles.status} role="status">
              Chưa có hoạt động nào trong phạm vi bạn được phép xem.
            </p>
          ) : (
            <ul className={styles.list}>
              {feedItems.map((item) => (
                <li key={item.id} className={styles.card}>
                  <div>
                    <strong>{item.actorLabel}</strong> {eventLabel(item.eventType)}{" "}
                    trên <strong>{item.safeLabel}</strong> ({item.sourceModule})
                  </div>
                  {item.snippet && (
                    <p className={styles.status}>{item.snippet}</p>
                  )}
                  <div className={styles.row}>
                    <time className={styles.status} dateTime={item.occurredAt}>
                      {new Date(item.occurredAt).toLocaleString("vi-VN")}
                    </time>
                    {isSafeInternalHref(item.linkHref) && (
                      <Link href={item.linkHref} className={styles.link}>
                        Mở nguồn
                      </Link>
                    )}
                  </div>
                </li>
              ))}
            </ul>
          )}
          {feedCursor && (
            <button
              type="button"
              className={styles.button}
              disabled={busy}
              onClick={() => void loadFeed(feedCursor)}
            >
              Tải thêm hoạt động
            </button>
          )}
        </section>
      )}

      {tab === "search" && (
        <section className={styles.card} aria-label="Tìm kiếm bình luận">
          <form className={styles.row} onSubmit={runSearch}>
            <label className="sr-only" htmlFor="m09-search-q">
              Từ khóa tìm kiếm
            </label>
            <input
              id="m09-search-q"
              type="search"
              className={styles.input}
              value={searchQuery}
              onChange={(event) => setSearchQuery(event.target.value)}
              placeholder="Tìm trong bình luận đang hoạt động được phép xem…"
              maxLength={200}
            />
            <select
              aria-label="Lọc phân hệ"
              className={styles.select}
              value={searchModule}
              onChange={(event) => setSearchModule(event.target.value)}
            >
              <option value="">Tất cả phân hệ</option>
              {MODULE_OPTIONS.map((mod) => (
                <option key={mod} value={mod}>
                  {mod}
                </option>
              ))}
            </select>
            <button
              type="submit"
              className={`${styles.button} ${styles.buttonPrimary}`}
              disabled={busy}
            >
              Tìm
            </button>
          </form>
          {searchTotal !== null && (
            <p className={styles.status} role="status">
              Tìm thấy {searchTotal} bình luận được phép xem.{" "}
              {Object.entries(searchFacets)
                .map(([k, v]) => `${k}: ${v}`)
                .join(" · ")}
            </p>
          )}
          <ul className={styles.list}>
            {searchItems.map((item) => (
              <li key={item.id} className={styles.card}>
                <div>
                  <strong>{item.authorLabel}</strong> trên{" "}
                  <strong>{item.safeLabel}</strong> ({item.sourceModule})
                  {item.isEdited && " • Đã chỉnh sửa"}
                </div>
                <p className={styles.status}>{item.snippet}</p>
                {isSafeInternalHref(item.linkHref) && (
                  <Link href={item.linkHref} className={styles.link}>
                    Mở nguồn
                  </Link>
                )}
              </li>
            ))}
          </ul>
        </section>
      )}

      {tab === "history" && (
        <section className={styles.card} aria-label="Lịch sử tương tác">
          {historyEvents.length === 0 ? (
            <p className={styles.status}>Chưa có lịch sử khả dụng.</p>
          ) : (
            <ul className={styles.list}>
              {historyEvents.map((ev) => (
                <li key={ev.id} className={styles.card}>
                  <div>
                    <strong>{ev.actorLabel}</strong> · <code>{ev.action}</code> ·{" "}
                    {ev.safeLabel} ({ev.sourceModule})
                  </div>
                  <p className={styles.status}>
                    Phiên bản: {ev.previousVersion ?? 0} →{" "}
                    {ev.currentVersion ?? 0} ·{" "}
                    {new Date(ev.occurredAt).toLocaleString("vi-VN")}
                  </p>
                </li>
              ))}
            </ul>
          )}
          {historyRevisions.length > 0 && (
            <div className={styles.card}>
              <h3>Phiên bản sửa đổi của bạn</h3>
              <ul className={styles.list}>
                {historyRevisions.map((rev) => (
                  <li key={rev.revision}>
                    v{rev.revision}: {rev.body}
                  </li>
                ))}
              </ul>
            </div>
          )}
        </section>
      )}

      {tab === "trash" && (
        <section className={styles.card} aria-label="Bình luận đã xóa mềm">
          <p className={styles.status}>
            Bình luận đã xóa nằm trong thùng rác 30 ngày đồng bộ với Trung tâm
            thùng rác M10. Khôi phục không phát lại thông báo mới và không cấp
            lại quyền nguồn đã thu hồi.
          </p>
          {trashItems.length === 0 ? (
            <p className={styles.status}>Không có bình luận nào trong thùng rác.</p>
          ) : (
            <ul className={styles.list}>
              {trashItems.map((item) => (
                <li key={item.trashId} className={styles.card}>
                  <div>
                    <strong>{item.safeLabel}</strong> ({item.sourceModule} /{" "}
                    {item.targetType})
                  </div>
                  <p className={styles.status}>
                    Hết hạn:{" "}
                    {new Date(item.expiresAt).toLocaleString("vi-VN")}
                  </p>
                  <button
                    type="button"
                    className={styles.button}
                    disabled={busy || !item.canRestore}
                    onClick={() => void restoreTrashItem(item.trashId)}
                  >
                    {item.canRestore ? "Khôi phục" : "Nguồn không khả dụng"}
                  </button>
                </li>
              ))}
            </ul>
          )}
        </section>
      )}

      {tab === "portability" && (
        <section className={styles.card} aria-label="Xuất và sao lưu">
          <div className={styles.row}>
            <button
              type="button"
              className={`${styles.button} ${styles.buttonPrimary}`}
              disabled={busy}
              onClick={() => void createExport()}
            >
              Tạo bản xuất JSON
            </button>
            <button
              type="button"
              className={styles.button}
              disabled={busy}
              onClick={() => void createBackup()}
            >
              Tạo bản sao lưu chỉ mục
            </button>
          </div>
          <div>
            <h3>Bản xuất được kiểm quyền lại khi tải</h3>
            {exports.length === 0 ? (
              <p className={styles.status}>Chưa có bản xuất nào.</p>
            ) : (
              <ul className={styles.list}>
                {exports.map((job) => (
                  <li key={job.id} className={styles.row}>
                    <span>
                      {job.manifest.commentCount} bình luận ·{" "}
                      {job.manifest.reactionCount} cảm xúc
                    </span>
                    <a
                      className={styles.link}
                      href={`/api/couple-interaction/export?job=${job.id}&download=1`}
                    >
                      Tải JSON
                    </a>
                  </li>
                ))}
              </ul>
            )}
          </div>
          <div>
            <h3>Bản sao lưu chỉ mục</h3>
            {backups.length === 0 ? (
              <p className={styles.status}>Chưa có bản sao lưu nào.</p>
            ) : (
              <ul className={styles.list}>
                {backups.map((snap) => (
                  <li key={snap.id} className={styles.row}>
                    <span>
                      {snap.commentCount} bình luận · {snap.reactionCount} cảm
                      xúc · {snap.settingCount} chế độ
                    </span>
                    <button
                      type="button"
                      className={styles.button}
                      disabled={busy}
                      onClick={() => void restoreBackup(snap.id)}
                    >
                      Khôi phục mục đủ điều kiện
                    </button>
                  </li>
                ))}
              </ul>
            )}
          </div>
        </section>
      )}
    </main>
  );
}
