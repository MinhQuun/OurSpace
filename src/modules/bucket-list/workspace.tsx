"use client";

import { InspirationBoard, Cover } from "./inspiration/board";

import Link from "next/link";
import { useEffect, useRef, useState } from "react";
import { Members } from "./collections/members";
import {
  AchievementsSection,
  GoalForm,
  GoalPanel,
  GoalSummary,
} from "./goals/goals";
import { states } from "./goals/model";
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
    case "400":
      return "Hãy kiểm tra lại dữ liệu đã nhập.";
    case "401":
      return "Hãy đăng nhập để tiếp tục.";
    case "403":
      return "Quyền truy cập đã thay đổi. Không thể thực hiện thao tác.";
    case "409":
      return "Phiên bản đã thay đổi. Hãy kiểm tra lại trước khi lưu.";
    case "429":
      return "Có quá nhiều yêu cầu. Vui lòng thử lại sau.";
    default:
      return "Không kết nối được. Kiểm tra mạng và thử lại.";
  }
}

function historyText(details: Record<string, unknown>) {
  const values: string[] = [];
  for (const [key, value] of Object.entries(details)) {
    if (value == null || value === "") continue;
    if ((key === "old" || key === "new") && typeof value === "object") {
      const entry = value as Record<string, unknown>;
      const label = key === "old" ? "cũ" : "mới";
      if (entry.definition !== undefined) {
        values.push(`${label} phiên bản ${entry.definition}`);
        if (entry.target != null)
          values.push(`${label} mục tiêu ${entry.target}`);
        if (entry.current_value !== undefined)
          values.push(
            `${label} tiến độ ${entry.current_value ?? "chưa có"}${
              entry.unit ? " " + entry.unit : ""
            }`,
          );
      }
      continue;
    }
    values.push(
      key === "source" && value === "manual" ? "thủ công" : String(value),
    );
  }
  return values.join(" · ");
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
    const warn = (event: BeforeUnloadEvent) => {
      if (dirty.current) {
        event.preventDefault();
        event.returnValue = true;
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
      .catch((reason) => {
        if (active) setError(message(reason));
      })
      .finally(() => {
        if (active) setBusy(false);
      });
    return () => {
      active = false;
      window.removeEventListener("beforeunload", warn);
    };
  }, []);
  // Only refresh the read-only projection. Never adopt a newer version under
  // an open form: its next write must still detect concurrent edits.
  const hasItems = items.length > 0;
  useEffect(() => {
    if (!hasItems) return;
    let sequence = 0;
    const refresh = async () => {
      const ticket = ++sequence;
      if (saving.current) return;
      const redact = (row: Item) =>
        row.goal?.method === "linked"
          ? {
              ...row,
              pins: [],
              calendar: {},
              goal: { ...row.goal, linked: null, ready: false },
            }
          : { ...row, pins: [], calendar: {} };
      setItems((rows) => rows.map(redact));
      setSelected((row) => row && redact(row));
      if (!navigator.onLine || document.hidden) return;
      try {
        const rows = new Map((await read()).map((row) => [row.id, row]));
        if (ticket !== sequence || saving.current) return;
        function project(row: Item) {
          const fresh = rows.get(row.id);
          if (!fresh || fresh.version !== row.version) return row;
          if (row.goal?.method !== "linked" || !fresh.goal)
            return { ...row, pins: fresh.pins, calendar: fresh.calendar };
          return {
            ...row,
            pins: fresh.pins,
            calendar: fresh.calendar,
            goal: {
              ...row.goal,
              linked: fresh.goal.linked,
              ready: fresh.goal.ready,
            },
          };
        }
        setItems((current) => current.map(project));
        setSelected((row) => row && project(row));
      } catch {
        // The unavailable state replaces the previous value until the next read.
      }
    };
    const events = ["online", "offline", "focus", "pageshow"];
    for (const event of events) window.addEventListener(event, refresh);
    document.addEventListener("visibilitychange", refresh);
    return () => {
      sequence++;
      for (const event of events) window.removeEventListener(event, refresh);
      document.removeEventListener("visibilitychange", refresh);
    };
  }, [hasItems]);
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
    } catch (reason) {
      setItems([]);
      show();
      setError(message(reason));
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
      const unsynced = Object.values(item?.calendar ?? {}).some(
        (link) => link.state !== "synced",
      );
      setNotice(
        unsynced ? "Đã lưu mục tiêu. Kiểm tra liên kết lịch." : "Đã lưu",
      );
      return true;
    } catch (reason) {
      setError(
        (recorded ? "Đã ghi, chưa tải lại được. " : "Chưa xác nhận lưu. ") +
          message(reason),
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
        onInput={(event) => {
          if ((event.target as HTMLElement).closest("form"))
            dirty.current = true;
        }}
      >
        {(selected || form) && (
          <button onClick={() => open()}>← Danh sách</button>
        )}
        {form === "goal" ? (
          <GoalForm
            item={selected}
            items={items}
            save={save}
            cancel={() => {
              if (leave()) setForm(undefined);
            }}
          />
        ) : form ? (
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
            convert={() => setForm("goal")}
          />
        ) : (
          <>
            <div className={styles.row}>
              <button className={styles.primary} onClick={() => create("wish")}>
                + Thêm ước muốn
              </button>
              <button onClick={() => create("goal")}>+ Tạo mục tiêu</button>
              <button onClick={() => create("collection")}>
                + Tạo bộ sưu tập
              </button>
              <button onClick={() => open()}>Làm mới</button>
              <a href="/api/bucket-list?view=export" download>
                Xuất JSON theo quyền
              </a>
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
                  onChange={(event) => change({ query: event.target.value })}
                />
              </label>
              <label>
                Loại
                <select
                  value={filter.kind}
                  onChange={(event) => change({ kind: event.target.value })}
                >
                  <option value="">Tất cả</option>
                  {Object.entries(kinds).map(([value, label]) => (
                    <option key={value} value={value}>
                      {label}
                    </option>
                  ))}
                </select>
              </label>
              <label>
                Phạm vi
                <select
                  value={filter.scope}
                  onChange={(event) => change({ scope: event.target.value })}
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
                  onChange={(event) => change({ state: event.target.value })}
                >
                  <option value="">Tất cả</option>
                  {Object.entries({ ...statuses, ...states }).map(
                    ([value, label]) => (
                      <option key={value} value={value}>
                        {label}
                      </option>
                    ),
                  )}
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
                  <Cover item={item} />
                  <strong>{item.title}</strong>
                  {item.goal && (
                    <span>
                      <GoalSummary goal={item.goal} />
                    </span>
                  )}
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
  convert,
  open,
}: {
  item: Item;
  items: Item[];
  save: Save;
  edit: () => void;
  convert: () => void;
  open: (id: string) => void;
}) {
  const owner = item.role === "owner";
  const { partner, grant } = item;
  const linkedGoals = items.filter(
    (candidate) =>
      !candidate.deleted &&
      candidate.goal &&
      candidate.sourceIds?.includes(item.id),
  );
  return (
    <article key={item.id + ":" + item.version} className={styles.panel}>
      <p>
        {kinds[item.kind]} · {item.isShared ? "Chia sẻ" : "Riêng tư"} ·{" "}
        {roles[item.role]} · v{item.version}
      </p>
      <Cover item={item} />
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
            {canEdit(item) &&
              !["completed", "cancelled"].includes(item.goal?.state ?? "") && (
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
          <InspirationBoard item={item} save={save} />
          {item.goal ? (
            <GoalPanel {...{ item, save, items, open }} goal={item.goal} />
          ) : item.kind === "collection" ? (
            <Members {...{ item, items, save, open }} />
          ) : (
            <section>
              <h3>Mục tiêu liên kết</h3>
              {item.kind === "wish" && (
                <AchievementsSection item={item} save={save} />
              )}
              {linkedGoals.map((goal) => (
                <button
                  key={goal.id}
                  type="button"
                  onClick={() => open(goal.id)}
                >
                  Mở {goal.title}
                </button>
              ))}
              {!item.archived && !item.frozen && (
                <button onClick={convert}>
                  {linkedGoals.length
                    ? "Tạo thêm mục tiêu"
                    : "Tạo mục tiêu từ ước muốn"}
                </button>
              )}
              <h3>Bộ sưu tập</h3>
              {items
                .filter(
                  (candidate) =>
                    !candidate.deleted && candidate.members?.includes(item.id),
                )
                .map((collection) => (
                  <button
                    key={collection.id}
                    type="button"
                    onClick={() => open(collection.id)}
                  >
                    {collection.title}
                  </button>
                ))}
              {items
                .filter(
                  (collection) =>
                    collection.members &&
                    !collection.members.includes(item.id) &&
                    canEdit(collection),
                )
                .map((collection) => (
                  <button
                    key={collection.id}
                    type="button"
                    onClick={() =>
                      save({
                        id: collection.id,
                        version: collection.version,
                        op: "add",
                        wishes: [item.id],
                      })
                    }
                  >
                    Thêm vào {collection.title}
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
                    type="button"
                    onClick={() => save({ op: "revoke", grant: grant.id })}
                  >
                    Thu hồi quyền
                  </button>
                </>
              ) : partner ? (
                <form
                  onSubmit={(event) => {
                    event.preventDefault();
                    void save({
                      op: "grant",
                      space: partner.space,
                      recipient: partner.recipient,
                      role: new FormData(event.currentTarget).get("role"),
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
                      {item.goal && (
                        <option value="contributor">Cộng tác viên</option>
                      )}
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
        {item.history?.map((entry, index) => (
          <p key={index}>
            {new Date(entry.time).toLocaleString("vi")} · {entry.by} ·{" "}
            {entry.action} {historyText(entry.details)}
          </p>
        ))}
      </details>
    </article>
  );
}
