"use client";
import Link from "next/link";
import { useRouter, useSearchParams } from "next/navigation";
import { useEffect, useRef, useState } from "react";
import { PlaceError, request, type Write } from "../client";
import type { Place } from "../directory";
import { Permissions } from "../permissions";
import styles from "../places.module.css";
import InteractionPanel from "@/modules/couple-interaction/features/panel/interaction-panel";
import {
  cancelChoices,
  formatPlanEventTime,
  formatProposal,
  isUnavailableCalendar,
  isUnavailablePlace,
  lifecycleNotice,
  planStatusLabel,
  planTimeZones,
  type CancelChoice,
  type CollectionOption,
  type PlanCalendarEvent,
  type PlanDetail,
  type PlanSummary,
} from "./model";

const path = "/places/plans";

export function Plans() {
  const params = useSearchParams();
  return (
    <Organizer
      key={params.toString()}
      id={params.get("id")}
      placeId={params.get("place")}
      collectionId={params.get("collection")}
    />
  );
}

function Organizer({
  id,
  placeId,
  collectionId,
}: {
  id: string | null;
  placeId: string | null;
  collectionId: string | null;
}) {
  const router = useRouter();
  const [plans, setPlans] = useState<PlanSummary[]>();
  const [plan, setPlan] = useState<PlanDetail>();
  const [place, setPlace] = useState<Place>();
  const [collections, setCollections] = useState<CollectionOption[]>([]);
  const [error, setError] = useState("");
  const [notice, setNotice] = useState("");
  const [saving, setSaving] = useState(false);
  const [refresh, reload] = useState(0);
  const pending = useRef<{ key: string; commandId: string } | null>(null);
  const locked = useRef(false);

  useEffect(() => {
    let active = true;
    async function load() {
      try {
        const lists = request<{ lists: CollectionOption[] }>({
          view: "collections",
        });
        if (id) {
          const [data, listsData] = await Promise.all([
            request<PlanDetail>({ view: "plans", plan: id }),
            lists,
          ]);
          if (!active) return;
          setPlan(data);
          setPlans(undefined);
          setPlace(undefined);
          setCollections(listsData.lists);
          setError("");
        } else if (placeId) {
          const [selected, listsData, data] = await Promise.all([
            request<Place>({ id: placeId }),
            lists,
            request<{ plans: PlanSummary[] }>({
              view: "plans",
              place: placeId,
            }),
          ]);
          if (!active) return;
          setPlace(selected);
          setPlan(undefined);
          setCollections(listsData.lists);
          setPlans(data.plans);
          setError("");
        } else {
          const [data, listsData] = await Promise.all([
            request<{ plans: PlanSummary[] }>({ view: "plans" }),
            lists,
          ]);
          if (!active) return;
          setPlans(data.plans);
          setPlan(undefined);
          setPlace(undefined);
          setCollections(listsData.lists);
          setError("");
        }
      } catch (e) {
        if (active) {
          setError((e as Error).message);
          setPlan(undefined);
          setPlans(undefined);
          setPlace(undefined);
        }
      }
    }
    void load();
    return () => {
      active = false;
    };
  }, [id, placeId, refresh]);

  async function freshPlan(target: string) {
    const data = await request<PlanDetail>({ view: "plans", plan: target });
    setPlan(data);
    return data;
  }

  async function send(
    fields: Record<string, unknown>,
    mode:
      | "create"
      | "update"
      | "schedule"
      | "event"
      | "permission"
      | "lifecycle",
  ) {
    if (locked.current) throw new PlaceError(409);
    const data =
      mode === "create"
        ? fields
        : { ...fields, id: plan?.id, version: plan?.version };
    const key = JSON.stringify(data);
    if (pending.current?.key !== key)
      pending.current = { key, commandId: crypto.randomUUID() };
    locked.current = true;
    setSaving(true);
    setError("");
    setNotice("");
    try {
      const result = await request<{ id: string }>(
        {},
        { ...data, commandId: pending.current.commandId },
      );
      pending.current = null;
      if (mode === "create") {
        router.push(path + "?id=" + encodeURIComponent(result.id));
        return result.id;
      }
      const fresh = await freshPlan(result.id);
      if (mode === "schedule") {
        const calendar = fresh.calendar;
        if (isUnavailableCalendar(calendar)) {
          setNotice(
            "Đã lưu kế hoạch nhưng Lịch M05 liên kết không khả dụng với tài khoản này.",
          );
        } else if (calendar && calendar.linkState === "conflict") {
          setNotice(
            "Chưa thể xem là đã dời lịch thành công: xung đột thời gian đang chờ xử lý với Lịch M05.",
          );
        } else if (calendar && calendar.linkState === "pending_sync") {
          setNotice(
            "Lịch M05 đang chờ đồng bộ. Hãy xác nhận hoặc dời lịch lại.",
          );
        } else if (calendar) {
          setNotice("Đã đồng bộ thời gian với Lịch M05.");
        } else {
          setNotice("Đã lưu kế hoạch.");
        }
      } else if (mode === "event") {
        setNotice("Đã đồng bộ lại kế hoạch với Lịch M05.");
      } else if (mode === "permission") {
        setNotice("Đã cập nhật quyền truy cập.");
      } else if (mode === "lifecycle") {
        setNotice(lifecycleNotice(fresh) || "Đã cập nhật trạng thái kế hoạch.");
      } else {
        setNotice("Đã lưu thông tin kế hoạch.");
      }
      return result.id;
    } catch (e) {
      setNotice("");
      setError((e as Error).message);
      throw e;
    } finally {
      locked.current = false;
      setSaving(false);
    }
  }

  const savePermissions: Write = async (fields) => {
    if (!plan) return "";
    return send(
      {
        ...fields,
        op: "plan." + String(fields.op),
        confirmed: true,
      },
      "permission",
    );
  };

  const resolveCalendar = (
    action: "apply" | "keep" | "confirm",
    calendar: PlanCalendarEvent,
  ) => {
    if (!plan || !calendar.review) return;
    void send(
      {
        op: "plan.event",
        event: calendar.id,
        link: calendar.link,
        action,
        eventVersion: calendar.version,
        linkVersion: calendar.linkVersion,
        sourceVersion: calendar.review.sourceVersion,
      },
      "event",
    ).catch(() => {});
  };

  return (
    <main className={styles.shell}>
      <header>
        <Link href="/places">Địa điểm và hẹn hò</Link>
        <h1>Kế hoạch hẹn</h1>
        <nav>
          {id && <Link href={path}>Tất cả kế hoạch</Link>}
          {placeId && <Link href={"/places?id=" + placeId}>Về địa điểm</Link>}
          <Link href="/places">Tất cả địa điểm</Link>
        </nav>
      </header>
      {error && (
        <p role="alert">
          {error} <button onClick={() => reload((r) => r + 1)}>Tải lại</button>
        </p>
      )}
      {notice && <p role="status">{notice}</p>}
      {saving && <p role="status">Đang lưu…</p>}
      {!error && !plans && !plan && !place && <p role="status">Đang tải…</p>}

      {plan && (
        <PlanView
          plan={plan}
          collections={collections}
          saving={saving}
          send={send}
          savePermissions={savePermissions}
          resolveCalendar={resolveCalendar}
        />
      )}

      {place && !plan && (
        <>
          <article>
            <small>Địa điểm chính · Tham chiếu Place, không sao chép</small>
            <h2>
              <Link href={"/places?id=" + place.id}>{place.name}</Link>
            </h2>
            <CreatePlanForm
              place={place}
              collections={collections}
              initialCollection={collectionId}
              saving={saving}
              submit={(fields) => send(fields, "create")}
            />
          </article>
          {plans && plans.length > 0 && (
            <section>
              <h2>Kế hoạch của địa điểm này</h2>
              {plans.map((item) => (
                <PlanCard key={item.id} plan={item} />
              ))}
            </section>
          )}
        </>
      )}

      {plans && !place && (
        <>
          <p>
            Mở một địa điểm và chọn <strong>Lập kế hoạch hẹn</strong> để bắt
            đầu. Kế hoạch mới luôn là Riêng tư cho đến khi bạn xác nhận chia sẻ.
          </p>
          <Link href="/places">Chọn địa điểm</Link>
          {!plans.length && <p>Chưa có kế hoạch hẹn nào.</p>}
          {plans.map((item) => (
            <PlanCard key={item.id} plan={item} />
          ))}
        </>
      )}
    </main>
  );
}

