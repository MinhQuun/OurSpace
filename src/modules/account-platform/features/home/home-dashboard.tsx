"use client";

import styles from "./home.module.css";
import Link from "next/link";
import { useCallback, useEffect, useRef, useState } from "react";
import { usePreferences } from "../preference-runtime";

type WidgetId =
  | "couple_summary"
  | "upcoming_events"
  | "recent_memories"
  | "goals_progress"
  | "unread_notifications";

type WidgetPref = {
  id: WidgetId;
  enabled: boolean;
};

type HomeDashboardData = {
  preferences: {
    version: number;
    widgets: WidgetPref[];
  };
  spaceState: "active" | "disconnecting" | "frozen" | null;
  coupleSummary: {
    spaceId: string | null;
    spaceState: string | null;
    title?: string | null;
    accent?: string | null;
    hasCoverMedia?: boolean;
    coverMediaRef?: string | null;
    coverMediaAccessible?: boolean;
    anniversaryId?: string | null;
    anniversaryName?: string | null;
    anniversaryDate?: string | null;
    anniversaryTimezone?: string | null;
    anniversaryFeb29Policy?: string | null;
  } | null;
  upcomingEvents: {
    totalCount: number;
    items: Array<{
      id: string;
      title: string;
      category: string;
      status: string;
      isAllDay: boolean;
      startDate: string;
      endDate: string | null;
      startAt: string | null;
      timeZone: string | null;
    }>;
  } | null;
  recentMemories: {
    totalCount: number;
    items: Array<{
      id: string;
      kind: "photobook" | "diary" | "moment";
      module: "M01" | "M08";
      title: string;
      status: string;
      updatedAt: string;
      href: string;
    }>;
  } | null;
  goalsProgress: {
    activeCount: number;
    completedCount: number;
    items: Array<{
      id: string;
      title: string;
      state: string;
      method: string;
      currentValue: number | null;
      unavailable?: boolean;
      target: number | null;
      unit: string | null;
      outcomeMet: boolean | null;
      deadlineDate: string | null;
    }>;
  } | null;
  unreadNotifications: {
    unreadCount: number;
    items: Array<{
      id: string;
      notificationType: string;
      sourceModule: string | null;
      titleKey: string | null;
      linkHref: string | null;
      priority: string;
      createdAt: string;
    }>;
  } | null;
};

const WIDGET_LABELS: Record<WidgetId, string> = {
  couple_summary: "Không gian chung",
  upcoming_events: "Sự kiện sắp tới",
  recent_memories: "Kỷ niệm gần đây",
  goals_progress: "Tiến độ mục tiêu",
  unread_notifications: "Thông báo chưa đọc",
};

const MEMORY_LABELS: Record<"photobook" | "diary" | "moment", string> = {
  photobook: "Photobook",
  diary: "Nhật ký",
  moment: "Khoảnh khắc",
};

const safeHref = (href: string | null): string =>
  href && /^\/(?!\/)[a-zA-Z0-9/_-]+$/.test(href)
    ? href
    : "/account/notifications";

function formatCalendarDate(isoDate: string): string {
  const m = /^(\d{4})-(\d{2})-(\d{2})$/.exec(isoDate);
  return m ? `${m[3]}/${m[2]}/${m[1]}` : isoDate;
}

