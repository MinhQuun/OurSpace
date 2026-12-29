"use client";
import Link from "next/link";
import { useRouter, useSearchParams } from "next/navigation";
import { useEffect, useRef, useState } from "react";
import { request, PlaceError, type Write } from "../client";
import type { Access, Place } from "../directory";
import { Permissions } from "../permissions";
import { PlaceReferences } from "../references/references";
import { TripExpenseLinks } from "../references/trip-expense";
import { TrashAction } from "../references/trash-action";
import { Reviews } from "../reviews/reviews";
import { FoodMenu } from "../menu/menu";
import styles from "../places.module.css";
import InteractionPanel from "@/modules/couple-interaction/features/panel/interaction-panel";

type Ref =
  | { id: string; name: string; branch?: string; status?: string }
  | { unavailable: true };
export type Visit = Access & {
  date: string;
  time: string | null;
  notes: string;
  activity: string;
  place: Ref;
  plan: Ref | null;
  participants: {
    account: string;
    name: string;
    role: string;
    state: string;
    me: boolean;
  }[];
};
const path = "/places/visits";
const link = (id: string) => path + "?id=" + encodeURIComponent(id);
const states: Record<string, string> = {
  confirmed: "Đã xác nhận",
  proposed: "Được đề xuất",
  declined: "Đã từ chối",
};
export function Visits() {
  const q = useSearchParams();
  return (
    <VisitScreen
      key={q.toString()}
      id={q.get("id")}
      placeId={q.get("place")}
      planId={q.get("plan")}
    />
  );
}
function VisitScreen({
  id,
  placeId,
  planId,
}: {
  id: string | null;
  placeId: string | null;
  planId: string | null;
}) {
  const router = useRouter();
  const [visit, setVisit] = useState<Visit>();
  const [visits, setVisits] = useState<Visit[]>();
  const [count, setCount] = useState(0);
  const [size, setSize] = useState(24);
  const [offset, setOffset] = useState(0);
  const [filters, setFilters] = useState<Record<string, string>>({});
  const [place, setPlace] = useState<Place>();
  const [editing, setEditing] = useState(false);
  const [error, setError] = useState("");
  const [busy, setBusy] = useState(false);
  const [refresh, reload] = useState(0);
  const pending = useRef<{ key: string; commandId: string } | null>(null);
  const lock = useRef(false);
  useEffect(() => {
    let active = true;
    async function load() {
      try {
        if (id) {
          const v = await request<Visit>({ view: "visits", visit: id });
          if (active) {
            setVisit(v);
            setError("");
          }
        } else {
          const [v, p] = await Promise.all([
            request<{ visits: Visit[]; count: number; size: number }>({
              view: "visits",
              ...(placeId ? { place: placeId } : {}),
              ...filters,
              offset: String(offset),
            }),
            placeId ? request<Place>({ id: placeId }) : undefined,
          ]);
          if (active) {
            setVisits(v.visits);
            setCount(v.count);
            setSize(v.size);
            setPlace(p);
            setError("");
          }
        }
      } catch (e) {
        if (active) {
          setError((e as Error).message);
          setVisit(undefined);
          setVisits(undefined);
          setPlace(undefined);
        }
      }
    }
    void load();
    return () => {
      active = false;
    };
  }, [id, placeId, refresh, filters, offset]);
  async function save(fields: Record<string, unknown>) {
    if (lock.current) throw new PlaceError(409);
    const data = { id: visit?.id, version: visit?.version, ...fields };
    const key = JSON.stringify(data);
    if (pending.current?.key !== key)
      pending.current = { key, commandId: crypto.randomUUID() };
    lock.current = true;
    setBusy(true);
    setError("");
    try {
      const result = await request<{ id: string }>(
        {},
        { ...data, commandId: pending.current.commandId },
      );
      pending.current = null;
      if (fields.op === "visit.delete") router.push(path);
      else if (!id) router.push(link(result.id));
      else {
        setEditing(false);
        reload((n) => n + 1);
      }
      return result.id;
    } catch (e) {
      setError((e as Error).message);
      if (e instanceof PlaceError && [401, 403].includes(e.status)) {
        setVisit(undefined);
        setVisits(undefined);
        setPlace(undefined);
      }
      throw e;
    } finally {
      lock.current = false;
      setBusy(false);
    }
  }
  return (
    <main className={styles.shell}>
      <header>
        <Link href="/places">Địa điểm và hẹn hò</Link>
        <h1>Lần ghé</h1>
        <Link href={path}>Lịch sử lần ghé</Link>
      </header>
      {error && (
        <p role="alert">
          {error} <button onClick={() => reload((n) => n + 1)}>Tải lại</button>
        </p>
      )}
      {busy && <p role="status">Đang lưu…</p>}
      {id ? (
        visit ? (
          editing ? (
            <VisitForm
              initial={visit}
              place={undefined}
              save={save}
              busy={busy}
              cancel={() => setEditing(false)}
            />
          ) : (
            <article>
              <h2>
                {"name" in visit.place
                  ? visit.place.name
                  : "Địa điểm không khả dụng"}{" "}
                · {visit.date}
              </h2>
              <p>{visit.time || "Chưa ghi giờ"}</p>
              {"id" in visit.place && (
                <Link href={"/places?id=" + visit.place.id}>Xem địa điểm</Link>
              )}
              {visit.plan && "id" in visit.plan && (
                <Link href={"/places/plans?id=" + visit.plan.id}>
                  Xem kế hoạch
                </Link>
              )}
              <p>{visit.notes}</p>
              <p>{visit.activity}</p>
              <TripExpenseLinks
                key={visit.id + "-expenses"}
                target={visit.id}
                kind="visit"
                date={visit.date}
                canEdit={!visit.frozen && visit.role !== "viewer"}
              />
              <PlaceReferences
                key={visit.id + "-references"}
                target={visit.id}
                kind="visit"
                date={visit.date}
                canEdit={!visit.frozen && visit.role !== "viewer"}
              />
              <Reviews
                visit={visit.id}
                categories={
                  "categories" in visit.place
                    ? (visit.place
                        .categories as import("../directory").Category[])
                    : []
                }
              />
              {"id" in visit.place && (
                <FoodMenu
                  place={visit.place.id}
                  visit={visit.id}
                  categories={
                    ("categories" in visit.place
                      ? visit.place.categories
                      : []) as import("../directory").Category[]
                  }
                  canEdit={!visit.frozen && visit.role !== "viewer"}
                  canReview={visit.participants.some(
                    (p) => p.me && p.state === "confirmed",
                  )}
                />
              )}
              <h3>Người tham gia</h3>
              {visit.participants.map((p) => (
                <Participant
                  key={p.account}
                  participant={p}
                  busy={busy}
                  save={save}
                />
              ))}
              <Permissions
                item={visit}
                save={(f) => save({ ...f, op: "visit." + f.op })}
              />
              {!visit.frozen && visit.role !== "viewer" && (
                <button onClick={() => setEditing(true)}>Sửa lần ghé</button>
              )}
              {!visit.frozen && visit.role === "owner" && (
                <TrashAction
                  target={visit.id}
                  kind="visit"
                  onConfirm={() =>
                    save({ op: "visit.delete", confirmed: true })
                  }
                />
              )}
              <InteractionPanel
                key={`m09-visit-${visit.id}`}
                sourceModule="M03"
                targetType="visit"
                targetId={visit.id}
                defaultExpanded={false}
                disclaimer="Bình luận tại đây không tạo đánh giá (Review), chấm sao hay xác nhận tham gia."
              />
            </article>
          )
        ) : (
          !error && <p role="status">Đang tải…</p>
        )
      ) : (
        <>
          {placeId && place && (
            <VisitForm place={place} planId={planId} save={save} busy={busy} />
          )}
          {!placeId && <p>Chọn một địa điểm để ghi lần ghé.</p>}
          {!placeId && <Link href="/places">Chọn địa điểm</Link>}
          {visits ? (
            <section>
              <h2>Lịch sử</h2>
              <form
                onSubmit={(e) => {
                  e.preventDefault();
                  const f = new FormData(e.currentTarget);
                  setOffset(0);
                  setFilters(
                    Object.fromEntries(
                      Array.from(f.entries()).map(([k, v]) => [k, String(v)]),
                    ),
                  );
                }}
              >
                <label>
                  Từ ngày
                  <input type="date" name="from" />
                </label>
                <label>
                  Đến ngày
                  <input type="date" name="to" />
                </label>
                <label>
                  Người tham gia
                  <select name="participant" defaultValue="">
                    <option value="">Tất cả</option>
                    <option value="me">Tôi</option>
                  </select>
                </label>
                <button>Lọc lịch sử</button>
              </form>
              {!visits.length && <p>Chưa có lần ghé được phép xem.</p>}
              {visits.map((v) => (
                <article key={v.id}>
                  <Link href={link(v.id)}>
                    {"name" in v.place
                      ? v.place.name
                      : "Địa điểm không khả dụng"}{" "}
                    · {v.date} {v.time}
                  </Link>
                </article>
              ))}
              {offset > 0 && (
                <button onClick={() => setOffset(Math.max(0, offset - size))}>
                  Trang trước
                </button>
              )}
              {offset + size < count && (
                <button onClick={() => setOffset(offset + size)}>
                  Trang sau
                </button>
              )}
            </section>
          ) : (
            !error && <p role="status">Đang tải…</p>
          )}
        </>
      )}
    </main>
  );
}
function Participant({
  participant: p,
  busy,
  save,
}: {
  participant: Visit["participants"][number];
  busy: boolean;
  save: Write;
}) {
  function respond(state: string) {
    void save({ op: "visit.respond", state }).catch(() => {});
  }
  return (
    <div>
      <p>
        {p.name} · {states[p.state]}
      </p>
      {p.me && p.state === "proposed" && (
        <>
          <button disabled={busy} onClick={() => respond("confirmed")}>
            Xác nhận tham gia
          </button>
          <button disabled={busy} onClick={() => respond("declined")}>
            Từ chối tham gia
          </button>
        </>
      )}
    </div>
  );
}
function VisitForm({
  initial,
  place,
  planId,
  save,
  busy,
  cancel,
}: {
  initial?: Visit;
  place?: Place;
  planId?: string | null;
  save: Write;
  busy: boolean;
  cancel?: () => void;
}) {
  const placeRef = initial?.place;
  const selectedId =
    place?.id ?? (placeRef && "id" in placeRef ? placeRef.id : "");
  const [date, setDate] = useState(initial?.date ?? "");
  const [matches, setMatches] = useState<Visit[]>([]);
  useEffect(() => {
    let active = true;
    if (!selectedId || !date) return;
    request<{ visits: Visit[] }>({
      view: "visits",
      place: selectedId,
      from: date,
      to: date,
    })
      .then((d) => {
        if (active) setMatches(d.visits.filter((v) => v.id !== initial?.id));
      })
      .catch(() => {
        if (active) setMatches([]);
      });
    return () => {
      active = false;
    };
  }, [selectedId, date, initial?.id]);
  return (
    <form
      onSubmit={(e) => {
        e.preventDefault();
        const f = new FormData(e.currentTarget);
        const shared = f.get("visibility") === "shared";
        if (shared && !confirm("Chia sẻ lần ghé này với người đồng hành?"))
          return;
        void save({
          op: "visit",
          place: selectedId,
          date,
          time: f.get("time"),
          notes: f.get("notes"),
          activity: f.get("activity"),
          ...(initial
            ? {}
            : {
                plan: planId,
                visibility: shared ? "shared" : "private",
                confirmed: shared,
              }),
          proposePartner: f.get("partner") === "on",
        }).catch(() => {});
      }}
    >
      <h2>{initial ? "Sửa lần ghé" : "Ghi lần ghé"}</h2>
      <p>
        {place?.name ??
          (placeRef && "name" in placeRef
            ? placeRef.name
            : "Địa điểm không khả dụng")}
      </p>
      <label>
        Ngày thực tế
        <input
          type="date"
          required
          min="1900-01-01"
          max="2100-12-31"
          value={date}
          onChange={(e) => {
            setMatches([]);
            setDate(e.target.value);
          }}
        />
      </label>
      {!!matches.length && (
        <aside>
          Có lần ghé cùng ngày. Bạn có thể mở lại hoặc ghi một lần riêng.
          {matches.map((v) => (
            <p key={v.id}>
              <Link href={link(v.id)}>
                Mở lần ghé {v.date} {v.time}
              </Link>
            </p>
          ))}
        </aside>
      )}
      <label>
        Giờ (tùy chọn)
        <input name="time" type="time" defaultValue={initial?.time ?? ""} />
      </label>
      <label>
        Ghi chú
        <textarea name="notes" maxLength={4000} defaultValue={initial?.notes} />
      </label>
      <label>
        Hoạt động
        <textarea
          name="activity"
          maxLength={4000}
          defaultValue={initial?.activity}
        />
      </label>
      {!initial && (
        <label>
          Phạm vi
          <select name="visibility" defaultValue="private">
            <option value="private">Riêng tư</option>
            <option value="shared">Chia sẻ</option>
          </select>
        </label>
      )}
      <label>
        <input type="checkbox" name="partner" />
        Đề xuất người đồng hành tham gia
      </label>
      <button type="submit" disabled={busy || !selectedId}>
        Lưu lần ghé
      </button>
      {cancel && (
        <button type="button" onClick={cancel}>
          Hủy
        </button>
      )}
    </form>
  );
}