function PlanCard({ plan }: { plan: PlanSummary }) {
  const calendar = plan.calendar;
  const available =
    calendar && !isUnavailableCalendar(calendar) ? calendar : undefined;
  return (
    <article>
      <small>
        {planStatusLabel(plan.status)} ·{" "}
        {plan.role === "owner" && !plan.grant ? "Riêng tư" : "Đã chia sẻ"}
      </small>
      <h2>
        <Link href={path + "?id=" + plan.id}>{plan.name}</Link>
      </h2>
      <p>
        Địa điểm chính:{" "}
        {isUnavailablePlace(plan.place) ? (
          "Không khả dụng hoặc riêng tư"
        ) : (
          <Link href={"/places?id=" + plan.place.id}>{plan.place.name}</Link>
        )}
      </p>
      {available && (
        <p>
          Lịch M05: {formatPlanEventTime(available)} ·{" "}
          {available.linkState === "linked"
            ? "Đã đồng bộ"
            : available.linkState === "pending_sync"
              ? "Đang chờ đồng bộ"
              : "Xung đột"}
        </p>
      )}
      {isUnavailableCalendar(plan.calendar) && (
        <p>Liên kết Lịch M05 không khả dụng hoặc Event riêng tư.</p>
      )}
      <Link href={path + "?id=" + plan.id}>Mở {plan.name}</Link>
    </article>
  );
}

