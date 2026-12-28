import Image from "next/image";
import {
  CapsuleFilters,
  CapsuleInbox,
  type CapsuleView,
} from "./capsule-inbox";
import { useState } from "react";
import { DeliveryFields, useDeliveryTime } from "./delivery-fields";
import {
  call,
  list,
  useCommand,
  type Act,
  type Row,
  type Workspace,
} from "./workspace-client";

const endpoint = "/api/special-moments/capsule-builder";
const field = "block w-full min-w-0 rounded-lg border bg-white p-2";
const button = "rounded-full border px-4 py-2 text-sm disabled:opacity-50";
const primary = button + " bg-rose-800 text-white";
const panel = "min-w-0 space-y-3 rounded-2xl border bg-white p-4";
type Props = {
  workspace: Workspace;
  capsules: Row[];
  capsule: Row | null;
  busy: boolean;
  act: Act;
  openCapsule: (id: string) => Promise<void>;
  close: () => void;
};
type Save = (payload: Row, message: string) => Promise<boolean>;
const ids = (value: unknown): string[] =>
  Array.isArray(value) ? value.map(String) : [];

function Settings({
  draft,
  workspace,
  save,
}: {
  draft: Row | null;
  workspace: Workspace;
  save: Save;
}) {
  const [title, setTitle] = useState(String(draft?.title ?? ""));
  const [mode, setMode] = useState(String(draft?.reveal_mode ?? "secret"));
  const [anniversary, setAnniversary] = useState("");
  const timing = useDeliveryTime();
  const [editing, setEditing] = useState(!draft);
  if (!editing)
    return (
      <button
        className={button}
        onClick={() => {
          timing.restore(draft?.unlock_at, draft?.timezone);
          setTitle(String(draft?.title));
          setMode(String(draft?.reveal_mode));
          setEditing(true);
        }}
      >
        Sửa tiêu đề và giờ mở
      </button>
    );
  return (
    <form
      className="space-y-3"
      onSubmit={async (e) => {
        e.preventDefault();
        const ok = await save(
          {
            action: draft ? "update" : "create",
            title,
            revealMode: mode,
            ...(!draft && anniversary ? { anniversaryId: anniversary } : {}),
            ...(timing.wall
              ? {
                  unlockAt: timing.wall,
                  timezone: timing.zone,
                  offsetMinutes: timing.offsetMinutes,
                }
              : {}),
          },
          draft ? "Đã cập nhật bản nháp." : "Đã tạo bản nháp.",
        );
        if (ok) {
          if (draft) setEditing(false);
          else {
            setTitle("");
            setMode("secret");
            setAnniversary("");
            timing.restore(null, null);
          }
        }
      }}
    >
      <label className="block">
        Tiêu đề
        <input
          className={field}
          required
          maxLength={160}
          value={title}
          onChange={(e) => setTitle(e.target.value)}
        />
      </label>
      <DeliveryFields timing={timing} label="Mở lúc" />
      <p className="text-sm text-stone-600">
        Có thể để trống giờ mở khi lưu nháp. Sau khi niêm phong, giờ mở sẽ cố
        định.
      </p>
      <label className="block">
        Trước giờ mở
        <select
          className={field}
          value={mode}
          onChange={(e) => setMode(e.target.value)}
        >
          <option value="secret">Bí mật</option>
          <option value="countdown">Hiện đếm ngược và giờ mở (UTC)</option>
        </select>
      </label>
      {!draft && workspace.anniversaries.length > 0 && (
        <label className="block">
          Ngày kỷ niệm liên quan
          <select
            className={field}
            value={anniversary}
            onChange={(e) => setAnniversary(e.target.value)}
          >
            <option value="">Không liên kết</option>
            {workspace.anniversaries.map((a) => (
              <option key={a.id} value={a.id}>
                {a.name} · {a.day}
              </option>
            ))}
          </select>
        </label>
      )}
      <button
        type="submit"
        className={primary}
        disabled={!title.trim() || (!!timing.wall && !timing.valid)}
      >
        {draft ? "Lưu thay đổi" : "Tạo bản nháp"}
      </button>
      {draft && (
        <button
          type="button"
          className={button}
          onClick={() => setEditing(false)}
        >
          Bỏ thay đổi
        </button>
      )}
    </form>
  );
}

