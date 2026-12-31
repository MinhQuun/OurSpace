"use client";
import Link from "next/link";
import { useEffect, useEffectEvent, useRef, useState } from "react";
import { PlaceError, request, type Write } from "./client";
import {
  categories,
  directions,
  safeUrl,
  type Place,
  type Directory,
} from "./directory";
import { Editor } from "./editor";
import { Permissions } from "./permissions";
import { PlacesOverview } from "./overview";
import { PlaceReferences } from "./references/references";
import { TripExpenseLinks } from "./references/trip-expense";
import { TrashAction } from "./references/trash-action";
import { Reviews } from "./reviews/reviews";
import { FoodMenu, FoodPreferences } from "./menu/menu";
import styles from "./places.module.css";
import InteractionPanel from "@/modules/couple-interaction/features/panel/interaction-panel";

function Facts({ place: p }: { place: Place }) {
  const d = p.details,
    link = directions(d);
  return (
    <>
      <small>{p.categories.map((k) => categories[k]).join(" · ")}</small>
      <h2>
        {p.name}
        {d.branch ? " · " + d.branch : ""}
      </h2>
      <p>{[d.brand, d.address, d.area, d.price].filter(Boolean).join(" · ")}</p>
      <p>
        {p.tags.map((tag) => (
          <span key={tag}>#{tag} </span>
        ))}
      </p>
      <small>
        {p.role === "owner" ? "Bạn thêm" : "Người đồng hành thêm"} · Cập nhật{" "}
        {new Date(p.updated).toLocaleDateString("vi-VN")}
      </small>
      <p>
        {link ? (
          <a target="_blank" rel="noreferrer" href={link}>
            Mở chỉ đường ↗
          </a>
        ) : (
          "Thêm địa chỉ hoặc bản đồ để chỉ đường."
        )}
      </p>
    </>
  );
}