function CreatePlanForm({
  place,
  collections,
  initialCollection,
  saving,
  submit,
}: {
  place: Place;
  collections: CollectionOption[];
  initialCollection: string | null;
  saving: boolean;
  submit: (fields: Record<string, unknown>) => Promise<string>;
}) {
  const initialCollectionAvailable =
    initialCollection &&
    collections.some((c) => c.id === initialCollection && !c.archived)
      ? initialCollection
      : "";
  const [visibility, setVisibility] = useState<"private" | "shared">("private");
  const [problem, setProblem] = useState("");
  return (
    <form
      onSubmit={(e) => {
        e.preventDefault();
        const form = new FormData(e.currentTarget);
        const shared = visibility === "shared";
        if (shared && form.get("shareConsent") !== "on") {
          setProblem(
            "Cần xác nhận rõ việc chia sẻ kế hoạch với người đồng hành trước khi lưu.",
          );
          return;
        }
        setProblem("");
        const budget = String(form.get("budget") ?? "").trim();
        const collection = String(form.get("collection") ?? "");
        const fields: Record<string, unknown> = {
          op: "plan",
          place: place.id,
          name: String(form.get("name") ?? "").trim(),
          notes: String(form.get("notes") ?? ""),
          budget: budget ? Number(budget) : null,
          collection: collection || null,
          proposePartner: form.get("proposePartner") === "on",
          visibility: shared ? "shared" : "private",
        };
        if (shared) {
          fields.confirmed = true;
          fields.role = String(form.get("role") ?? "editor");
        }
        void submit(fields).catch(() => {});
      }}
    >
      <h3>Kế hoạch mới</h3>
      <label>
        Tên kế hoạch
        <input name="name" defaultValue={place.name} required maxLength={160} />
      </label>
      <p>
        Địa điểm chính:{" "}
        <Link href={"/places?id=" + place.id}>{place.name}</Link>
      </p>
      <label>
        Ghi chú
        <textarea name="notes" maxLength={4000} />
      </label>
      <div className={styles.grid}>
        <label>
          Ngân sách dự kiến
          <input name="budget" type="number" min="0" step="1" />
        </label>
        <label>
          Danh sách liên quan
          <select name="collection" defaultValue={initialCollectionAvailable}>
            <option value="">Không liên kết</option>
            {collections
              .filter((c) => !c.archived)
              .map((c) => (
                <option key={c.id} value={c.id}>
                  {c.wishlist ? "Wishlist · " : "Bộ sưu tập · "}
                  {c.name}
                </option>
              ))}
          </select>
        </label>
      </div>
      <label>
        <input type="checkbox" name="proposePartner" />
        Đề xuất người đồng hành tham gia (chưa xác nhận)
      </label>
      <fieldset>
        <legend>Quyền riêng tư</legend>
        <label>
          Hiển thị
          <select
            name="visibility"
            value={visibility}
            onChange={(e) =>
              setVisibility(e.target.value === "shared" ? "shared" : "private")
            }
          >
            <option value="private">Riêng tư (mặc định)</option>
            <option value="shared">Chia sẻ với người đồng hành</option>
          </select>
        </label>
        {visibility === "shared" && (
          <>
            <label>
              Quyền cho người đồng hành
              <select name="role" defaultValue="editor">
                <option value="editor">Chỉnh sửa</option>
                <option value="viewer">Chỉ xem</option>
              </select>
            </label>
            <label>
              <input type="checkbox" name="shareConsent" />
              Tôi đồng ý chia sẻ kế hoạch này với người đồng hành
            </label>
          </>
        )}
      </fieldset>
      {problem && <p role="alert">{problem}</p>}
      <footer>
        <button type="submit" disabled={saving}>
          Lưu ý tưởng
        </button>
        <Link href={"/places?id=" + place.id}>Quay lại địa điểm</Link>
      </footer>
    </form>
  );
}

