"use client";

import { Suspense, useCallback, useEffect, useState } from "react";
import Link from "next/link";
import { StoryLinks } from "./story-links";
import { MomentsPanel, MilestonesPanel } from "./stories";
import {
  call,
  list,
  errorText,
  useCommand,
  type Row,
  type Act,
  type Workspace,
} from "./workspace-client";

type Tab =
  | "moments"
  | "collections"
  | "milestones"
  | "letters"
  | "surprises"
  | "capsules"
  | "trash"
  | "backup"
  | "resume";

const tabs: { id: Tab; label: string }[] = [
  { id: "moments", label: "Khoảnh khắc" },
  { id: "collections", label: "Bộ sưu tập" },
  { id: "milestones", label: "Dấu mốc" },
  { id: "letters", label: "Thư tình" },
  { id: "surprises", label: "Bất ngờ" },
  { id: "capsules", label: "Hộp thời gian" },
  { id: "resume", label: "Đang tạm dừng" },
  { id: "trash", label: "Thùng rác" },
  { id: "backup", label: "Xuất / Sao lưu" },
];

function laterIso(hours = 24) {
  return new Date(Date.now() + hours * 3600_000).toISOString();
}

export function SpecialMomentsWorkspace() {
  const [tab, setTab] = useState<Tab>("moments");
  const [workspace, setWorkspace] = useState<Workspace>();
  const [revision, setRevision] = useState(0);
  const [moments, setMoments] = useState<Row[]>([]);
  const [more, setMore] = useState<{ after: string; day: string } | null>(null);
  const [collections, setCollections] = useState<Row[]>([]);
  const [collectionMoments, setCollectionMoments] = useState<Row[]>([]);
  const [selectedCollection, setSelectedCollection] = useState("");
  const [milestones, setMilestones] = useState<Row[]>([]);
  const [letters, setLetters] = useState<Row[]>([]);
  const [surprises, setSurprises] = useState<Row[]>([]);
  const [capsules, setCapsules] = useState<Row[]>([]);
  const [capsule, setCapsule] = useState<Row | null>(null);
  const [pending, setPending] = useState<Row[]>([]);
  const [trash, setTrash] = useState<Row[]>([]);
  const [exports, setExports] = useState<Row[]>([]);
  const [backups, setBackups] = useState<Row[]>([]);
  const [status, setStatus] = useState("");
  const [error, setError] = useState("");
  const [busy, setBusy] = useState(false);

  const reload = useCallback(
    async (signal?: AbortSignal) => {
      try {
        if (["moments", "collections", "milestones"].includes(tab)) {
          const data = await call("/api/special-moments/workspace");
          if (signal?.aborted) return;
          setWorkspace(data.context as Workspace);
          if (tab === "moments") setRevision((prev) => prev + 1);
        }
        if (tab === "collections") {
          const [m, c] = await Promise.all([
            call("/api/special-moments/moments"),
            call("/api/special-moments/collections"),
          ]);
          if (signal?.aborted) return;
          setMoments(list(m.moments));
          setMore(m.next as typeof more);
          setCollections(list(c.collections));
        } else if (tab === "milestones") {
          const mi = await call("/api/special-moments/milestones");
          if (signal?.aborted) return;
          setMilestones(list(mi.milestones));
        } else if (tab === "letters") {
          const l = await call("/api/special-moments/letters");
          if (signal?.aborted) return;
          setLetters(list(l.letters));
        } else if (tab === "surprises") {
          const s = await call("/api/special-moments/surprises");
          if (signal?.aborted) return;
          setSurprises(list(s.surprises));
        } else if (tab === "capsules") {
          const cb = await call("/api/special-moments/capsule-builder");
          if (signal?.aborted) return;
          setCapsules(list(cb.capsules));
        } else if (tab === "resume") {
          const data = await call("/api/special-moments/reconnect");
          if (signal?.aborted) return;
          setPending(list(data.pending));
        } else if (tab === "trash") {
          const tr = await call("/api/special-moments/trash");
          if (signal?.aborted) return;
          setTrash(list(tr.items));
        } else if (tab === "backup") {
          const [ex, bk] = await Promise.all([
            call("/api/special-moments/export"),
            call("/api/special-moments/backup"),
          ]);
          if (signal?.aborted) return;
          setExports(list(ex.jobs));
          setBackups(list(bk.snapshots));
        }
      } catch (e) {
        if (signal?.aborted) return;
        setLetters([]);
        setSurprises([]);
        setCapsules([]);
        setPending([]);
        setTrash([]);
        setExports([]);
        setBackups([]);
        setWorkspace(undefined);
        setMilestones([]);
        setCollections([]);
        setMoments([]);
        setError(
          errorText[e instanceof Error ? e.message : "unavailable"] ??
            "Tạm thời chưa thể xử lý.",
        );
      }
    },
    [tab],
  );

  useEffect(() => {
    const controller = new AbortController();
    const refresh = () => void reload(controller.signal);
    refresh();
    window.addEventListener("online", refresh);
    return () => {
      controller.abort();
      window.removeEventListener("online", refresh);
    };
  }, [reload]);

  async function act(action: () => Promise<unknown>, success: string) {
    setBusy(true);
    setError("");
    setStatus("");
    try {
      await action();
      setStatus(success);
      await reload();
      return true;
    } catch (e) {
      const key = e instanceof Error ? e.message : "unavailable";
      if (key === "conflict" || key === "denied") await reload();
      setError(errorText[key] ?? errorText.unavailable);
      return false;
    } finally {
      setBusy(false);
    }
  }

  async function openCapsule(id: string) {
    setError("");
    try {
      const data = await call(
        `/api/special-moments/capsule-builder?id=${encodeURIComponent(id)}`,
      );
      setCapsule((data.capsule as Row) ?? null);
    } catch (e) {
      setError(
        errorText[e instanceof Error ? e.message : "unavailable"] ??
          "Không tải được hộp thời gian.",
      );
    }
  }

  async function openCollection(id: string) {
    setSelectedCollection(id);
    setCollectionMoments([]);
    try {
      const data = await call(
        `/api/special-moments/collections?collectionId=${encodeURIComponent(id)}`,
      );
      setCollectionMoments(list(data.moments));
    } catch {
      setCollectionMoments([]);
      setError(errorText.unavailable);
    }
  }

  return (
    <div className="mx-auto max-w-6xl space-y-5 p-4 sm:p-6 [overflow-wrap:anywhere]">
      <header className="space-y-1">
        <p className="text-xs font-semibold uppercase tracking-widest text-rose-700">
          OUR SPACE
        </p>
        <h1 className="text-2xl font-semibold sm:text-3xl">
          Khoảnh khắc của chúng mình
        </h1>
        <p className="text-sm text-neutral-600">
          Lưu lại một ngày đáng nhớ, viết thư hoặc hẹn ngày cùng mở hộp thời
          gian.{" "}
          <Link className="underline" href="/calendar/month">
            Mở lịch chung
          </Link>
        </p>
      </header>
      <nav
        aria-label="Mục Special Moments"
        className="flex gap-2 overflow-x-auto pb-1"
      >
        {tabs.map((item) => (
          <button
            key={item.id}
            type="button"
            onClick={() => {
              setError("");
              setStatus("");
              setTab(item.id);
              setCapsule(null);
              setSelectedCollection("");
              setCollectionMoments([]);
            }}
            aria-current={tab === item.id ? "page" : undefined}
            className={`shrink-0 rounded-full border px-3 py-2 text-sm ${tab === item.id ? "border-rose-800 bg-rose-800 text-white" : "border-neutral-300 bg-white text-neutral-800"}`}
          >
            {item.label}
          </button>
        ))}
      </nav>
      {status && (
        <p
          role="status"
          className="rounded-md bg-emerald-50 px-3 py-2 text-sm text-emerald-900"
        >
          {status}
        </p>
      )}
      {error && (
        <p
          role="alert"
          className="rounded-md bg-red-50 px-3 py-2 text-sm text-red-900"
        >
          {error}{" "}
          <button
            type="button"
            className="underline"
            onClick={() => {
              setError("");
              void reload();
            }}
          >
            Thử tải lại
          </button>
        </p>
      )}

      {!workspace &&
        !error &&
        ["moments", "collections", "milestones"].includes(tab) && (
          <p role="status">Đang tải…</p>
        )}
      {tab === "moments" && workspace && (
        <Suspense fallback={<p>Đang tải…</p>}>
          <MomentsPanel
            workspace={workspace}
            busy={busy}
            revision={revision}
            act={act}
          />
        </Suspense>
      )}
      {tab === "collections" && workspace && (
        <CollectionsPanel
          actor={workspace.actor}
          loadMore={
            more
              ? async () => {
                  try {
                    const data = await call(
                      "/api/special-moments/moments?" +
                        new URLSearchParams(more),
                    );
                    setMoments((prev) => [...prev, ...list(data.moments)]);
                    setMore(data.next as typeof more);
                  } catch {
                    setError(errorText.unavailable);
                  }
                }
              : undefined
          }
          collections={collections}
          selected={selectedCollection}
          selectedMoments={collectionMoments}
          moments={moments}
          busy={busy}
          reload={reload}
          act={act}
          openCollection={openCollection}
        />
      )}
      {tab === "milestones" && workspace && (
        <MilestonesPanel
          workspace={workspace}
          milestones={milestones}
          busy={busy}
          act={act}
        />
      )}
      {tab === "letters" && (
        <LettersPanel letters={letters} busy={busy} reload={reload} act={act} />
      )}
      {tab === "surprises" && (
        <SurprisesPanel
          surprises={surprises}
          busy={busy}
          reload={reload}
          act={act}
        />
      )}
      {tab === "capsules" && (
        <CapsulesPanel
          capsules={capsules}
          capsule={capsule}
          busy={busy}
          reload={reload}
          act={act}
          openCapsule={openCapsule}
        />
      )}
      {tab === "resume" && (
        <section className="space-y-4">
          <h2 className="font-semibold">Xác nhận lại từng nội dung</h2>
          <p>
            Ghép đôi lại không tự gửi nội dung cũ. Nếu đã đến hạn, nội dung có
            thể được trao ngay khi đủ xác nhận. Hộp thời gian chung cần cả hai
            người đồng ý.
          </p>
          {pending.length === 0 && !error && (
            <p>Không có nội dung cần xác nhận sau khi ghép đôi lại.</p>
          )}
          {pending.map((item) => (
            <article key={String(item.id)} className="rounded-xl border p-4">
              <h3>
                {item.kind === "letter"
                  ? "Thư"
                  : item.kind === "surprise"
                    ? "Bất ngờ"
                    : "Hộp thời gian"}{" "}
                · {String(item.id)} · Phiên bản {String(item.revision)}
              </h3>
              {item.confirmed ? (
                <p>Đã xác nhận. Đang chờ người cùng tạo.</p>
              ) : (
                <button
                  type="button"
                  disabled={busy}
                  className="mt-2 rounded border px-4 py-3"
                  onClick={() => {
                    if (
                      window.confirm(
                        "Tiếp tục lịch trao nội dung này cho đúng người nhận ban đầu?",
                      )
                    ) {
                      void act(
                        () =>
                          call("/api/special-moments/reconnect", {
                            action: "consent",
                            id: item.id,
                            revision: Number(item.revision),
                            commandId: crypto.randomUUID(),
                            spaceId: item.target_space,
                            confirmed: true,
                          }),
                        "Đã ghi nhận xác nhận cho nội dung này.",
                      );
                    }
                  }}
                >
                  Xác nhận tiếp tục
                </button>
              )}
            </article>
          ))}
        </section>
      )}
      {tab === "trash" && (
        <TrashPanel trash={trash} busy={busy} reload={reload} act={act} />
      )}
      {tab === "backup" && (
        <BackupPanel
          exports={exports}
          backups={backups}
          busy={busy}
          reload={reload}
          act={act}
        />
      )}
    </div>
  );
}

