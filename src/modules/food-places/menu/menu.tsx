"use client";
import { useEffect, useRef, useState } from "react";
import { PlaceError, request } from "../client";
import type { Category } from "../directory";
import { Permissions } from "../permissions";

type Dish = {
  id: string;
  name: string;
  kind: string;
  notes: string;
  reference_price: number | null;
  currency: string | null;
  version: number;
  want: boolean;
  favorite: boolean;
};
type Item = {
  id: string;
  dish_id: string | null;
  label: string;
  quantity: number | null;
  observed_price: number | null;
  currency: string | null;
  version: number;
  myReview: { rating: number | null; notes: string } | null;
};
type Preference = import("../directory").Access & {
  favorite: boolean;
  revisit: boolean | null;
  note: string;
  mine: boolean;
};
type MenuData = { dishes: Dish[]; items: Item[]; preferences: Preference[] };

export function FoodPreferences({ place }: { place: string }) {
  return <MenuPanel place={place} preferencesOnly />;
}
export function FoodMenu({
  place,
  visit,
  categories = [],
  canEdit = false,
  canReview = false,
}: {
  place: string;
  visit?: string;
  categories?: Category[];
  canEdit?: boolean;
  canReview?: boolean;
}) {
  return (
    <details>
      <summary>
        {categories.some((c) => c === "restaurant" || c === "cafe")
          ? "Thực đơn và món đã thử"
          : "Bật thực đơn hoặc ghi món (tùy chọn)"}
      </summary>
      <MenuPanel
        place={place}
        visit={visit}
        canEdit={canEdit}
        canReview={canReview}
      />
    </details>
  );
}
function MenuPanel({
  place,
  visit,
  preferencesOnly = false,
  canEdit = false,
  canReview = false,
}: {
  place: string;
  visit?: string;
  preferencesOnly?: boolean;
  canEdit?: boolean;
  canReview?: boolean;
}) {
  const [data, setData] = useState<MenuData>();
  const [error, setError] = useState("");
  const [busy, setBusy] = useState(false);
  const [refresh, reload] = useState(0);
  const [dish, setDish] = useState<Dish>();
  const [item, setItem] = useState<Item>();
  const [selected, setSelected] = useState<Dish>();
  const pending = useRef<{ key: string; id: string } | null>(null);
  const lock = useRef(false);
  useEffect(() => {
    let active = true;
    async function load() {
      try {
        const result = await request<MenuData>({
          view: "menu",
          place,
          ...(visit ? { visit } : {}),
        });
        if (active) {
          setData(result);
          setError("");
        }
      } catch (e) {
        if (active) {
          setData(undefined);
          setError((e as Error).message);
        }
      }
    }
    void load();
    const focus = () => void load();
    window.addEventListener("focus", focus);
    const timer = window.setInterval(focus, 15000);
    return () => {
      active = false;
      window.removeEventListener("focus", focus);
      window.clearInterval(timer);
    };
  }, [place, visit, refresh]);
  async function save(fields: Record<string, unknown>) {
    if (lock.current) throw new PlaceError(409);
    const body = { place, visit, ...fields };
    const key = JSON.stringify(body);
    if (pending.current?.key !== key)
      pending.current = { key, id: crypto.randomUUID() };
    lock.current = true;
    setBusy(true);
    setError("");
    try {
      const result = await request<{ id: string }>(
        {},
        { ...body, commandId: pending.current.id },
      );
      pending.current = null;
      setDish(undefined);
      setItem(undefined);
      setSelected(undefined);
      reload((n) => n + 1);
      return result.id;
    } catch (e) {
      setError((e as Error).message);
      if (e instanceof PlaceError && [401, 403].includes(e.status))
        setData(undefined);
      throw e;
    } finally {
      lock.current = false;
      setBusy(false);
    }
  }
  function act(fields: Record<string, unknown>) {
    void save(fields).catch(() => {});
  }
  const mine = data?.preferences.find((p) => p.mine);
  return (
    <section>
      {error && (
        <p role="alert">
          {error} <button onClick={() => reload((n) => n + 1)}>Tải lại</button>
        </p>
      )}
      {!data && !error && <p role="status">Đang tải…</p>}
      {data &&
        (preferencesOnly ? (
          <>
            <h2>Yêu thích và muốn ghé lại</h2>
            <form
              key={mine?.version ?? "new"}
              onSubmit={(e) => {
                e.preventDefault();
                const f = new FormData(e.currentTarget);
                act({
                  op: "preference",
                  id: mine?.id,
                  version: mine?.version,
                  favorite: f.get("favorite") === "on",
                  revisit:
                    f.get("revisit") === "" ? null : f.get("revisit") === "yes",
                  note: f.get("note"),
                });
              }}
            >
              <label>
                <input
                  type="checkbox"
                  name="favorite"
                  defaultChecked={mine?.favorite}
                />{" "}
                Địa điểm yêu thích của tôi
              </label>
              <label>
                Muốn ghé lại
                <select
                  name="revisit"
                  defaultValue={
                    mine?.revisit == null ? "" : mine.revisit ? "yes" : "no"
                  }
                >
                  <option value="">Chưa chọn</option>
                  <option value="yes">Có</option>
                  <option value="no">Không</option>
                </select>
              </label>
              <label>
                Ghi chú cá nhân
                <textarea
                  name="note"
                  maxLength={4000}
                  defaultValue={mine?.note}
                />
              </label>
              <button disabled={busy}>Lưu tùy chọn</button>
            </form>
            {mine && (
              <Permissions
                item={mine}
                readOnly
                save={(f) => save({ ...f, op: "preference." + f.op })}
              />
            )}
            {data.preferences
              .filter((p) => !p.mine)
              .map((p) => (
                <p key={p.id}>
                  Người đồng hành ·{" "}
                  {p.favorite ? "Yêu thích" : "Chưa yêu thích"} ·{" "}
                  {p.revisit === null
                    ? "Chưa chọn"
                    : p.revisit
                      ? "Muốn ghé lại"
                      : "Chưa muốn ghé lại"}
                </p>
              ))}
          </>
        ) : (
          <>
            {visit && (
              <section>
                <h3>Món của lần ghé</h3>
                {data.items.map((i) => (
                  <article key={i.id}>
                    <h4>{i.label}</h4>
                    <p>
                      {i.quantity ?? "—"} · {i.observed_price ?? "—"}{" "}
                      {i.currency}
                    </p>
                    {canEdit && (
                      <>
                        <button
                          onClick={() => {
                            setItem(i);
                            setSelected(undefined);
                          }}
                        >
                          Sửa món đã gọi
                        </button>
                        <button
                          disabled={busy}
                          onClick={() => {
                            if (confirm("Gỡ món khỏi lần ghé?"))
                              act({
                                op: "item.remove",
                                id: i.id,
                                version: i.version,
                                confirmed: true,
                              });
                          }}
                        >
                          Gỡ món
                        </button>
                      </>
                    )}
                    {canReview && (
                      <form
                        onSubmit={(e) => {
                          e.preventDefault();
                          const f = new FormData(e.currentTarget);
                          act({
                            op: "item.review",
                            id: i.id,
                            rating: f.get("rating") || null,
                            notes: f.get("notes"),
                          });
                        }}
                      >
                        <label>
                          Điểm món của tôi
                          <input
                            name="rating"
                            type="number"
                            min="1"
                            max="5"
                            step="0.5"
                            defaultValue={i.myReview?.rating ?? ""}
                          />
                        </label>
                        <label>
                          Nhận xét món của tôi
                          <input
                            name="notes"
                            maxLength={4000}
                            defaultValue={i.myReview?.notes ?? ""}
                          />
                        </label>
                        <button disabled={busy}>Lưu đánh giá món</button>
                      </form>
                    )}
                  </article>
                ))}
                {canEdit && (
                  <form
                    key={item?.id ?? selected?.id ?? "quick"}
                    onSubmit={(e) => {
                      e.preventDefault();
                      const f = new FormData(e.currentTarget);
                      act({
                        op: "item",
                        id: item?.id,
                        version: item?.version,
                        dish: item?.dish_id ?? selected?.id,
                        label: f.get("label"),
                        quantity: f.get("quantity"),
                        price: f.get("price"),
                        currency: f.get("price") ? f.get("currency") : null,
                      });
                    }}
                  >
                    <label>
                      Tên món đã gọi
                      <input
                        name="label"
                        required
                        maxLength={180}
                        defaultValue={item?.label ?? selected?.name}
                      />
                    </label>
                    <label>
                      Số lượng
                      <input
                        name="quantity"
                        type="number"
                        min="0.01"
                        step="0.01"
                        defaultValue={item?.quantity ?? ""}
                      />
                    </label>
                    <label>
                      Giá quan sát
                      <input
                        name="price"
                        type="number"
                        min="0"
                        step="0.01"
                        defaultValue={
                          item?.observed_price ??
                          selected?.reference_price ??
                          ""
                        }
                      />
                    </label>
                    <label>
                      Tiền tệ
                      <input
                        name="currency"
                        pattern="[A-Z]{3}"
                        maxLength={3}
                        defaultValue={
                          item?.currency ?? selected?.currency ?? "VND"
                        }
                      />
                    </label>
                    <button disabled={busy}>Lưu món đã gọi</button>
                    {(item || selected) && (
                      <button
                        type="button"
                        onClick={() => {
                          setItem(undefined);
                          setSelected(undefined);
                        }}
                      >
                        Nhập món khác
                      </button>
                    )}
                  </form>
                )}
              </section>
            )}
            <h3>Danh sách món</h3>
            {data.dishes.map((d) => (
              <article key={d.id}>
                <h4>{d.name}</h4>
                <p>
                  {d.reference_price ?? "Chưa có giá"} {d.currency}
                </p>
                <p>{d.notes}</p>
                <button
                  disabled={busy}
                  onClick={() =>
                    act({
                      op: "dish.preference",
                      dish: d.id,
                      want: !d.want,
                      favorite: d.favorite,
                    })
                  }
                >
                  {d.want ? "Bỏ muốn thử" : "Muốn thử"}
                </button>
                <button
                  disabled={busy}
                  onClick={() =>
                    act({
                      op: "dish.preference",
                      dish: d.id,
                      want: d.want,
                      favorite: !d.favorite,
                    })
                  }
                >
                  {d.favorite ? "Bỏ yêu thích món" : "Yêu thích món"}
                </button>
                {visit && canEdit && (
                  <button
                    onClick={() => {
                      setSelected(d);
                      setItem(undefined);
                    }}
                  >
                    Chọn món này
                  </button>
                )}
                {!visit && canEdit && (
                  <>
                    <button onClick={() => setDish(d)}>Sửa món</button>
                    <button
                      disabled={busy}
                      onClick={() => {
                        if (confirm("Lưu trữ món? Lịch sử lần ghé được giữ."))
                          act({
                            op: "dish.archive",
                            id: d.id,
                            version: d.version,
                            confirmed: true,
                          });
                      }}
                    >
                      Lưu trữ món
                    </button>
                  </>
                )}
              </article>
            ))}
            {!visit && canEdit && (
              <form
                key={dish?.id ?? "new"}
                onSubmit={(e) => {
                  e.preventDefault();
                  const f = new FormData(e.currentTarget);
                  act({
                    op: "dish",
                    id: dish?.id,
                    version: dish?.version,
                    name: f.get("name"),
                    kind: f.get("kind"),
                    notes: f.get("notes"),
                    price: f.get("price"),
                    currency: f.get("price") ? f.get("currency") : null,
                  });
                }}
              >
                <label>
                  Tên món
                  <input
                    name="name"
                    required
                    maxLength={180}
                    defaultValue={dish?.name}
                  />
                </label>
                <label>
                  Loại
                  <select name="kind" defaultValue={dish?.kind ?? "food"}>
                    <option value="food">Món ăn</option>
                    <option value="drink">Đồ uống</option>
                    <option value="other">Khác</option>
                  </select>
                </label>
                <label>
                  Ghi chú món
                  <textarea
                    name="notes"
                    maxLength={4000}
                    defaultValue={dish?.notes}
                  />
                </label>
                <label>
                  Giá tham khảo
                  <input
                    name="price"
                    type="number"
                    min="0"
                    step="0.01"
                    defaultValue={dish?.reference_price ?? ""}
                  />
                </label>
                <label>
                  Tiền tệ
                  <input
                    name="currency"
                    pattern="[A-Z]{3}"
                    maxLength={3}
                    defaultValue={dish?.currency ?? "VND"}
                  />
                </label>
                <button disabled={busy}>Lưu món</button>
                {dish && (
                  <button type="button" onClick={() => setDish(undefined)}>
                    Hủy sửa món
                  </button>
                )}
              </form>
            )}
          </>
        ))}
    </section>
  );
}
