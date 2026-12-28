"use client";

import Link from "next/link";
import { useRef, useState } from "react";
import { DeliveryFields, useDeliveryTime } from "./delivery-fields";
import { StoryLinks } from "./story-links";
import {
  type Workspace,
  type Act,
  type Row,
  useCommand,
} from "./workspace-client";

const api = "/api/special-moments/surprises";
const field = "block w-full rounded-lg border border-neutral-300 bg-white p-2";
const button =
  "min-h-11 rounded-lg border border-rose-200 bg-white px-3 py-2 text-sm font-medium text-rose-950 disabled:opacity-50";
const labels: Record<string, string> = {
  draft: "Nháp",
  preparing: "Đang chuẩn bị",
  scheduled: "Đã hẹn",
  revealed: "Đã tiết lộ",
  cancelled: "Đã hủy",
};
export function SurprisesPanel({
  surprises,
  workspace,
  busy,
  act,
}: {
  surprises: Row[];
  workspace: Workspace;
  busy: boolean;
  act: Act;
}) {
  const command = useCommand();
  const timing = useDeliveryTime();
  const [editing, setEditing] = useState<Row>();
  const [title, setTitle] = useState("");
  const [content, setContent] = useState("");
  const [notes, setNotes] = useState("");
  const [mode, setMode] = useState("secret");
  const [teaser, setTeaser] = useState("");
  const [day, setDay] = useState("");
  const [archive, setArchive] = useState(false);
  const heading = useRef<HTMLInputElement>(null);
  const visible = surprises.filter((s) => Boolean(s.archived) === archive);
  const stale =
    editing &&
    surprises.find((s) => s.id === editing.id)?.version !== editing.version;
  const canSave =
    !!workspace.partner &&
    !!title.trim() &&
    !stale &&
    (!timing.wall || timing.valid) &&
    (mode === "secret" || !!teaser.trim());
  const canSchedule = canSave && !!content.trim() && timing.valid;
  function edit(item?: Row) {
    setEditing(item);
    setTitle(String(item?.title ?? ""));
    setContent(String(item?.content ?? ""));
    setNotes(String(item?.notes ?? ""));
    setMode(String(item?.mode ?? "secret"));
    setTeaser(String(item?.teaser_text ?? ""));
    setDay(String(item?.anniversary_id ?? ""));
    timing.restore(item?.reveal_at, item?.timezone);
    heading.current?.focus();
  }
  async function save(state: string) {
    if (
      state === "scheduled" &&
      !window.confirm(
        "Hẹn tiết lộ cho người ấy lúc " +
          timing.wall.replace("T", " ") +
          " · " +
          timing.zone +
          "?",
      )
    )
      return;
    if (
      state !== "scheduled" &&
      editing?.state === "scheduled" &&
      !window.confirm("Lưu thay đổi sẽ dừng lịch tiết lộ hiện tại. Tiếp tục?")
    )
      return;
    const ok = await act(
      () =>
        command(api, {
          action: editing ? "update" : "create",
          id: editing?.id,
          version: editing?.version,
          state,
          title,
          content,
          notes,
          mode,
          teaserText: mode === "teaser" ? teaser.trim() : undefined,
          recipientId: workspace.partner,
          anniversaryId: day || null,
          revealAt: timing.wall || null,
          timezone: timing.zone,
          offsetMinutes: timing.offsetMinutes,
        }),
      state === "scheduled"
        ? "Đã hẹn tiết lộ."
        : state === "draft"
          ? "Đã lưu nháp bất ngờ."
          : "Đã lưu kế hoạch riêng.",
    );
    if (ok) {
      edit();
      setArchive(false);
    }
  }
  return (
    <section className="grid items-start gap-6 lg:grid-cols-2">
      <fieldset
        disabled={busy}
        className="min-w-0 space-y-3 rounded-2xl border border-rose-100 bg-rose-50/60 p-4"
      >
        <legend className="px-1 text-lg font-semibold">
          {editing ? "Sửa bất ngờ" : "Chuẩn bị bất ngờ"}
        </legend>
        <p className="text-sm">
          {workspace.partner
            ? "Dành cho người ấy trong không gian hiện tại."
            : "Cần kết nối đang hoạt động để lập kế hoạch."}
        </p>
        <label className="block">
          Tên bất ngờ
          <input
            ref={heading}
            maxLength={160}
            className={field}
            value={title}
            onChange={(e) => setTitle(e.target.value)}
          />
        </label>
        <label className="block">
          Nội dung khi tiết lộ
          <textarea
            rows={4}
            maxLength={12000}
            className={field}
            value={content}
            onChange={(e) => setContent(e.target.value)}
          />
        </label>
        <label className="block">
          Ghi chú riêng của bạn
          <textarea
            maxLength={12000}
            className={field}
            value={notes}
            onChange={(e) => setNotes(e.target.value)}
          />
        </label>
        <label className="block">
          Ngày kỷ niệm liên quan
          <select
            className={field}
            value={day}
            onChange={(e) => setDay(e.target.value)}
          >
            <option value="">Không liên kết</option>
            {workspace.anniversaries.map((a) => (
              <option key={a.id} value={a.id}>
                {a.name} · {a.day}
              </option>
            ))}
          </select>
        </label>
        <label className="block">
          Trước khi tiết lộ
          <select
            className={field}
            value={mode}
            onChange={(e) => setMode(e.target.value)}
          >
            <option value="secret">Bí mật hoàn toàn</option>
            <option value="teaser">Chỉ hiện lời gợi ý</option>
          </select>
        </label>
        {mode === "teaser" && (
          <label className="block">
            Lời gợi ý công khai cho người ấy
            <input
              maxLength={240}
              className={field}
              value={teaser}
              onChange={(e) => setTeaser(e.target.value)}
            />
          </label>
        )}
        <aside className="break-words rounded-lg bg-white p-3 text-sm">
          <h3 className="font-semibold">Người ấy thấy gì trước giờ hẹn?</h3>
          <p>
            {mode === "secret"
              ? "Không có thông tin nào."
              : teaser || "Nhập lời gợi ý để xem trước."}
          </p>
        </aside>
        <DeliveryFields timing={timing} label="Thời điểm tiết lộ" />
        {stale && (
          <p role="alert">
            Kế hoạch đã thay đổi. Mở lại phiên bản hiện tại để sửa.
          </p>
        )}
        <div className="flex flex-wrap gap-2">
          <button
            type="button"
            className={button}
            disabled={!canSave}
            onClick={() => void save("draft")}
          >
            Lưu nháp
          </button>
          <button
            type="button"
            className={button}
            disabled={!canSave}
            onClick={() => void save("preparing")}
          >
            Lưu kế hoạch
          </button>
          <button
            type="button"
            className="min-h-11 rounded-lg bg-rose-800 px-4 py-2 text-white disabled:opacity-50"
            disabled={!canSchedule}
            onClick={() => void save("scheduled")}
          >
            Hẹn tiết lộ
          </button>
          {editing && (
            <button type="button" className={button} onClick={() => edit()}>
              Tạo mới
            </button>
          )}
        </div>
      </fieldset>
      <div className="min-w-0 space-y-3">
        <div className="flex flex-wrap items-center justify-between gap-2">
          <h2 className="font-semibold">
            {archive ? "Bất ngờ đã lưu trữ" : "Những bất ngờ"}
          </h2>
          <button
            type="button"
            className={button}
            onClick={() => setArchive(!archive)}
          >
            {archive ? "Về danh sách" : "Xem lưu trữ"}
          </button>
        </div>
        {!visible.length && (
          <p className="rounded-xl border border-dashed p-6 text-neutral-600">
            Chưa có bất ngờ nào ở đây.
          </p>
        )}
        {visible.map((item) => {
          const owner = !!item.owner;
          const state = String(item.state);
          const writable =
            owner && ["draft", "preparing", "scheduled"].includes(state);
          const when = item.reveal_at || item.revealed_at;
          return (
            <article
              className="space-y-3 break-words rounded-2xl border bg-white p-4"
              key={String(item.id)}
            >
              <p className="text-sm text-rose-900">
                {owner ? "Của tôi · " : ""}
                {labels[state]}
                {!owner && state === "revealed"
                  ? item.opened
                    ? " · Đã mở"
                    : " · Chưa mở"
                  : ""}
              </p>
              <h3 className="font-semibold">
                {String(item.title ?? item.teaser_text ?? "Một lời nhắn")}
              </h3>
              {!!when && (
                <p className="text-sm">
                  {new Date(String(when)).toLocaleString("vi-VN", {
                    timeZone: String(item.timezone ?? "UTC"),
                  })}{" "}
                  · {String(item.timezone ?? "UTC")}
                </p>
              )}
              {owner && (
                <StoryLinks
                  story={item}
                  type="surprise"
                  act={act}
                  busy={busy}
                  canManage={writable}
                />
              )}
              <div className="flex flex-wrap gap-2">
                {writable && (
                  <>
                    <button
                      className={button}
                      type="button"
                      disabled={busy}
                      onClick={() => edit(item)}
                    >
                      Sửa kế hoạch
                    </button>
                    <button
                      className={button}
                      type="button"
                      disabled={busy}
                      onClick={() => {
                        if (
                          window.confirm(
                            "Hủy bất ngờ và dừng lịch tiết lộ? Các nguồn riêng vẫn được giữ.",
                          )
                        )
                          void act(
                            () =>
                              command(api, {
                                action: "cancel",
                                id: item.id,
                                version: item.version,
                              }),
                            "Đã hủy bất ngờ.",
                          );
                      }}
                    >
                      Hủy bất ngờ
                    </button>
                  </>
                )}
                {(state === "revealed" || !owner) && (
                  <Link
                    className={button}
                    prefetch={false}
                    href={"/special-moments/surprises/" + String(item.id)}
                  >
                    {state === "scheduled" ? "Xem gợi ý" : "Mở bất ngờ"}
                  </Link>
                )}
                {!archive && ["cancelled", "revealed"].includes(state) && (
                  <button
                    type="button"
                    className={button}
                    disabled={busy}
                    onClick={() =>
                      void act(
                        () => command(api, { action: "archive", id: item.id }),
                        "Đã lưu trữ cho riêng bạn.",
                      )
                    }
                  >
                    Lưu trữ
                  </button>
                )}
              </div>
            </article>
          );
        })}
      </div>
    </section>
  );
}