const covers = [
  { id: "paper", name: "Giấy kem", style: "bg-amber-50 text-amber-950" },
  { id: "blossom", name: "Hoa hồng", style: "bg-rose-100 text-rose-950" },
  { id: "night", name: "Đêm sao", style: "bg-indigo-950 text-indigo-50" },
];
function Cover({ draft, save }: { draft: Row; save?: Save }) {
  const current = covers.find((c) => c.id === draft.cover) ?? covers[0];
  return (
    <div className="space-y-2">
      <div className={"rounded-xl px-5 py-6 text-center " + current.style}>
        <div aria-hidden="true" className="text-2xl tracking-widest">
          {current.id === "night"
            ? "· ✧ ✦ ✧ ·"
            : current.id === "blossom"
              ? "❀ ✿ ❀"
              : "— ♡ —"}
        </div>
        <p className="mt-2 break-words font-serif text-xl">
          {String(draft.title)}
        </p>
        <p className="pt-2 text-xs">Bìa {current.name}</p>
      </div>
      {save && (
        <div
          role="group"
          aria-label="Chọn bìa"
          className="flex flex-wrap gap-2"
        >
          {covers.map((c) => (
            <button
              className={button + " " + c.style}
              key={c.id}
              aria-pressed={current.id === c.id}
              disabled={current.id === c.id}
              onClick={() =>
                void save({ action: "cover", cover: c.id }, "Đã đổi bìa.")
              }
            >
              {c.name}
            </button>
          ))}
        </div>
      )}
    </div>
  );
}

function Review({ draft, workspace }: { draft: Row; workspace: Workspace }) {
  return (
    <section
      aria-label="Nội dung đã lưu"
      className="rounded-xl border p-3 space-y-2"
    >
      <h4 className="font-semibold">
        Sẵn sàng xác nhận · v{String(draft.version)}
      </h4>
      <Cover draft={draft} />
      <p>
        Gửi cho{" "}
        {ids(draft.recipients)
          .map((id) => (id === workspace.actor ? "tôi" : "người ấy"))
          .join(" và ")}{" "}
        · {draft.reveal_mode === "secret" ? "Bí mật" : "Đếm ngược"}
      </p>
      <p>
        {new Date(String(draft.unlock_at)).toLocaleString("vi-VN", {
          timeZone: String(draft.timezone),
        })}{" "}
        · {String(draft.timezone)}
      </p>
      <p className="text-sm">
        UTC · {new Date(String(draft.unlock_at)).toISOString()}
      </p>
      <ol className="space-y-3 list-inside list-decimal">
        {list(draft.items).map((i) => (
          <li
            className="whitespace-pre-wrap break-words"
            key={String(i.position)}
          >
            {i.kind === "photo" && i.media_resource_id ? (
              <Image
                unoptimized
                src={"/api/media/preview/" + String(i.media_resource_id)}
                alt={"Ảnh trong hộp " + String(i.position)}
                width={360}
                height={240}
                className="max-h-60 w-full rounded-lg object-contain"
              />
            ) : i.kind === "video" && i.media_resource_id ? (
              <video
                aria-label="Video trong hộp"
                controls
                preload="metadata"
                className="w-full"
                src={"/api/media/video/" + String(i.media_resource_id)}
              />
            ) : (
              String(i.text ?? i.link_url ?? "Nguồn không khả dụng")
            )}
          </li>
        ))}
      </ol>
      <p className="text-sm">
        Chỉ các mục đã lưu ở phiên bản này được niêm phong. Ảnh và video giữ
        phiên bản gốc. Người nhận vẫn cần quyền xem khi mở.
      </p>
    </section>
  );
}

