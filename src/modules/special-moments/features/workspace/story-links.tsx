"use client";

import Image from "next/image";
import Link from "next/link";
import { useState } from "react";
import { call, list, useCommand, type Act, type Row } from "./workspace-client";

const endpoint = "/api/special-moments/sources";
const names: Record<string, string> = {
  media: "Ảnh và video",
  diary: "Nhật ký",
  photobook: "Sách ảnh",
  place: "Địa điểm",
  visit: "Lần ghé thăm",
  trip: "Chuyến đi",
  activity: "Hoạt động",
  goal: "Mục tiêu",
  achievement: "Thành tựu",
  task: "Công việc",
  expense: "Khoản chi",
  moment: "Khoảnh khắc",
  letter: "Thư riêng",
  capsule: "Hộp thời gian",
};
const choices = {
  letter: ["media", "moment"],
  moment: [
    "media",
    "diary",
    "photobook",
    "place",
    "visit",
    "trip",
    "activity",
    "goal",
    "achievement",
    "expense",
  ],
  milestone: [
    "moment",
    "media",
    "diary",
    "photobook",
    "place",
    "visit",
    "trip",
    "activity",
    "goal",
    "achievement",
  ],
  surprise: [
    "task",
    "goal",
    "expense",
    "media",
    "letter",
    "capsule",
    "place",
    "trip",
    "activity",
  ],
};
const button =
  "min-h-11 rounded-lg border px-3 py-2 text-sm disabled:opacity-50";
function destination(item: Row) {
  const id = String(item.id);
  switch (item.kind) {
    case "diary":
      return "/diary/read?entry=" + id;
    case "photobook":
      return "/photobooks/" + id;
    case "media":
      return item.preview
        ? "/api/media/preview/" + id
        : "/api/media/video/" + id;
    case "place":
      return "/places?id=" + id;
    case "visit":
      return "/places/visits";
    case "trip":
    case "activity":
      return "/trips";
    case "task":
    case "achievement":
      return "/bucket-list";
    case "goal":
      return "/bucket-list?id=" + id;
    case "expense":
      return "/budget-savings";
    case "moment":
      return "/special-moments?moment=" + id;
    default:
      return "/special-moments";
  }
}

function Cover({ source }: { source: Row }) {
  const [failed, setFailed] = useState(false);
  return failed ? (
    <p>Không tải được ảnh bìa.</p>
  ) : (
    <Image
      unoptimized
      width={640}
      height={360}
      className="max-h-60 w-full rounded-lg bg-stone-100 object-contain"
      referrerPolicy="no-referrer"
      alt={String(source.label)}
      src={destination(source)}
      onError={() => setFailed(true)}
    />
  );
}

export function StoryLinks({
  story,
  type,
  canManage,
  act,
  busy,
}: {
  story: Row;
  type: keyof typeof choices;
  canManage: boolean;
  act?: Act;
  busy: boolean;
}) {
  const linked = list(story.sources);
  const [kind, setKind] = useState(choices[type][0]);
  const [term, setTerm] = useState("");
  const [options, setOptions] = useState<Row[]>();
  const [loading, setLoading] = useState(false);
  const [error, setError] = useState(false);
  const command = useCommand();
  const cover = linked.find((row) => row.kind === "media" && row.preview);
  if (!canManage && !linked.length) return null;
  async function find() {
    setOptions(undefined);
    setLoading(true);
    setError(false);
    try {
      const result = await call(
        endpoint +
          "?" +
          new URLSearchParams({
            storyId: String(story.id),
            kind,
            search: term.trim(),
          }),
      );
      setOptions(list(result.sources));
    } catch {
      setError(true);
    } finally {
      setLoading(false);
    }
  }
  async function change(item: Row, attach: boolean) {
    if (!canManage || !act) return;
    const ok = await act(
      () =>
        command(endpoint, {
          id: story.id,
          kind: attach ? kind : item.kind,
          ref: attach ? item.id : item.ref,
          action: attach ? "attach" : "detach",
        }),
      attach
        ? "Đã liên kết nguồn. Quyền xem nguồn không đổi."
        : "Đã gỡ liên kết. Nguồn vẫn được giữ.",
    );
    if (ok) {
      setOptions(undefined);
      setTerm("");
    }
  }
  return (
    <div className="min-w-0 space-y-2 text-sm">
      {cover && type !== "surprise" && (
        <Cover key={String(cover.id)} source={cover} />
      )}
      {linked.map((item) => (
        <div
          key={String(item.ref ?? item.id)}
          className="flex flex-wrap items-center justify-between gap-2 border-t py-1"
        >
          {item.id ? (
            <Link
              prefetch={false}
              className="py-2 text-rose-900 underline"
              href={destination(item)}
            >
              {names[String(item.kind)]} ·{" "}
              {String(item.label ?? "Không có tên")}
            </Link>
          ) : (
            <span>Nguồn không còn khả dụng</span>
          )}
          {canManage && (
            <button
              type="button"
              disabled={busy}
              className={button}
              onClick={() => void change(item, false)}
            >
              Gỡ liên kết
            </button>
          )}
        </div>
      ))}
      {canManage && (
        <details
          onToggle={(e) => {
            if (!e.currentTarget.open) {
              setOptions(undefined);
              setError(false);
            }
          }}
        >
          <summary className="cursor-pointer py-3 font-medium">
            {type === "surprise" ? "Chuẩn bị riêng" : "Liên kết nguồn"}
          </summary>
          <p className="mb-3 text-neutral-600">
            {type === "surprise"
              ? "Chỉ bạn thấy danh sách chuẩn bị, kể cả sau khi trao bất ngờ."
              : "Nguồn riêng tư vẫn được ẩn với người chưa có quyền. Ảnh đầu tiên có thể xem được sẽ làm ảnh bìa."}
          </p>
          <form
            className="grid gap-2"
            onSubmit={(e) => {
              e.preventDefault();
              void find();
            }}
          >
            <select
              className={button + " w-full bg-white"}
              aria-label="Loại nguồn"
              disabled={loading}
              value={kind}
              onChange={(e) => {
                setOptions(undefined);
                setKind(e.target.value);
                setTerm("");
              }}
            >
              {choices[type].map((k) => (
                <option key={k} value={k}>
                  {names[k]}
                </option>
              ))}
            </select>
            <input
              aria-label="Tên nguồn"
              type="search"
              className={button + " min-w-0"}
              value={term}
              disabled={loading}
              maxLength={160}
              onChange={(e) => {
                setTerm(e.target.value);
                setOptions(undefined);
              }}
              placeholder="Tìm theo tên"
            />
            <button className={button} disabled={busy || loading}>
              {loading ? "Đang tìm…" : error ? "Thử tìm lại" : "Tìm nguồn"}
            </button>
          </form>
          {error && (
            <p role="alert">
              Không thể tải danh sách. Hãy kiểm tra lại quyền hoặc kết nối.
            </p>
          )}
          {options?.length === 0 && <p>Không có nguồn phù hợp.</p>}
          {options?.map((item) => (
            <button
              key={String(item.id)}
              type="button"
              disabled={busy}
              className="block min-h-11 w-full border-b py-2 text-left underline"
              onClick={() => void change(item, true)}
            >
              Gắn {String(item.label ?? "Không có tên")}
            </button>
          ))}
          {options?.length === 40 && (
            <p>Nhập thêm ký tự để thu hẹp danh sách.</p>
          )}
        </details>
      )}
    </div>
  );
}
