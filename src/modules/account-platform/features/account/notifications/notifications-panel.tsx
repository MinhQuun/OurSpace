"use client";

import {
  useCallback,
  useEffect,
  useRef,
  useState,
  type FormEvent,
} from "react";
import Link from "next/link";
import { useRouter } from "next/navigation";

type NotificationItem = {
  id: string;
  notification_type: string;
  space_id: string | null;
  source_module: string | null;
  source_id: string | null;
  title_key: string | null;
  body_key: string | null;
  link_href: string | null;
  priority: string;
  is_essential: boolean;
  read_at: string | null;
  created_at: string;
};

type Preferences = {
  version: string;
  enabled: boolean;
  quiet_hours_enabled: boolean;
  quiet_start_minutes: number;
  quiet_end_minutes: number;
  type_preferences: Record<string, boolean>;
};

const formatTime = (minutes: number) => {
  const h = Math.floor(minutes / 60) % 24;
  const m = minutes % 60;
  return `${String(h).padStart(2, "0")}:${String(m).padStart(2, "0")}`;
};

const safeHref = (href: string | null | undefined): string | null =>
  href && /^\/(?!\/)[a-zA-Z0-9/_-]+(\?[a-zA-Z0-9_=&-]+)?(#[a-zA-Z0-9_=-]+)?$/.test(href)
    ? href
    : null;

const notificationTypes = [
  { key: "pairing", label: "Ghép đôi" },
  { key: "space", label: "Không gian chung (gồm thư, hộp thời gian & bất ngờ M08)" },
  { key: "profile", label: "Hồ sơ" },
  { key: "security", label: "Bảo mật (thiết yếu, không thể tắt)", locked: true },
  { key: "system", label: "Hệ thống" },
  { key: "calendar_reminder", label: "Nhắc lịch" },
  { key: "m08_letter_delivered", label: "Thư tình mới (M08)" },
  { key: "m08_surprise_revealed", label: "Bất ngờ đến hẹn (M08)" },
  { key: "m08_capsule_ready", label: "Hộp thời gian đến hẹn (M08)" },
  { key: "m09_comment", label: "Bình luận mới" },
  { key: "m09_reply", label: "Phản hồi bình luận" },
  { key: "m09_mention", label: "Nhắc tên (@mention)" },
  { key: "m09_reaction", label: "Cảm xúc (reaction)" },
];

const notificationTitle = (item: NotificationItem) => {
  switch (item.notification_type) {
    case "calendar_reminder":
      return "Nhắc lịch";
    case "m08_letter_delivered":
      return "Bạn có thư mới";
    case "m08_surprise_revealed":
      return "Một bất ngờ đã sẵn sàng";
    case "m08_capsule_ready":
      return "Có hộp thời gian đến hẹn";
    case "m09_comment":
      return "Bình luận mới";
    case "m09_reply":
      return "Phản hồi mới";
    case "m09_mention":
      return "Bạn được nhắc tên";
    case "m09_reaction":
      return "Cảm xúc mới";
    default:
      if (item.title_key === "space.frozen") return "Không gian chung đã đóng băng";
      if (item.title_key === "security.password_changed")
        return "Cảnh báo bảo mật: Mật khẩu đã thay đổi";
      if (item.title_key === "security.mfa_enabled")
        return "Cảnh báo bảo mật: Đã bật xác thực hai bước";
      if (item.title_key === "security.mfa_removed")
        return "Cảnh báo bảo mật: Đã gỡ xác thực hai bước";
      if (item.title_key === "security.login_rate_limited")
        return "Cảnh báo bảo mật: Phát hiện giới hạn đăng nhập";
      if (item.title_key?.startsWith("security.")) return "Cảnh báo bảo mật tài khoản";
      return item.title_key || item.notification_type;
  }
};

const notificationBody = (item: NotificationItem) => {
  if (item.body_key === "quiet.recorded" || item.body_key === "m09.quiet") {
    return "Ghi nhận trong giờ yên tĩnh. Mở để kiểm tra quyền truy cập.";
  }
  if (item.notification_type === "calendar_reminder") {
    return "Mở lịch để xem sự kiện.";
  }
  if (item.notification_type.startsWith("m08_")) {
    return "Mở để kiểm tra và xem nội dung nếu bạn còn quyền truy cập.";
  }
  if (item.notification_type.startsWith("m09_")) {
    return "Mở để xem tương tác nếu bạn còn quyền truy cập.";
  }
  if (item.is_essential) {
    return "Sự kiện bảo mật hoặc vòng đời quan trọng.";
  }
  return item.body_key || "Không có nội dung xem trước.";
};

export default function NotificationsPanel() {
  const router = useRouter();
  const [tab, setTab] = useState<"center" | "preferences">("center");
  const [notifications, setNotifications] = useState<NotificationItem[]>([]);
  const [unread, setUnread] = useState(0);
  const [prefs, setPrefs] = useState<Preferences | null>(null);
  const [draft, setDraft] = useState<Preferences | null>(null);
  const [busy, setBusy] = useState(false);
  const [expired, setExpired] = useState(false);
  const [message, setMessage] = useState("");
  const [failed, setFailed] = useState(false);
  const [conflict, setConflict] = useState(false);
  const retry = useRef({ payload: "", commandId: "" });
  const seqRef = useRef(0);
  const countSeqRef = useRef(0);
  const prefsSeqRef = useRef(0);
  const abortRef = useRef<AbortController | null>(null);

  const loadList = useCallback(async (signal?: AbortSignal) => {
    const seq = ++seqRef.current;
    try {
      const response = await fetch("/api/notifications/list?limit=50", {
        cache: "no-store",
        signal,
      });
      if (seq !== seqRef.current) return;
      if (response.status === 401) {
        setExpired(true);
        return;
      }
      if (response.status === 429) {
        setFailed(true);
        setMessage("Quá nhiều yêu cầu. Vui lòng chờ rồi thử lại.");
        return;
      }
      if (!response.ok) throw new Error();
      const data = await response.json();
      if (seq !== seqRef.current) return;
      setNotifications(data.notifications ?? []);
    } catch {
      if (signal?.aborted || seq !== seqRef.current) return;
      setFailed(true);
      setMessage("Không thể tải thông báo.");
    }
  }, []);

  const loadCount = useCallback(async (signal?: AbortSignal) => {
    const seq = ++countSeqRef.current;
    try {
      const response = await fetch("/api/notifications/count", {
        cache: "no-store",
        signal,
      });
      if (signal?.aborted || seq !== countSeqRef.current) return;
      if (response.status === 401) {
        setExpired(true);
        return;
      }
      if (!response.ok) return;
      const data = await response.json();
      if (!signal?.aborted && seq === countSeqRef.current) {
        setUnread(data.unread ?? 0);
      }
    } catch {
      // keep previous count on transient failure
    }
  }, []);

  const loadPrefs = useCallback(async (signal?: AbortSignal) => {
    const seq = ++prefsSeqRef.current;
    try {
      const response = await fetch("/api/notifications/preferences", {
        cache: "no-store",
        signal,
      });
      if (signal?.aborted || seq !== prefsSeqRef.current) return;
      if (response.status === 401) {
        setExpired(true);
        return;
      }
      if (response.status === 429) {
        setFailed(true);
        setMessage("Quá nhiều yêu cầu. Vui lòng chờ rồi thử lại.");
        return;
      }
      if (!response.ok) throw new Error();
      const data = await response.json();
      if (signal?.aborted || seq !== prefsSeqRef.current) return;
      setPrefs(data.preferences);
      setDraft(data.preferences);
      setConflict(false);
      setFailed(false);
      setMessage((prev) =>
        prev === "Cài đặt đã thay đổi ở phiên khác. Tải lại trước khi lưu."
          ? ""
          : prev,
      );
    } catch {
      if (signal?.aborted || seq !== prefsSeqRef.current) return;
      setFailed(true);
      setMessage("Không thể tải cài đặt thông báo.");
    }
  }, []);

  useEffect(() => {
    const controller = new AbortController();
    abortRef.current = controller;
    const run = async () => {
      setBusy(true);
      setMessage("");
      setFailed(false);
      setConflict(false);
      await Promise.all([
        loadList(controller.signal),
        loadCount(controller.signal),
        loadPrefs(controller.signal),
      ]);
      if (!controller.signal.aborted) setBusy(false);
    };
    void run();
    return () => {
      controller.abort();
    };
  }, [loadList, loadCount, loadPrefs]);

  useEffect(() => {
    if (expired || tab !== "center") return;
    function refresh() {
      if (!document.hidden && navigator.onLine) {
        void loadList();
        void loadCount();
      }
    }
    const interval = window.setInterval(refresh, 60000);
    window.addEventListener("online", refresh);
    document.addEventListener("visibilitychange", refresh);
    return () => {
      window.clearInterval(interval);
      window.removeEventListener("online", refresh);
      document.removeEventListener("visibilitychange", refresh);
    };
  }, [expired, tab, loadList, loadCount]);

  async function openNotification(item: NotificationItem) {
    setMessage("");
    setFailed(false);
    try {
      const response = await fetch(
        `/api/notifications/open?notificationId=${encodeURIComponent(item.id)}`,
        { cache: "no-store" },
      );
      if (response.status === 401) {
        setExpired(true);
        return;
      }
      if (response.status === 429) {
        setFailed(true);
        setMessage("Quá nhiều yêu cầu. Vui lòng chờ rồi thử lại.");
        return;
      }
      if (!response.ok) {
        setFailed(true);
        setMessage("Không thể kiểm tra quyền mở thông báo này.");
        return;
      }
      const data = (await response.json()) as {
        target?: { available?: boolean; href?: string };
      };
      const targetHref = safeHref(data.target?.href);
      if (!data.target?.available || !targetHref) {
        setFailed(true);
        setMessage(
          "Nội dung liên quan không còn khả dụng hoặc bạn đã bị thu hồi quyền.",
        );
        void loadList();
        void loadCount();
        return;
      }
      if (!item.read_at) {
        const ok = await markRead(item.id);
        if (!ok) return;
      }
      router.push(targetHref);
    } catch {
      setFailed(true);
      setMessage("Không thể kết nối khi mở thông báo.");
    }
  }

  async function markRead(id: string): Promise<boolean> {
    try {
      const response = await fetch("/api/notifications/read", {
        method: "POST",
        headers: {
          "Content-Type": "application/json",
          Origin: window.location.origin,
        },
        body: JSON.stringify({ notificationId: id }),
      });
      if (response.status === 401) {
        setExpired(true);
        return false;
      }
      if (response.status === 429) {
        setFailed(true);
        setMessage("Quá nhiều yêu cầu. Vui lòng chờ rồi thử lại.");
        return false;
      }
      if (!response.ok) {
        setFailed(true);
        setMessage("Không thể đánh dấu đã đọc. Hãy thử lại.");
        return false;
      }
      const data = (await response.json().catch(() => ({}))) as {
        updated?: boolean;
      };
      if (data.updated === false) {
        setFailed(true);
        setMessage(
          "Thông báo không còn khả dụng hoặc bạn đã bị thu hồi quyền.",
        );
        void loadList();
        void loadCount();
        return false;
      }
      setNotifications((items) =>
        items.map((item) =>
          item.id === id
            ? { ...item, read_at: item.read_at ?? new Date().toISOString() }
            : item,
        ),
      );
      void loadCount();
      return true;
    } catch {
      setFailed(true);
      setMessage("Không thể kết nối khi đánh dấu đã đọc.");
      return false;
    }
  }

  async function markAllRead() {
    try {
      const response = await fetch("/api/notifications/read_all", {
        method: "POST",
        headers: {
          "Content-Type": "application/json",
          Origin: window.location.origin,
        },
        body: JSON.stringify({}),
      });
      if (response.status === 401) {
        setExpired(true);
        return;
      }
      if (response.status === 429) {
        setFailed(true);
        setMessage("Quá nhiều yêu cầu. Vui lòng chờ rồi thử lại.");
        return;
      }
      if (!response.ok) {
        setFailed(true);
        setMessage("Không thể đánh dấu tất cả đã đọc. Hãy thử lại.");
        return;
      }
      await Promise.all([loadList(), loadCount()]);
    } catch {
      setFailed(true);
      setMessage("Không thể kết nối khi đánh dấu tất cả đã đọc.");
    }
  }

  async function hide(id: string) {
    try {
      const response = await fetch("/api/notifications/hide", {
        method: "POST",
        headers: {
          "Content-Type": "application/json",
          Origin: window.location.origin,
        },
        body: JSON.stringify({ notificationId: id }),
      });
      if (response.status === 401) {
        setExpired(true);
        return;
      }
      if (response.status === 429) {
        setFailed(true);
        setMessage("Quá nhiều yêu cầu. Vui lòng chờ rồi thử lại.");
        return;
      }
      if (!response.ok) {
        setFailed(true);
        setMessage("Không thể ẩn thông báo. Hãy thử lại.");
        return;
      }
      const data = (await response.json().catch(() => ({}))) as {
        updated?: boolean;
      };
      if (data.updated === false) {
        setFailed(true);
        setMessage(
          "Thông báo không còn khả dụng hoặc bạn đã bị thu hồi quyền.",
        );
        void loadList();
        void loadCount();
        return;
      }
      setNotifications((items) => items.filter((item) => item.id !== id));
      void loadCount();
    } catch {
      setFailed(true);
      setMessage("Không thể kết nối khi ẩn thông báo.");
    }
  }

  function updatePref(patch: Partial<Preferences>) {
    if (!draft) return;
    setDraft({ ...draft, ...patch });
  }

  function toggleType(key: string) {
    if (!draft || key === "security") return;
    setDraft({
      ...draft,
      type_preferences: {
        ...(draft.type_preferences ?? {}),
        [key]: !(draft.type_preferences?.[key] ?? true),
      },
    });
  }

  async function savePrefs(event: FormEvent<HTMLFormElement>) {
    event.preventDefault();
    if (!draft || !prefs || busy || conflict) return;
    const body = {
      version: Number(draft.version),
      enabled: draft.enabled,
      quietHoursEnabled: draft.quiet_hours_enabled,
      quietStartMinutes: Number(draft.quiet_start_minutes),
      quietEndMinutes: Number(draft.quiet_end_minutes),
      typePreferences: draft.type_preferences ?? {},
    };
    const payload = JSON.stringify(body);
    if (retry.current.payload !== payload)
      retry.current = { payload, commandId: crypto.randomUUID() };
    setBusy(true);
    setMessage("");
    setFailed(false);
    try {
      const response = await fetch("/api/notifications/preferences_update", {
        method: "POST",
        headers: {
          "Content-Type": "application/json",
          Origin: window.location.origin,
        },
        body: JSON.stringify({ ...body, commandId: retry.current.commandId }),
      });
      if (response.status === 401) {
        setExpired(true);
        return;
      }
      if (response.status === 409) {
        setConflict(true);
        setFailed(true);
        setMessage("Cài đặt đã thay đổi ở phiên khác. Tải lại trước khi lưu.");
        return;
      }
      if (response.status === 429) {
        setFailed(true);
        setMessage("Thay đổi quá nhanh. Hãy thử lại sau.");
        return;
      }
      if (response.status === 400) {
        setFailed(true);
        setMessage("Giá trị không hợp lệ. Kiểm tra lại thời gian và thử lại.");
        return;
      }
      if (!response.ok) throw new Error();
      await loadPrefs();
      setMessage("Đã lưu cài đặt thông báo.");
      setConflict(false);
    } catch {
      setFailed(true);
      setMessage("Không thể kết nối. Vui lòng thử lại.");
    } finally {
      setBusy(false);
    }
  }

  return (
    <section className="account-card" aria-busy={busy}>
      <h1>Thông báo</h1>
      <p className="intro">
        Trung tâm thông báo trong ứng dụng, cài đặt theo loại và Quiet Hours.
      </p>
      {message && (
        <p
          className={failed ? "form-message form-error" : "form-message"}
          role={failed ? "alert" : "status"}
        >
          {message}
        </p>
      )}
      {expired ? (
        <Link href="/account">Đăng nhập lại</Link>
      ) : (
        <>
          <div style={{ display: "flex", gap: "1rem", flexWrap: "wrap" }}>
            <button
              type="button"
              className={tab === "center" ? "button primary" : "button"}
              onClick={() => setTab("center")}
            >
              Trung tâm thông báo {unread > 0 ? `(${unread})` : ""}
            </button>
            <button
              type="button"
              className={tab === "preferences" ? "button primary" : "button"}
              onClick={() => setTab("preferences")}
            >
              Tùy chọn và Quiet Hours
            </button>
          </div>
          {tab === "center" && (
            <>
              <div
                style={{
                  display: "flex",
                  gap: "0.75rem",
                  flexWrap: "wrap",
                  marginTop: "1rem",
                }}
              >
                <button
                  type="button"
                  className="button"
                  onClick={() => void markAllRead()}
                  disabled={busy || unread === 0}
                >
                  Đánh dấu tất cả đã đọc
                </button>
                <button
                  type="button"
                  className="button"
                  onClick={() => {
                    void loadList();
                    void loadCount();
                  }}
                  disabled={busy}
                >
                  Tải lại
                </button>
              </div>
              {notifications.length === 0 ? (
                <p role="status" style={{ marginTop: "1rem" }}>
                  Không có thông báo.
                </p>
              ) : (
                <ul
                  style={{
                    listStyle: "none",
                    padding: 0,
                    marginTop: "1rem",
                    display: "grid",
                    gap: "0.75rem",
                  }}
                >
                  {notifications.map((item) => (
                    <li
                      key={item.id}
                      style={{
                        border: "1px solid var(--border)",
                        borderRadius: "0.5rem",
                        padding: "0.75rem",
                      }}
                    >
                      <div
                        style={{
                          display: "flex",
                          justifyContent: "space-between",
                          gap: "0.75rem",
                          flexWrap: "wrap",
                        }}
                      >
                        <div>
                          <strong>{notificationTitle(item)}</strong>
                          {item.is_essential && (
                            <span> • Bảo mật thiết yếu</span>
                          )}
                          {!item.read_at && <span> • Chưa đọc</span>}
                          <p style={{ margin: "0.25rem 0 0 0", opacity: 0.8 }}>
                            {notificationBody(item)}
                          </p>
                          <p
                            style={{
                              margin: "0.25rem 0 0 0",
                              fontSize: "0.875rem",
                              opacity: 0.7,
                            }}
                          >
                            {new Date(item.created_at).toLocaleString("vi-VN")}
                          </p>
                        </div>
                        <div
                          style={{
                            display: "flex",
                            gap: "0.5rem",
                            flexWrap: "wrap",
                            alignItems: "flex-start",
                          }}
                        >
                          {!item.read_at && (
                            <button
                              type="button"
                              className="button"
                              onClick={() => void markRead(item.id)}
                            >
                              Đánh dấu đã đọc
                            </button>
                          )}
                          {safeHref(item.link_href) && (
                            <button
                              type="button"
                              className="button"
                              onClick={() => void openNotification(item)}
                            >
                              Mở
                            </button>
                          )}
                          <button
                            type="button"
                            className="button"
                            onClick={() => void hide(item.id)}
                          >
                            Ẩn
                          </button>
                        </div>
                      </div>
                    </li>
                  ))}
                </ul>
              )}
            </>
          )}
          {tab === "preferences" && draft && (
            <form
              className="account-form"
              onSubmit={savePrefs}
              style={{ marginTop: "1rem" }}
            >
              <fieldset disabled={busy || conflict}>
                <legend className="sr-only">Tùy chọn thông báo</legend>
                <label className="field">
                  Nhận thông báo
                  <select
                    value={draft.enabled ? "on" : "off"}
                    onChange={(event) =>
                      updatePref({ enabled: event.target.value === "on" })
                    }
                  >
                    <option value="on">Bật</option>
                    <option value="off">Tắt</option>
                  </select>
                </label>
                <p className="field-help">
                  Thông báo bảo mật thiết yếu có chính sách riêng và không bị vô
                  hiệu hóa thiếu an toàn.
                </p>
                <fieldset
                  style={{
                    border: "1px solid var(--border)",
                    borderRadius: "0.5rem",
                    padding: "0.75rem",
                  }}
                >
                  <legend>Quiet Hours</legend>
                  <label className="field">
                    Nhắc lịch trong giờ yên tĩnh (theo múi giờ tài khoản)
                    <select value={draft.type_preferences?.calendar_defer ? "defer" : "skip"}
                      onChange={(ev) => updatePref({ type_preferences: {
                        ...draft.type_preferences, calendar_defer: ev.target.value === "defer",
                      } })}>
                      <option value="skip">Bỏ qua, không gửi bù</option>
                      <option value="defer">Hoãn đến hết giờ yên tĩnh nếu còn hữu ích</option>
                    </select>
                  </label>
                  <label className="field">
                    Bật Quiet Hours
                    <select
                      value={draft.quiet_hours_enabled ? "on" : "off"}
                      onChange={(event) =>
                        updatePref({
                          quiet_hours_enabled: event.target.value === "on",
                        })
                      }
                    >
                      <option value="off">Tắt</option>
                      <option value="on">Bật</option>
                    </select>
                  </label>
                  <div
                    style={{
                      display: "grid",
                      gridTemplateColumns:
                        "repeat(auto-fit, minmax(200px, 1fr))",
                      gap: "0.75rem",
                    }}
                  >
                    <label className="field">
                      Bắt đầu
                      <input
                        type="time"
                        value={formatTime(draft.quiet_start_minutes)}
                        onChange={(event) => {
                          const [h, m] = event.target.value
                            .split(":")
                            .map(Number);
                          updatePref({ quiet_start_minutes: h * 60 + m });
                        }}
                      />
                    </label>
                    <label className="field">
                      Kết thúc
                      <input
                        type="time"
                        value={formatTime(draft.quiet_end_minutes)}
                        onChange={(event) => {
                          const [h, m] = event.target.value
                            .split(":")
                            .map(Number);
                          updatePref({ quiet_end_minutes: h * 60 + m });
                        }}
                      />
                    </label>
                  </div>
                  <p className="field-help">
                    Quiet Hours chỉ điều chỉnh việc thông báo, không tự hoãn
                    trạng thái nghiệp vụ.
                  </p>
                </fieldset>
                <fieldset
                  style={{
                    border: "1px solid var(--border)",
                    borderRadius: "0.5rem",
                    padding: "0.75rem",
                  }}
                >
                  <legend>Loại thông báo không bắt buộc</legend>
                  {notificationTypes.map((type) => (
                    <label
                      key={type.key}
                      style={{
                        display: "flex",
                        alignItems: "center",
                        gap: "0.5rem",
                        marginBottom: "0.5rem",
                      }}
                    >
                      <input
                        type="checkbox"
                        checked={
                          type.locked
                            ? true
                            : (draft.type_preferences?.[type.key] ?? true)
                        }
                        disabled={Boolean(type.locked)}
                        onChange={() => toggleType(type.key)}
                      />
                      {type.label}
                    </label>
                  ))}
                </fieldset>
              </fieldset>
              <div className="preference-actions">
                <button
                  className="button primary"
                  type="submit"
                  disabled={busy || conflict}
                >
                  {busy ? "Đang lưu…" : "Lưu tùy chọn"}
                </button>
                <button
                  className="button"
                  type="button"
                  disabled={busy}
                  onClick={() => void loadPrefs()}
                >
                  Tải lại
                </button>
              </div>
            </form>
          )}
        </>
      )}
    </section>
  );
}