function Items({ draft, save, act }: { draft: Row; save: Save; act: Act }) {
  const items = list(draft.items);
  const [kind, setKind] = useState("text");
  const [body, setBody] = useState("");
  const [selected, setSelected] = useState<number>();
  const [options, setOptions] = useState<Row[]>();
  const position =
    selected ??
    Array.from({ length: 100 }, (_, i) => i).find(
      (i) => !items.some((item) => item.position === i),
    );
  const put = (data: Row) =>
    save(
      { action: "item", position, ...data },
      selected === undefined ? "Đã thêm mục." : "Đã thay mục.",
    );
  return (
    <section className="space-y-3">
      <h4 className="font-semibold">Nội dung trong hộp</h4>
      {!items.length && <p>Thêm ít nhất một mục để niêm phong.</p>}
      {items.map((i, index) => (
        <div key={String(i.position)} className="rounded-lg bg-stone-50 p-3">
          <p className="whitespace-pre-wrap break-words">
            {i.unavailable
              ? "Nguồn không khả dụng"
              : String(
                  i.text ??
                    i.link_url ??
                    (i.kind === "photo" ? "Ảnh" : "Video"),
                )}
          </p>
          {[-1, 1].map((step) => (
            <button
              key={step}
              className={button}
              aria-label={
                "Chuyển mục " + (index + 1) + (step < 0 ? " lên" : " xuống")
              }
              disabled={!items[index + step] || selected !== undefined}
              onClick={() =>
                void save(
                  {
                    action: "swap",
                    from: i.position,
                    to: items[index + step].position,
                  },
                  "Đã đổi thứ tự.",
                )
              }
            >
              {step < 0 ? "↑ Lên" : "↓ Xuống"}
            </button>
          ))}
          <button
            className={button}
            onClick={() => {
              setSelected(Number(i.position));
              setKind(
                i.media_resource_id || i.unavailable ? "media" : String(i.kind),
              );
              setBody(String(i.text ?? i.link_url ?? ""));
              setOptions(undefined);
            }}
          >
            Thay mục
          </button>
          <button
            className={button}
            onClick={() =>
              void save(
                { action: "removeItem", position: i.position },
                "Đã bỏ mục.",
              )
            }
          >
            Bỏ mục
          </button>
        </div>
      ))}
      {selected !== undefined && (
        <p>
          Đang thay mục {selected + 1}{" "}
          <button
            className={button}
            onClick={() => {
              setSelected(undefined);
              setBody("");
            }}
          >
            Thôi thay
          </button>
        </p>
      )}
      {position !== undefined && (
        <>
          <label className="block">
            Loại nội dung
            <select
              className={field}
              value={kind}
              onChange={(e) => {
                setKind(e.target.value);
                setBody("");
                setOptions(undefined);
              }}
            >
              <option value="text">Lời nhắn</option>
              <option value="link">Liên kết</option>
              <option value="media">Ảnh hoặc video</option>
            </select>
          </label>
          {kind === "media" ? (
            <>
              <label className="block">
                Tên ảnh hoặc video
                <input
                  className={field}
                  maxLength={160}
                  value={body}
                  onChange={(e) => {
                    setBody(e.target.value);
                    setOptions(undefined);
                  }}
                />
              </label>
              <button
                className={button}
                onClick={() =>
                  void act(async () => {
                    setOptions(undefined);
                    const data = await call(
                      endpoint +
                        "?" +
                        new URLSearchParams({
                          id: String(draft.id),
                          media: body,
                        }),
                    );
                    setOptions(list(data.sources));
                  }, "")
                }
              >
                Tìm trong thư viện
              </button>
              {options?.length === 0 && (
                <p>Chưa có tệp phù hợp đã tải lên hoàn tất.</p>
              )}
              {options?.map((row) => (
                <button
                  key={String(row.id)}
                  className={button}
                  onClick={() =>
                    void put({ kind: row.kind, mediaResourceId: row.id })
                  }
                >
                  {row.kind === "photo" ? "Ảnh" : "Video"} · {String(row.label)}
                </button>
              ))}
            </>
          ) : (
            <form
              className="space-y-3"
              onSubmit={(e) => {
                e.preventDefault();
                void put({
                  kind,
                  ...(kind === "text"
                    ? { text: body }
                    : { linkUrl: body.trim() }),
                });
              }}
            >
              {kind === "text" ? (
                <label className="block">
                  Nội dung mục hộp thời gian
                  <textarea
                    className={field}
                    maxLength={20000}
                    value={body}
                    onChange={(e) => setBody(e.target.value)}
                  />
                </label>
              ) : (
                <label className="block">
                  Liên kết http hoặc https
                  <input
                    className={field}
                    type="url"
                    required
                    maxLength={508}
                    value={body}
                    onChange={(e) => setBody(e.target.value)}
                  />
                </label>
              )}
              <button type="submit" className={button} disabled={!body.trim()}>
                {selected === undefined ? "Thêm mục" : "Lưu mục"}
              </button>
            </form>
          )}
        </>
      )}
    </section>
  );
}

