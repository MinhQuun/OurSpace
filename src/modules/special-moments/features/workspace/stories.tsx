"use client";

import { useSearchParams } from "next/navigation";
import Link from "next/link";
import { StoryLinks } from "./story-links";
import InteractionPanel from "@/modules/couple-interaction/features/panel/interaction-panel";
import { useEffect, useRef, useState } from "react";
import {
  call,
  errorText,
  list,
  today,
  useCommand,
  type Row,
  type Act,
  type Workspace,
} from "./workspace-client";

const moments = "/api/special-moments/moments";
const milestonesUrl = "/api/special-moments/milestones";
const input =
  "mt-1 min-h-11 w-full min-w-0 rounded-lg border border-stone-300 bg-white px-3 py-2";
const button =
  "min-h-11 rounded-lg border border-stone-300 bg-white px-3 py-2 text-sm disabled:opacity-50";
const primary =
  "min-h-11 rounded-lg bg-rose-800 px-4 py-2 text-sm font-medium text-white disabled:opacity-50";
const card =
  "min-w-0 space-y-3 rounded-2xl border border-stone-200 bg-white p-4 shadow-sm";
const labels: Record<string, string> = {
  draft: "Nháp",
  published: "Đã đăng",
  archived: "Lưu trữ",
};
type Props = { workspace: Workspace; act: Act; busy: boolean };
type Cursor = { day: string; after: string };

function dateLabel(value: unknown) {
  return value
    ? String(value).slice(0, 10).split("-").reverse().join("/")
    : "Ngày không còn khả dụng";
}

function Perspectives({ id, workspace, act, busy }: { id: string } & Props) {
  const [entries, setEntries] = useState<Row[]>();
  const [editing, setEditing] = useState(false);
  const [value, setValue] = useState("");
  const [failed, setFailed] = useState(false);
  const [refresh, setRefresh] = useState(0);
  const command = useCommand();
  useEffect(() => {
    let current = true;
    call(moments + "?momentId=" + id)
      .then((data) => {
        if (!current) return;
        const rows = list(data.perspectives);
        setEntries(rows);
        setEditing(false);
        setValue(
          String(
            rows.find((row) => row.author_id === workspace.actor)?.body ?? "",
          ),
        );
        setFailed(false);
      })
      .catch(() => {
        if (current) setFailed(true);
      });
    return () => {
      current = false;
    };
  }, [id, workspace.actor, refresh]);
  if (failed)
    return (
      <button
        type="button"
        className={button}
        onClick={() => setRefresh((r) => r + 1)}
      >
        Thử tải lại góc nhìn
      </button>
    );
  if (!entries) return <p>Đang tải góc nhìn…</p>;
  const mine = entries.find((p) => p.author_id === workspace.actor);
  return (
    <div className="space-y-2 border-t pt-3">
      <h4 className="font-medium">Góc nhìn ({entries.length})</h4>
      {entries.map((p) => (
        <div key={String(p.author_id)}>
          <strong className="text-xs text-rose-800">
            {p.author_id === workspace.actor
              ? "Bạn"
              : p.author_id === workspace.partner
                ? "Người ấy"
                : "Tác giả trước đây"}
          </strong>
          <p className="whitespace-pre-wrap">{String(p.body)}</p>
        </div>
      ))}
      {mine && !editing ? (
        <button
          type="button"
          className={button}
          onClick={() => setEditing(true)}
        >
          Sửa góc nhìn của tôi
        </button>
      ) : (
        <>
          <textarea
            aria-label="Góc nhìn của tôi"
            className={input}
            value={value}
            maxLength={20000}
            onChange={(e) => setValue(e.target.value)}
          />
          <button
            type="button"
            className={button}
            disabled={busy || !value.trim()}
            onClick={async () => {
              if (
                await act(
                  () =>
                    command(moments, {
                      action: "perspective",
                      momentId: id,
                      body: value,
                      expectedVersion: Number(mine?.version ?? 0),
                    }),
                  "Đã lưu góc nhìn.",
                )
              )
                setRefresh((r) => r + 1);
            }}
          >
            Lưu góc nhìn
          </button>
        </>
      )}
    </div>
  );
}

