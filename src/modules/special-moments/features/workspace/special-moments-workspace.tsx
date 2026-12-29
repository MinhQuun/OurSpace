"use client";

import { Suspense, useCallback, useEffect, useState } from "react";
import Link from "next/link";
import { CapsulesPanel } from "./capsules";
import { DeletionRequests } from "./deletion-requests";
import { ExportActions } from "./export-actions";
import { LettersPanel } from "./letters";
import { SurprisesPanel } from "./surprises";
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
  | "deletion"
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
  { id: "deletion", label: "Yêu cầu xóa" },
];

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
  const [requests, setRequests] = useState<Row[]>([]);
  const [trash, setTrash] = useState<Row[]>([]);
  const [exports, setExports] = useState<Row[]>([]);
  const [backups, setBackups] = useState<Row[]>([]);
  const [status, setStatus] = useState("");
  const [error, setError] = useState("");
  const [busy, setBusy] = useState(false);

  const reload = useCallback(
    async (signal?: AbortSignal) => {
      try {
        if (
          [
            "moments",
            "collections",
            "milestones",
            "letters",
            "surprises",
            "capsules",
          ].includes(tab)
        ) {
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
        } else if (tab === "deletion") {
          const result = await call("/api/special-moments/deletion-requests");
          if (signal?.aborted) return;
          setRequests(list(result.requests));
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
        setCapsule(null);
        setCapsules([]);
        setPending([]);
        setTrash([]);
        setRequests([]);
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

  async function act(
    action: () => Promise<unknown>,
    success: string | ((response: unknown) => string),
  ) {
    setBusy(true);
    setError("");
    setStatus("");
    try {
      const response = await action();
      setStatus(typeof success === "string" ? success : success(response));
      await reload();
      return true;
    } catch (e) {
      const key = e instanceof Error ? e.message : "unavailable";
      if (key === "conflict" || key === "denied" || key === "unauthenticated") {
        setCapsule(null);
        await reload();
      }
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
      setCapsule(null);
      throw e;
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
        [
          "moments",
          "collections",
          "milestones",
          "letters",
          "surprises",
          "capsules",
        ].includes(tab) && <p role="status">Đang tải…</p>}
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
      {tab === "letters" && workspace && (
        <LettersPanel
          workspace={workspace}
          letters={letters}
          busy={busy}
          act={act}
        />
      )}
      {tab === "surprises" && workspace && (
        <SurprisesPanel
          surprises={surprises}
          workspace={workspace}
          busy={busy}
          act={act}
        />
      )}
      {tab === "capsules" && workspace && (
        <CapsulesPanel
          workspace={workspace}
          capsules={capsules}
          capsule={capsule}
          busy={busy}
          close={() => setCapsule(null)}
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
      {tab === "deletion" && (
        <DeletionRequests requests={requests} busy={busy} act={act} />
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
  const command = useCommand();
  return (
    <section className="space-y-3">
      <h2 className="font-semibold">Thùng rác (giữ ít nhất 30 ngày)</h2>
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
              {String(item.source_type)} · hết hạn{" "}
              {new Date(String(item.expires_at)).toLocaleString("vi-VN")}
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
                    command("/api/special-moments/trash", {
                      action: "restore",
                      trashId: item.id,
                    }),
                  "Đã khôi phục.",
                )
              }
            >
              Khôi phục
            </button>
            <span className="text-xs">
              {item.source_type === "time_capsule"
                ? "Khôi phục không mở hộp hay đặt lại lịch."
                : "Không khôi phục quyền chia sẻ cũ."}
            </span>
          </div>
        </article>
      ))}
    </section>
  );
}

function restoreResult(response: unknown) {
  const result = (response as Row)?.restored as Row | undefined;
  if (result?.already_applied === true)
    return "Đã xử lý yêu cầu khôi phục trước đó. Không khôi phục lần hai.";
  if (
    result?.already_applied !== false ||
    typeof result.total !== "number" ||
    typeof result.unavailable !== "number"
  )
    throw new Error("unavailable");
  const message =
    result.total > 0
      ? `Đã khôi phục bản sao lưu. Số mục đã khôi phục là ${result.total}.`
      : "Không có mục nào đủ điều kiện khôi phục.";
  return result.unavailable
    ? message +
        ` Có ${result.unavailable} mục đã hết hạn hoặc không còn khả dụng.`
    : message;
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
  const [backupScope, setBackupScope] = useState("personal");
  const [scope, setScope] = useState("personal");
  const command = useCommand();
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
                command("/api/special-moments/export", {
                  action: "create",
                  scope,
                }),
              "Đã tạo bản xuất.",
            )
          }
        >
          Tạo bản xuất
        </button>
        <ExportActions
          key={scope + ":" + String(exports[0]?.id ?? "")}
          jobs={exports}
        />
      </div>
      <div className="space-y-3 rounded-xl border p-4">
        <h2 className="font-semibold">Sao lưu & khôi phục</h2>
        <p className="text-sm">
          Bản sao lưu này đánh dấu các mục bạn sở hữu. Bạn chỉ có thể khôi phục
          những mục được đưa vào Thùng rác sau đó và còn hạn. Nội dung hiện tại
          được giữ nguyên.
        </p>
        <label className="block text-sm">
          Phạm vi sao lưu
          <select
            className="mt-1 w-full rounded border px-3 py-2"
            value={backupScope}
            onChange={(event) => setBackupScope(event.target.value)}
          >
            <option value="personal">Tất cả mục của tôi</option>
            <option value="shared">Mục của tôi đang cấp quyền chia sẻ</option>
          </select>
        </label>
        <button
          type="button"
          disabled={busy}
          className="rounded bg-neutral-800 px-3 py-2 text-sm text-white"
          onClick={() =>
            void act(
              () =>
                command("/api/special-moments/backup", {
                  action: "create",
                  scope: backupScope,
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
              {snapshot.scope === "personal" ? "Cá nhân" : "Chia sẻ"} ·{" "}
              {new Date(String(snapshot.created_at)).toLocaleString("vi-VN")}
            </span>
            <button
              type="button"
              disabled={busy}
              className="rounded border px-2 py-1 text-xs"
              onClick={() =>
                void act(
                  () =>
                    command("/api/special-moments/backup", {
                      action: "restore",
                      snapshotId: snapshot.id,
                    }),
                  restoreResult,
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