function PlanView({
  plan,
  collections,
  saving,
  send,
  savePermissions,
  resolveCalendar,
}: {
  plan: PlanDetail;
  collections: CollectionOption[];
  saving: boolean;
  send: (
    fields: Record<string, unknown>,
    mode: "update" | "schedule" | "event" | "permission" | "lifecycle",
  ) => Promise<string>;
  savePermissions: Write;
  resolveCalendar: (
    action: "apply" | "keep" | "confirm",
    calendar: PlanCalendarEvent,
  ) => void;
}) {
  const calendar = plan.calendar;
  const availableCalendar =
    calendar && !isUnavailableCalendar(calendar) ? calendar : undefined;
  const editable =
    !plan.frozen &&
    plan.role !== "viewer" &&
    plan.status !== "completed" &&
    plan.status !== "cancelled";
  const placeUnavailable = isUnavailablePlace(plan.place);
  const canEdit = editable && !placeUnavailable;
  const creator = plan.participants.find((p) => p.role === "creator");
  const partner = plan.participants.find((p) => p.role === "partner");
  const defaultZone = availableCalendar?.timeZone ?? planTimeZones[0];
  const defaultDate =
    availableCalendar?.startLocal?.slice(0, 10) ??
    availableCalendar?.startDate ??
    "";
  const defaultTime = availableCalendar?.startLocal?.slice(11, 16) ?? "19:00";
  const scheduleKey = [
    plan.version,
    availableCalendar?.id ?? "none",
    availableCalendar?.startLocal ?? "none",
    availableCalendar?.linkState ?? "none",
    availableCalendar?.linkVersion ?? 0,
  ].join(":");

  return (
    <>
      <article>
        <small>
          {planStatusLabel(plan.status)} ·{" "}
          {plan.role === "owner" && !plan.grant
            ? "Riêng tư"
            : plan.role === "owner"
              ? "Đã chia sẻ"
              : plan.role === "editor"
                ? "Người đồng hành · Có thể chỉnh sửa"
                : "Người đồng hành · Chỉ xem"}
        </small>
        <h2>{plan.name}</h2>
        <p>
          Địa điểm chính:{" "}
          {isUnavailablePlace(plan.place) ? (
            "Không khả dụng hoặc riêng tư"
          ) : (
            <Link href={"/places?id=" + plan.place.id}>{plan.place.name}</Link>
          )}
        </p>
        {plan.notes && <p>{plan.notes}</p>}
        <p>
          Ngân sách dự kiến:{" "}
          {plan.budget === null
            ? "Chưa nhập"
            : new Intl.NumberFormat("vi-VN").format(plan.budget) + " ₫"}
        </p>
        {plan.collection && (
          <p>
            Danh sách liên quan:{" "}
            <Link href={"/places/collections?id=" + plan.collection.id}>
              {plan.collection.wishlist ? "Wishlist · " : "Bộ sưu tập · "}
              {plan.collection.name}
            </Link>
          </p>
        )}
        <p>
          Người tạo: {creator?.name ?? "Bạn"}{" "}
          {creator?.state === "confirmed" ? "(đã xác nhận)" : ""}
        </p>
        {partner && (
          <p>
            Người đồng hành: {partner.name} ·{" "}
            {partner.state === "confirmed"
              ? "đã xác nhận tham gia"
              : "đề xuất, chưa xác nhận"}
          </p>
        )}
        {plan.frozen && <p>Không gian đã tạm dừng. Kế hoạch chỉ có thể xem.</p>}
      </article>

      <article>
        <h3>Lịch M05</h3>
        {!calendar && <p>Chưa có lịch. Kế hoạch đang ở trạng thái Ý tưởng.</p>}
        {isUnavailableCalendar(calendar) && (
          <p>
            Lịch M05 liên kết không khả dụng với tài khoản này do quyền riêng tư
            của Event.
          </p>
        )}
        {availableCalendar && (
          <>
            <p>
              Thời gian theo Lịch M05:{" "}
              <strong>{formatPlanEventTime(availableCalendar)}</strong>
            </p>
            {availableCalendar.linkState === "linked" && (
              <p>Đã đồng bộ với Lịch M05.</p>
            )}
            {availableCalendar.linkState === "pending_sync" && (
              <div role="alert">
                <strong>Đang chờ đồng bộ (Pending Sync)</strong>
                <p>
                  Event đã được sửa trực tiếp trong M05. Kế hoạch chưa được xác
                  nhận theo giờ mới.
                </p>
                {editable && availableCalendar.review?.canResolve && (
                  <button
                    disabled={saving}
                    onClick={() =>
                      resolveCalendar("confirm", availableCalendar)
                    }
                  >
                    Xác nhận giờ từ Lịch
                  </button>
                )}
              </div>
            )}
            {availableCalendar.linkState === "conflict" && (
              <div role="alert">
                <strong>Xung đột thời gian (Conflict)</strong>
                <p>
                  Đề xuất dời lịch từ kế hoạch chưa được áp dụng vào Lịch M05.
                </p>
                {availableCalendar.review?.proposal && (
                  <p>
                    Giờ đề xuất:{" "}
                    {formatProposal(availableCalendar.review.proposal)}
                  </p>
                )}
                {editable && availableCalendar.review?.canResolve && (
                  <>
                    <button
                      disabled={saving}
                      onClick={() =>
                        resolveCalendar("apply", availableCalendar)
                      }
                    >
                      Áp dụng giờ đề xuất vào Lịch
                    </button>
                    <button
                      disabled={saving}
                      onClick={() => resolveCalendar("keep", availableCalendar)}
                    >
                      Giữ giờ hiện tại của Lịch
                    </button>
                  </>
                )}
              </div>
            )}
            <small>
              Event M05 {availableCalendar.id} · trạng thái{" "}
              {availableCalendar.status}
            </small>
          </>
        )}
      </article>

      {editable && (
        <LifecycleActions
          key={"lifecycle-" + plan.version}
          plan={plan}
          calendar={availableCalendar}
          unavailableLink={isUnavailableCalendar(plan.calendar)}
          saving={saving}
          send={send}
        />
      )}

      {plan.status === "completed" && (
        <article>
          <h3>Ghi nhận buổi hẹn</h3>
          <p>
            Đánh dấu hoàn thành không tự tạo Visit hoặc Review. Hãy ghi nhận
            riêng nếu buổi hẹn đã diễn ra.
          </p>
          {isUnavailablePlace(plan.place) ? (
            <p>Cần quyền truy cập địa điểm chính để thêm Visit riêng.</p>
          ) : (
            <Link
              href={
                "/places/visits?place=" + plan.place.id + "&plan=" + plan.id
              }
            >
              Thêm Visit riêng
            </Link>
          )}
        </article>
      )}

      {editable && placeUnavailable && (
        <p>
          Cần quyền truy cập địa điểm chính để chỉnh sửa kế hoạch. Nội dung địa
          điểm riêng tư không được chia sẻ qua kế hoạch.
        </p>
      )}

      {canEdit && (
        <>
          <details open>
            <summary>Thông tin kế hoạch</summary>
            <form
              key={"info-" + plan.version}
              onSubmit={(e) => {
                e.preventDefault();
                const form = new FormData(e.currentTarget);
                const budget = String(form.get("budget") ?? "").trim();
                const collection = String(form.get("collection") ?? "");
                void send(
                  {
                    op: "plan",
                    place: isUnavailablePlace(plan.place)
                      ? undefined
                      : plan.place.id,
                    name: String(form.get("name") ?? "").trim(),
                    notes: String(form.get("notes") ?? ""),
                    budget: budget ? Number(budget) : null,
                    collection: collection || null,
                    proposePartner: form.get("proposePartner") === "on",
                  },
                  "update",
                ).catch(() => {});
              }}
            >
              <label>
                Tên kế hoạch
                <input
                  name="name"
                  defaultValue={plan.name}
                  required
                  maxLength={160}
                />
              </label>
              <label>
                Ghi chú
                <textarea
                  name="notes"
                  defaultValue={plan.notes}
                  maxLength={4000}
                />
              </label>
              <div className={styles.grid}>
                <label>
                  Ngân sách dự kiến
                  <input
                    name="budget"
                    type="number"
                    min="0"
                    step="1"
                    defaultValue={plan.budget ?? ""}
                  />
                </label>
                <label>
                  Danh sách liên quan
                  <select
                    name="collection"
                    defaultValue={plan.collection?.id ?? ""}
                  >
                    <option value="">Không liên kết</option>
                    {collections
                      .filter(
                        (c) => !c.archived || c.id === plan.collection?.id,
                      )
                      .map((c) => (
                        <option key={c.id} value={c.id}>
                          {c.wishlist ? "Wishlist · " : "Bộ sưu tập · "}
                          {c.name}
                        </option>
                      ))}
                  </select>
                </label>
              </div>
              <label>
                <input type="checkbox" name="proposePartner" />
                Đề xuất người đồng hành tham gia (chưa xác nhận)
              </label>
              <button type="submit" disabled={saving}>
                Lưu thông tin kế hoạch
              </button>
            </form>
          </details>

          <form
            key={"schedule-" + scheduleKey}
            onSubmit={(e) => {
              e.preventDefault();
              const form = new FormData(e.currentTarget);
              const date = String(form.get("date") ?? "");
              const time = String(form.get("time") ?? "");
              const timeZone = String(form.get("timeZone") ?? defaultZone);
              void send(
                {
                  op: "plan.schedule",
                  timing: {
                    kind: "timed",
                    startLocal: date + "T" + time,
                    timeZone,
                  },
                },
                "schedule",
              ).catch(() => {});
            }}
          >
            <h3>{availableCalendar ? "Dời lịch" : "Đặt lịch"}</h3>
            <p>
              Giờ được lưu tại M05; thời gian hiển thị luôn lấy từ Event nguồn.
            </p>
            <div className={styles.grid}>
              <label>
                Ngày
                <input
                  name="date"
                  type="date"
                  required
                  defaultValue={defaultDate}
                />
              </label>
              <label>
                Giờ
                <input
                  name="time"
                  type="time"
                  required
                  defaultValue={defaultTime}
                />
              </label>
              <label>
                Múi giờ
                <select name="timeZone" defaultValue={defaultZone}>
                  {[
                    ...new Set([
                      ...(defaultZone ? [defaultZone] : []),
                      ...planTimeZones,
                    ]),
                  ].map((zone) => (
                    <option key={zone} value={zone}>
                      {zone}
                    </option>
                  ))}
                </select>
              </label>
            </div>
            <button type="submit" disabled={saving}>
              {availableCalendar ? "Dời lịch" : "Đặt lịch"}
            </button>
          </form>
        </>
      )}

      <Permissions item={plan} save={savePermissions} />
      <InteractionPanel
        key={`m09-plan-${plan.id}`}
        sourceModule="M03"
        targetType="date_plan"
        targetId={plan.id}
        defaultExpanded={false}
        disclaimer="Bình luận không tự tạo lượt ghé (Visit), đánh giá hay xác nhận tham dự."
      />
    </>
  );
}