function MomentEditor({
  editing,
  day,
  done,
  act,
  busy,
}: { editing?: Row; day: string; done: () => void } & Props) {
  const command = useCommand();
  const [state, setState] = useState(String(editing?.state ?? "published"));
  const [time, setTime] = useState(
    String(editing?.occurred_time ?? "").slice(0, 5),
  );
  const [shared, setShared] = useState(false);
  const [name, setName] = useState(String(editing?.title ?? ""));
  const [body, setBody] = useState(String(editing?.body ?? ""));
  const [preview, setPreview] = useState(false);
  return (
    <form
      className={card + " h-fit text-sm"}
      onSubmit={async (e) => {
        e.preventDefault();
        const form = e.currentTarget;
        const data = new FormData(form);
        const ok = await act(
          () =>
            command(moments, {
              ...(editing
                ? {
                    action: "update",
                    id: editing.id,
                    expectedVersion: Number(editing.version),
                  }
                : { action: "create", shared }),
              title: name,
              body,
              occurredOn: data.get("day"),
              occurredTime: time || null,
              timezone: time ? data.get("zone") || null : null,
              state,
            }),
          "Đã lưu khoảnh khắc.",
        );
        if (ok) {
          form.reset();
          setShared(false);
          setTime("");
          setBody("");
          setName("");
          setState("published");
          setPreview(false);
          done();
        }
      }}
    >
      <h2 className="font-semibold text-lg">
        {editing ? "Sửa khoảnh khắc" : "Thêm khoảnh khắc"}
      </h2>
      <label className="block">
        Tiêu đề
        <input
          className={input}
          value={name}
          onChange={(e) => setName(e.target.value)}
          required
          maxLength={160}
          pattern=".*\S.*"
          title="Nhập tên khoảnh khắc"
        />
      </label>
      <label className="block">
        Nội dung
        <textarea
          className={input + " min-h-28"}
          value={body}
          onChange={(e) => setBody(e.target.value)}
          maxLength={20000}
        />
      </label>
      <label className="block">
        Ngày diễn ra
        <input
          className={input}
          name="day"
          type="date"
          required
          defaultValue={String(editing?.occurred_on ?? day)}
        />
      </label>
      <label className="block">
        Giờ diễn ra (nếu có)
        <input
          className={input}
          type="time"
          value={time}
          onChange={(e) => setTime(e.target.value)}
        />
      </label>
      {time && (
        <label className="block">
          Múi giờ
          <input
            name="zone"
            className={input}
            defaultValue={String(
              editing?.timezone ??
                Intl.DateTimeFormat().resolvedOptions().timeZone,
            )}
          />
        </label>
      )}
      <label className="block">
        Trạng thái
        <select
          className={input}
          value={state}
          onChange={(e) => setState(e.target.value)}
        >
          <option value="published">Đã đăng</option>
          <option value="draft">Nháp</option>
          {editing && <option value="archived">Lưu trữ</option>}
        </select>
      </label>
      {editing ? (
        <p>
          {editing.shared ? "Đã chia sẻ" : "Riêng tư"} · Phiên bản{" "}
          {String(editing.version)}
        </p>
      ) : (
        <label className="flex min-h-11 items-center gap-3">
          <input
            type="checkbox"
            className="size-5"
            checked={shared}
            onChange={(e) => setShared(e.target.checked)}
          />
          Chia sẻ với người ấy
        </label>
      )}
      {preview && (
        <div className="rounded-xl bg-rose-50 p-3">
          <strong>{name}</strong>
          <p className="whitespace-pre-wrap">{body}</p>
          <p>
            {(editing ? editing.shared : shared)
              ? "Chỉ chia sẻ câu chuyện. Quyền nguồn giữ nguyên."
              : "Chỉ bạn có thể xem."}
          </p>
        </div>
      )}
      <div className="flex flex-wrap gap-2">
        <button type="submit" disabled={busy} className={primary}>
          Lưu khoảnh khắc
        </button>
        <button
          type="button"
          className={button}
          onClick={() => setPreview(!preview)}
        >
          {preview ? "Đóng xem trước" : "Xem trước"}
        </button>
        {editing && (
          <button type="button" className={button} onClick={done}>
            Hủy sửa
          </button>
        )}
      </div>
    </form>
  );
}

