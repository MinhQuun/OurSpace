"use client";

import Link from "next/link";
import Image from "next/image";
import {
  useCallback,
  useEffect,
  useRef,
  useState,
  type FormEvent,
} from "react";

import { renderDiaryInlinePreview } from "./diary-inline-preview";
import styles from "./diary-reader.module.css";
import InteractionPanel from "@/modules/couple-interaction/features/panel/interaction-panel";

type Note = {
  title: string | null;
  body: string;
  mood: string | null;
  place: string | null;
  tags: string[];
  eventDate: string;
  updatedAt: string;
  status: "draft" | "published" | "archived" | "trashed";
  version: number;
};
type Entry = Note & {
  id: string;
  mine: boolean;
  shared: boolean;
  shareSpace: string | null;
  createdAt: string;
  media: {
    id: string;
    variantId: string | null;
    type: string;
    title: string | null;
  }[];
};
type Query = Record<string, string>;
type Result = { entries: Entry[]; nextCursor: Query | null };
const statuses = {
  draft: "Bản nháp",
  published: "Đã xuất bản",
  archived: "Đã lưu trữ",
  trashed: "Thùng rác",
};
const actions = {
  share: [
    "Chia sẻ với người ấy",
    "Người ấy sẽ được đọc nội dung đã xuất bản và những chỉnh sửa sau này. Quyền xem từng ảnh, video vẫn giữ nguyên. Chia sẻ bài này?",
  ],
  revoke: [
    "Thu hồi chia sẻ",
    "Ngừng chia sẻ nhật ký này? Những trang sách đã tạo trước đó vẫn được giữ.",
  ],
  archive: ["Lưu trữ", "Lưu trữ bài này và thu hồi quyền đọc đã cấp?"],
  unarchive: ["Bỏ lưu trữ", "Đưa bài về dòng thời gian ở chế độ riêng tư?"],
  trash: [
    "Chuyển vào thùng rác",
    "Chuyển bài vào thùng rác và thu hồi chia sẻ? Bản sao trong Photobook vẫn còn.",
  ],
  restore: ["Khôi phục nhật ký", "Khôi phục bài này ở chế độ riêng tư?"],
  place: [
    "Lưu địa điểm",
    "Lưu địa điểm này vào bài viết? Người đang có quyền đọc cũng sẽ thấy thay đổi.",
  ],
};
type Action = keyof typeof actions;
type Command = {
  entryId: string;
  commandId: string;
  expectedVersion: number;
  action: Action;
  confirmed: true;
  spaceId?: string;
  place?: string;
};
const day = (value: string) =>
  new Date(value + "T00:00:00Z").toLocaleDateString("vi-VN", {
    day: "numeric",
    month: "long",
    year: "numeric",
    timeZone: "UTC",
  });
const time = (value: string) =>
  new Date(value).toLocaleString("vi-VN", {
    dateStyle: "medium",
    timeStyle: "short",
  });
function mediaPath(item: Entry["media"][number]) {
  if (item.type.startsWith("video/"))
    return `/api/media/video/${encodeURIComponent(item.id)}`;
  return item.variantId
    ? `/api/media/variants/${encodeURIComponent(item.variantId)}`
    : `/api/media/preview/${encodeURIComponent(item.id)}`;
}
async function request(payload: unknown, method = "POST") {
  return fetch("/api/diary/explore", {
    method,
    body: JSON.stringify(payload),
    cache: "no-store",
    credentials: "same-origin",
    headers: { "Content-Type": "application/json" },
  });
}

function NoteText({ note }: { note: Note }) {
  return (
    <>
      <p className={styles.meta}>
        {[note.place, note.mood, ...note.tags.map((tag) => "#" + tag)]
          .filter(Boolean)
          .join(" · ")}
      </p>
      <div className={styles.prose}>
        {note.body.split("\n").map((line, index) => (
          <p key={index}>{line ? renderDiaryInlinePreview(line) : <br />}</p>
        ))}
      </div>
    </>
  );
}