function Participants({
  draft,
  workspace,
  save,
  act,
  refresh,
}: {
  draft: Row;
  workspace: Workspace;
  save: Save;
  act: Act;
  refresh: () => void;
}) {
  const { actor, partner } = workspace;
  const recipients = ids(draft.recipients);
  const collaborators = ids(draft.collaborators);
  const confirmed = ids(draft.confirmed_by);
  const owner = draft.owner_id === actor;
  const [chosen, setChosen] = useState(recipients);
  const [accepted, setAccepted] = useState(false);
  const [review, setReview] = useState<Row>();
  const reviewed =
    review?.version === draft.version && review?.state === "ready";
  const items = list(draft.items);
  const ready =
    !!draft.unlock_at &&
    !!draft.timezone &&
    recipients.length > 0 &&
    items.length > 0 &&
    !items.some((i) => i.unavailable);
  const allSigned = [String(draft.owner_id), ...collaborators].every((id) =>
    confirmed.includes(id),
  );
  const changed =
    chosen.length !== recipients.length ||
    chosen.some((id) => !recipients.includes(id));
  return (
    <section className="space-y-3 border-t pt-4">
      <h4 className="font-semibold">Người nhận</h4>
      {[actor, partner].map(
        (id) =>
          id && (
            <label
              className="mr-4 inline-flex items-center gap-2 py-2"
              key={id}
            >
              <input
                type="checkbox"
                checked={chosen.includes(id)}
                onChange={(e) =>
                  setChosen(
                    e.target.checked
                      ? [...chosen, id]
                      : chosen.filter((x) => x !== id),
                  )
                }
              />
              {id === actor ? "Tôi" : "Người ấy"}
            </label>
          ),
      )}
      <button
        className={button}
        disabled={!changed}
        onClick={() =>
          void save(
            { action: "recipients", recipientIds: chosen },
            "Đã đặt người nhận.",
          )
        }
      >
        Đặt người nhận
      </button>
      {owner && partner && !collaborators.length && (
        <div>
          <p className="text-sm">
            Người cùng soạn có thể xem và sửa bản nháp. Cả hai sẽ phải xác nhận
            cùng phiên bản.
          </p>
          <button
            className={button}
            onClick={() =>
              void save(
                { action: "collaborator", collaboratorId: partner },
                "Đã mời người ấy cùng soạn.",
              )
            }
          >
            Mời người ấy cùng soạn
          </button>
        </div>
      )}
      <p>
        Phiên bản {String(draft.version)} ·{" "}
        {confirmed.includes(actor) ? "Bạn đã xác nhận" : "Bạn chưa xác nhận"}
        {!!collaborators.length &&
          (partner && confirmed.includes(partner)
            ? " · Người ấy đã xác nhận"
            : " · Chờ người ấy xác nhận")}
      </p>
      <button className={button} onClick={refresh}>
        Tải lại phiên bản
      </button>
      {!ready && (
        <p>Kiểm tra giờ mở, người nhận và nội dung trước khi xác nhận.</p>
      )}
      <button
        className={button}
        disabled={!ready || changed}
        onClick={() =>
          void act(async () => {
            setReview(undefined);
            setAccepted(false);
            const query = new URLSearchParams({
              id: String(draft.id),
              review: String(draft.version),
            });
            const data = await call(endpoint + "?" + query);
            setReview(data.capsule as Row);
          }, "Đã kiểm tra bản nháp.")
        }
      >
        Xem lại trước khi ký
      </button>
      {review && reviewed && !changed && (
        <Review draft={review} workspace={workspace} />
      )}
      <button
        className={button}
        disabled={changed || !reviewed || !ready || confirmed.includes(actor)}
        onClick={() =>
          void save(
            { action: "confirm", revision: Number(draft.version) },
            "Đã xác nhận phiên bản hiện tại.",
          )
        }
      >
        Xác nhận phiên bản
      </button>
      {owner && (
        <>
          <label className="flex items-start gap-2">
            <input
              className="mt-1"
              type="checkbox"
              checked={accepted}
              onChange={(e) => setAccepted(e.target.checked)}
            />
            Tôi hiểu rằng nội dung, người nhận và thời điểm mở sẽ được khóa.
          </label>
          <button
            className={primary}
            disabled={changed || !reviewed || !ready || !allSigned || !accepted}
            onClick={() =>
              void save(
                {
                  action: "seal",
                  revision: Number(draft.version),
                  confirmed: true,
                },
                "Đã niêm phong hộp thời gian.",
              )
            }
          >
            Niêm phong
          </button>
        </>
      )}
    </section>
  );
}