function MomentCard({
  item,
  edit,
  ...props
}: Props & { item: Row; edit: () => void }) {
  const [show, setShow] = useState(false);
  const [role, setRole] = useState("viewer");
  const { act, busy } = props;
  const command = useCommand();
  const id = String(item.id);
  const owner = item.role === "owner";
  const editable = owner || item.role === "editor";
  return (
    <article className={card}>
      <div className="text-sm text-rose-800">
        {dateLabel(item.day)} {String(item.occurred_time ?? "").slice(0, 5)} ·{" "}
        {labels[String(item.state)]} · {item.shared ? "Chia sẻ" : "Riêng tư"}
      </div>
      <h3 className="font-semibold text-lg">
        <Link href={"/special-moments?moment=" + id}>{String(item.title)}</Link>
      </h3>
      <p className="whitespace-pre-wrap">{String(item.body ?? "")}</p>
      <StoryLinks
        story={item}
        type="moment"
        act={act}
        busy={busy}
        canManage={owner}
      />
      <p className="text-xs text-neutral-600">
        Ghi lại ngày {dateLabel(item.created_at)} · {owner ? "Bạn" : "Người ấy"}
      </p>
      <div className="flex flex-wrap gap-2">
        <button
          type="button"
          className={button}
          aria-expanded={show}
          onClick={() => setShow(!show)}
        >
          Góc nhìn
        </button>
        {editable && (
          <button type="button" className={button} onClick={edit}>
            Sửa
          </button>
        )}
        {editable && item.state !== "archived" && (
          <button
            type="button"
            className={button}
            disabled={busy}
            onClick={() =>
              void act(
                () =>
                  command(moments, {
                    action: "update",
                    id,
                    title: item.title,
                    body: item.body,
                    occurredOn: item.occurred_on,
                    occurredTime: item.occurred_time,
                    timezone: item.timezone,
                    state: "archived",
                    expectedVersion: Number(item.version),
                  }),
                "Đã lưu trữ khoảnh khắc.",
              )
            }
          >
            Lưu trữ
          </button>
        )}
        {owner && (
          <button
            type="button"
            className={button + " text-red-800"}
            disabled={busy}
            onClick={() =>
              void act(
                () =>
                  command("/api/special-moments/trash", {
                    action: "trash",
                    resourceId: id,
                  }),
                "Đã chuyển vào thùng rác.",
              )
            }
          >
            Xóa
          </button>
        )}
      </div>
      {show && <Perspectives {...props} id={id} />}
      {owner && (
        <details>
          <summary className="cursor-pointer py-3 text-sm font-medium">
            Quyền xem và chỉnh sửa
          </summary>
          <p className="text-sm">
            Quyền này chỉ áp dụng cho câu chuyện. Nguồn liên kết vẫn cần quyền
            riêng.
          </p>
          <select
            className={input}
            aria-label="Quyền của người ấy"
            value={role}
            onChange={(e) => setRole(e.target.value)}
          >
            <option value="viewer">Chỉ xem</option>
            <option value="editor">Cho phép sửa</option>
            <option value="private">Thu hồi quyền</option>
          </select>
          <button
            type="button"
            disabled={busy}
            className={button + " mt-2"}
            onClick={() =>
              void act(
                () =>
                  command(moments, {
                    action: "share",
                    id,
                    expectedVersion: Number(item.version),
                    role,
                    confirmed: true,
                  }),
                "Đã cập nhật quyền.",
              )
            }
          >
            Xác nhận thay đổi quyền
          </button>
        </details>
      )}
      {item.state === "published" && (
        <InteractionPanel
          key={`m09-moment-${id}`}
          sourceModule="M08"
          targetType="moment"
          targetId={id}
          defaultExpanded={false}
        />
      )}
    </article>
  );
}