type Reload = () => Promise<void>;

function CollectionsPanel({
  actor,
  loadMore,
  collections,
  selected,
  selectedMoments,
  moments,
  busy,
  act,
  openCollection,
}: {
  actor: string;
  loadMore?: () => Promise<void>;
  collections: Row[];
  selected: string;
  selectedMoments: Row[];
  moments: Row[];
  busy: boolean;
  reload: Reload;
  act: Act;
  openCollection: (id: string) => Promise<void>;
}) {
  const [title, setTitle] = useState("");
  const [description, setDescription] = useState("");
  const [shared, setShared] = useState(false);
  const command = useCommand();
  const [momentId, setMomentId] = useState("");
  return (
    <section className="grid gap-5 lg:grid-cols-[1fr_1.2fr]">
      <form
        className="space-y-3 rounded-xl border p-4"
        onSubmit={(e) => {
          e.preventDefault();
          void act(
            () =>
              command("/api/special-moments/collections", {
                action: "create",
                title,
                description,
                shared,
              }),
            "Đã tạo bộ sưu tập.",
          ).then((ok) => {
            if (ok) {
              setTitle("");
              setDescription("");
            }
          });
        }}
      >
        <h2 className="font-semibold">Tạo bộ sưu tập</h2>
        <label className="block text-sm">
          Tên
          <input
            className="mt-1 w-full rounded border px-3 py-2"
            value={title}
            required
            maxLength={160}
            onChange={(e) => setTitle(e.target.value)}
          />
        </label>
        <label className="block text-sm">
          Mô tả
          <textarea
            className="mt-1 w-full rounded border px-3 py-2"
            value={description}
            maxLength={4000}
            onChange={(e) => setDescription(e.target.value)}
          />
        </label>
        <label className="flex items-center gap-2 text-sm">
          <input
            type="checkbox"
            checked={shared}
            onChange={(e) => setShared(e.target.checked)}
          />
          Chia sẻ
        </label>
        <button
          disabled={busy}
          className="rounded-full bg-rose-800 px-4 py-2 text-sm text-white"
        >
          Tạo bộ sưu tập
        </button>
      </form>
      <div className="space-y-3">
        {collections.length === 0 && <p>Chưa có bộ sưu tập nào.</p>}
        {collections.map((item) => (
          <article key={String(item.id)} className="rounded-xl border p-4">
            <div className="flex flex-wrap items-center justify-between gap-2">
              <div>
                <h3 className="font-semibold">{String(item.title)}</h3>
                <p className="text-sm">{String(item.description ?? "")}</p>
                <p className="text-xs text-neutral-600">
                  {String(item.moment_count)} khoảnh khắc
                </p>
              </div>
              <button
                type="button"
                className="rounded border px-2 py-1 text-xs"
                onClick={() => void openCollection(String(item.id))}
              >
                Xem
              </button>
            </div>
            {selected === String(item.id) && (
              <div className="mt-3 space-y-2 rounded bg-neutral-50 p-3">
                {selectedMoments.map((m) => (
                  <p key={String(m.id)} className="text-sm">
                    {String(m.title)} · {String(m.occurred_on)}
                  </p>
                ))}
                {item.owner_id === actor && (
                  <>
                    {selectedMoments.map((m) => (
                      <button
                        type="button"
                        key={String(m.id)}
                        className="p-3 text-sm underline"
                        disabled={busy}
                        onClick={async () => {
                          if (
                            await act(
                              () =>
                                command("/api/special-moments/collections", {
                                  action: "remove",
                                  collectionId: item.id,
                                  momentId: m.id,
                                }),
                              "Đã gỡ khỏi bộ sưu tập.",
                            )
                          )
                            await openCollection(String(item.id));
                        }}
                      >
                        Gỡ {String(m.title)}
                      </button>
                    ))}
                    <p className="text-sm">
                      Thêm vào bộ sưu tập không thay đổi quyền xem khoảnh khắc.
                    </p>
                    {loadMore && (
                      <button
                        type="button"
                        onClick={loadMore}
                        className="p-2 underline"
                      >
                        Tải thêm lựa chọn
                      </button>
                    )}
                    <div className="flex flex-wrap gap-2">
                      <select
                        aria-label="Chọn khoảnh khắc"
                        className="max-w-full rounded border px-2 py-1 text-sm"
                        value={momentId}
                        onChange={(e) => setMomentId(e.target.value)}
                      >
                        <option value="">Chọn khoảnh khắc</option>
                        {moments.map((m) => (
                          <option key={String(m.id)} value={String(m.id)}>
                            {String(m.title)}
                          </option>
                        ))}
                      </select>
                      <button
                        type="button"
                        disabled={busy || !momentId}
                        className="rounded border px-2 py-1 text-xs"
                        onClick={() =>
                          void act(
                            () =>
                              call("/api/special-moments/collections", {
                                action: "add",
                                commandId: crypto.randomUUID(),
                                collectionId: item.id,
                                momentId,
                              }),
                            "Đã thêm vào bộ sưu tập.",
                          ).then((ok) => {
                            if (ok) void openCollection(String(item.id));
                          })
                        }
                      >
                        Thêm
                      </button>
                    </div>
                    <button
                      type="button"
                      disabled={busy}
                      className="p-3 text-red-800"
                      onClick={() =>
                        void act(
                          () =>
                            command("/api/special-moments/trash", {
                              action: "trash",
                              resourceId: item.id,
                            }),
                          "Đã chuyển bộ sưu tập vào thùng rác. Các khoảnh khắc vẫn được giữ.",
                        )
                      }
                    >
                      Xóa bộ sưu tập
                    </button>
                  </>
                )}
              </div>
            )}
          </article>
        ))}
      </div>
    </section>
  );
}

