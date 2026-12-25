"use client";
import Link from "next/link";
import { useSearchParams, useRouter } from "next/navigation";
import { useEffect, useRef, useState } from "react";
import type { Access, Directory, Place } from "../directory";
import { request, PlaceError, type Write } from "../client";
import { Permissions } from "../permissions";
import styles from "../places.module.css";

type Entry = {
  place: string;
  name: string;
  branch?: string;
  mine: boolean;
  priority: number;
  note: string;
  revision: string;
};
type List = Access & {
  name: string;
  wishlist: boolean;
  description: string;
  archived: boolean;
  deleted?: string;
  deadline?: string;
};
type Detail = List & { entries: Entry[] };
const path = "/places/collections";

export function Collections() {
  const params = useSearchParams();
  return (
    <Organizer
      key={params.toString()}
      id={params.get("id")}
      placeId={params.get("place")}
    />
  );
}

function Organizer({
  id,
  placeId,
}: {
  id: string | null;
  placeId: string | null;
}) {
  const router = useRouter();
  const [loadedAt, setLoadedAt] = useState(0);
  const [lists, setLists] = useState<List[]>();
  const [list, setList] = useState<Detail>();
  const [selected, setSelected] = useState<Place>();
  const [error, setError] = useState("");
  const [saving, setSaving] = useState(false);
  const [refresh, reload] = useState(0);
  const pending = useRef<{ key: string; commandId: string } | null>(null);
  const locked = useRef(false);
  useEffect(() => {
    let active = true;
    async function load() {
      try {
        const query: Record<string, string> = { view: "collections" };
        if (id) query.collection = id;
        const [data, place] = await Promise.all([
          request<Detail | { lists: List[] }>(query),
          placeId ? request<Place>({ id: placeId }) : undefined,
        ]);
        if (!active) return;
        setLoadedAt(Date.now());
        if ("lists" in data) setLists(data.lists);
        else setList(data);
        setSelected(place);
        setError("");
      } catch (e) {
        if (active) {
          setError((e as Error).message);
          setLists(undefined);
          setList(undefined);
          setSelected(undefined);
        }
      }
    }
    void load();
    return () => {
      active = false;
    };
  }, [id, placeId, refresh]);
  const save: Write = async (fields) => {
    if (locked.current) throw new PlaceError(409);
    const data = {
      id: list?.id,
      version: list?.version,
      ...fields,
      op: "list." + fields.op,
    };
    const key = JSON.stringify(data);
    if (pending.current?.key !== key)
      pending.current = { key, commandId: crypto.randomUUID() };
    locked.current = true;
    setSaving(true);
    setError("");
    try {
      const result = await request<{ id: string }>(
        {},
        { ...data, commandId: pending.current.commandId },
      );
      pending.current = null;
      if (fields.op === "create" || fields.op === "restore")
        router.push(
          path +
            "?id=" +
            result.id +
            (placeId ? "&place=" + encodeURIComponent(placeId) : ""),
        );
      else if (fields.op === "trash") router.replace(path);
      else reload((r) => r + 1);
      return result.id;
    } catch (e) {
      if (e instanceof PlaceError && [401, 403].includes(e.status)) {
        setList(undefined);
        setLists(undefined);
        setSelected(undefined);
      }
      setError((e as Error).message);
      throw e;
    } finally {
      locked.current = false;
      setSaving(false);
    }
  };
  const act = (fields: Record<string, unknown>) =>
    void save(fields).catch(() => {});
  const editable =
    list && !list.archived && !list.frozen && list.role !== "viewer";
  return (
    <main className={styles.shell}>
      <header>
        <Link href="/places">Địa điểm và hẹn hò</Link>
        <h1>Wishlist và bộ sưu tập</h1>
        {id && <Link href={path}>Tất cả danh sách</Link>}
      </header>
      {error && (
        <p role="alert">
          {error} <button onClick={() => reload((r) => r + 1)}>Tải lại</button>
        </p>
      )}
      {!error && !lists && !list && <p role="status">Đang tải…</p>}
      {saving && <p role="status">Đang lưu…</p>}
      {selected && (
        <p>
          Địa điểm đã chọn · {selected.name} {selected.details.branch}
        </p>
      )}
      {lists && (
        <div className={styles.layout}>
          <form
            onSubmit={(e) => {
              e.preventDefault();
              const form = new FormData(e.currentTarget);
              act({
                op: "create",
                name: form.get("title"),
                description: form.get("description"),
                wishlist: form.get("kind") === "wishlist",
              });
            }}
          >
            <h2>Tạo danh sách</h2>
            <label>
              Tên danh sách
              <input name="title" required maxLength={180} pattern=".*\S.*" />
            </label>
            <label>
              Loại danh sách
              <select name="kind">
                <option value="wishlist">Wishlist · Muốn đến</option>
                <option value="collection">Bộ sưu tập</option>
              </select>
            </label>
            <label>
              Mô tả
              <textarea name="description" />
            </label>
            <p>Riêng tư khi tạo. Bạn có thể chia sẻ sau khi lưu.</p>
            <button type="submit" disabled={saving}>
              Tạo danh sách riêng
            </button>
          </form>
          <section>
            {!lists.length && (
              <p>
                Chưa có danh sách. Tạo Wishlist đầu tiên để lưu những nơi bạn
                muốn đến.
              </p>
            )}
            {lists.map((c) => (
              <article key={c.id}>
                <small>
                  {c.wishlist ? "Wishlist" : "Bộ sưu tập"} ·{" "}
                  {c.deleted
                    ? "Thùng rác"
                    : c.archived
                      ? "Lưu trữ"
                      : c.role === "owner" && !c.grant
                        ? "Riêng tư"
                        : "Đã chia sẻ"}
                </small>
                <h2>{c.name}</h2>
                <p>{c.description}</p>
                {c.deadline ? (
                  <>
                    <p>
                      Hạn khôi phục ·{" "}
                      {new Date(c.deadline).toLocaleString("vi-VN", {
                        timeZoneName: "short",
                      })}
                    </p>
                    <button
                      disabled={saving || Date.parse(c.deadline) <= loadedAt}
                      onClick={() => {
                        if (
                          confirm(
                            "Khôi phục riêng tư và giữ những liên kết còn hợp lệ?",
                          )
                        )
                          act({
                            op: "restore",
                            id: c.id,
                            version: c.version,
                            confirmed: true,
                          });
                      }}
                    >
                      Khôi phục {c.name}
                    </button>
                  </>
                ) : (
                  <Link
                    href={
                      path +
                      "?id=" +
                      c.id +
                      (selected ? "&place=" + selected.id : "")
                    }
                  >
                    Mở {c.name}
                  </Link>
                )}
              </article>
            ))}
          </section>
        </div>
      )}
      {list && (
        <>
          <article>
            <small>
              {list.wishlist ? "Wishlist · Muốn đến" : "Bộ sưu tập"}
              {list.archived ? " · Lưu trữ" : ""}
            </small>
            <h2>{list.name}</h2>
            <p>{list.description}</p>
            {editable && (
              <details>
                <summary>Sửa danh sách</summary>
                <form
                  key={list.version}
                  onSubmit={(e) => {
                    e.preventDefault();
                    const f = new FormData(e.currentTarget);
                    act({
                      op: "edit",
                      name: f.get("title"),
                      description: f.get("description"),
                    });
                  }}
                >
                  <label>
                    Tên danh sách
                    <input
                      name="title"
                      defaultValue={list.name}
                      required
                      maxLength={180}
                    />
                  </label>
                  <label>
                    Mô tả
                    <textarea
                      name="description"
                      defaultValue={list.description}
                    />
                  </label>
                  <button type="submit" disabled={saving}>
                    Lưu thay đổi
                  </button>
                </form>
              </details>
            )}
            <Permissions item={list} save={save} />
            {list.role === "owner" && !list.frozen && (
              <>
                <button
                  disabled={saving}
                  onClick={() =>
                    act({
                      op: list.archived ? "unarchive" : "archive",
                      confirmed: true,
                    })
                  }
                >
                  {list.archived ? "Bỏ lưu trữ" : "Lưu trữ danh sách"}
                </button>
                <button
                  disabled={saving}
                  onClick={() => {
                    if (
                      confirm(
                        "Đưa danh sách vào thùng rác 30 ngày và thu hồi chia sẻ? Tất cả địa điểm và lần ghé vẫn được giữ.",
                      )
                    )
                      act({ op: "trash", confirmed: true });
                  }}
                >
                  Xóa danh sách
                </button>
              </>
            )}
          </article>
          <div className={styles.layout}>
            {editable ? (
              <Picker
                key={list.id + refresh}
                selected={selected}
                list={list}
                saving={saving}
                add={(places) => act({ op: "add", places })}
              />
            ) : (
              <p>Danh sách chỉ đọc.</p>
            )}
            <section>
              <h2>{list.entries.length} địa điểm hiển thị</h2>
              {!list.entries.length && (
                <p>Chưa có địa điểm nào hiển thị trong danh sách này.</p>
              )}
              {list.entries.map((entry, i) => {
                const move = (peer: Entry) =>
                  act({
                    op: "move",
                    place: entry.place,
                    revision: entry.revision,
                    peer: peer.place,
                    peerRevision: peer.revision,
                  });
                return (
                  <article key={entry.revision}>
                    <h3>
                      <Link href={"/places?id=" + entry.place}>
                        {entry.name} {entry.branch}
                      </Link>
                    </h3>
                    <small>
                      {entry.mine ? "Bạn thêm" : "Người đồng hành thêm"} ·{" "}
                      {
                        ["Ưu tiên thường", "Ưu tiên cao", "Ưu tiên nhất"][
                          entry.priority
                        ]
                      }
                    </small>
                    <p>{entry.note}</p>
                    {!list.archived && !list.frozen && (
                      <Link
                        href={
                          "/places/plans?place=" +
                          entry.place +
                          "&collection=" +
                          list.id
                        }
                      >
                        Lập kế hoạch hẹn cho {entry.name}
                      </Link>
                    )}
                    {editable && (
                      <>
                        <details>
                          <summary>Ghi chú và ưu tiên</summary>
                          <form
                            onSubmit={(e) => {
                              e.preventDefault();
                              const f = new FormData(e.currentTarget);
                              act({
                                op: "note",
                                place: entry.place,
                                revision: entry.revision,
                                note: f.get("note"),
                                priority: Number(f.get("priority")),
                              });
                            }}
                          >
                            <label>
                              Ghi chú riêng của danh sách
                              <textarea name="note" defaultValue={entry.note} />
                            </label>
                            <label>
                              Ưu tiên
                              <select
                                name="priority"
                                defaultValue={entry.priority}
                              >
                                <option value="0">Thường</option>
                                <option value="1">Cao</option>
                                <option value="2">Cao nhất</option>
                              </select>
                            </label>
                            <button type="submit" disabled={saving}>
                              Lưu ghi chú
                            </button>
                          </form>
                        </details>
                        {i > 0 && (
                          <button
                            disabled={saving}
                            onClick={() => move(list.entries[i - 1])}
                          >
                            Đưa {entry.name} lên
                          </button>
                        )}
                        {i + 1 < list.entries.length && (
                          <button
                            disabled={saving}
                            onClick={() => move(list.entries[i + 1])}
                          >
                            Đưa {entry.name} xuống
                          </button>
                        )}
                        <button
                          disabled={saving}
                          onClick={() =>
                            act({
                              op: "remove",
                              place: entry.place,
                              revision: entry.revision,
                            })
                          }
                        >
                          Gỡ {entry.name} khỏi danh sách
                        </button>
                      </>
                    )}
                  </article>
                );
              })}
            </section>
          </div>
        </>
      )}
    </main>
  );
}

