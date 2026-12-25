"use client";
import Link from "next/link";
import { useEffect, useRef, useState } from "react";
import { PlaceError, request } from "../client";
import type { Access, Category } from "../directory";
import { Permissions } from "../permissions";

type Review = Access & {
  visit: string;
  reviewer: string;
  reviewerName: string;
  mine: boolean;
  overall: number;
  aspects: Record<string, number>;
  notes: string;
  wouldRevisit: boolean | null;
  history: {
    version: number;
    overall: number;
    notes: string;
    recorded: string;
  }[];
};
type Summary = {
  count: number;
  visitCount: number;
  average: number | null;
  reviews: Review[];
};
const labels: Record<string, string> = {
  food: "Món ăn và đồ uống",
  service: "Dịch vụ",
  atmosphere: "Không gian",
  value: "Giá trị",
  experience: "Trải nghiệm",
};
export function Reviews({
  visit,
  place,
  categories = [],
}: {
  visit?: string;
  place?: string;
  categories?: Category[];
}) {
  const [summary, setSummary] = useState<Summary>();
  const [editing, setEditing] = useState(false);
  const [error, setError] = useState("");
  const [busy, setBusy] = useState(false);
  const [refresh, reload] = useState(0);
  const pending = useRef<{ key: string; id: string } | null>(null);
  const locked = useRef(false);
  useEffect(() => {
    let active = true;
    async function load() {
      try {
        const data = await request<Summary>({
          view: "reviews",
          ...(visit ? { visit } : { place: place! }),
        });
        if (active) {
          setSummary(data);
          setError("");
        }
      } catch (e) {
        if (active) {
          setSummary(undefined);
          setEditing(false);
          setError((e as Error).message);
        }
      }
    }
    void load();
    const onFocus = () => void load();
    window.addEventListener("focus", onFocus);
    const timer = window.setInterval(onFocus, 15000);
    return () => {
      active = false;
      window.removeEventListener("focus", onFocus);
      window.clearInterval(timer);
    };
  }, [visit, place, refresh]);
  async function save(fields: Record<string, unknown>) {
    if (locked.current) throw new PlaceError(409);
    const data = { ...fields, visit };
    const key = JSON.stringify(data);
    if (pending.current?.key !== key)
      pending.current = { key, id: crypto.randomUUID() };
    locked.current = true;
    setBusy(true);
    setError("");
    try {
      const result = await request<{ id: string }>(
        {},
        { ...data, commandId: pending.current.id },
      );
      pending.current = null;
      setEditing(false);
      reload((n) => n + 1);
      return result.id;
    } catch (e) {
      setError((e as Error).message);
      if (e instanceof PlaceError && [401, 403].includes(e.status))
        setSummary(undefined);
      throw e;
    } finally {
      locked.current = false;
      setBusy(false);
    }
  }
  const mine = summary?.reviews.find((r) => r.mine);
  const aspects = Object.entries(labels).filter(
    ([key]) =>
      key !== "food" ||
      categories.includes("restaurant") ||
      categories.includes("cafe"),
  );
  return (
    <section aria-label="Đánh giá">
      <h2>Đánh giá</h2>
      {error && (
        <p role="alert">
          {error} <button onClick={() => reload((n) => n + 1)}>Tải lại</button>
        </p>
      )}
      {!summary && !error && <p role="status">Đang tải…</p>}
      {summary && (
        <>
          <p>
            {summary.average === null
              ? "Chưa có đánh giá được phép xem"
              : `Trung bình ${summary.average.toFixed(2)}/5 · ${summary.count} đánh giá · ${summary.visitCount} lần ghé`}
          </p>
          {summary.reviews.map((r) => (
            <article key={r.id}>
              <h3>
                {r.reviewerName} · {r.overall}/5
              </h3>
              {place && (
                <Link href={"/places/visits?id=" + r.visit}>Xem lần ghé</Link>
              )}
              <p>{r.notes}</p>
              {r.mine && !!r.history?.length && (
                <details>
                  <summary>Lịch sử sửa của tôi</summary>
                  {r.history.map((h) => (
                    <p key={h.version}>
                      Phiên bản {h.version} · {h.overall}/5 · {h.notes}
                    </p>
                  ))}
                </details>
              )}
              {Object.entries(r.aspects).map(([k, v]) => (
                <p key={k}>
                  {labels[k]} · {v}/5
                </p>
              ))}
              {r.wouldRevisit !== null && (
                <p>{r.wouldRevisit ? "Muốn ghé lại" : "Không muốn ghé lại"}</p>
              )}
              {visit && r.mine && (
                <Permissions
                  item={r}
                  readOnly
                  save={(f) => save({ ...f, op: "review." + f.op })}
                />
              )}
            </article>
          ))}
          {visit &&
            (editing ? (
              <form
                key={mine?.version ?? "new"}
                onSubmit={(e) => {
                  e.preventDefault();
                  const f = new FormData(e.currentTarget);
                  const values: Record<string, number> = {};
                  for (const [key] of aspects)
                    if (f.get(key)) values[key] = Number(f.get(key));
                  const revisit = f.get("revisit");
                  void save({
                    op: "review",
                    id: mine?.id,
                    version: mine?.version,
                    overall: Number(f.get("overall")),
                    aspects: values,
                    notes: f.get("notes"),
                    wouldRevisit: revisit === "" ? null : revisit === "yes",
                  }).catch(() => {});
                }}
              >
                <h3>{mine ? "Sửa đánh giá của tôi" : "Đánh giá của tôi"}</h3>
                <label>
                  Điểm tổng thể
                  <input
                    name="overall"
                    type="number"
                    min="1"
                    max="5"
                    step="0.5"
                    required
                    defaultValue={mine?.overall}
                  />
                </label>
                {aspects.map(([key, label]) => (
                  <label key={key}>
                    {label} (tùy chọn)
                    <input
                      name={key}
                      type="number"
                      min="1"
                      max="5"
                      step="0.5"
                      defaultValue={mine?.aspects[key] ?? ""}
                    />
                  </label>
                ))}
                <label>
                  Nhận xét
                  <textarea
                    name="notes"
                    maxLength={4000}
                    defaultValue={mine?.notes}
                  />
                </label>
                <label>
                  Muốn ghé lại?
                  <select
                    name="revisit"
                    defaultValue={
                      mine?.wouldRevisit == null
                        ? ""
                        : mine.wouldRevisit
                          ? "yes"
                          : "no"
                    }
                  >
                    <option value="">Chưa trả lời</option>
                    <option value="yes">Có</option>
                    <option value="no">Không</option>
                  </select>
                </label>
                <button disabled={busy}>Lưu đánh giá</button>
                <button type="button" onClick={() => setEditing(false)}>
                  Hủy đánh giá
                </button>
              </form>
            ) : (
              <button onClick={() => setEditing(true)}>
                {mine ? "Sửa đánh giá" : "Thêm đánh giá"}
              </button>
            ))}
        </>
      )}
    </section>
  );
}