function LettersPanel({
  letters,
  busy,
  act,
}: {
  letters: Row[];
  busy: boolean;
  reload: Reload;
  act: Act;
}) {
  const [title, setTitle] = useState("");
  const [body, setBody] = useState("");
  const [recipientId, setRecipientId] = useState("");
  const [scheduledAt, setScheduledAt] = useState(laterIso());
  const [timezone, setTimezone] = useState("UTC");
  const [selected, setSelected] = useState("");
  const [openLetter, setOpenLetter] = useState<Row | null>(null);
  const current = letters.find(
    (item) => item.id === selected && item.role === "author",
  );
  const dirty = current && (title !== current.title || body !== current.body);

  async function deliver(item: Row, action: "send" | "retry") {
    if (
      !window.confirm(
        "Gửi bản thư đã lưu cho người nhận này? Sau khi trao, bạn chỉ có thể viết thư đính chính.",
      )
    )
      return;
    const ok = await act(async () => {
      const data = await call("/api/special-moments/letters", {
        action,
        id: item.id,
        commandId: crypto.randomUUID(),
        recipientId,
        version: Number(item.version),
      });
      if ((data.letter as Row)?.state !== "delivered")
        throw new Error("delivery_failed");
    }, "Đã trao thư.");
    if (ok) {
      setSelected("");
      setTitle("");
      setBody("");
    }
  }

  async function create() {
    if (current) {
      await act(
        () =>
          call("/api/special-moments/letters", {
            action: "update",
            commandId: crypto.randomUUID(),
            id: current.id,
            title,
            body,
            expectedVersion: Number(current.version),
          }),
        "Đã cập nhật thư.",
      );
      return;
    }
    const ok = await act(
      () =>
        call("/api/special-moments/letters", {
          action: "create",
          commandId: crypto.randomUUID(),
          id: crypto.randomUUID(),
          title,
          body,
        }),
      "Đã tạo bản nháp thư.",
    );
    if (ok) {
      setTitle("");
      setBody("");
    }
  }
  return (
    <section className="space-y-5">
      <div className="grid gap-5 lg:grid-cols-[1fr_1.2fr]">
        <form
          className="space-y-3 rounded-xl border p-4"
          onSubmit={(e) => {
            e.preventDefault();
            void create();
          }}
        >
          <h2 className="font-semibold">Viết thư tình</h2>
          <label className="block text-sm">
            Tiêu đề
            <input
              className="mt-1 w-full rounded border px-3 py-2"
              value={title}
              required
              maxLength={200}
              onChange={(e) => setTitle(e.target.value)}
            />
          </label>
          <label className="block text-sm">
            Nội dung
            <textarea
              className="mt-1 min-h-28 w-full rounded border px-3 py-2"
              value={body}
              maxLength={30000}
              onChange={(e) => setBody(e.target.value)}
            />
          </label>
          <button
            disabled={busy}
            className="rounded-full bg-rose-800 px-4 py-2 text-sm text-white"
          >
            {current ? "Lưu nội dung nháp" : "Lưu nháp"}
          </button>
          {current && (
            <button
              type="button"
              className="ml-3 underline"
              onClick={() => {
                setSelected("");
                setTitle("");
                setBody("");
              }}
            >
              Viết thư mới
            </button>
          )}
        </form>
        <div className="space-y-3">
          <button
            type="button"
            disabled={busy}
            className="rounded border px-3 py-2 text-sm"
            onClick={() =>
              void act(
                () =>
                  call("/api/special-moments/letters", { action: "process" }),
                "Đã kiểm tra thư đến hạn.",
              )
            }
          >
            Xử lý thư đến hạn
          </button>
          {letters.map((item) => (
            <article
              key={`${String(item.id)}-${String(item.role)}`}
              className="rounded-xl border p-4"
            >
              <h3 className="font-semibold">
                {String(item.title)}{" "}
                {item.role === "recipient" ? "(đã nhận)" : "(của tôi)"}
              </h3>
              <p className="text-xs text-neutral-600">
                {String(item.state)} · {String(item.role)}{" "}
                {item.delivered_at ? `· giao ${String(item.delivered_at)}` : ""}
              </p>
              {item.role === "recipient" && item.state === "delivered" && (
                <div className="mt-2">
                  <button
                    type="button"
                    disabled={busy}
                    className="rounded bg-rose-800 px-3 py-1 text-xs text-white"
                    onClick={async () => {
                      setOpenLetter(null);
                      await act(async () => {
                        const data = await call(
                          "/api/special-moments/letters",
                          {
                            action: "open",
                            commandId: crypto.randomUUID(),
                            id: item.id,
                          },
                        );
                        setOpenLetter(data.letter as Row);
                      }, "Đã mở thư.");
                    }}
                  >
                    Mở thư
                  </button>
                  <span className="px-2 text-sm">
                    {item.opened_at ? "Đã đọc" : "Chưa đọc"}
                  </span>
                  <button
                    type="button"
                    className="p-2 underline"
                    disabled={busy}
                    onClick={() =>
                      void act(
                        () =>
                          call("/api/special-moments/letters", {
                            action: "archive",
                            commandId: crypto.randomUUID(),
                            id: item.id,
                            version: Number(item.version),
                          }),
                        "Đã lưu trữ thư trong hộp thư của bạn.",
                      )
                    }
                  >
                    Lưu trữ
                  </button>
                  {openLetter?.id === item.id && (
                    <p className="mt-2 whitespace-pre-wrap text-sm">
                      {String(openLetter?.body ?? item.body ?? "")}
                    </p>
                  )}
                </div>
              )}
              {item.role === "author" && item.state === "failed" && (
                <button
                  type="button"
                  disabled={busy}
                  onClick={() => void deliver(item, "retry")}
                >
                  Thử gửi lại
                </button>
              )}
              {item.role === "author" && item.state === "delivered" && (
                <p className="mt-2 whitespace-pre-wrap">{String(item.body)}</p>
              )}
              {item.role === "author" && item.state === "draft" && (
                <div className="mt-2 space-y-2">
                  <button
                    type="button"
                    className="text-xs underline"
                    onClick={() => {
                      setSelected(String(item.id));
                      setTitle(String(item.title));
                      setBody(String(item.body ?? ""));
                    }}
                  >
                    Sửa nháp
                  </button>
                </div>
              )}
              {item.role === "author" && item.state === "scheduled" && (
                <button
                  type="button"
                  disabled={busy}
                  className="mt-2 rounded border px-2 py-1 text-xs"
                  onClick={() =>
                    void act(
                      () =>
                        call("/api/special-moments/letters", {
                          action: "cancel",
                          commandId: crypto.randomUUID(),
                          id: item.id,
                        }),
                      "Đã hủy thư.",
                    )
                  }
                >
                  Hủy hẹn gửi
                </button>
              )}
            </article>
          ))}
        </div>
      </div>
      <div className="rounded-xl border p-4">
        <h2 className="font-semibold">Lên lịch gửi thư</h2>
        {selected ? (
          <p className="text-sm">Đang chọn: {selected}</p>
        ) : (
          <p className="text-sm text-neutral-600">
            Chọn “Sửa nháp” ở một lá thư để lên lịch.
          </p>
        )}
        <div className="mt-2 grid gap-2 sm:grid-cols-3">
          <input
            aria-label="Mã người nhận"
            className="rounded border px-3 py-2 text-sm"
            placeholder="UUID người nhận"
            value={recipientId}
            onChange={(e) => setRecipientId(e.target.value)}
          />
          <input
            aria-label="Thời điểm gửi"
            className="rounded border px-3 py-2 text-sm"
            value={scheduledAt}
            onChange={(e) => setScheduledAt(e.target.value)}
          />
          <input
            aria-label="Múi giờ"
            className="rounded border px-3 py-2 text-sm"
            value={timezone}
            onChange={(e) => setTimezone(e.target.value)}
          />
        </div>
        <div className="mt-2 flex flex-wrap gap-2">
          <button
            type="button"
            disabled={busy || !current || !!dirty || !recipientId}
            className="rounded bg-neutral-800 px-3 py-2 text-xs text-white"
            onClick={() =>
              void act(
                () =>
                  call("/api/special-moments/letters", {
                    action: "schedule",
                    commandId: crypto.randomUUID(),
                    id: selected,
                    recipientId,
                    scheduledAt,
                    timezone,
                  }),
                "Đã lên lịch gửi thư.",
              ).then((ok) => {
                if (ok) setSelected("");
              })
            }
          >
            Lên lịch
          </button>
          {current && (
            <button
              type="button"
              disabled={busy || !!dirty || !recipientId}
              className="rounded bg-rose-800 px-4 py-2 text-white"
              onClick={() => void deliver(current, "send")}
            >
              Gửi ngay
            </button>
          )}
          {dirty && <p>Hãy lưu nội dung mới trước khi gửi.</p>}
        </div>
      </div>
    </section>
  );
}