function Picker({
  list,
  selected,
  saving,
  add,
}: {
  list: Detail;
  selected?: Place;
  saving: boolean;
  add: (ids: string[]) => void;
}) {
  const [data, setData] = useState<Directory>();
  const [error, setError] = useState("");
  const [offset, setOffset] = useState(0);
  const [text, setText] = useState("");
  const [retry, setRetry] = useState(0);
  useEffect(() => {
    let active = true;
    request<Directory>({ text, offset: String(offset) })
      .then((d) => {
        if (active) {
          setData(d);
          setError("");
        }
      })
      .catch((e) => {
        if (active) {
          setError(e.message);
          setData(undefined);
        }
      });
    return () => {
      active = false;
    };
  }, [offset, text, retry]);
  const included = (id: string) => list.entries.some((e) => e.place === id);
  return (
    <aside>
      <h3>Thêm địa điểm</h3>
      <p>
        Người xem danh sách chỉ thấy những nơi họ có quyền mở. Địa điểm riêng tư
        vẫn được ẩn.
      </p>
      {selected && !selected.archived && !included(selected.id) && (
        <button disabled={saving} onClick={() => add([selected.id])}>
          Thêm {selected.name}
        </button>
      )}
      <form
        onSubmit={(e) => {
          e.preventDefault();
          setOffset(0);
          setText(String(new FormData(e.currentTarget).get("search")));
        }}
      >
        <label>
          Tìm trong địa điểm đã lưu
          <input type="search" name="search" />
        </label>
        <button>Tìm</button>
      </form>
      {error && (
        <p role="alert">
          {error}
          <button onClick={() => setRetry((n) => n + 1)}>Thử lại</button>
        </p>
      )}
      {data && (
        <form
          onSubmit={(e) => {
            e.preventDefault();
            const ids = new FormData(e.currentTarget)
              .getAll("places")
              .map(String);
            if (ids.length) add(ids);
          }}
        >
          {data.places.map((p) => (
            <label key={p.id}>
              <input
                type="checkbox"
                name="places"
                value={p.id}
                disabled={included(p.id)}
              />
              {p.name} {p.details.branch} {included(p.id) ? "· Đã thêm" : ""}
            </label>
          ))}
          {!data.count && <p>Chưa tìm thấy địa điểm phù hợp.</p>}
          <button type="submit" disabled={saving}>
            Thêm mục đã chọn
          </button>
          {offset > 0 && (
            <button type="button" onClick={() => setOffset(offset - data.size)}>
              Trang trước
            </button>
          )}
          {offset + data.size < data.count && (
            <button type="button" onClick={() => setOffset(offset + data.size)}>
              Trang sau
            </button>
          )}
        </form>
      )}
    </aside>
  );
}