export function Places() {
  const [query, setQuery] = useState<Record<string, string>>({});
  const [directory, setDirectory] = useState<Directory>();
  const [place, setPlace] = useState<Place>();
  const [editor, setEditor] = useState(false);
  const [busy, setBusy] = useState(false);
  const [loading, setLoading] = useState(true);
  const [message, setMessage] = useState("");
  const [grid, setGrid] = useState(true);
  const serial = useRef(0);
  const pending = useRef<{ key: string; id: string } | null>(null);
  const writing = useRef(false);
  async function load(id?: string, filters = query) {
    const ticket = ++serial.current;
    setMessage("");
    setLoading(true);
    try {
      const data = await request<Place | Directory>(id ? { id } : filters);
      if (ticket !== serial.current) return;
      setEditor(false);
      if ("places" in data) {
        setDirectory(data);
        setPlace(undefined);
        setQuery(filters);
      } else setPlace(data);
    } catch (err) {
      if (ticket === serial.current) {
        setPlace(undefined);
        setDirectory(undefined);
        setMessage((err as Error).message);
      }
    } finally {
      if (ticket === serial.current) setLoading(false);
    }
  }
  function navigate(id?: string) {
    history.pushState(
      null,
      "",
      id ? "/places?id=" + encodeURIComponent(id) : "/places",
    );
    void load(id);
    window.scrollTo(0, 0);
  }
  const restoreUrl = useEffectEvent(() => {
    void load(new URLSearchParams(location.search).get("id") ?? undefined);
  });
  useEffect(() => {
    const sync = () => restoreUrl();
    sync();
    window.addEventListener("popstate", sync);
    return () => {
      window.removeEventListener("popstate", sync);
    };
  }, []);
  const save: Write = async (fields, open = false) => {
    if (writing.current) throw new PlaceError(409);
    writing.current = true;
    setBusy(true);
    setMessage("");
    const key = JSON.stringify(fields);
    if (pending.current?.key !== key)
      pending.current = { key, id: crypto.randomUUID() };
    try {
      const result = await request<{ id: string }>(
        {},
        { ...fields, commandId: pending.current.id },
      );
      pending.current = null;
      if (fields.op === "place.trash") {
        history.pushState(null, "", "/places");
        await load();
      } else {
        if (open) history.pushState(null, "", "/places?id=" + result.id);
        await load(open ? result.id : place?.id);
      }
      return result.id;
    } catch (e) {
      if (e instanceof PlaceError && [401, 403].includes(e.status)) {
        setPlace(undefined);
        setDirectory(undefined);
        setEditor(false);
      }
      setMessage((e as Error).message);
      throw e;
    } finally {
      setBusy(false);
      writing.current = false;
    }
  };
  const offset = Number(query.offset || 0);
  return (
    <main className={styles.shell}>
      <header>
        <Link href="/">← Trang chủ</Link>
        <h1>Địa điểm và hẹn hò</h1>
        <nav>
          <button disabled={busy} onClick={() => navigate()}>
            Tất cả địa điểm
          </button>
          {!editor && (
            <>
              <Link
                href={
                  place
                    ? "/places/collections?place=" + place.id
                    : "/places/collections"
                }
              >
                {place
                  ? "Thêm vào Wishlist hoặc bộ sưu tập"
                  : "Wishlist và bộ sưu tập"}
              </Link>
              <Link href="/places/plans">Kế hoạch hẹn</Link>
              <Link href="/places/visits">Lần ghé</Link>
              <Link href="/places/discover">Tìm, chọn và thống kê</Link>
              <Link href="/places/discover?favorite=mine">Địa điểm yêu thích</Link>
              <Link href="/places/portability">Sao lưu và xuất dữ liệu</Link>
            </>
          )}
          {!loading && !editor && !place && (
            <button
              onClick={() => {
                setMessage("");
                setEditor(true);
              }}
            >
              Thêm địa điểm
            </button>
          )}
        </nav>
      </header>
      {message && (
        <p role="alert">
          {message}{" "}
          {!editor && (
            <button
              onClick={() =>
                void load(
                  new URLSearchParams(location.search).get("id") ?? undefined,
                )
              }
            >
              Thử lại
            </button>
          )}
        </p>
      )}
      {busy && <p role="status">Đang lưu…</p>}
      {directory && !loading && !editor && !place && Object.keys(query).length === 0 && (
        <PlacesOverview />
      )}
      {loading ? (
        <p role="status">Đang tải…</p>
      ) : editor ? (
        <Editor
          initial={place}
          save={save}
          busy={busy}
          onCancel={() => {
            setEditor(false);
            setMessage("");
          }}
        />
      ) : place ? (
        <article>
          <Facts place={place} />
          <p>{place.details.note}</p>
          {place.details.source && safeUrl(place.details.source) && (
            <p>
              <a
                href={safeUrl(place.details.source)}
                rel="noreferrer"
                target="_blank"
              >
                Xem nguồn ↗
              </a>
            </p>
          )}
          {place.archived && <strong>Đã lưu trữ</strong>}
          {place.frozen && (
            <p>Không gian đã tạm dừng. Địa điểm chỉ có thể xem.</p>
          )}
          {!place.frozen && !place.archived && place.role !== "viewer" && (
            <button onClick={() => setEditor(true)}>Sửa địa điểm</button>
          )}
          {!place.frozen && !place.archived && (
            <p>
              <Link href={"/places/visits?place=" + place.id}>Ghi lần ghé</Link>
              <Link href={"/places/plans?place=" + place.id}>
                Lập kế hoạch hẹn
              </Link>
            </p>
          )}
          {!place.frozen && place.role === "owner" && (
            <button
              onClick={() => {
                void save({
                  op: place.archived ? "unarchive" : "archive",
                  id: place.id,
                  version: place.version,
                  confirmed: true,
                }).catch(() => {});
              }}
            >
              {place.archived ? "Đưa về danh sách" : "Lưu trữ"}
            </button>
          )}
          {!place.frozen && place.role === "owner" && (
            <TrashAction
              target={place.id}
              kind="place"
              onConfirm={() =>
                save({
                  op: "place.trash",
                  id: place.id,
                  version: place.version,
                  confirmed: true,
                })
              }
            />
          )}
          <Permissions item={place} save={save} />
          <PlaceReferences
            key={place.id + "-references"}
            target={place.id}
            kind="place"
            canEdit={
              !place.frozen && !place.archived && place.role !== "viewer"
            }
          />
          <TripExpenseLinks
            key={place.id + "-trip"}
            target={place.id}
            kind="place"
            canEdit={!place.archived}
          />
          <FoodPreferences key={place.id + "-preferences"} place={place.id} />
          <FoodMenu
            key={place.id + "-menu"}
            place={place.id}
            categories={place.categories}
            canEdit={
              !place.frozen && !place.archived && place.role !== "viewer"
            }
          />
          <Reviews
            key={place.id}
            place={place.id}
            categories={place.categories}
          />
          <InteractionPanel
            key={`m09-place-${place.id}`}
            sourceModule="M03"
            targetType="place"
            targetId={place.id}
            defaultExpanded={false}
          />
        </article>
      ) : (
        directory && (
          <div className={styles.layout}>
            <form
              key={JSON.stringify(query)}
              onSubmit={(e) => {
                e.preventDefault();
                void load(
                  undefined,
                  Object.fromEntries(new FormData(e.currentTarget)) as Record<
                    string,
                    string
                  >,
                );
              }}
            >
              <label>
                Tìm địa điểm
                <input
                  type="search"
                  name="text"
                  defaultValue={query.text}
                  placeholder="Tên, thẻ hoặc ghi chú"
                />
              </label>
              <details open={!!Object.keys(query).length}>
                <summary>Bộ lọc</summary>
                <label>
                  Nhóm
                  <select name="category" defaultValue={query.category}>
                    <option value="">Tất cả</option>
                    {Object.entries(categories).map(([k, t]) => (
                      <option key={k} value={k}>
                        {t}
                      </option>
                    ))}
                  </select>
                </label>
                <label>
                  Khu vực
                  <input name="area" defaultValue={query.area} />
                </label>
                <label>
                  Thẻ
                  <input name="tag" defaultValue={query.tag} />
                </label>
                <label>
                  Người thêm
                  <select name="by" defaultValue={query.by}>
                    <option value="">Tất cả</option>
                    <option value="me">Tôi</option>
                    <option value="partner">Người đồng hành</option>
                  </select>
                </label>
                <label>
                  Giá tham khảo
                  <select name="price" defaultValue={query.price}>
                    <option value="">Tất cả</option>
                    {["Bình dân", "Vừa phải", "Cao"].map((t) => (
                      <option key={t}>{t}</option>
                    ))}
                  </select>
                </label>
                <label>
                  Sắp xếp
                  <select name="sort" defaultValue={query.sort}>
                    <option value="updated">Mới cập nhật</option>
                    <option value="name">Tên</option>
                    <option value="created">Mới thêm</option>
                  </select>
                </label>
                <label>
                  <input
                    type="checkbox"
                    name="archived"
                    value="true"
                    defaultChecked={query.archived === "true"}
                  />
                  Đã lưu trữ
                </label>
              </details>
              <button type="submit">Tìm kiếm</button>
              <button type="button" onClick={() => void load(undefined, {})}>
                Xóa bộ lọc
              </button>
            </form>
            <div>
              <nav>
                <strong>{directory.count} địa điểm</strong>
                <button onClick={() => setGrid(!grid)}>
                  {grid ? "Dạng danh sách" : "Dạng lưới"}
                </button>
              </nav>
              {!directory.count && (
                <p>
                  Không có địa điểm phù hợp. Hãy thêm địa điểm hoặc xóa bộ lọc.
                </p>
              )}
              <div className={grid ? styles.grid : ""}>
                {directory.places.map((p) => (
                  <article key={p.id}>
                    <Facts place={p} />
                    <button onClick={() => navigate(p.id)}>Xem {p.name}</button>
                  </article>
                ))}
              </div>
              {offset > 0 && (
                <button
                  onClick={() =>
                    void load(undefined, {
                      ...query,
                      offset: String(offset - directory.size),
                    })
                  }
                >
                  Trang trước
                </button>
              )}
              {offset + directory.size < directory.count && (
                <button
                  onClick={() =>
                    void load(undefined, {
                      ...query,
                      offset: String(offset + directory.size),
                    })
                  }
                >
                  Trang sau
                </button>
              )}
            </div>
          </div>
        )
      )}
    </main>
  );
}