function SurprisesPanel({
  surprises,
  busy,
  act,
}: {
  surprises: Row[];
  busy: boolean;
  reload: Reload;
  act: Act;
}) {
  const [recipientId, setRecipientId] = useState("");
  const [title, setTitle] = useState("");
  const [content, setContent] = useState("");
  const [revealAt, setRevealAt] = useState(laterIso());
  const [timezone, setTimezone] = useState("UTC");
  const [mode, setMode] = useState("secret");
  const [teaserText, setTeaserText] = useState("");
  return (
    <section className="grid gap-5 lg:grid-cols-[1fr_1.2fr]">
      <form
        className="space-y-3 rounded-xl border p-4"
        onSubmit={(e) => {
          e.preventDefault();
          void act(
            () =>
              call("/api/special-moments/surprises", {
                commandId: crypto.randomUUID(),
                id: crypto.randomUUID(),
                recipientId,
                title,
                content,
                revealAt,
                timezone,
                mode,
                ...(mode === "teaser" ? { teaserText } : {}),
              }),
            "Đã lên lịch bất ngờ.",
          ).then((ok) => {
            if (ok) {
              setTitle("");
              setContent("");
            }
          });
        }}
      >
        <h2 className="font-semibold">Tạo bất ngờ bí mật</h2>
        <label className="block text-sm">
          Mã người nhận
          <input
            className="mt-1 w-full rounded border px-3 py-2"
            value={recipientId}
            required
            onChange={(e) => setRecipientId(e.target.value)}
          />
        </label>
        <label className="block text-sm">
          Tiêu đề
          <input
            className="mt-1 w-full rounded border px-3 py-2"
            value={title}
            required
            maxLength={160}
            onChange={(e) => setTitle(e.target.value)}
          />
        </label>
        <label className="block text-sm">
          Nội dung
          <textarea
            className="mt-1 min-h-20 w-full rounded border px-3 py-2"
            value={content}
            required
            maxLength={12000}
            onChange={(e) => setContent(e.target.value)}
          />
        </label>
        <label className="block text-sm">
          Mở lúc
          <input
            className="mt-1 w-full rounded border px-3 py-2"
            value={revealAt}
            required
            onChange={(e) => setRevealAt(e.target.value)}
          />
        </label>
        <label className="block text-sm">
          Múi giờ
          <input
            className="mt-1 w-full rounded border px-3 py-2"
            value={timezone}
            required
            onChange={(e) => setTimezone(e.target.value)}
          />
        </label>
        <label className="block text-sm">
          Chế độ
          <select
            className="mt-1 w-full rounded border px-3 py-2"
            value={mode}
            onChange={(e) => setMode(e.target.value)}
          >
            <option value="secret">Bí mật đến khi mở</option>
            <option value="teaser">Gợi ý trước</option>
          </select>
        </label>
        {mode === "teaser" && (
          <label className="block text-sm">
            Lời gợi ý
            <input
              className="mt-1 w-full rounded border px-3 py-2"
              value={teaserText}
              maxLength={240}
              required
              onChange={(e) => setTeaserText(e.target.value)}
            />
          </label>
        )}
        <button
          disabled={busy}
          className="rounded-full bg-rose-800 px-4 py-2 text-sm text-white"
        >
          Lên lịch bất ngờ
        </button>
      </form>
      <div className="space-y-3">
        {surprises.map((item) => (
          <article key={String(item.id)} className="rounded-xl border p-4">
            <div className="flex flex-wrap items-center justify-between gap-2">
              <div>
                <h3 className="font-semibold">
                  {String(item.title ?? "Bất ngờ bí mật")}
                </h3>
                <p className="text-xs text-neutral-600">
                  {String(item.state)} · {String(item.reveal_mode)} ·{" "}
                  {String(item.reveal_at ?? "")}
                </p>
              </div>
              <div className="flex gap-2">
                <a
                  className="rounded border px-2 py-1 text-xs underline"
                  href={`/special-moments/surprises/${String(item.id)}`}
                >
                  Mở trang
                </a>
                {item.state === "scheduled" && Array.isArray(item.sources) && (
                  <button
                    type="button"
                    disabled={busy}
                    className="rounded border px-2 py-1 text-xs"
                    onClick={() =>
                      void act(
                        () =>
                          call(
                            `/api/special-moments/surprises/${String(item.id)}/cancel`,
                            {},
                          ),
                        "Đã hủy bất ngờ.",
                      )
                    }
                  >
                    Hủy
                  </button>
                )}
              </div>
            </div>
            {Array.isArray(item.sources) && (
              <StoryLinks
                story={item}
                type="surprise"
                act={act}
                busy={busy}
                canManage={item.state === "scheduled"}
              />
            )}
          </article>
        ))}
      </div>
    </section>
  );
}