export default function HomeDashboard({ accountId }: { accountId: string }) {
  const { formatDateTime } = usePreferences();
  const [dashboard, setDashboard] = useState<HomeDashboardData | null>(null);
  const [draftWidgets, setDraftWidgets] = useState<WidgetPref[]>([]);
  const [editing, setEditing] = useState(false);
  const [loading, setLoading] = useState(true);
  const [saving, setSaving] = useState(false);
  const [message, setMessage] = useState("");
  const [isError, setIsError] = useState(false);
  const [unauthenticated, setUnauthenticated] = useState(false);

  const seqRef = useRef(0);
  const abortRef = useRef<AbortController | null>(null);
  const mountedRef = useRef(true);
  const retryRef = useRef<{ payload: string; commandId: string }>({
    payload: "",
    commandId: "",
  });

  const loadDashboard = useCallback(async (): Promise<boolean> => {
    abortRef.current?.abort();
    const controller = new AbortController();
    abortRef.current = controller;
    const seq = ++seqRef.current;
    setLoading(true);
    setMessage("");
    setIsError(false);
    try {
      const response = await fetch("/api/home/dashboard", {
        cache: "no-store",
        signal: controller.signal,
      });
      if (seq !== seqRef.current) return false;
      if (response.status === 401) {
        setUnauthenticated(true);
        setDashboard(null);
        return false;
      }
      if (response.status === 429) {
        setIsError(true);
        setMessage("Quá nhiều yêu cầu. Vui lòng chờ giây lát rồi thử lại.");
        return false;
      }
      if (!response.ok) {
        setIsError(true);
        setMessage("Không thể tải dữ liệu trang chủ. Hãy thử lại.");
        return false;
      }
      const data = (await response.json()) as { dashboard: HomeDashboardData };
      if (seq !== seqRef.current) return false;
      setUnauthenticated(false);
      setDashboard(data.dashboard);
      setDraftWidgets(data.dashboard.preferences.widgets);
      retryRef.current = { payload: "", commandId: "" };
      return true;
    } catch {
      if (controller.signal.aborted || seq !== seqRef.current) return false;
      setIsError(true);
      setMessage("Không thể kết nối máy chủ. Hãy thử lại.");
      return false;
    } finally {
      if (seq === seqRef.current) setLoading(false);
    }
  }, []);

  const invalidate = useCallback(() => {
    mountedRef.current = false;
    seqRef.current++;
    abortRef.current?.abort();
  }, []);

  useEffect(() => {
    mountedRef.current = true;
    void Promise.resolve().then(() => loadDashboard());
    return invalidate;
  }, [loadDashboard, invalidate]);

  function toggleWidget(id: WidgetId) {
    setDraftWidgets((prev) =>
      prev.map((w) => (w.id === id ? { ...w, enabled: !w.enabled } : w)),
    );
  }

  function moveWidget(index: number, delta: -1 | 1) {
    setDraftWidgets((prev) => {
      const target = index + delta;
      if (target < 0 || target >= prev.length) return prev;
      const next = [...prev];
      const [moved] = next.splice(index, 1);
      next.splice(target, 0, moved);
      return next;
    });
  }

  async function saveWidgets() {
    if (!dashboard || saving) return;
    const payloadObj = {
      version: dashboard.preferences.version,
      widgets: draftWidgets,
    };
    const serialized = JSON.stringify(payloadObj);
    if (retryRef.current.payload !== serialized) {
      retryRef.current = {
        payload: serialized,
        commandId: crypto.randomUUID(),
      };
    }
    setSaving(true);
    setMessage("");
    setIsError(false);
    try {
      const response = await fetch("/api/home/widgets", {
        method: "POST",
        headers: {
          "Content-Type": "application/json",
          Origin: window.location.origin,
        },
        body: JSON.stringify({
          ...payloadObj,
          commandId: retryRef.current.commandId,
        }),
      });
      if (response.status === 401) {
        setUnauthenticated(true);
        setDashboard(null);
        return;
      }
      if (response.status === 409) {
        setIsError(true);
        setMessage(
          "Bố cục trang chủ vừa thay đổi ở phiên khác. Đã tải bản mới nhất.",
        );
        await loadDashboard();
        return;
      }
      if (response.status === 429) {
        setIsError(true);
        setMessage("Quá nhiều yêu cầu. Vui lòng chờ rồi thử lại.");
        return;
      }
      if (!response.ok) {
        setIsError(true);
        setMessage("Không thể lưu tùy chỉnh trang chủ. Hãy thử lại.");
        return;
      }
      if (!mountedRef.current) return;
      const reloaded = await loadDashboard();
      if (!mountedRef.current) return;
      if (reloaded) {
        setEditing(false);
        setIsError(false);
        setMessage("Đã lưu tùy chỉnh trang chủ.");
      } else {
        setIsError(true);
        setMessage(
          "Đã lưu tùy chỉnh trang chủ nhưng không thể tải lại dữ liệu mới nhất.",
        );
      }
    } catch {
      if (!mountedRef.current) return;
      setIsError(true);
      setMessage("Không thể kết nối máy chủ. Thay đổi chưa được lưu.");
    } finally {
      if (mountedRef.current) setSaving(false);
    }
  }

  if (unauthenticated) {
    return (
      <section className="account-card">
        <p className="form-message form-error" role="alert">
          Phiên đăng nhập đã kết thúc.
        </p>
        <Link className="button primary" href="/account">
          Đăng nhập lại
        </Link>
      </section>
    );
  }

  const orderedWidgets = dashboard?.preferences.widgets ?? [];
  const enabledCount = orderedWidgets.filter((w) => w.enabled).length;

  function renderWidget(widget: WidgetPref) {
    if (!widget.enabled || !dashboard) return null;

    if (widget.id === "couple_summary") {
      const info = dashboard.coupleSummary;
      return (
        <article
          key={widget.id}
          className="account-card"
          data-widget="couple_summary"
        >
          <h2>Không gian chung</h2>
          {!info || !info.spaceId ? (
            <>
              <p>
                Bạn chưa ghép đôi. Dữ liệu cá nhân của bạn vẫn luôn riêng tư.
              </p>
              <Link href="/account/pairing">Đi đến ghép đôi</Link>
            </>
          ) : (
            <>
              {info.accent && (
                <div
                  className="couple-theme-band"
                  style={{ background: info.accent }}
                  aria-hidden="true"
                />
              )}
              <p>
                <strong>{info.title ?? "Chưa đặt tên không gian chung"}</strong>
              </p>
              {info.hasCoverMedia && info.coverMediaAccessible === false && (
                <p role="status">
                  Ảnh bìa không còn khả dụng hoặc bạn không có quyền xem.
                </p>
              )}
              {info.anniversaryName && info.anniversaryDate && (
                <p>
                  Kỷ niệm: <strong>{info.anniversaryName}</strong> ·{" "}
                  <time dateTime={info.anniversaryDate}>
                    {formatCalendarDate(info.anniversaryDate)}
                  </time>
                </p>
              )}
              <p>
                Trạng thái:{" "}
                {info.spaceState === "active"
                  ? "Đang hoạt động"
                  : info.spaceState === "frozen"
                    ? "Đã đóng băng"
                    : "Đang xử lý ngắt liên kết"}
              </p>
              <Link href="/account/couple">Xem hồ sơ chung</Link>
            </>
          )}
        </article>
      );
    }

    if (widget.id === "upcoming_events") {
      const data = dashboard.upcomingEvents;
      return (
        <article
          key={widget.id}
          className="account-card"
          data-widget="upcoming_events"
        >
          <h2>
            Sự kiện sắp tới{" "}
            <span className="home-widget-count">({data?.totalCount ?? 0})</span>
          </h2>
          {!data || data.items.length === 0 ? (
            <p>Chưa có sự kiện sắp tới.</p>
          ) : (
            <ul>
              {data.items.map((ev) => (
                <li key={ev.id}>
                  <strong>{ev.title}</strong>{" "}
                  <span>
                    {ev.isAllDay
                      ? `${formatCalendarDate(ev.startDate)} (cả ngày)`
                      : ev.startAt
                        ? formatDateTime(ev.startAt)
                        : formatCalendarDate(ev.startDate)}
                  </span>
                </li>
              ))}
            </ul>
          )}
          <Link href="/calendar">Mở lịch</Link>
        </article>
      );
    }

    if (widget.id === "recent_memories") {
      const data = dashboard.recentMemories;
      return (
        <article
          key={widget.id}
          className="account-card"
          data-widget="recent_memories"
        >
          <h2>
            Kỷ niệm gần đây{" "}
            <span className="home-widget-count">({data?.totalCount ?? 0})</span>
          </h2>
          {!data || data.items.length === 0 ? (
            <p>Chưa có kỷ niệm nào ở đây.</p>
          ) : (
            <ul>
              {data.items.map((item) => (
                <li key={item.id}>
                  <Link href={safeHref(item.href)}>{item.title}</Link>{" "}
                  <small>
                    ({MEMORY_LABELS[item.kind]} ·{" "}
                    {formatDateTime(item.updatedAt)})
                  </small>
                </li>
              ))}
            </ul>
          )}
          <div className="session-actions">
            <Link href="/photobooks">Photobook</Link>
            <Link href="/diary">Nhật ký</Link>
            <Link href="/special-moments">Khoảnh khắc</Link>
          </div>
        </article>
      );
    }

    if (widget.id === "goals_progress") {
      const data = dashboard.goalsProgress;
      return (
        <article
          key={widget.id}
          className="account-card"
          data-widget="goals_progress"
        >
          <h2>Tiến độ mục tiêu</h2>
          <p>
            Đang thực hiện: {data?.activeCount ?? 0} · Hoàn thành:{" "}
            {data?.completedCount ?? 0}
          </p>
          {!data || data.items.length === 0 ? (
            <p>Chưa có mục tiêu nào ở đây.</p>
          ) : (
            <ul>
              {data.items.map((goal) => (
                <li key={goal.id}>
                  <strong>{goal.title}</strong>{" "}
                  <span>
                    {goal.unavailable
                      ? "Nguồn liên kết không khả dụng"
                      : goal.method === "numeric" || goal.method === "linked"
                        ? `${goal.currentValue ?? 0}${goal.target != null ? ` / ${goal.target}` : ""}${goal.unit ? ` ${goal.unit}` : ""}`
                        : goal.method === "outcome"
                          ? goal.outcomeMet
                            ? "Đã đạt"
                            : "Chưa đạt"
                          : goal.state}
                  </span>
                </li>
              ))}
            </ul>
          )}
          <Link href="/bucket-list">Mở ước muốn và mục tiêu</Link>
        </article>
      );
    }

    if (widget.id === "unread_notifications") {
      const data = dashboard.unreadNotifications;
      return (
        <article
          key={widget.id}
          className="account-card"
          data-widget="unread_notifications"
        >
          <h2>
            Thông báo chưa đọc{" "}
            <span className="home-widget-count">
              ({data?.unreadCount ?? 0})
            </span>
          </h2>
          {!data || data.items.length === 0 ? (
            <p>Bạn không có thông báo chưa đọc nào.</p>
          ) : (
            <ul>
              {data.items.map((n) => (
                <li key={n.id}>
                  <Link href={safeHref(n.linkHref)}>
                    {n.titleKey ?? n.notificationType}
                  </Link>{" "}
                  <small>({formatDateTime(n.createdAt)})</small>
                </li>
              ))}
            </ul>
          )}
          <Link href="/account/notifications">Mở hộp thư thông báo</Link>
        </article>
      );
    }

    return null;
  }

  return (
    <div className={styles.dashboard} aria-busy={loading || saving}>
      <div className="session-actions">
        <button
          type="button"
          className="button"
          onClick={() => {
            setEditing((v) => !v);
            if (dashboard) setDraftWidgets(dashboard.preferences.widgets);
            setMessage("");
            setIsError(false);
          }}
          disabled={loading || saving || !dashboard}
        >
          {editing ? "Đóng tùy chỉnh trang chủ" : "Tùy chỉnh trang chủ"}
        </button>
        <button
          type="button"
          className="button"
          onClick={() => void loadDashboard()}
          disabled={loading || saving}
        >
          Tải lại trang chủ
        </button>
      </div>

      {message && (
        <p
          className={isError ? "form-message form-error" : "form-message"}
          role={isError ? "alert" : "status"}
        >
          {message}
        </p>
      )}

      {(dashboard?.spaceState === "frozen" ||
        dashboard?.spaceState === "disconnecting") && (
        <aside role="status" className="account-card">
          <h2>
            {dashboard.spaceState === "frozen"
              ? "Không gian chung đang đóng băng"
              : "Không gian chung đang xử lý ngắt liên kết"}
          </h2>
          <p>
            Không thể tạo nội dung chung mới. Các mục hiển thị bên dưới chỉ bao
            gồm dữ liệu bạn hiện có quyền xem.
          </p>
          <Link href="/account/spaces">Quản lý Space</Link>
        </aside>
      )}

      {editing && (
        <section
          className="account-card"
          aria-label="Tùy chỉnh các khối trang chủ"
        >
          <h2>Tùy chỉnh các khối trang chủ</h2>
          <p>
            Thay đổi chỉ áp dụng cho tài khoản {accountId.slice(0, 8)}… của bạn.
          </p>
          <ol>
            {draftWidgets.map((w, index) => (
              <li key={w.id}>
                <label>
                  <input
                    type="checkbox"
                    checked={w.enabled}
                    disabled={saving}
                    onChange={() => toggleWidget(w.id)}
                  />{" "}
                  {WIDGET_LABELS[w.id]}
                </label>{" "}
                <button
                  type="button"
                  className="button"
                  disabled={saving || index === 0}
                  aria-label={`Đưa ${WIDGET_LABELS[w.id]} lên`}
                  onClick={() => moveWidget(index, -1)}
                >
                  Lên
                </button>{" "}
                <button
                  type="button"
                  className="button"
                  disabled={saving || index === draftWidgets.length - 1}
                  aria-label={`Đưa ${WIDGET_LABELS[w.id]} xuống`}
                  onClick={() => moveWidget(index, 1)}
                >
                  Xuống
                </button>
              </li>
            ))}
          </ol>
          <button
            type="button"
            className="button primary"
            disabled={saving}
            onClick={() => void saveWidgets()}
          >
            {saving ? "Đang lưu..." : "Lưu tùy chỉnh"}
          </button>
        </section>
      )}

      {loading && !dashboard ? (
        <section className="account-card" aria-busy="true">
          <p role="status">Đang tải các khối trang chủ...</p>
          <div className={styles.skeletonGrid} aria-hidden="true">
            <div className={`os-skeleton ${styles.skeletonCard}`} />
            <div className={`os-skeleton ${styles.skeletonCard}`} />
            <div className={`os-skeleton ${styles.skeletonCard}`} />
          </div>
        </section>
      ) : dashboard && enabledCount === 0 ? (
        <section className="account-card">
          <p>
            Tất cả khối trang chủ đang bị ẩn. Nhấn &ldquo;Tùy chỉnh trang
            chủ&rdquo; để bật lại.
          </p>
        </section>
      ) : (
        <div className={`home-widget-list ${styles.widgets}`}>
          {orderedWidgets.map((w) => renderWidget(w))}
        </div>
      )}
    </div>
  );
}
