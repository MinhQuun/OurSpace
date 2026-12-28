"use client";

import { StoryLinks } from "./story-links";
import { useRef, useState } from "react";
import { possibleOffsetMinutes } from "@/domain/calendar-time";
import {
  type Act,
  type Row,
  type Workspace,
  useCommand,
} from "./workspace-client";

const api = "/api/special-moments/letters";
const field =
  "block w-full rounded-lg border border-neutral-300 bg-white p-2 font-normal";
const button =
  "min-h-11 rounded-lg border border-rose-200 bg-white px-3 py-2 text-sm font-medium text-rose-950 disabled:opacity-50";
const primary =
  "min-h-11 rounded-lg bg-rose-800 px-4 py-2 text-white disabled:opacity-50";
const labels: Record<string, string> = {
  draft: "Bản nháp",
  scheduled: "Đã hẹn giờ",
  processing: "Đang gửi",
  failed: "Gửi chưa thành công",
  cancelled: "Đã hủy",
  delivered: "Đã trao",
};
type Draft = {
  id?: string;
  version?: number;
  title: string;
  body: string;
  anniversaryId?: string;
  previousId?: string;
};
const empty: Draft = { title: "", body: "" };
function fromRow(item: Row): Draft {
  return {
    id: String(item.id),
    version: Number(item.version),
    title: String(item.title),
    body: String(item.body ?? ""),
    anniversaryId: item.anniversary_id as string | undefined,
    previousId: item.previous_id as string | undefined,
  };
}

