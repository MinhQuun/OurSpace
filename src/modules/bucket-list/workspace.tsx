"use client";

import Link from "next/link";
import { useEffect, useRef, useState } from "react";
import {
  canEdit,
  initialFilter,
  kinds,
  matches,
  roles,
  statuses,
  type Item,
  type Save,
} from "./model";
import { Members } from "./collections/members";
import { WishForm } from "./wishes/wish-form";
import styles from "./workspace.module.css";

const api = "/api/bucket-list";
async function read(id?: string): Promise<Item[]> {
  const response = await fetch(
    api + (id ? "?id=" + encodeURIComponent(id) : ""),
    { cache: "no-store" },
  );
  if (!response.ok) throw new Error(String(response.status));
  return response.json();
}
function message(error: unknown) {
  switch (error instanceof Error ? error.message : "") {
    case "401":
      return "Hãy đăng nhập để tiếp tục.";
    case "403":
      return "Quyền truy cập đã thay đổi. Không thể thực hiện thao tác.";
    case "409":
      return "Phiên bản đã thay đổi. Hãy kiểm tra lại trước khi lưu.";
    case "400":
      return "Hãy kiểm tra lại dữ liệu đã nhập.";
    case "429":
      return "Có quá nhiều yêu cầu. Vui lòng thử lại sau.";
    default:
      return "Không kết nối được. Kiểm tra mạng và thử lại.";
  }
}

