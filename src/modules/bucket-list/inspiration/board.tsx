import Image from "next/image";
import { useEffect, useState } from "react";
import { canEdit, type Item, type Save } from "../model";
import styles from "../workspace.module.css";

const kinds = {
  media: "Ảnh hoặc video M02",
  note: "Ghi chú",
  url: "Liên kết ngoài",
  diary: "Nhật ký",
  book: "Sách ảnh",
  surprise: "Bất ngờ đã tiết lộ",
  capsule: "Hộp thời gian đã mở",
  trip: "Chuyến đi",
  place: "Địa điểm",
  visit: "Lần ghé thăm",
};
const paths = {
  diary: "/diary/read?entry=",
  book: "/photobooks/",
  surprise: "/special-moments/surprises/",
  capsule: "/special-moments/capsules/",
  trip: "/trips/",
  place: "/places?id=",
  visit: "/places/visits?id=",
};
type Kind = keyof typeof kinds;
export type Pin = {
  id: string;
  revision: number;
  kind: Kind;
  title?: string;
  mime?: string;
  description?: string;
  url?: string;
  source?: string;
  evidence?: string;
  cover?: boolean;
  unavailable?: boolean;
};

function mediaUrl(item: Item, pin: Pin) {
  return "/api/bucket-list?view=boardMedia&id=" + item.id + "&pin=" + pin.id;
}
function Photo({
  item,
  pin,
  cover = false,
}: {
  item: Item;
  pin: Pin;
  cover?: boolean;
}) {
  const [failed, setFailed] = useState(false);
  if (failed) return <span>Tư liệu không còn khả dụng.</span>;
  return (
    <Image
      unoptimized
      width={cover ? 360 : 220}
      height={cover ? 168 : 150}
      alt={cover ? "Ảnh bìa" : (pin.title ?? "Ảnh")}
      src={mediaUrl(item, pin)}
      onError={() => setFailed(true)}
      style={{
        display: "block",
        objectFit: "cover",
        maxWidth: "100%",
        borderRadius: 12,
      }}
    />
  );
}
export function Cover({ item }: { item: Item }) {
  const pin = item.pins?.find((p) => p.cover);
  return pin ? <Photo key={pin.id} item={item} pin={pin} cover /> : null;
}

function Picker({ kind }: { kind: Kind }) {
  const [rows, setRows] = useState<{ source: string; title: string }[]>();
  const [error, setError] = useState(false);
  const [query, setQuery] = useState("");
  const [attempt, retry] = useState(0);
  const isMedia = kind === "media";
  useEffect(() => {
    const controller = new AbortController();
    const path = isMedia
      ? "/api/media/picker" + (query ? "?q=" + encodeURIComponent(query) : "")
      : "/api/bucket-list?view=boardSources&kind=" + kind;
    fetch(path, { signal: controller.signal, cache: "no-store" })
      .then(async (res) => {
        if (!res.ok) throw Error();
        const data = await res.json();
        if (controller.signal.aborted) return;
        setRows(
          isMedia
            ? data.media.map((m: { id: string; title: string }) => ({
                source: m.id,
                title: m.title,
              }))
            : data,
        );
      })
      .catch(() => {
        if (!controller.signal.aborted) setError(true);
      });
    return () => controller.abort();
  }, [isMedia, kind, query, attempt]);
  function refresh() {
    setRows(undefined);
    setError(false);
    retry((n) => n + 1);
  }
  useEffect(() => {
    window.addEventListener("focus", refresh);
    return () => window.removeEventListener("focus", refresh);
  }, []);
  return (
    <>
      {isMedia && (
        <div className={styles.row}>
          <label>
            Tìm trong thư viện
            <input name="search" maxLength={80} />
          </label>
          <button
            type="button"
            onClick={(event) => {
              setQuery(
                String(
                  new FormData(event.currentTarget.form!).get("search") ?? "",
                ).trim(),
              );
              refresh();
            }}
          >
            Tìm tư liệu
          </button>
        </div>
      )}
      {error ? (
        <button onClick={refresh} type="button">
          Thử tải lại danh sách
        </button>
      ) : rows === undefined ? (
        <p>Đang đọc nguồn…</p>
      ) : !rows.length ? (
        <p>Không có nội dung phù hợp mà bạn được xem.</p>
      ) : null}
      <label>
        Chọn nội dung
        <select name="source" required defaultValue="">
          <option value="">Chọn từ nguồn</option>
          {rows?.map((row) => (
            <option key={row.source} value={row.source}>
              {row.title || kinds[kind]}
            </option>
          ))}
        </select>
      </label>
    </>
  );
}
function Description({ kind, pin }: { kind: Kind; pin?: Pin }) {
  return (
    <>
      <label>
        Lời ghi chú
        <input
          name="description"
          required={kind === "note"}
          defaultValue={pin?.description}
          maxLength={1000}
        />
      </label>
      {kind === "url" && (
        <label>
          Địa chỉ trang web
          <input
            name="url"
            type="url"
            required
            maxLength={2048}
            defaultValue={pin?.url}
            placeholder="https://…"
          />
        </label>
      )}
    </>
  );
}
function PinContent({ pin, item }: { pin: Pin; item: Item }) {
  if (pin.unavailable)
    return (
      <p>Nguồn không khả dụng. Kiểm tra thùng rác hoặc quyền tại nguồn.</p>
    );
  const video = pin.mime?.startsWith("video/");
  const href =
    pin.kind === "media"
      ? mediaUrl(item, pin) + (video ? "&size=video" : "&size=viewer")
      : pin.kind === "url"
        ? pin.url
        : pin.kind === "note"
          ? undefined
          : paths[pin.kind] + pin.source;
  return (
    <>
      {pin.kind === "media" && !video && <Photo item={item} pin={pin} />}
      {href && (
        <a
          href={href}
          target="_blank"
          rel="noopener noreferrer"
          referrerPolicy="no-referrer"
        >
          {pin.title ?? pin.url} ↗
        </a>
      )}
      {pin.kind === "url" && (
        <p>Trang ngoài có thể thay đổi hoặc ngừng hoạt động.</p>
      )}
      {pin.description && <p>{pin.description}</p>}
    </>
  );
}