export function LettersPanel({
  workspace,
  letters,
  busy,
  act,
}: {
  workspace: Workspace;
  letters: Row[];
  busy: boolean;
  act: Act;
}) {
  const command = useCommand();
  const [draft, setDraft] = useState<Draft>(empty);
  const [recipient, setRecipient] = useState("");
  const [when, setWhen] = useState("");
  const [zone, setZone] = useState(
    () =>
      Intl.DateTimeFormat().resolvedOptions().timeZone || "Asia/Ho_Chi_Minh",
  );
  const [offset, setOffset] = useState("");
  const [archive, setArchive] = useState(false);
  const [opened, setOpened] = useState<Row | null>(null);
  const editor = useRef<HTMLInputElement>(null);
  const [signature, setSignature] = useState("");
  const [folder, setFolder] = useState("all");
  const current = letters.find(
    (l) => l.id === draft.id && l.role === "author" && l.state === "draft",
  );
  const stale =
    !!draft.id && (!current || Number(current.version) !== draft.version);
  const dirty =
    !!current && (current.title !== draft.title || current.body !== draft.body);
  const previous = letters.find((l) => l.id === draft.previousId);
  const ready =
    !!current &&
    !dirty &&
    !stale &&
    !!draft.body.trim() &&
    recipient === workspace.partner;
  const visible = letters.filter(
    (l) =>
      Boolean(l.archived_at) === archive &&
      (archive ||
        folder === "all" ||
        folder === l.role ||
        (folder === "unread" && l.role === "recipient" && !l.opened_at)),
  );
  let offsets: number[] = [];
  if (when && zone) {
    try {
      offsets = possibleOffsetMinutes(when, zone);
    } catch {
      offsets = [];
    }
  }
  function edit(next: Draft) {
    setDraft(next);
    setSignature("");
    setRecipient("");
    setWhen("");
    setOffset("");
    editor.current?.focus();
  }
  async function save() {
    const ok = await act(
      () =>
        command(
          api,
          draft.id
            ? {
                action: "update",
                id: draft.id,
                title: draft.title.trim() || "Thư riêng",
                body: draft.body,
                expectedVersion: draft.version,
              }
            : {
                action: "create",
                title: draft.title.trim() || "Thư riêng",
                body: draft.body,
                previousId: draft.previousId,
                anniversaryId: draft.anniversaryId,
              },
        ),
      draft.id ? "Đã cập nhật thư." : "Đã tạo bản nháp thư.",
    );
    if (ok) {
      setFolder("all");
      setArchive(false);
      edit(empty);
    }
  }
  async function send(item: Row, action: "send" | "retry" | "schedule") {
    if (
      !window.confirm(
        action === "schedule"
          ? "Hẹn gửi bản đã lưu cho người ấy vào thời điểm đã chọn?"
          : "Trao bản thư đã lưu cho người ấy? Sau khi trao, bạn chỉ có thể viết thư đính chính.",
      )
    )
      return;
    const ok = await act(
      async () => {
        const result = await command(api, {
          action,
          id: item.id,
          version: Number(item.version),
          recipientId: action === "retry" ? undefined : recipient,
          ...(action === "schedule"
            ? {
                scheduledAt: when,
                timezone: zone,
                offsetMinutes: offset ? Number(offset) : undefined,
              }
            : {}),
        });
        if (
          action !== "schedule" &&
          (result.letter as Row)?.state !== "delivered"
        )
          throw new Error("conflict");
      },
      action === "schedule" ? "Đã lên lịch gửi thư." : "Đã trao thư.",
    );
    if (ok && item.id === draft.id) edit(empty);
  }
  return (
    <section className="grid items-start gap-6 lg:grid-cols-2">
      <fieldset
        disabled={busy}
        className="min-w-0 space-y-4 rounded-2xl border border-rose-100 bg-rose-50/60 p-4"
      >
        <legend className="px-1 text-lg font-semibold">
          {draft.previousId ? "Viết thư đính chính" : "Viết thư tình"}
        </legend>
        {previous && (
          <p className="break-words">
            Về thư “{String(previous.title)}”. Bản đã trao được giữ nguyên.
          </p>
        )}
        <label className="block">
          Tiêu đề (tùy chọn)
          <input
            ref={editor}
            className={field}
            maxLength={200}
            value={draft.title}
            onChange={(e) => setDraft({ ...draft, title: e.target.value })}
          />
        </label>
        <label className="block">
          Nội dung
          <textarea
            rows={7}
            className={field}
            maxLength={30000}
            value={draft.body}
            onChange={(e) => setDraft({ ...draft, body: e.target.value })}
          />
        </label>
        <details>
          <summary className="cursor-pointer py-2">
            Thêm chữ ký vào nội dung
          </summary>
          <label>
            Chữ ký
            <input
              maxLength={100}
              className={field}
              value={signature}
              onChange={(e) => setSignature(e.target.value)}
            />
          </label>
          <button
            type="button"
            className={button}
            disabled={
              !signature.trim() ||
              draft.body.length + signature.length + 2 > 30000
            }
            onClick={() => {
              setDraft({
                ...draft,
                body: draft.body + "\n\n" + signature.trim(),
              });
              setSignature("");
            }}
          >
            Chèn chữ ký
          </button>
        </details>
        <label className="block">
          Ngày kỷ niệm liên quan (tùy chọn)
          <select
            className={field}
            disabled={!!draft.id}
            value={draft.anniversaryId ?? ""}
            onChange={(e) =>
              setDraft({ ...draft, anniversaryId: e.target.value || undefined })
            }
          >
            <option value="">Không liên kết</option>
            {workspace.anniversaries.map((a) => (
              <option key={a.id} value={a.id}>
                {a.name} · {a.day}
              </option>
            ))}
          </select>
        </label>
        <div className="flex flex-wrap gap-2">
          <button
            type="button"
            className={primary}
            disabled={stale || (!!draft.id && !dirty)}
            onClick={() => void save()}
          >
            {draft.id ? "Lưu thay đổi" : "Lưu nháp"}
          </button>
          <button type="button" className={button} onClick={() => edit(empty)}>
            Viết thư mới
          </button>
        </div>
        {stale && (
          <p role="alert">
            Bản nháp đã thay đổi. Chọn lại bản mới nhất trong hộp thư để tiếp
            tục.
          </p>
        )}
        {(dirty || !current) && (
          <p className="text-sm">
            Lưu nội dung và chọn “Sửa nháp” trong hộp thư trước khi gửi.
          </p>
        )}
        {current && !stale && (
          <>
            <label className="block">
              Người nhận thư
              <select
                className={field}
                value={recipient}
                onChange={(e) => setRecipient(e.target.value)}
              >
                <option value="">Chọn người nhận</option>
                {workspace.partner && (
                  <option value={workspace.partner}>
                    Người ấy trong không gian hiện tại
                  </option>
                )}
              </select>
            </label>
            {!workspace.partner && (
              <p>Cần kết nối đang hoạt động để trao thư.</p>
            )}
            {!draft.body.trim() && <p>Hãy viết nội dung trước khi gửi.</p>}
            <button
              type="button"
              className={primary}
              disabled={!ready}
              onClick={() => void send(current, "send")}
            >
              Gửi ngay
            </button>
            <div className="space-y-3 border-t border-rose-200 pt-3">
              <h3 className="font-semibold">Lên lịch gửi thư</h3>
              <label className="block">
                Ngày giờ gửi
                <input
                  type="datetime-local"
                  className={field}
                  value={when}
                  onChange={(e) => {
                    setWhen(e.target.value);
                    setOffset("");
                  }}
                />
              </label>
              <label className="block">
                Múi giờ gửi
                <input
                  className={field}
                  value={zone}
                  list="mail-zones"
                  onChange={(e) => {
                    setZone(e.target.value);
                    setOffset("");
                  }}
                />
              </label>
              <datalist id="mail-zones">
                {["UTC", ...Intl.supportedValuesOf("timeZone")].map((z) => (
                  <option key={z} value={z} />
                ))}
              </datalist>
              {when && offsets.length === 0 && (
                <p role="alert">
                  Giờ này không tồn tại hoặc múi giờ chưa hợp lệ.
                </p>
              )}
              {offsets.length > 1 && (
                <label>
                  Giờ này lặp hai lần. Chọn độ lệch UTC
                  <select
                    className={field}
                    value={offset}
                    onChange={(e) => setOffset(e.target.value)}
                  >
                    <option value="">Chọn lần gửi</option>
                    {offsets.map((o) => (
                      <option key={o} value={o}>
                        {o > 0 ? "+" : ""}
                        {o} phút
                      </option>
                    ))}
                  </select>
                </label>
              )}
              <button
                type="button"
                className={button}
                disabled={
                  !ready || !offsets.length || (offsets.length > 1 && !offset)
                }
                onClick={() => void send(current, "schedule")}
              >
                Lên lịch
              </button>
            </div>
          </>
        )}
      </fieldset>
      <div className="min-w-0 space-y-3">
        <div className="flex flex-wrap items-center justify-between gap-2">
          <h2 className="text-lg font-semibold">
            {archive ? "Thư đã lưu trữ" : "Hộp thư"}
          </h2>
          <button
            type="button"
            className={button}
            onClick={() => {
              setOpened(null);
              setArchive(!archive);
            }}
          >
            {archive ? "Về hộp thư" : "Xem thư lưu trữ"}
          </button>
        </div>
        {!archive && (
          <label className="block text-sm">
            Lọc hộp thư
            <select
              className={field}
              value={folder}
              onChange={(e) => {
                setFolder(e.target.value);
                setOpened(null);
              }}
            >
              <option value="all">Tất cả</option>
              <option value="author">Thư của tôi</option>
              <option value="recipient">Đã nhận</option>
              <option value="unread">Chưa đọc</option>
            </select>
          </label>
        )}
        {!visible.length && (
          <p className="rounded-xl border border-dashed p-6 text-neutral-600">
            {archive
              ? "Chưa có thư lưu trữ."
              : folder !== "all"
                ? "Không có thư trong mục này."
                : "Chưa có thư. Viết một lời nhắn và lưu nháp để bắt đầu."}
          </p>
        )}
        {visible.map((item) => {
          const author = item.role === "author";
          const state = String(item.state);
          const date = workspace.anniversaries.find(
            (a) => a.id === item.anniversary_id,
          );
          const linked = letters.find((l) => l.id === item.previous_id);
          const time = String(
            item.delivered_at ?? item.scheduled_at ?? item.created_at,
          );
          const tz = String(item.timezone ?? "UTC");
          return (
            <article
              key={String(item.id)}
              className="space-y-3 break-words rounded-2xl border bg-white p-4"
            >
              <p className="text-sm font-medium text-rose-900">
                {author ? labels[state] : item.opened_at ? "Đã mở" : "Chưa đọc"}
              </p>
              <h3 className="font-semibold">{String(item.title)}</h3>
              <p className="text-sm text-neutral-600">
                {new Date(time).toLocaleString("vi-VN", { timeZone: tz })} ·{" "}
                {tz}
              </p>
              {linked && <p>Đính chính cho “{String(linked.title)}”</p>}
              {date && (
                <p>
                  {date.name} · {date.day}
                </p>
              )}
              {author && (
                <StoryLinks
                  story={item}
                  type="letter"
                  canManage={state === "draft"}
                  act={act}
                  busy={busy}
                />
              )}
              {author ? (
                <>
                  <details>
                    <summary className="cursor-pointer py-2">
                      Xem bản thư · Phiên bản {String(item.revision)}
                    </summary>
                    <p className="whitespace-pre-wrap">{String(item.body)}</p>
                  </details>
                  <div className="flex flex-wrap gap-2">
                    {state === "draft" && (
                      <button
                        type="button"
                        className={button}
                        disabled={busy}
                        onClick={() => edit(fromRow(item))}
                      >
                        Sửa nháp
                      </button>
                    )}
                    {state === "scheduled" && (
                      <button
                        type="button"
                        className={button}
                        disabled={busy}
                        onClick={() => {
                          if (
                            window.confirm(
                              "Dừng lịch cũ và chuyển về bản nháp để sửa? Bạn cần xác nhận lại để gửi.",
                            )
                          )
                            void act(
                              () =>
                                command(api, {
                                  action: "unschedule",
                                  id: item.id,
                                  version: Number(item.version),
                                }),
                              "Đã dừng lịch cũ và chuyển thư về nháp.",
                            );
                        }}
                      >
                        Chuyển về nháp
                      </button>
                    )}
                    {state === "delivered" && (
                      <button
                        type="button"
                        className={button}
                        disabled={busy}
                        onClick={() =>
                          edit({ ...empty, previousId: String(item.id) })
                        }
                      >
                        Viết thư đính chính
                      </button>
                    )}
                    {state === "failed" && (
                      <button
                        type="button"
                        className={button}
                        disabled={busy}
                        onClick={() => void send(item, "retry")}
                      >
                        Thử gửi lại
                      </button>
                    )}
                    {["scheduled", "failed"].includes(state) && (
                      <button
                        type="button"
                        className={button}
                        disabled={busy}
                        onClick={() => {
                          if (window.confirm("Hủy gửi thư này?"))
                            void act(
                              () =>
                                command(api, { action: "cancel", id: item.id }),
                              "Đã hủy thư.",
                            );
                        }}
                      >
                        Hủy gửi
                      </button>
                    )}
                  </div>
                </>
              ) : (
                <>
                  <div className="flex flex-wrap gap-2">
                    <button
                      type="button"
                      className={button}
                      disabled={busy}
                      onClick={() => {
                        setOpened(null);
                        void act(async () => {
                          const data = await command(api, {
                            action: "open",
                            id: item.id,
                          });
                          setOpened(data.letter as Row);
                          if (folder === "unread") setFolder("recipient");
                        }, "Đã mở thư.");
                      }}
                    >
                      Mở thư
                    </button>
                    {!archive && (
                      <button
                        type="button"
                        className={button}
                        disabled={busy}
                        onClick={() => {
                          setOpened(null);
                          void act(
                            () =>
                              command(api, {
                                action: "archive",
                                id: item.id,
                                version: Number(item.version),
                              }),
                            "Đã lưu trữ thư trong hộp thư của bạn.",
                          );
                        }}
                      >
                        Lưu trữ
                      </button>
                    )}
                  </div>
                  {opened?.id === item.id && opened && (
                    <StoryLinks
                      story={opened}
                      type="letter"
                      canManage={false}
                      act={act}
                      busy={busy}
                    />
                  )}
                  {opened?.id === item.id && (
                    <p className="whitespace-pre-wrap">
                      {String(opened?.body ?? "")}
                    </p>
                  )}
                </>
              )}
            </article>
          );
        })}
      </div>
    </section>
  );
}