function DiaryHistory({ entryId }: { entryId: string }) {
  const [entries, setEntries] = useState<Note[]>([]);
  const [next, setNext] = useState<number | null>();
  const [busy, setBusy] = useState(false);
  const [error, setError] = useState("");
  const load = async () => {
    setBusy(true);
    setError("");
    try {
      const response = await request({
        history: true,
        entryId,
        beforeVersion: next ?? undefined,
      });
      if (!response.ok) throw new Error();
      const data = (await response.json()) as {
        entries: Note[];
        nextVersion: number | null;
      };
      setEntries((prev) => (next ? [...prev, ...data.entries] : data.entries));
      setNext(data.nextVersion);
    } catch {
      setEntries([]);
      setNext(undefined);
      setError("Không thể đọc lịch sử. Hãy kiểm tra lại quyền truy cập.");
    } finally {
      setBusy(false);
    }
  };
  return (
    <section className={styles.history} aria-label="Lịch sử chỉnh sửa">
      {next !== null && (
        <button type="button" disabled={busy} onClick={() => void load()}>
          {busy
            ? "Đang đọc…"
            : next
              ? "Xem phiên bản cũ hơn"
              : "Lịch sử chỉnh sửa"}
        </button>
      )}
      {error && <p role="alert">{error}</p>}
      {next === null && entries.length === 0 && <p>Chưa có phiên bản trước.</p>}
      {entries.map((note) => (
        <details key={note.version}>
          <summary>
            Phiên bản {note.version} · {time(note.updatedAt)} ·{" "}
            {statuses[note.status]}
          </summary>
          <h3>{note.title || day(note.eventDate)}</h3>
          <time dateTime={note.eventDate}>{day(note.eventDate)}</time>
          <NoteText note={note} />
        </details>
      ))}
    </section>
  );
}

function Filters({
  apply,
  busy,
}: {
  apply: (values: Query) => void;
  busy: boolean;
}) {
  const submit = (event: FormEvent<HTMLFormElement>) => {
    event.preventDefault();
    const filters: Query = {};
    new FormData(event.currentTarget).forEach((v, key) => {
      if (typeof v === "string" && v.trim()) filters[key] = v.trim();
    });
    apply(filters);
  };
  return (
    <form className={styles.filters} onSubmit={submit} aria-label="Tìm nhật ký">
      <div className={styles.search}>
        <label>
          Tìm trong nhật ký
          <input
            type="search"
            name="query"
            maxLength={300}
            placeholder="Tiêu đề, nội dung, thẻ…"
          />
        </label>
        <button type="submit" disabled={busy}>
          Tìm kiếm
        </button>
      </div>
      <details>
        <summary>Bộ lọc và sắp xếp</summary>
        <div className={styles.fields}>
          <label>
            Từ ngày
            <input type="date" name="from" />
          </label>
          <label>
            Đến ngày
            <input type="date" name="to" />
          </label>
          <label>
            Sắp xếp theo
            <select name="sort">
              <option value="event">Ngày kỷ niệm</option>
              <option value="created">Ngày tạo</option>
            </select>
          </label>
          <label>
            Người viết
            <select name="author">
              <option value="all">Cả hai</option>
              <option value="mine">Tôi</option>
              <option value="partner">Người ấy</option>
            </select>
          </label>
          <label>
            Quyền xem
            <select name="access">
              <option value="all">Tất cả</option>
              <option value="private">Riêng tư</option>
              <option value="shared">Được chia sẻ</option>
            </select>
          </label>
          <label>
            Trạng thái
            <select name="status">
              <option value="active">Đang hoạt động</option>
              {Object.entries(statuses).map(([value, label]) => (
                <option key={value} value={value}>
                  {label}
                </option>
              ))}
            </select>
          </label>
          <label>
            Tâm trạng
            <input name="mood" maxLength={200} />
          </label>
          <label>
            Thẻ
            <input name="tag" maxLength={100} />
          </label>
          <label>
            Địa điểm
            <input name="place" maxLength={200} />
          </label>
        </div>
        <div className={styles.row}>
          <button type="submit" disabled={busy}>
            Áp dụng bộ lọc
          </button>
          <button type="reset" disabled={busy} onClick={() => apply({})}>
            Xóa bộ lọc
          </button>
        </div>
      </details>
    </form>
  );
}

