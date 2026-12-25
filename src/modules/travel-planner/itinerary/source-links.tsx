import { useRef, useState } from "react";
import { newCommandId, tripsRequest, TripApiError } from "../client";
import { isReadablePlace, type ActivityItem } from "./model";
import styles from "../travel.module.css";

type Options = {
  visits: { id: string; date: string; time: string | null }[];
  events: { id: string; version: number; title: string; start: string }[];
};

export function SourceLinks({
  act,
  editable,
  changed,
}: {
  act: ActivityItem;
  editable: boolean;
  changed: () => void;
}) {
  const [options, setOptions] = useState<Options>();
  const [error, setError] = useState("");
  const [busy, setBusy] = useState(false);
  const pending = useRef(new Map<string, string>());
  const link = act.calendarLink;
  const event = link && "title" in link.event ? link.event : null;
  const canVisit = act.status === "completed" && isReadablePlace(act.place);
  const mine = act.visits.find((v) => v.mine);
  const mayAdd = editable && !["cancelled", "skipped"].includes(act.status);
  async function load() {
    setError("");
    setOptions(undefined);
    try {
      setOptions(
        await tripsRequest<Options>({ view: "sourceOptions", id: act.id }),
      );
    } catch (e) {
      setError(e instanceof TripApiError ? e.message : "Không tải được nguồn.");
    }
  }
  async function save(
    op: string,
    question: string,
    fields: Record<string, unknown> = {},
  ) {
    if (!window.confirm(question)) return;
    const request = {
      op: "source." + op,
      id: act.id,
      tripId: act.tripId,
      version: act.version,
      confirmed: true,
      linkId: link?.linkId,
      linkVersion: link?.linkVersion,
      eventId: event?.id,
      eventVersion: event?.version,
      ...fields,
    };
    const key = JSON.stringify(request);
    const commandId = pending.current.get(key) ?? newCommandId();
    pending.current.set(key, commandId);
    setBusy(true);
    setError("");
    try {
      await tripsRequest({}, { ...request, commandId });
      pending.current.delete(key);
      setOptions(undefined);
      changed();
    } catch (e) {
      setError(
        (op === "push" || op === "apply"
          ? "Đồng bộ thất bại. Lịch trình đã lưu. "
          : "") + (e instanceof TripApiError ? e.message : "Vui lòng thử lại."),
      );
      if (e instanceof TripApiError && [401, 403].includes(e.status)) {
        setOptions(undefined);
        changed();
      }
    } finally {
      setBusy(false);
    }
  }
  const button = (
    op: string,
    title: string,
    message: string,
    fields?: Record<string, unknown>,
  ) => (
    <button
      type="button"
      className={styles.btn}
      disabled={busy}
      onClick={() => save(op, message, fields)}
    >
      {title}
    </button>
  );
  return (
    <>
      {act.visits.map((v) => (
        <p key={v.id + String(v.mine)}>
          Đã liên kết lượt ghé ngày {v.date}{" "}
          {v.mine &&
            editable &&
            button(
              "unvisit",
              "Gỡ liên kết lượt ghé",
              "Giữ lịch sử ghé thăm trong Địa điểm và chỉ gỡ liên kết này?",
            )}
        </p>
      ))}
      {canVisit && !mine && editable && (
        <p className={styles.muted}>
          Hoàn thành hoạt động không tự tạo lượt ghé. Bạn đã đến đây?
        </p>
      )}
      {event && (
        <p>
          Lịch · {event.title} · {event.startLocal} {event.timeZone}{" "}
          {event.status === "cancelled" && " · Đã hủy"}
        </p>
      )}
      {event && act.needsSync && (
        <p role="status" className={styles.alert}>
          {link?.state === "conflict"
            ? "Xung đột giờ. "
            : link?.state === "pending_sync"
              ? "Giờ trên Lịch đã đổi. "
              : act.syncFailed
                ? "Đồng bộ thất bại. "
                : "Chờ đồng bộ. "}
          Hoạt động đã lưu. Giờ trên Lịch và lịch trình chưa khớp.
        </p>
      )}
      {editable && (
        <div className={styles.actions}>
          {event && act.needsSync && event.review?.canPropose && (
            <>
              {act.startAt &&
                button(
                  "push",
                  "Thử đồng bộ lại",
                  "Gửi giờ hoạt động sang Lịch?",
                )}
              {event.review.canResolve &&
                event.review.proposal &&
                button(
                  "apply",
                  "Dùng giờ hoạt động",
                  "Thay giờ trên Lịch bằng giờ hoạt động?",
                )}
              {!event.isAllDay &&
                button(
                  "pull",
                  "Dùng giờ trên Lịch",
                  "Đổi ngày và giờ hoạt động theo Lịch? Nếu ngoài chuyến, hoạt động sẽ về Chưa xếp ngày.",
                )}
            </>
          )}
          {!link &&
            mayAdd &&
            act.startAt &&
            button(
              "create",
              "Thêm vào Lịch",
              "Tạo một sự kiện riêng tư theo tiêu đề và giờ hoạt động?",
            )}
          {(event || (!link && mayAdd) || (canVisit && !mine)) && (
            <details
              onToggle={(e) => {
                if (e.currentTarget.open) void load();
                else setOptions(undefined);
              }}
            >
              <summary>Liên kết Lịch và lượt ghé</summary>
              {event && (
                <>
                  {button(
                    "unlink",
                    "Gỡ liên kết Lịch",
                    "Giữ nguyên sự kiện và hoạt động, chỉ gỡ liên kết?",
                  )}
                  {button(
                    "cancel",
                    "Chỉ hủy hoạt động",
                    "Hủy hoạt động và giữ sự kiện trên Lịch?",
                    { choice: "activity" },
                  )}
                  {event.status !== "cancelled" && (
                    <>
                      {button(
                        "cancel",
                        "Chỉ hủy sự kiện",
                        "Hủy sự kiện trên Lịch và giữ hoạt động?",
                        { choice: "event" },
                      )}
                      {button(
                        "cancel",
                        "Hủy cả hai",
                        "Hủy cả hoạt động và sự kiện đã liên kết?",
                        { choice: "both" },
                      )}
                    </>
                  )}
                </>
              )}
              {!link && mayAdd && options && options.events.length > 0 && (
                <form
                  onSubmit={(e) => {
                    e.preventDefault();
                    const selected = new FormData(e.currentTarget).get("event");
                    const entry = options.events.find((x) => x.id === selected);
                    if (entry)
                      void save(
                        "link",
                        "Liên kết sự kiện này và giữ nguyên giờ hiện tại?",
                        { eventId: entry.id, eventVersion: entry.version },
                      );
                  }}
                >
                  <label className={styles.field}>
                    Sự kiện đã có
                    <select name="event">
                      {options.events.map((x) => (
                        <option key={x.id} value={x.id}>
                          {x.title} · {x.start}
                        </option>
                      ))}
                    </select>
                  </label>
                  <button disabled={busy} className={styles.btn}>
                    Liên kết sự kiện
                  </button>
                </form>
              )}
              {canVisit && !mine && options && (
                <>
                  {options.visits.map((v) => (
                    <div key={v.id}>
                      {button(
                        "visit",
                        "Liên kết lượt ghé " + v.date + " " + (v.time ?? ""),
                        "Dùng lượt ghé đã có?",
                        { visit: v.id },
                      )}
                    </div>
                  ))}
                  <form
                    onSubmit={(e) => {
                      e.preventDefault();
                      void save(
                        "visit",
                        "Ghi một lượt ghé riêng tư mới tại địa điểm này?",
                        Object.fromEntries(new FormData(e.currentTarget)),
                      );
                    }}
                  >
                    <label className={styles.field}>
                      Ngày thực sự ghé
                      <input required type="date" name="date" />
                    </label>
                    <label className={styles.field}>
                      Giờ ghé (nếu nhớ)
                      <input type="time" name="time" />
                    </label>
                    <button disabled={busy} className={styles.btn}>
                      Ghi lượt ghé mới
                    </button>
                  </form>
                </>
              )}
            </details>
          )}
        </div>
      )}
      {busy && <p role="status">Đang cập nhật liên kết…</p>}
      {error && (
        <p className={styles.alert} role="alert">
          {error}
        </p>
      )}
    </>
  );
}