function CapsulesPanel({
  capsules,
  capsule,
  busy,
  act,
  openCapsule,
}: {
  capsules: Row[];
  capsule: Row | null;
  busy: boolean;
  reload: Reload;
  act: Act;
  openCapsule: (id: string) => Promise<void>;
}) {
  const [title, setTitle] = useState("");
  const [unlockAt, setUnlockAt] = useState(laterIso(48));
  const [timezone, setTimezone] = useState("UTC");
  const [revealMode, setRevealMode] = useState("secret");
  const [kind, setKind] = useState("text");
  const [audience, setAudience] = useState("both");
  const [itemText, setItemText] = useState("");
  const [recipientId, setRecipientId] = useState("");
  const [collaboratorId, setCollaboratorId] = useState("");
  return (
    <section className="grid gap-5 lg:grid-cols-[1fr_1.2fr]">
      <div className="space-y-4">
        <form
          className="space-y-3 rounded-xl border p-4"
          onSubmit={(e) => {
            e.preventDefault();
            void act(
              () =>
                call("/api/special-moments/capsule-builder", {
                  action: "create",
                  commandId: crypto.randomUUID(),
                  id: crypto.randomUUID(),
                  title,
                  unlockAt,
                  timezone,
                  revealMode,
                  anniversaryId: null,
                }),
              "Đã tạo bản nháp hộp thời gian.",
            ).then((ok) => {
              if (ok) setTitle("");
            });
          }}
        >
          <h2 className="font-semibold">Tạo hộp thời gian</h2>
          <label className="block text-sm">
            Tiêu đề
            <input
              className="mt-1 w-full rounded border px-3 py-2"
              value={title}
              required
              maxLength={160}
              onChange={(e) => setTitle(e.target.value)}
            />
          </label>
          <label className="block text-sm">
            Mở lúc
            <input
              className="mt-1 w-full rounded border px-3 py-2"
              value={unlockAt}
              required
              onChange={(e) => setUnlockAt(e.target.value)}
            />
          </label>
          <label className="block text-sm">
            Múi giờ
            <input
              className="mt-1 w-full rounded border px-3 py-2"
              value={timezone}
              required
              onChange={(e) => setTimezone(e.target.value)}
            />
          </label>
          <label className="block text-sm">
            Chế độ mở
            <select
              className="mt-1 w-full rounded border px-3 py-2"
              value={revealMode}
              onChange={(e) => setRevealMode(e.target.value)}
            >
              <option value="secret">Bí mật</option>
              <option value="countdown">Đếm ngược</option>
            </select>
          </label>
          <button
            disabled={busy}
            className="rounded-full bg-rose-800 px-4 py-2 text-sm text-white"
          >
            Tạo bản nháp
          </button>
        </form>
        <div className="space-y-2">
          {capsules.map((c) => (
            <article key={String(c.id)} className="rounded-xl border p-3">
              <div className="flex flex-wrap items-center justify-between gap-2">
                <div>
                  <h3 className="font-semibold">{String(c.title)}</h3>
                  <p className="text-xs text-neutral-600">
                    {String(c.state)} · {String(c.item_count)} mục ·{" "}
                    {String(c.recipient_count)} người nhận · v
                    {String(c.version)}
                  </p>
                </div>
                <button
                  type="button"
                  className="rounded border px-2 py-1 text-xs"
                  onClick={() => void openCapsule(String(c.id))}
                >
                  Quản lý
                </button>
              </div>
            </article>
          ))}
        </div>
      </div>
      <div className="space-y-3">
        {!capsule ? (
          <p className="text-sm text-neutral-600">
            Chọn một hộp thời gian để thêm nội dung, người nhận và xác nhận niêm
            phong.
          </p>
        ) : (
          <div className="space-y-4 rounded-xl border p-4">
            <h2 className="font-semibold">
              {String(capsule.title)}{" "}
              <span className="text-sm font-normal">
                ({String(capsule.state)}, v{String(capsule.version)})
              </span>
            </h2>
            {capsule.state === "draft" || capsule.state === "ready" ? (
              <>
                <div className="space-y-2 rounded bg-neutral-50 p-3">
                  <h3 className="text-sm font-semibold">Thêm mục văn bản</h3>
                  <label className="block text-sm">
                    Loại nội dung
                    <select
                      value={kind}
                      onChange={(e) => {
                        setKind(e.target.value);
                        setItemText("");
                      }}
                      className="block rounded border p-2"
                    >
                      <option value="text">Lời nhắn</option>
                      <option value="photo">Ảnh</option>
                      <option value="video">Video</option>
                      <option value="link">Liên kết</option>
                    </select>
                  </label>
                  <textarea
                    placeholder={
                      kind === "text"
                        ? "Lời nhắn"
                        : kind === "link"
                          ? "https://"
                          : "Mã tệp trong thư viện"
                    }
                    aria-label="Nội dung mục hộp thời gian"
                    className="w-full rounded border p-2 text-sm"
                    value={itemText}
                    maxLength={20000}
                    onChange={(e) => setItemText(e.target.value)}
                  />
                  <button
                    type="button"
                    disabled={busy || !itemText.trim()}
                    className="rounded border px-2 py-1 text-xs"
                    onClick={() =>
                      void act(async () => {
                        await call("/api/special-moments/capsule-builder", {
                          action: "item",
                          commandId: crypto.randomUUID(),
                          id: capsule.id,
                          position: ListCount(capsule.items),
                          kind,
                          text: kind === "text" ? itemText : null,
                          linkUrl: kind === "link" ? itemText : null,
                          mediaResourceId: ["photo", "video"].includes(kind)
                            ? itemText.trim()
                            : null,
                        });
                        setItemText("");
                        await openCapsule(String(capsule.id));
                      }, "Đã thêm mục.")
                    }
                  >
                    Thêm mục
                  </button>
                  {list(capsule.items).map((i) => (
                    <p key={String(i.position)} className="text-sm">
                      {String(i.position)}.{" "}
                      {String(i.text ?? i.link_url ?? i.media_resource_id)}
                    </p>
                  ))}
                </div>
                <div className="grid gap-2 sm:grid-cols-2">
                  <label className="block text-sm">
                    Gửi cho
                    <select
                      className="block rounded border p-2"
                      value={audience}
                      onChange={(e) => setAudience(e.target.value)}
                    >
                      <option value="both">Cả hai</option>
                      <option value="partner">Người ấy</option>
                      <option value="me">Chỉ mình tôi</option>
                    </select>
                  </label>
                  <label className="block text-sm">
                    Mã người nhận
                    <input
                      className="mt-1 w-full rounded border px-3 py-2"
                      value={recipientId}
                      onChange={(e) => setRecipientId(e.target.value)}
                    />
                  </label>
                  <button
                    type="button"
                    disabled={busy || (audience !== "me" && !recipientId)}
                    className="self-end rounded border px-2 py-2 text-xs"
                    onClick={() =>
                      void act(async () => {
                        await call("/api/special-moments/capsule-builder", {
                          action: "recipients",
                          commandId: crypto.randomUUID(),
                          id: capsule.id,
                          recipientIds:
                            audience === "both"
                              ? [capsule.owner_id, recipientId]
                              : [
                                  audience === "me"
                                    ? capsule.owner_id
                                    : recipientId,
                                ],
                        });
                        await openCapsule(String(capsule.id));
                      }, "Đã đặt người nhận.")
                    }
                  >
                    Đặt người nhận (kèm tôi nếu là người nhận)
                  </button>
                  <label className="block text-sm">
                    Mã cộng tác viên
                    <input
                      className="mt-1 w-full rounded border px-3 py-2"
                      value={collaboratorId}
                      onChange={(e) => setCollaboratorId(e.target.value)}
                    />
                  </label>
                  <button
                    type="button"
                    disabled={busy || !collaboratorId}
                    className="self-end rounded border px-2 py-2 text-xs"
                    onClick={() =>
                      void act(async () => {
                        await call("/api/special-moments/capsule-builder", {
                          action: "collaborator",
                          commandId: crypto.randomUUID(),
                          id: capsule.id,
                          collaboratorId,
                        });
                        await openCapsule(String(capsule.id));
                      }, "Đã thêm cộng tác viên.")
                    }
                  >
                    Thêm cộng tác viên
                  </button>
                </div>
                <div className="flex flex-wrap gap-2">
                  <button
                    type="button"
                    disabled={busy}
                    className="rounded border px-3 py-2 text-xs"
                    onClick={() =>
                      void act(async () => {
                        await call("/api/special-moments/capsule-builder", {
                          action: "confirm",
                          commandId: crypto.randomUUID(),
                          id: capsule.id,
                          revision: capsule.version,
                        });
                        await openCapsule(String(capsule.id));
                      }, "Đã xác nhận phiên bản hiện tại.")
                    }
                  >
                    Xác nhận phiên bản
                  </button>
                  <button
                    type="button"
                    disabled={busy}
                    className="rounded bg-rose-800 px-3 py-2 text-xs text-white"
                    onClick={() =>
                      void act(async () => {
                        await call("/api/special-moments/capsule-builder", {
                          action: "seal",
                          revision: Number(capsule.version),
                          commandId: crypto.randomUUID(),
                          id: capsule.id,
                          confirmed: true,
                        });
                        await openCapsule(String(capsule.id));
                      }, "Đã niêm phong hộp thời gian.")
                    }
                  >
                    Niêm phong
                  </button>
                </div>
              </>
            ) : (
              <div className="space-y-2 text-sm">
                <p>Trạng thái: {String(capsule.state)}</p>
                <p>
                  Người nhận:{" "}
                  {Array.isArray(capsule.recipients)
                    ? capsule.recipients.length
                    : 0}{" "}
                  · Cộng tác viên:{" "}
                  {Array.isArray(capsule.collaborators)
                    ? capsule.collaborators.length
                    : 0}
                </p>
                <p>
                  Hộp đã niêm phong chỉ mở được bởi người nhận khi đến hạn và
                  chính sách cho phép.
                </p>
              </div>
            )}
            <a className="block text-sm underline" href="/calendar">
              Về lịch để xem hộp đến hạn
            </a>
          </div>
        )}
      </div>
    </section>
  );
}