function LifecycleActions({
  plan,
  calendar,
  unavailableLink,
  saving,
  send,
}: {
  plan: PlanDetail;
  calendar: PlanCalendarEvent | undefined;
  unavailableLink: boolean;
  saving: boolean;
  send: (fields: Record<string, unknown>, mode: "lifecycle") => Promise<string>;
}) {
  const [choice, setChoice] = useState<CancelChoice>(
    "cancel_source_keep_event",
  );
  const [confirmed, setConfirmed] = useState(false);
  const canCancelEvent = calendar?.canCancel === true;
  return (
    <section>
      <h3>Trạng thái kế hoạch</h3>
      <p>
        Postpone giữ nguyên địa điểm, ghi chú và người tham gia; bạn có thể dời
        lịch lại. Complete không tự tạo Visit hoặc Review.
      </p>
      {(plan.status === "idea" || plan.status === "scheduled") && (
        <button
          type="button"
          disabled={saving}
          onClick={() => {
            void send({ op: "plan.postpone" }, "lifecycle").catch(() => {});
          }}
        >
          Hoãn kế hoạch
        </button>
      )}
      {plan.status === "scheduled" && (
        <button
          type="button"
          disabled={saving}
          onClick={() => {
            if (
              confirm(
                "Xác nhận buổi hẹn đã diễn ra? Không có Visit hay Review nào được tạo tự động.",
              )
            ) {
              void send(
                { op: "plan.complete", confirmed: true },
                "lifecycle",
              ).catch(() => {});
            }
          }}
        >
          Đánh dấu hoàn thành
        </button>
      )}

      {["idea", "scheduled", "postponed"].includes(plan.status) && (
        <form
          onSubmit={(e) => {
            e.preventDefault();
            if (!confirmed) return;
            const selected =
              calendar || unavailableLink ? choice : "cancel_source_keep_event";
            void send(
              {
                op: "plan.cancel",
                confirmed: true,
                choice: unavailableLink ? "cancel_source_keep_event" : selected,
              },
              "lifecycle",
            ).catch(() => {});
          }}
        >
          <h4>Hủy kế hoạch</h4>
          {calendar && (
            <fieldset>
              <legend>Lựa chọn DEC-05</legend>
              <label>
                <input
                  type="radio"
                  name="cancelChoice"
                  value="cancel_source_keep_event"
                  checked={choice === "cancel_source_keep_event"}
                  onChange={() => setChoice("cancel_source_keep_event")}
                />
                {cancelChoices.cancel_source_keep_event}
              </label>
              <p>
                Event sẽ còn trên Calendar như lịch độc lập; liên kết bị gỡ.
                Không tự xóa Event hoặc Booking.
              </p>
              <label>
                <input
                  type="radio"
                  name="cancelChoice"
                  value="cancel_source_cancel_event"
                  checked={choice === "cancel_source_cancel_event"}
                  onChange={() => setChoice("cancel_source_cancel_event")}
                />
                {cancelChoices.cancel_source_cancel_event}
              </label>
              <p>
                Thực hiện từng bước theo quyền và báo trạng thái của cả hai; lỗi
                một bên không được báo cả hai đã thành công.
                {!canCancelEvent &&
                  " Bạn không có quyền hủy Event này; chỉ kế hoạch được hủy và liên kết được gỡ hoặc đánh dấu không khả dụng."}
              </p>
              {canCancelEvent && (
                <>
                  <label>
                    <input
                      type="radio"
                      name="cancelChoice"
                      value="keep_source_cancel_event"
                      checked={choice === "keep_source_cancel_event"}
                      onChange={() => setChoice("keep_source_cancel_event")}
                    />
                    {cancelChoices.keep_source_cancel_event}
                  </label>
                  <p>Chỉ hủy Event M05; kế hoạch và Place được giữ nguyên.</p>
                </>
              )}
            </fieldset>
          )}
          {unavailableLink && (
            <p>
              Lịch M05 liên kết không khả dụng hoặc Event riêng tư với tài khoản
              này. Chỉ có thể hủy kế hoạch và đánh dấu liên kết không khả dụng;
              Event không bị thay đổi.
            </p>
          )}
          {!calendar && !unavailableLink && (
            <p>Kế hoạch chưa có Lịch M05 liên kết.</p>
          )}
          <label>
            <input
              type="checkbox"
              checked={confirmed}
              onChange={(e) => setConfirmed(e.target.checked)}
            />
            Tôi xác nhận hủy theo lựa chọn trên
          </label>
          <button type="submit" disabled={saving || !confirmed}>
            Xác nhận hủy kế hoạch
          </button>
        </form>
      )}
    </section>
  );
}