export function BucketWorkspace() {
  const [items, setItems] = useState<Item[]>([]);
  const [selected, setSelected] = useState<Item>();
  const [form, setForm] = useState<keyof typeof kinds>();
  const [busy, setBusy] = useState<boolean | "saving">(true);
  const [error, setError] = useState("");
  const [notice, setNotice] = useState("");
  const [filter, setFilter] = useState(initialFilter);
  const [count, setCount] = useState(12);
  const [list, setList] = useState(false);
  const [sort, setSort] = useState(false);
  const pending = useRef({ json: "", commandId: "" });
  const dirty = useRef(false);
  const saving = useRef(false);

  useEffect(() => {
    let active = true;
    const warn = (e: BeforeUnloadEvent) => {
      if (dirty.current) {
        e.preventDefault();
        e.returnValue = true;
      }
    };
    window.addEventListener("beforeunload", warn);
    const id = new URLSearchParams(location.search).get("id") ?? undefined;
    Promise.all([read(), id ? read(id) : Promise.resolve([])])
      .then(([all, [item]]) => {
        if (active) {
          setItems(all);
          setSelected(item);
        }
      })
      .catch((e) => {
        if (active) setError(message(e));
      })
      .finally(() => {
        if (active) setBusy(false);
      });
    return () => {
      active = false;
      window.removeEventListener("beforeunload", warn);
    };
  }, []);
  function leave() {
    if (dirty.current && !confirm("Bỏ thay đổi chưa lưu?")) return false;
    dirty.current = false;
    pending.current = { json: "", commandId: "" };
    setNotice("");
    setError("");
    return true;
  }
  function show(item?: Item) {
    setSelected(item);
    setForm(undefined);
    window.history.replaceState(
      null,
      "",
      item ? "?id=" + item.id : "/bucket-list",
    );
    window.scrollTo(0, 0);
  }
  async function open(id?: string) {
    if (!leave()) return;
    setBusy(true);
    try {
      const [all, [item]] = await Promise.all([
        read(),
        id ? read(id) : Promise.resolve([]),
      ]);
      setItems(all);
      show(item);
    } catch (e) {
      setItems([]);
      show();
      setError(message(e));
    } finally {
      setBusy(false);
    }
  }
  const save: Save = async (fields, close = false) => {
    if (saving.current) return false;
    saving.current = true;
    setBusy("saving");
    setNotice("");
    setError("");
    let recorded = false;
    try {
      const body = { id: selected?.id, version: selected?.version, ...fields };
      const json = JSON.stringify(body);
      if (pending.current.json !== json)
        pending.current = { json, commandId: crypto.randomUUID() };
      const response = await fetch(api, {
        method: "POST",
        headers: { "Content-Type": "application/json" },
        body: JSON.stringify({ ...body, commandId: pending.current.commandId }),
      });
      if (!response.ok) throw new Error(String(response.status));
      const { id } = await response.json();
      if (!id) throw new Error();
      recorded = true;
      dirty.current = false;
      const [all, [item]] = await Promise.all([
        read(),
        close ? Promise.resolve([]) : read(id),
      ]);
      pending.current = { json: "", commandId: "" };
      setItems(all);
      show(item);
      setNotice("Đã lưu");
      return true;
    } catch (e) {
      setError(
        (recorded ? "Đã ghi, chưa tải lại được. " : "Chưa xác nhận lưu. ") +
          message(e),
      );
      return false;
    } finally {
      setBusy(false);
      saving.current = false;
    }
  };
  const results = items.filter((item) => matches(item, filter));
  if (sort) results.sort((a, b) => a.title.localeCompare(b.title, "vi"));
  const change = (patch: Partial<typeof filter>) => {
    setFilter({ ...filter, ...patch });
    setCount(12);
  };
  const create = (kind: keyof typeof kinds) => {
    if (leave()) {
      show();
      setForm(kind);
    }
  };
  return (
    <main className={styles.main}>
      <Link href="/">← Our Space</Link>
      <h1>Ước muốn và mục tiêu</h1>
      <div className={styles.feedback}>
        <span role="status">
          {busy ? (busy === "saving" ? "Đang lưu…" : "Đang tải…") : notice}
        </span>
        {error && (
          <div role="alert">
            {error}{" "}
            <button disabled={!!busy} onClick={() => open(selected?.id)}>
              Tải lại
            </button>
          </div>
        )}
      </div>
      <fieldset
        disabled={!!busy}
        onInput={(e) => {
          if ((e.target as HTMLElement).closest("form")) dirty.current = true;
        }}
      >
        {(selected || form) && (
          <button onClick={() => open()}>← Danh sách</button>
        )}
        {form ? (
          <div className={styles.panel}>
            <WishForm
              item={selected}
              kind={form}
              items={items}
              save={save}
              cancel={() => {
                if (leave()) setForm(undefined);
              }}
            />
          </div>
        ) : selected ? (
          <Detail
            item={selected}
            items={items}
            open={open}
            save={save}
            edit={() => setForm(selected.kind)}
          />
        ) : (
          <>
            <div className={styles.row}>
              <button className={styles.primary} onClick={() => create("wish")}>
                + Thêm ước muốn
              </button>
              <button onClick={() => create("collection")}>
                + Tạo bộ sưu tập
              </button>
              <button onClick={() => open()}>Làm mới</button>
            </div>
            <p>
              Ý tưởng và trải nghiệm bạn muốn thực hiện. Lưu riêng địa điểm ở{" "}
              <Link href="/places">Địa điểm</Link>.
            </p>
            <div className={styles.row}>
              {Object.entries({
                active: "Thư viện",
                archive: "Lưu trữ",
                trash: "Thùng rác",
              }).map(([key, label]) => (
                <button
                  key={key}
                  aria-pressed={filter.section === key}
                  onClick={() => change({ ...initialFilter, section: key })}
                >
                  {label}
                </button>
              ))}
            </div>
            <div className={styles.grid}>
              <label>
                Tìm kiếm
                <input
                  type="search"
                  placeholder="Tên, thẻ, danh mục…"
                  value={filter.query}
                  onChange={(e) => change({ query: e.target.value })}
                />
              </label>
              <label>
                Loại
                <select
                  value={filter.kind}
                  onChange={(e) => change({ kind: e.target.value })}
                >
                  <option value="">Tất cả</option>
                  {Object.entries(kinds).map(([v, l]) => (
                    <option key={v} value={v}>
                      {l}
                    </option>
                  ))}
                </select>
              </label>
              <label>
                Phạm vi
                <select
                  value={filter.scope}
                  onChange={(e) => change({ scope: e.target.value })}
                >
                  <option value="">Tất cả</option>
                  <option value="private">Riêng tư</option>
                  <option value="shared">Chia sẻ</option>
                </select>
              </label>
              <label>
                Trạng thái
                <select
                  value={filter.state}
                  onChange={(e) => change({ state: e.target.value })}
                >
                  <option value="">Tất cả</option>
                  {Object.entries(statuses).map(([v, l]) => (
                    <option key={v} value={v}>
                      {l}
                    </option>
                  ))}
                </select>
              </label>
            </div>
            <div className={styles.row}>
              <button onClick={() => setSort(!sort)}>
                {sort ? "Xếp theo cập nhật" : "Xếp theo tên"}
              </button>
              <button onClick={() => setList(!list)}>
                {list ? "Dạng thẻ" : "Dạng danh sách"}
              </button>
              <button onClick={() => change(initialFilter)}>Xóa bộ lọc</button>
            </div>
            {!busy && !error && !results.length && (
              <p>
                {items.length
                  ? "Không có mục phù hợp."
                  : "Hãy thêm ước muốn đầu tiên của bạn."}
              </p>
            )}
            <div className={list ? styles.stack : styles.grid}>
              {results.slice(0, count).map((item) => (
                <button
                  className={styles.card}
                  key={item.id}
                  onClick={() => open(item.id)}
                >
                  <span>
                    {kinds[item.kind]} ·{" "}
                    {item.isShared ? "Chia sẻ" : "Riêng tư"}
                  </span>
                  <strong>{item.title}</strong>
                  <span>
                    {[
                      item.status && statuses[item.status],
                      item.category,
                      item.priority,
                      ...item.tags,
                    ]
                      .filter(Boolean)
                      .join(" · ")}
                  </span>
                </button>
              ))}
            </div>
            {results.length > count && (
              <button onClick={() => setCount(count + 12)}>Xem thêm</button>
            )}
          </>
        )}
      </fieldset>
    </main>
  );
}