function ListCount(value: unknown) {
  return Array.isArray(value) ? value.length : 0;
}

function TrashPanel({
  trash,
  busy,
  act,
}: {
  trash: Row[];
  busy: boolean;
  reload: Reload;
  act: Act;
}) {
  return (
    <section className="space-y-3">
      <h2 className="font-semibold">Thùng rác (giữ 30 ngày)</h2>
      {trash.length === 0 && (
        <p className="text-sm text-neutral-600">Thùng rác trống.</p>
      )}
      {trash.map((item) => (
        <article
          key={String(item.id)}
          className="flex flex-wrap items-center justify-between gap-2 rounded-xl border p-3"
        >
          <div>
            <h3 className="font-semibold">{String(item.title_key)}</h3>
            <p className="text-xs text-neutral-600">
              {String(item.source_type)} · hết hạn {String(item.expires_at)}
            </p>
          </div>
          <div className="flex gap-2">
            <button
              type="button"
              disabled={busy}
              className="rounded border px-2 py-1 text-xs"
              onClick={() =>
                void act(
                  () =>
                    call("/api/special-moments/trash", {
                      action: "restore",
                      commandId: crypto.randomUUID(),
                      trashId: item.id,
                    }),
                  "Đã khôi phục.",
                )
              }
            >
              Khôi phục
            </button>
            <span className="text-xs">Giữ ít nhất 30 ngày</span>
          </div>
        </article>
      ))}
    </section>
  );
}