export function CapsulesPanel({
  capsules,
  capsule,
  workspace,
  act,
  busy,
  openCapsule,
  close,
}: Props) {
  const [view, setView] = useState<CapsuleView>("own");
  const command = useCommand();
  const manage = (id: string) => void act(() => openCapsule(id), "");
  const save: Save = (data, message) =>
    act(async () => {
      const result = await command(
        endpoint,
        data.action === "create"
          ? data
          : {
              ...data,
              id: capsule?.id,
              expectedVersion: Number(capsule?.version),
            },
      );
      const id = capsule?.id ?? (result.capsule as Row).id;
      await openCapsule(String(id));
    }, message);
  return (
    <>
      <CapsuleFilters
        view={view}
        select={(value) => {
          if (view === "cancel" && value === "own") {
            void act(async () => {
              if (capsule?.state === "sealed") close();
            }, "");
          }
          setView(value);
        }}
      />
      {view !== "own" && <CapsuleInbox key={view} view={view} />}
      <div hidden={view !== "own"}>
        <fieldset
          disabled={busy}
          className="grid min-w-0 items-start gap-4 md:grid-cols-[minmax(0,2fr)_minmax(0,3fr)]"
        >
          <section className={panel}>
            <h2 className="font-semibold">Hộp của bạn</h2>
            <button className={button} onClick={close}>
              Soạn hộp mới
            </button>
            {!capsules.length && <p>Bạn chưa có hộp thời gian.</p>}
            {capsules.map((c) => (
              <article key={String(c.id)} className="space-y-2 border-t py-3">
                <h3 className="break-words font-medium">{String(c.title)}</h3>
                <p className="text-sm">
                  {c.state === "draft"
                    ? "Bản nháp"
                    : c.state === "sealed"
                      ? "Đã niêm phong"
                      : c.state === "cancelled"
                        ? "Đã hủy"
                        : c.state === "revoked"
                          ? "Đã thu hồi"
                          : String(c.state)}{" "}
                  · v{String(c.version)}
                </p>
                <button className={button} onClick={() => manage(String(c.id))}>
                  Quản lý
                </button>
              </article>
            ))}
            <a className="block underline" href="/calendar/month">
              Xem các hộp đến hạn trong lịch
            </a>
          </section>
          <section
            className={panel}
            key={
              capsule
                ? String(capsule.id) + ":" + String(capsule.version)
                : "new"
            }
          >
            {!capsule ? (
              <>
                <h2 className="font-semibold">Soạn hộp thời gian</h2>
                {workspace.partner ? (
                  <Settings draft={null} workspace={workspace} save={save} />
                ) : (
                  <p>Ghép đôi để bắt đầu soạn.</p>
                )}
              </>
            ) : (
              <>
                <h2 className="break-words font-semibold">
                  {String(capsule.title)} (
                  {capsule.cancelled_at
                    ? "Đã hủy"
                    : capsule.revoked_at
                      ? "Đã thu hồi"
                      : String(capsule.state)}
                  , v{String(capsule.version)})
                </h2>
                <p>
                  {capsule.reveal_mode === "countdown"
                    ? "Hiện đếm ngược"
                    : "Bí mật"}{" "}
                  ·{" "}
                  {capsule.unlock_at && capsule.timezone
                    ? new Date(String(capsule.unlock_at)).toLocaleString(
                        "vi-VN",
                        {
                          timeZone: String(capsule.timezone),
                        },
                      ) +
                      " " +
                      String(capsule.timezone)
                    : "Chưa chọn giờ mở"}
                </p>
                {capsule.state === "draft" || capsule.state === "ready" ? (
                  <>
                    <Cover draft={capsule} save={save} />
                    <Settings
                      draft={capsule}
                      workspace={workspace}
                      save={save}
                    />
                    <Items draft={capsule} save={save} act={act} />
                    <Participants
                      draft={capsule}
                      workspace={workspace}
                      save={save}
                      act={act}
                      refresh={() => manage(String(capsule.id))}
                    />
                  </>
                ) : (
                  <>
                    <p>
                      {capsule.cancelled_at || capsule.revoked_at
                        ? "Hộp này sẽ không mở khi đến hạn."
                        : "Chỉ người nhận còn quyền mới có thể mở khi đến hạn."}
                    </p>
                    {Boolean(capsule.cancelled_at) &&
                      ids(capsule.collaborators).length === 0 && (
                        <button
                          type="button"
                          className={button}
                          onClick={() =>
                            void act(async () => {
                              await command("/api/special-moments/trash", {
                                action: "trash",
                                resourceId: capsule.id,
                              });
                              close();
                            }, "Đã chuyển hộp đã hủy vào thùng rác.")
                          }
                        >
                          Chuyển hộp đã hủy vào thùng rác
                        </button>
                      )}
                  </>
                )}
              </>
            )}
          </section>
        </fieldset>
      </div>
    </>
  );
}