export function MomentsPanel({
  revision,
  ...props
}: Props & { revision: number }) {
  const search = useSearchParams();
  const detail = search.get("moment");
  const [layout, setLayout] = useState("list");
  const [filter, setFilter] = useState("gallery");
  const [month, setMonth] = useState("");
  const [term, setTerm] = useState("");
  const [order, setOrder] = useState("desc");
  const [history, setHistory] = useState<Cursor[]>([]);
  const [editing, setEditing] = useState<Row>();
  const [reload, setReload] = useState(0);
  const editor = useRef<HTMLDivElement>(null);
  const [page, setPage] = useState<{
    key: string;
    rows: Row[];
    next?: Cursor;
    failed?: boolean;
  }>();
  const timeline = layout === "timeline";
  const params = new URLSearchParams({
    kind: filter,
    month,
    search: term,
    order,
    ...(history.at(-1) ?? {}),
  });
  const url =
    moments + "?" + (detail ? new URLSearchParams({ id: detail }) : params);
  const key = JSON.stringify([url, reload]);
  const result = page?.key === key ? page : null;
  useEffect(() => {
    let current = true;
    call(url)
      .then((data) => {
        if (current)
          setPage({
            key,
            rows: list(data.moments),
            next: data.next as Cursor | undefined,
          });
      })
      .catch(() => {
        if (current) setPage({ key, rows: [], failed: true });
      });
    return () => {
      current = false;
    };
  }, [key, url, revision]);
  const canEdit =
    editing &&
    result?.rows.some(
      (row) =>
        row.id === editing.id &&
        (row.role === "owner" || row.role === "editor"),
    );
  const selected = canEdit || !result ? editing : undefined;
  function reset() {
    setHistory([]);
    setEditing(undefined);
  }
  function chooseLayout(value: string) {
    setLayout(value);
    setFilter(value === "timeline" ? "all" : "gallery");
    reset();
  }
  return (
    <section className="grid items-start gap-5 lg:grid-cols-[minmax(18rem,1fr)_2fr]">
      <div ref={editor} tabIndex={-1} className="min-w-0">
        <MomentEditor
          {...props}
          key={String(selected?.id ?? month)}
          editing={selected}
          day={month ? month + "-01" : today()}
          done={() => setEditing(undefined)}
        />
      </div>
      <div className="min-w-0 space-y-4">
        {detail ? (
          <Link className={button} href="/special-moments">
            Về thư viện
          </Link>
        ) : (
          <>
            <div className="flex flex-wrap gap-2">
              {Object.entries({
                list: "Danh sách",
                grid: "Thư viện",
                timeline: "Dòng thời gian",
              }).map(([mode, label]) => (
                <button
                  key={mode}
                  className={layout === mode ? primary : button}
                  type="button"
                  aria-pressed={layout === mode}
                  onClick={() => chooseLayout(mode)}
                >
                  {label}
                </button>
              ))}
            </div>
            <form
              className="grid grid-cols-1 gap-2 sm:grid-cols-2"
              onSubmit={(e) => {
                e.preventDefault();
                setTerm(
                  String(new FormData(e.currentTarget).get("term")).trim(),
                );
                reset();
              }}
            >
              <div className="flex min-w-0 items-end gap-2 sm:col-span-2">
                <input
                  className={input}
                  aria-label="Tìm trong câu chuyện"
                  name="term"
                  type="search"
                  placeholder="Tìm trong câu chuyện"
                  maxLength={160}
                />
                <button className={button}>Tìm</button>
              </div>
              <input
                type="month"
                className={input}
                aria-label="Tháng diễn ra"
                value={month}
                onChange={(e) => {
                  setMonth(e.target.value);
                  reset();
                }}
              />
              <select
                aria-label="Bộ lọc hiển thị"
                className={input}
                value={filter}
                onChange={(e) => {
                  setFilter(e.target.value);
                  reset();
                }}
              >
                {timeline ? (
                  <>
                    <option value="all">Khoảnh khắc và dấu mốc</option>
                    <option value="moment">Khoảnh khắc</option>
                    <option value="milestone">Dấu mốc</option>
                  </>
                ) : (
                  <>
                    <option value="gallery">Mọi trạng thái</option>
                    {Object.entries(labels).map(([value, label]) => (
                      <option key={value} value={value}>
                        {label}
                      </option>
                    ))}
                  </>
                )}
              </select>
              <select
                aria-label="Thứ tự ngày"
                className={input}
                value={order}
                onChange={(e) => {
                  setOrder(e.target.value);
                  reset();
                }}
              >
                <option value="desc">Mới nhất trước</option>
                <option value="asc">Cũ nhất trước</option>
              </select>
            </form>
          </>
        )}
        {!result ? (
          <p>Đang tải…</p>
        ) : result.failed ? (
          <p role="alert">{errorText.unavailable}</p>
        ) : result.rows.length === 0 ? (
          <p>
            {detail
              ? "Không thể mở khoảnh khắc này."
              : "Chưa có khoảnh khắc nào phù hợp."}
          </p>
        ) : (
          <div
            className={
              layout === "grid"
                ? "grid items-start gap-4 sm:grid-cols-2"
                : "space-y-4"
            }
          >
            {result.rows.map((row, i) => (
              <div
                key={String(row.id)}
                className={
                  timeline ? "border-l-2 border-rose-200 pl-4" : "min-w-0"
                }
              >
                {timeline &&
                  String(row.day).slice(0, 7) !==
                    String(result.rows[i - 1]?.day).slice(0, 7) && (
                    <h2 className="pb-2 font-semibold text-rose-900">
                      Tháng {String(row.day).slice(5, 7)} ·{" "}
                      {String(row.day).slice(0, 4)}
                    </h2>
                  )}
                {row.kind === "milestone" ? (
                  <article className={card}>
                    <p className="text-sm text-rose-800">
                      Dấu mốc · {dateLabel(row.day)}
                    </p>
                    <h3 className="text-lg font-semibold">
                      {String(row.title)}
                    </h3>
                    <p>{String(row.description)}</p>
                    <InteractionPanel
                      key={`m09-tl-milestone-${String(row.id)}`}
                      sourceModule="M08"
                      targetType="milestone"
                      targetId={String(row.id)}
                      defaultExpanded={false}
                    />
                  </article>
                ) : (
                  <MomentCard
                    {...props}
                    item={row}
                    edit={() => {
                      setEditing(row);
                      editor.current?.focus();
                      editor.current?.scrollIntoView({ block: "start" });
                    }}
                  />
                )}
              </div>
            ))}
          </div>
        )}
        <div className="flex flex-wrap gap-2">
          {history.length > 0 && (
            <button
              className={button}
              onClick={() => setHistory(history.slice(0, -1))}
            >
              Trang trước
            </button>
          )}
          {result?.next && (
            <button
              className={button}
              onClick={() => {
                if (result.next) setHistory([...history, result.next]);
              }}
            >
              Trang sau
            </button>
          )}
          <button
            type="button"
            className={button}
            onClick={() => {
              setEditing(undefined);
              setReload((r) => r + 1);
            }}
          >
            Tải lại
          </button>
        </div>
      </div>
    </section>
  );
}