function BackupPanel({
  exports,
  backups,
  busy,
  act,
}: {
  exports: Row[];
  backups: Row[];
  busy: boolean;
  reload: Reload;
  act: Act;
}) {
  const [scope, setScope] = useState("personal");
  const [payload, setPayload] = useState<Row | null>(null);
  return (
    <section className="grid gap-5 lg:grid-cols-2">
      <div className="space-y-3 rounded-xl border p-4">
        <h2 className="font-semibold">Xuất dữ liệu</h2>
        <label className="block text-sm">
          Phạm vi
          <select
            className="mt-1 w-full rounded border px-3 py-2"
            value={scope}
            onChange={(e) => setScope(e.target.value)}
          >
            <option value="personal">Cá nhân</option>
            <option value="shared">Chia sẻ mà tôi được xem</option>
          </select>
        </label>
        <button
          type="button"
          disabled={busy}
          className="rounded bg-rose-800 px-3 py-2 text-sm text-white"
          onClick={() =>
            void act(
              () =>
                call("/api/special-moments/export", {
                  action: "create",
                  commandId: crypto.randomUUID(),
                  scope,
                }),
              "Đã tạo bản xuất.",
            )
          }
        >
          Tạo bản xuất
        </button>
        <p className="text-xs text-neutral-600">
          Bất ngờ bí mật và hộp thời gian chưa mở không bao giờ có trong bản
          xuất.
        </p>
        {exports.map((job) => (
          <div key={String(job.id)} className="rounded border p-2 text-sm">
            <div className="flex items-center justify-between gap-2">
              <span>
                {String(job.scope)} · {String(job.created_at)}
              </span>
              <button
                type="button"
                className="text-xs underline"
                onClick={async () => {
                  try {
                    const data = await call(
                      `/api/special-moments/export?job=${encodeURIComponent(String(job.id))}`,
                    );
                    setPayload((data.payload as Row) ?? null);
                  } catch {
                    setPayload(null);
                  }
                }}
              >
                Xem
              </button>
            </div>
          </div>
        ))}
        {payload && (
          <pre className="max-h-72 overflow-auto rounded bg-neutral-100 p-2 text-xs">
            {JSON.stringify(payload, null, 2)}
          </pre>
        )}
      </div>
      <div className="space-y-3 rounded-xl border p-4">
        <h2 className="font-semibold">Sao lưu & khôi phục</h2>
        <button
          type="button"
          disabled={busy}
          className="rounded bg-neutral-800 px-3 py-2 text-sm text-white"
          onClick={() =>
            void act(
              () =>
                call("/api/special-moments/backup", {
                  action: "create",
                  commandId: crypto.randomUUID(),
                  scope,
                }),
              "Đã tạo bản sao lưu.",
            )
          }
        >
          Tạo bản sao lưu
        </button>
        {backups.map((snapshot) => (
          <div
            key={String(snapshot.id)}
            className="flex flex-wrap items-center justify-between gap-2 rounded border p-2 text-sm"
          >
            <span>
              {String(snapshot.scope)} · {String(snapshot.created_at)}
            </span>
            <button
              type="button"
              disabled={busy}
              className="rounded border px-2 py-1 text-xs"
              onClick={() =>
                void act(
                  () =>
                    call("/api/special-moments/backup", {
                      action: "restore",
                      commandId: crypto.randomUUID(),
                      snapshotId: snapshot.id,
                    }),
                  "Đã khôi phục bản sao lưu.",
                )
              }
            >
              Khôi phục
            </button>
          </div>
        ))}
        <p className="text-xs text-neutral-600">
          Khôi phục không tạo quyền mới, không mở hộp đã niêm phong và không
          khôi phục dữ liệu của người khác.
        </p>
      </div>
    </section>
  );
}