function DiaryDetail({
  entry,
  refresh,
  deny,
}: {
  entry: Entry;
  refresh: () => void;
  deny: () => void;
}) {
  const [busy, setBusy] = useState(false);
  const [pending, setPending] = useState<Command | null>(null);
  const [error, setError] = useState("");
  const [place, setPlace] = useState(entry.place ?? "");
  const editable = entry.status === "draft" || entry.status === "published";
  const send = async (command: Command) => {
    setBusy(true);
    setError("");
    try {
      const response = await request(command, "PATCH");
      if ([401, 403, 404].includes(response.status)) {
        deny();
        return;
      }
      if ([400, 409].includes(response.status)) {
        setPending(null);
        setError(
          response.status === 409
            ? "Bài đã thay đổi. Hãy tải lại trước khi tiếp tục."
            : "Không thể thực hiện thao tác ở trạng thái hiện tại.",
        );
        return;
      }
      if (!response.ok) throw new Error();
      const receipt = await response.json();
      if (receipt.id !== entry.id || receipt.commandId !== command.commandId)
        throw new Error();
      setPending(null);
      if (command.action === "trash" || command.action === "restore") {
        window.location.replace(
          `/diary/read?entry=${encodeURIComponent(entry.id)}${command.action === "trash" ? "&trash=1" : ""}`,
        );
        return;
      }
      refresh();
    } catch {
      setPending(command);
      setError(
        "Chưa xác nhận được kết quả. Thử lại đúng lệnh hoặc tải lại bài để kiểm tra.",
      );
    } finally {
      setBusy(false);
    }
  };
  const control = (action: Action) => (
    <button
      type="button"
      disabled={busy || !!pending}
      onClick={() => {
        if (!window.confirm(actions[action][1])) return;
        void send({
          entryId: entry.id,
          commandId: crypto.randomUUID(),
          action,
          confirmed: true,
          expectedVersion: entry.version,
          ...(action === "share" && entry.shareSpace
            ? { spaceId: entry.shareSpace }
            : {}),
          ...(action === "place" ? { place: place.trim() } : {}),
        });
      }}
    >
      {actions[action][0]}
    </button>
  );
  return (
    <article className={styles.paper} aria-label="Chi tiết nhật ký">
      <p className={styles.eyebrow}>
        {entry.mine ? "Tôi" : "Người ấy"} · {statuses[entry.status]} ·{" "}
        {entry.shared ? "Được chia sẻ" : "Riêng tư"}
      </p>
      <h1>{entry.title || "Nhật ký không tiêu đề"}</h1>
      <time dateTime={entry.eventDate}>{day(entry.eventDate)}</time>
      <NoteText note={entry} />
      {!!entry.media.length && (
        <div className={styles.gallery}>
          {entry.media.map((item, index) => {
            const url = mediaPath(item);
            return item.type.startsWith("video/") ? (
              <video
                key={index}
                controls
                preload="metadata"
                aria-label={item.title || "Video nhật ký"}
                src={url}
              />
            ) : (
              <a
                key={index}
                href={url}
                target="_blank"
                rel="noreferrer"
                aria-label={`Mở ảnh lớn: ${item.title || index + 1}`}
              >
                <Image
                  unoptimized
                  width={540}
                  height={400}
                  src={url}
                  alt={item.title || "Ảnh nhật ký"}
                />
              </a>
            );
          })}
        </div>
      )}
      <p className={styles.meta}>
        Tạo lúc {time(entry.createdAt)} · Cập nhật {time(entry.updatedAt)}
      </p>
      {entry.mine && (
        <>
          {editable && (
            <div className={styles.row}>
              <Link href={`/diary?edit=${entry.id}`}>Chỉnh sửa</Link>
              <Link href={`/diary?edit=${entry.id}&snapshot=1`}>
                Thêm vào Photobook
              </Link>
            </div>
          )}
          {editable && (
            <div className={styles.search}>
              <label>
                Địa điểm ghi trong bài
                <input
                  value={place}
                  onChange={(event) => setPlace(event.target.value)}
                  maxLength={200}
                  disabled={busy || !!pending}
                />
              </label>
              {control("place")}
            </div>
          )}
          <div className={styles.row}>
            {entry.status === "published" && (
              <>
                {entry.shared ? (
                  control("revoke")
                ) : entry.shareSpace ? (
                  control("share")
                ) : (
                  <p>Cần kết nối với người ấy để chia sẻ.</p>
                )}
                {control("archive")}
              </>
            )}
            {entry.status === "archived" && control("unarchive")}
            {entry.status === "trashed" ? control("restore") : control("trash")}
          </div>
          {error && <p role="alert">{error}</p>}
          {pending && (
            <button
              type="button"
              disabled={busy}
              onClick={() => void send(pending)}
            >
              Thử lại đúng thao tác
            </button>
          )}
          {entry.status !== "trashed" && <DiaryHistory entryId={entry.id} />}
        </>
      )}
      {entry.status !== "trashed" && (
        <InteractionPanel
          key={`m09-diary-${entry.id}`}
          sourceModule="M01"
          targetType="diary"
          targetId={entry.id}
          defaultExpanded={false}
        />
      )}
    </article>
  );
}