function Detail({
  item,
  items,
  save,
  edit,
  open,
}: {
  item: Item;
  items: Item[];
  save: Save;
  edit: () => void;
  open: (id: string) => void;
}) {
  const owner = item.role === "owner";
  const { partner, grant } = item;
  return (
    <article key={item.id + ":" + item.version} className={styles.panel}>
      <p>
        {kinds[item.kind]} · {item.isShared ? "Chia sẻ" : "Riêng tư"} ·{" "}
        {roles[item.role]} · v{item.version}
      </p>
      <h2>{item.title}</h2>
      {item.archived && <p>Đã lưu trữ</p>}
      {item.frozen && <p>Đã ngắt kết nối. Chỉnh sửa chung bị khóa.</p>}
      {item.status && (
        <p>
          {statuses[item.status]} {item.fulfilledDate} {item.fulfillmentNote}
        </p>
      )}
      <p>{item.description}</p>
      <p>
        {[item.category, ...item.tags, item.priority, item.timeframe]
          .filter(Boolean)
          .join(" · ")}
      </p>
      {item.deleted ? (
        <>
          <p>
            Đã xóa ngày {new Date(item.deleted).toLocaleDateString("vi")}. Giữ
            ít nhất 30 ngày.
          </p>
          <button onClick={() => save({ op: "restore" })}>Khôi phục</button>
        </>
      ) : (
        <>
          <div className={styles.row}>
            {canEdit(item) && (
              <button className={styles.primary} onClick={edit}>
                Chỉnh sửa
              </button>
            )}
            {owner && !item.frozen && (
              <button
                onClick={() =>
                  save({ op: item.archived ? "unarchive" : "archive" })
                }
              >
                {item.archived ? "Bỏ lưu trữ" : "Lưu trữ"}
              </button>
            )}
          </div>
          {item.kind === "collection" ? (
            <Members {...{ item, items, save, open }} />
          ) : (
            <section>
              <h3>Bộ sưu tập</h3>
              {items
                .filter((x) => !x.deleted && x.members?.includes(item.id))
                .map((x) => (
                  <button key={x.id} onClick={() => open(x.id)}>
                    {x.title}
                  </button>
                ))}
              {items
                .filter(
                  (x) =>
                    x.members && !x.members.includes(item.id) && canEdit(x),
                )
                .map((x) => (
                  <button
                    key={x.id}
                    onClick={() =>
                      save({
                        id: x.id,
                        version: x.version,
                        op: "add",
                        wishes: [item.id],
                      })
                    }
                  >
                    Thêm vào {x.title}
                  </button>
                ))}
            </section>
          )}
          {owner && (
            <section>
              <h3>Quyền truy cập</h3>
              {grant ? (
                <>
                  <p>
                    {grant.recipientName} · {roles[grant.role]}
                  </p>
                  <button
                    onClick={() => save({ op: "revoke", grant: grant.id })}
                  >
                    Thu hồi quyền
                  </button>
                </>
              ) : partner ? (
                <form
                  onSubmit={(e) => {
                    e.preventDefault();
                    void save({
                      op: "grant",
                      space: partner.space,
                      recipient: partner.recipient,
                      role: new FormData(e.currentTarget).get("role"),
                    });
                  }}
                >
                  <p>
                    Người nhận sẽ thấy ghi chú. Ảnh, liên kết và ước muốn trong
                    bộ sưu tập vẫn có quyền riêng.
                  </p>
                  <label>
                    Quyền của {partner.name}
                    <select name="role">
                      <option value="viewer">Chỉ xem</option>
                      <option value="editor">Được chỉnh sửa</option>
                    </select>
                  </label>
                  <button>Chia sẻ với {partner.name}</button>
                </form>
              ) : (
                <p>Chưa có người đồng hành để chia sẻ.</p>
              )}
            </section>
          )}
          {owner && !item.frozen && (
            <button
              onClick={() => {
                if (
                  confirm(
                    "Đưa vào thùng rác? Các ước muốn và nguồn liên kết khác vẫn được giữ. Quyền chia sẻ sẽ bị thu hồi.",
                  )
                )
                  void save({ op: "trash" }, true);
              }}
            >
              Đưa vào thùng rác
            </button>
          )}
        </>
      )}
      <details>
        <summary>Lịch sử</summary>
        {item.history?.map((e, i) => (
          <p key={i}>
            {new Date(e.time).toLocaleString("vi")} · {e.by} · {e.action}{" "}
            {Object.values(e.details).join(" · ")}
          </p>
        ))}
      </details>
    </article>
  );
}