export function InspirationBoard({
  item,
  save,
  evidence,
}: {
  item: Item;
  save: Save;
  evidence?: string;
}) {
  const [adding, setAdding] = useState(false);
  const [kind, setKind] = useState<Kind>("media");
  const pins =
    item.pins?.filter((p) => (p.evidence ?? undefined) === evidence) ?? [];
  const editable = canEdit(item);
  const label = evidence ? "minh chứng" : "cảm hứng";
  return (
    <section>
      <h3>{evidence ? "Minh chứng" : "Bảng cảm hứng"}</h3>
      {!pins.length && <p>Chưa có {label} để hiển thị.</p>}
      <div className={styles.grid}>
        {pins.map((pin, index) => {
          const change = (op: string, data: Record<string, unknown> = {}) =>
            save({
              op: "pin." + op,
              pin: pin.id,
              revision: pin.revision,
              ...data,
            });
          const move = (other: Pin) =>
            change("move", { other: other.id, otherRevision: other.revision });
          return (
            <div className={styles.panel} key={pin.id + ":" + pin.revision}>
              <PinContent pin={pin} item={item} />
              {editable && (
                <>
                  {!pin.unavailable && (
                    <>
                      <details>
                        <summary>Sửa ghi chú hoặc đường dẫn</summary>
                        <form
                          onSubmit={(event) => {
                            event.preventDefault();
                            const data = new FormData(event.currentTarget);
                            void change("edit", {
                              description: data.get("description"),
                              url: data.get("url"),
                            });
                          }}
                        >
                          <Description kind={pin.kind} pin={pin} />
                          <button>Lưu nội dung ghim</button>
                        </form>
                      </details>
                      <div className={styles.row}>
                        {!evidence &&
                          item.role === "owner" &&
                          pin.mime?.startsWith("image/") && (
                            <button
                              type="button"
                              onClick={() => void change("cover")}
                            >
                              {pin.cover ? "Bỏ ảnh bìa" : "Đặt làm ảnh bìa"}
                            </button>
                          )}
                        {index > 0 && (
                          <button
                            type="button"
                            onClick={() => void move(pins[index - 1])}
                          >
                            Đưa lên
                          </button>
                        )}
                        {index + 1 < pins.length && (
                          <button
                            type="button"
                            onClick={() => void move(pins[index + 1])}
                          >
                            Đưa xuống
                          </button>
                        )}
                      </div>
                    </>
                  )}
                  <button type="button" onClick={() => void change("remove")}>
                    Gỡ ghim
                  </button>
                </>
              )}
            </div>
          );
        })}
      </div>
      {editable && (
        <button
          type="button"
          aria-expanded={adding}
          onClick={() => setAdding(!adding)}
        >
          {adding ? "Đóng trình chọn" : "Thêm " + label}
        </button>
      )}
      {adding && editable && (
        <form
          className={styles.panel}
          onSubmit={async (event) => {
            event.preventDefault();
            const data = new FormData(event.currentTarget);
            if (
              await save({
                op: "pin.add",
                kind,
                evidence,
                description: data.get("description"),
                url: data.get("url"),
                source: data.get("source"),
              })
            )
              setAdding(false);
          }}
        >
          <label>
            Loại nội dung
            <select
              value={kind}
              onChange={(event) => setKind(event.target.value as Kind)}
            >
              {Object.entries(kinds).map(([key, value]) => (
                <option key={key} value={key}>
                  {value}
                </option>
              ))}
            </select>
          </label>
          {kind !== "note" && kind !== "url" && (
            <Picker kind={kind} key={kind} />
          )}
          <Description kind={kind} />
          <p>
            Quyền xem tệp được quản lý tại nguồn. Chia sẻ mục này không cấp thêm
            quyền.
          </p>
          <button className={styles.primary}>Ghim vào bảng</button>
        </form>
      )}
    </section>
  );
}