export default function DiaryReader({
  entryId,
  trash,
}: {
  entryId?: string;
  trash: boolean;
}) {
  const [rows, setRows] = useState<Entry[]>([]);
  const [busy, setBusy] = useState(true);
  const [error, setError] = useState("");
  const [cursor, setCursor] = useState<Query | null>(null);
  const active = useRef<Query>({});
  const sequence = useRef(0);
  const invalidate = useCallback(() => {
    sequence.current++;
  }, []);
  const deny = useCallback(() => {
    invalidate();
    setRows([]);
    setCursor(null);
    setBusy(false);
    setError(
      "Không thể đọc nhật ký này. Bài không còn khả dụng hoặc quyền xem đã thay đổi.",
    );
  }, [invalidate]);
  const load = useCallback(
    async (query: Query = {}, more?: Query) => {
      const id = ++sequence.current;
      active.current = query;
      setBusy(true);
      setError("");
      if (!more) {
        setRows([]);
        setCursor(null);
      }
      try {
        const response = await request(
          entryId
            ? { entryId, ...(trash ? { status: "trashed" } : {}) }
            : { ...query, ...more },
        );
        if (id !== sequence.current) return;
        if ([401, 403, 404].includes(response.status)) {
          deny();
          return;
        }
        if (!response.ok)
          throw new Error(response.status === 400 ? "invalid" : "failed");
        const result = (await response.json()) as Result;
        if (id !== sequence.current) return;
        setRows((items) =>
          more ? [...items, ...result.entries] : result.entries,
        );
        setCursor(result.nextCursor);
      } catch (reason) {
        if (id !== sequence.current) return;
        setRows([]);
        setCursor(null);
        setError(
          reason instanceof Error && reason.message === "invalid"
            ? "Kiểm tra lại bộ lọc và khoảng ngày."
            : "Chưa tải được nhật ký. Hãy thử lại.",
        );
      } finally {
        if (id === sequence.current) setBusy(false);
      }
    },
    [entryId, trash, deny],
  );
  const refresh = useCallback(() => {
    void load(active.current);
  }, [load]);
  useEffect(() => {
    const timer = window.setTimeout(refresh, 0);
    const onVisibility = () => {
      if (document.hidden) {
        invalidate();
        setRows([]);
        setCursor(null);
        setBusy(true);
      } else refresh();
    };
    document.addEventListener("visibilitychange", onVisibility);
    return () => {
      invalidate();
      window.clearTimeout(timer);
      document.removeEventListener("visibilitychange", onVisibility);
    };
  }, [refresh, invalidate]);
  return (
    <main className={styles.reader}>
      <nav className={styles.row} aria-label="Điều hướng nhật ký">
        {entryId && <Link href="/diary/read">← Dòng thời gian</Link>}
        <Link href="/diary">Viết nhật ký</Link>
        <button type="button" disabled={busy} onClick={refresh}>
          Tải lại
        </button>
      </nav>
      {!entryId && (
        <>
          <header>
            <p className={styles.eyebrow}>OUR SPACE · NHẬT KÝ</p>
            <h1>Những ngày đáng nhớ</h1>
            <p>
              Tìm theo ngày kỷ niệm hoặc ngày viết. Chỉ những bài bạn có quyền
              đọc mới xuất hiện.
            </p>
          </header>
          <Filters apply={(query) => void load(query)} busy={busy} />
        </>
      )}
      {busy && <p role="status">Đang tải nhật ký…</p>}
      {error && <p role="alert">{error}</p>}
      {!busy && !error && !rows.length && <p>Không có nhật ký phù hợp.</p>}
      {entryId ? (
        rows[0] && (
          <DiaryDetail
            key={rows[0].id + ":" + rows[0].version}
            entry={rows[0]}
            refresh={refresh}
            deny={deny}
          />
        )
      ) : (
        <>
          <div className={styles.grid}>
            {rows.map((entry) => (
              <Link
                className={styles.card}
                key={entry.id}
                href={`/diary/read?entry=${encodeURIComponent(entry.id)}${entry.status === "trashed" ? "&trash=1" : ""}`}
              >
                {entry.media[0]?.type.startsWith("image/") && (
                  <Image
                    unoptimized
                    width={380}
                    height={200}
                    src={mediaPath(entry.media[0])}
                    alt=""
                  />
                )}
                <time dateTime={entry.eventDate}>{day(entry.eventDate)}</time>
                <h2>{entry.title || "Nhật ký không tiêu đề"}</h2>
                <p>{entry.body}</p>
                <small>
                  {entry.mine ? "Tôi" : "Người ấy"} · {statuses[entry.status]} ·{" "}
                  {entry.shared ? "Được chia sẻ" : "Riêng tư"}
                </small>
              </Link>
            ))}
          </div>
          {cursor && (
            <button
              type="button"
              disabled={busy}
              onClick={() => void load(active.current, cursor)}
            >
              Xem thêm nhật ký
            </button>
          )}
        </>
      )}
    </main>
  );
}