export function MilestonesPanel({
  milestones,
  workspace,
  act,
  busy,
}: Props & { milestones: Row[] }) {
  const command = useCommand();
  const [editing, setEditing] = useState<Row>();
  const [source, setSource] = useState("");
  const current = workspace.anniversaries.find((a) => a.id === source);
  const formRef = useRef<HTMLFormElement>(null);
  function change(item?: Row) {
    setEditing(item);
    setSource(String(item?.anniversary_id ?? ""));
    formRef.current?.scrollIntoView({ block: "start" });
  }
  return (
    <section className="grid items-start gap-5 lg:grid-cols-2">
      <form
        key={String(editing?.id ?? "new")}
        ref={formRef}
        className={card + " text-sm"}
        onSubmit={async (e) => {
          e.preventDefault();
          const form = e.currentTarget;
          const fields = new FormData(form);
          if (
            await act(
              () =>
                command(milestonesUrl, {
                  ...(editing
                    ? {
                        action: "update",
                        id: editing.id,
                        state: fields.get("state"),
                        expectedVersion: Number(editing.version),
                      }
                    : { action: "create", shared: fields.has("shared") }),
                  title: fields.get("title"),
                  description: fields.get("description"),
                  occurredOn: source ? null : fields.get("day"),
                  anniversaryId: source || null,
                }),
              "Đã lưu dấu mốc.",
            )
          ) {
            form.reset();
            change();
          }
        }}
      >
        <h2 className="font-semibold text-lg">
          {editing ? "Sửa dấu mốc" : "Thêm dấu mốc"}
        </h2>
        <label className="block">
          Tên
          <input
            className={input}
            name="title"
            required
            maxLength={160}
            defaultValue={String(editing?.title ?? "")}
          />
        </label>
        <label className="block">
          Mô tả
          <textarea
            className={input}
            name="description"
            maxLength={12000}
            defaultValue={String(editing?.description ?? "")}
          />
        </label>
        <label className="block">
          Ngày kỷ niệm từ Lịch
          <select
            className={input}
            value={source}
            onChange={(e) => setSource(e.target.value)}
          >
            <option value="">Ngày độc lập</option>
            {workspace.anniversaries.map((a) => (
              <option key={a.id} value={a.id}>
                {a.name} · {dateLabel(a.day)}
              </option>
            ))}
          </select>
        </label>
        {source ? (
          <p>
            {current ? dateLabel(current.day) : "Ngày không còn khả dụng."}{" "}
            <button
              type="button"
              className={button}
              onClick={() => setSource("")}
            >
              Bỏ liên kết
            </button>
          </p>
        ) : (
          <label className="block">
            Ngày diễn ra
            <input
              type="date"
              className={input}
              name="day"
              required
              defaultValue={String(
                editing ? (editing.occurred_on ?? "") : today(),
              )}
            />
          </label>
        )}
        {editing ? (
          <label className="block">
            Trạng thái
            <select
              className={input}
              name="state"
              defaultValue={String(editing.state)}
            >
              {Object.entries(labels).map(([value, label]) => (
                <option value={value} key={value}>
                  {label}
                </option>
              ))}
            </select>
          </label>
        ) : (
          <label className="flex min-h-11 items-center gap-3">
            <input type="checkbox" name="shared" className="size-5" />
            Chia sẻ
          </label>
        )}
        <button
          className={primary}
          disabled={busy || Boolean(source && !current)}
        >
          Lưu dấu mốc
        </button>
        {editing && (
          <button className={button} type="button" onClick={() => change()}>
            Hủy sửa
          </button>
        )}
      </form>
      <div className="min-w-0 space-y-3">
        {milestones.length === 0 && <p>Chưa có dấu mốc nào.</p>}
        {milestones.map((item) => {
          const linked = workspace.anniversaries.find(
            (a) => a.id === item.anniversary_id,
          );
          return (
            <article key={String(item.id)} className={card}>
              <p className="text-sm text-rose-800">
                {dateLabel(item.occurred_on ?? item.anniversary_date)} ·{" "}
                {labels[String(item.state)]}
              </p>
              <h3 className="font-semibold text-lg">{String(item.title)}</h3>
              <p className="whitespace-pre-wrap">
                {String(item.description ?? "")}
              </p>
              <StoryLinks
                story={item}
                type="milestone"
                act={act}
                busy={busy}
                canManage={item.owner_id === workspace.actor}
              />
              {linked && (
                <p>
                  {linked.name} · {linked.elapsed} ngày đã qua ·{" "}
                  <Link
                    className="underline"
                    href="/calendar#anniversary-title"
                  >
                    Quản lý trong Lịch
                  </Link>
                </p>
              )}
              {item.owner_id === workspace.actor && (
                <button
                  type="button"
                  className={button}
                  onClick={() => change(item)}
                >
                  Sửa dấu mốc
                </button>
              )}
              {item.state === "published" && (
                <InteractionPanel
                  key={`m09-milestone-${String(item.id)}`}
                  sourceModule="M08"
                  targetType="milestone"
                  targetId={String(item.id)}
                  defaultExpanded={false}
                />
              )}
            </article>
          );
        })}
      </div>
    </section>
  );
}
