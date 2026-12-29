"use client";

import { InspirationBoard, Cover } from "./inspiration/board";
import { ExportPanel } from "./recovery/export-panel";
import { InsightsPanel } from "./recovery/insights";

import Link from "next/link";
import { useEffect, useRef, useState } from "react";
import { Members } from "./collections/members";
import {
  AchievementsSection,
  GoalForm,
  GoalPanel,
  GoalSummary,
} from "./goals/goals";
import { localDate, states } from "./goals/model";
import {
  canEdit,
  initialFilter,
  kinds,
  roles,
  statuses,
  type Item,
  type Save,
  type SearchResult,
} from "./model";
import { WishForm } from "./wishes/wish-form";
import styles from "./workspace.module.css";
import InteractionPanel from "@/modules/couple-interaction/features/panel/interaction-panel";

const pageSize = 12;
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
  const [searchResult, setSearchResult] = useState<SearchResult>();
  const [searchError, setSearchError] = useState("");
  const [refreshKey, setRefreshKey] = useState(0);
  const [offset, setOffset] = useState(0);
  const [list, setList] = useState(false);
  const [showInsights, setShowInsights] = useState(false);
  const [showExport, setShowExport] = useState(false);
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
  const selectedId = selected?.id;
  const [checkingAccess, setCheckingAccess] = useState(false);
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
      setSearchResult(undefined);
      setCheckingAccess(true);
      setItems((rows) => rows.map(redact));
      setSelected((row) => row && redact(row));
      if (!navigator.onLine || document.hidden) return;
      try {
        const rows = new Map((await read()).map((row) => [row.id, row]));
        if (ticket !== sequence || saving.current) return;
        setItems(Array.from(rows.values()));
        if (selectedId && !rows.has(selectedId)) {
          setNotice("");
          setError(message(new Error("403")));
          // Leave an unsaved edit in the form so the user can recover their input.
          // Its original version and the server ACL still protect the next write.
          if (!form || !dirty.current) {
            setForm(undefined);
            setSelected(undefined);
            window.history.replaceState(null, "", "/bucket-list");
          }
        } else {
          setSelected((row) => {
            if (!row) return row;
            const fresh = rows.get(row.id);
            if (!fresh || fresh.version !== row.version) return row;
            return { ...fresh, history: row.history };
          });
        }
        setRefreshKey((value) => value + 1);
      } catch (reason) {
        if (ticket === sequence && !saving.current)
          setSearchError(message(reason));
      } finally {
        if (ticket === sequence) setCheckingAccess(false);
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
  }, [hasItems, selectedId, form]);
  useEffect(() => {
    if (selected || form || checkingAccess) return;
    const controller = new AbortController();
    const params = new URLSearchParams({
      view: "search",
      section: filter.section,
      sort: filter.sort,
      limit: String(pageSize),
      offset: String(offset),
      today: localDate(),
    });
    if (filter.query.trim()) params.set("query", filter.query.trim());
    if (filter.kind) params.set("kind", filter.kind);
    if (filter.scope) params.set("scope", filter.scope);
    if (filter.state) params.set("state", filter.state);
    if (filter.owner) params.set("owner", filter.owner);
    if (filter.category) params.set("category", filter.category);
    if (filter.year.trim()) params.set("year", filter.year.trim());
    if (filter.linkedModule) params.set("linkedModule", filter.linkedModule);
    if (filter.progress) params.set("progress", filter.progress);
    fetch(api + "?" + params.toString(), {
      cache: "no-store",
      signal: controller.signal,
    })
      .then(async (response) => {
        if (!response.ok) throw new Error(String(response.status));
        const data: SearchResult = await response.json();
        if (!controller.signal.aborted) {
          if (offset && data.count <= offset) {
            setOffset(
              Math.max(0, Math.ceil(data.count / pageSize) - 1) * pageSize,
            );
            return;
          }
          setSearchResult(data);
          setSearchError("");
        }
      })
      .catch((reason) => {
        if (!controller.signal.aborted) {
          setSearchResult(undefined);
          setSearchError(message(reason));
        }
      });
    return () => controller.abort();
  }, [filter, offset, refreshKey, selected, form, checkingAccess]);
  function leave() {
    if (form && selected && !items.some((row) => row.id === selected.id)) {
      if (dirty.current && !confirm("Bỏ thay đổi chưa lưu?")) return false;
      dirty.current = false;
      show();
    }
    if (dirty.current && !confirm("Bỏ thay đổi chưa lưu?")) return false;
    dirty.current = false;
    pending.current = { json: "", commandId: "" };
    setNotice("");
    setError("");
    return true;
  }
  function show(item?: Item) {
    setCheckingAccess(false);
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
      setRefreshKey((value) => value + 1);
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
      setRefreshKey((value) => value + 1);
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
  const results = searchResult?.items ?? [];
  const totalCount = searchResult?.count ?? 0;
  const visibleCategories = searchResult?.categories ?? [];
  const change = (patch: Partial<typeof filter>) => {
    setFilter({ ...filter, ...patch });
    setOffset(0);
  };
  const turnPage = (next: number) => {
    setSearchResult(undefined);
    setOffset(next);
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
              <button
                aria-pressed={showInsights}
                onClick={() => setShowInsights(!showInsights)}
              >
                Thống kê
              </button>
              <button
                aria-pressed={showExport}
                onClick={() => setShowExport(!showExport)}
              >
                Xuất JSON theo quyền
              </button>
            </div>
            {showInsights && !checkingAccess && (
              <InsightsPanel
                refreshKey={refreshKey}
                onFilter={(patch) => change({ ...initialFilter, ...patch })}
              />
            )}
            {showExport && !checkingAccess && (
              <ExportPanel refreshKey={refreshKey} />
            )}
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
                  <option value="overdue">Quá hạn dự kiến</option>
                </select>
              </label>
              <label>
                Người tạo
                <select
                  value={filter.owner}
                  onChange={(event) => change({ owner: event.target.value })}
                >
                  <option value="">Tất cả</option>
                  <option value="me">Của bạn</option>
                  <option value="other">Của người đồng hành</option>
                </select>
              </label>
              <label>
                Danh mục
                <select
                  value={filter.category}
                  onChange={(event) => change({ category: event.target.value })}
                >
                  <option value="">Tất cả</option>
                  {visibleCategories.map((cat) => (
                    <option key={cat} value={cat}>
                      {cat}
                    </option>
                  ))}
                </select>
              </label>
              <label>
                Năm
                <input
                  inputMode="numeric"
                  maxLength={4}
                  placeholder="Tất cả năm"
                  value={filter.year}
                  onChange={(event) =>
                    change({
                      year: event.target.value.replace(/\D/g, "").slice(0, 4),
                    })
                  }
                />
              </label>
              <label>
                Liên kết phân hệ
                <select
                  value={filter.linkedModule}
                  onChange={(event) =>
                    change({ linkedModule: event.target.value })
                  }
                >
                  <option value="">Tất cả</option>
                  <option value="M01">M01 · Nhật ký / Sách ảnh</option>
                  <option value="M02">M02 · Ảnh / Video</option>
                  <option value="M03">M03 · Địa điểm</option>
                  <option value="M04">M04 · Chuyến đi</option>
                  <option value="M05">M05 · Lịch</option>
                  <option value="M08">M08 · Khoảnh khắc</option>
                </select>
              </label>
              <label>
                Tiến độ mục tiêu
                <select
                  value={filter.progress}
                  onChange={(event) => change({ progress: event.target.value })}
                >
                  <option value="">Tất cả</option>
                  <option value="not_started">Chưa bắt đầu</option>
                  <option value="in_progress">Đang tiến triển</option>
                  <option value="ready">Chờ xác nhận</option>
                  <option value="completed">Đã hoàn thành</option>
                </select>
              </label>
            </div>
            <div className={styles.row}>
              <label>
                Sắp xếp
                <select
                  value={filter.sort}
                  onChange={(event) =>
                    change({
                      sort: event.target.value as
                        | "updated"
                        | "title"
                        | "deadline",
                    })
                  }
                >
                  <option value="updated">Cập nhật gần nhất</option>
                  <option value="title">Theo tên</option>
                  <option value="deadline">Theo hạn</option>
                </select>
              </label>
              <button onClick={() => setList(!list)}>
                {list ? "Dạng thẻ" : "Dạng danh sách"}
              </button>
              <button onClick={() => change(initialFilter)}>Xóa bộ lọc</button>
              {searchResult && <span>{totalCount} kết quả</span>}
            </div>
            {searchError && <p role="alert">{searchError}</p>}
            {!busy && !error && !searchError && !results.length && (
              <p>
                {items.length
                  ? "Không có mục phù hợp."
                  : "Hãy thêm ước muốn đầu tiên của bạn."}
              </p>
            )}
            <div className={list ? styles.stack : styles.grid}>
              {results.map((item) => (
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
            {totalCount > pageSize && (
              <nav aria-label="Trang kết quả" className={styles.row}>
                <button
                  disabled={!offset}
                  onClick={() => turnPage(offset - pageSize)}
                >
                  Trang trước
                </button>
                <span aria-live="polite">
                  {offset + 1}–{offset + results.length} / {totalCount}
                </span>
                <button
                  disabled={offset + results.length >= totalCount}
                  onClick={() => turnPage(offset + pageSize)}
                >
                  Trang sau
                </button>
              </nav>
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
  const [historyLimit, setHistoryLimit] = useState(20);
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
      {item.missingAfterRestore && (
        <p role="note">
          Một số liên kết nguồn không còn khả dụng sau khi khôi phục. Nội dung
          nguồn không bị tái tạo.
        </p>
      )}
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
          <p role="note">
            Đã xóa ngày {new Date(item.deleted).toLocaleDateString("vi")}.{" "}
            {item.canPurge
              ? "Đã hết hạn khôi phục."
              : "Giữ ít nhất 30 ngày. Khôi phục ở chế độ riêng tư."}
          </p>
          <div className={styles.row}>
            {!item.canPurge && (
              <button onClick={() => save({ op: "restore" })}>Khôi phục</button>
            )}
            {owner && item.canPurge && (
              <button
                onClick={() => {
                  if (
                    confirm(
                      "Xóa vĩnh viễn mục này, lịch sử và thành tích đi kèm? Các nguồn liên kết ngoài phân hệ vẫn được giữ nguyên.",
                    )
                  )
                    void save({ op: "purge", confirmed: true }, true);
                }}
              >
                Xóa vĩnh viễn
              </button>
            )}
          </div>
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
      {!item.deleted && item.kind === "wish" && (
        <InteractionPanel
          key={`m09-wish-${item.id}`}
          sourceModule="M06"
          targetType="wish"
          targetId={item.id}
          defaultExpanded={false}
        />
      )}
      <details>
        <summary>Lịch sử</summary>
        {item.history?.slice(0, historyLimit).map((entry, index) => (
          <p key={index}>
            {new Date(entry.time).toLocaleString("vi")} · {entry.by} ·{" "}
            {entry.action} {historyText(entry.details)}
          </p>
        ))}
        {item.history && historyLimit < item.history.length && (
          <button onClick={() => setHistoryLimit(historyLimit + 20)}>
            Xem thêm lịch sử
          </button>
        )}
      </details>
    </article>
  );
}
