"use client";
import Link from "next/link";
import { useRouter, useSearchParams } from "next/navigation";
import { useEffect, useRef, useState } from "react";
import { request } from "../client";
import { categories, type Place } from "../directory";
import styles from "../places.module.css";

type ResultPlace = Place & {
  visits: number;
  lastVisited: string | null;
  rating: number | null;
  ratingSamples: number | null;
};
type Insights = {
  saved: number;
  distinctVisited: number;
  totalVisits: number;
  revisited: number;
  favorites: number;
  wishlistEntries: number;
  spending: { currency: string; amount: string }[];
  months: { month: string; total: number }[];
  categoryMix: { category: string; total: number }[];
  mostVisited: { id: string; name: string; visits: number }[];
};
type Result = {
  count: number;
  size: number;
  places: ResultPlace[];
  picked: Place | null;
  insights: Insights;
};
type List = { id: string; name: string };
export function Discover() {
  const params = useSearchParams();
  const value = params.get("favorite");
  const favorite = value === "mine" || value === "both" ? value : "";
  return <DiscoverScreen key={favorite} initialFavorite={favorite} />;
}
function DiscoverScreen({ initialFavorite }: { initialFavorite: string }) {
  const router = useRouter();
  const [filters, setFilters] = useState<Record<string, string>>(
    initialFavorite ? { favorite: initialFavorite } : {},
  );
  const [offset, setOffset] = useState(0);
  const [formKey, setFormKey] = useState(0);
  const [result, setResult] = useState<Result>();
  const [lists, setLists] = useState<List[]>([]);
  const [picked, setPicked] = useState<Place | null>();
  const [error, setError] = useState("");
  const [picking, setPicking] = useState(false);
  const [refresh, reload] = useState(0);
  const generation = useRef(0);
  useEffect(() => {
    let active = true;
    async function load() {
      try {
        const [data, collections] = await Promise.all([
          request<Result>({
            view: "discover",
            ...filters,
            offset: String(offset),
          }),
          request<{ lists: List[] }>({ view: "collections" }),
        ]);
        if (active) {
          setResult(data);
          setPicked(undefined);
          setLists(collections.lists);
          setError("");
        }
      } catch (e) {
        if (active) {
          setResult(undefined);
          setPicked(undefined);
          setError((e as Error).message);
        }
      }
    }
    void load();
    const focus = () => void load();
    window.addEventListener("focus", focus);
    return () => {
      active = false;
      window.removeEventListener("focus", focus);
    };
  }, [filters, offset, refresh]);
  function resetPage(nextOffset: number) {
    // Retire the previous picker immediately, even if its response never arrives.
    generation.current += 1;
    setPicking(false);
    setPicked(undefined);
    setOffset(nextOffset);
    setResult(undefined);
    setError("");
  }
  function clear() {
    setFilters({});
    resetPage(0);
    setFormKey((n) => n + 1);
    router.replace("/places/discover");
  }
  async function pick() {
    const current = generation.current;
    setPicking(true);
    setError("");
    setPicked(undefined);
    try {
      const fresh = await request<Result>({
        view: "discover",
        ...filters,
        seed: crypto.randomUUID(),
        offset: String(offset),
      });
      if (current === generation.current) {
        setResult(fresh);
        setPicked(fresh.picked);
      }
    } catch (e) {
      if (current === generation.current) {
        setResult(undefined);
        setError((e as Error).message);
      }
    } finally {
      if (current === generation.current) setPicking(false);
    }
  }
  return (
    <main className={styles.shell}>
      <header>
        <Link href="/places">Địa điểm và hẹn hò</Link>
        <h1>Tìm và chọn địa điểm</h1>
      </header>
      <div className={styles.layout}>
        <form
          key={formKey}
          onSubmit={(e) => {
            e.preventDefault();
            const f = new FormData(e.currentTarget);
            setFilters(
              Object.fromEntries(
                Array.from(f.entries())
                  .filter(([, v]) => String(v) !== "")
                  .map(([k, v]) => [k, String(v)]),
              ),
            );
            resetPage(0);
          }}
        >
          <h2>Bộ lọc kết hợp</h2>
          <label>
            Từ khóa
            <input name="text" type="search" />
          </label>
          <label>
            Nhóm
            <select name="category">
              <option value="">Tất cả</option>
              {Object.entries(categories).map(([k, v]) => (
                <option key={k} value={k}>
                  {v}
                </option>
              ))}
            </select>
          </label>
          <label>
            Khu vực
            <input name="area" />
          </label>
          <label>
            Thẻ, cách nhau bằng dấu phẩy
            <input name="tags" />
          </label>
          <label>
            Danh sách
            <select name="list">
              <option value="">Tất cả</option>
              {lists.map((l) => (
                <option key={l.id} value={l.id}>
                  {l.name}
                </option>
              ))}
            </select>
          </label>
          <label>
            Nguồn chọn
            <select name="pool">
              <option value="">Tất cả địa điểm</option>
              <option value="wishlist">Wishlist</option>
            </select>
          </label>
          <label>
            Yêu thích
            <select name="favorite" defaultValue={filters.favorite ?? ""}>
              <option value="">Tất cả</option>
              <option value="mine">Của tôi</option>
              <option value="both">Cả hai cùng thích</option>
            </select>
          </label>
          <label>
            <input name="revisit" type="checkbox" value="yes" /> Tôi muốn ghé
            lại
          </label>
          <label>
            Đã ghé
            <select name="visited">
              <option value="">Tất cả</option>
              <option value="yes">Đã ghé</option>
              <option value="no">Chưa ghé</option>
            </select>
          </label>
          <label>
            <input name="planned" type="checkbox" value="yes" /> Có kế hoạch
          </label>
          <label>
            Người thêm
            <select name="by">
              <option value="">Tất cả</option>
              <option value="me">Tôi</option>
              <option value="partner">Người đồng hành</option>
            </select>
          </label>
          <label>
            Giá tham khảo
            <select name="price">
              <option value="">Tất cả</option>
              {["Bình dân", "Vừa phải", "Cao"].map((v) => (
                <option key={v}>{v}</option>
              ))}
            </select>
          </label>
          <label>
            Điểm tối thiểu
            <input name="rating" type="number" min="1" max="5" step="0.5" />
          </label>
          <label>
            Ghé từ ngày
            <input name="since" type="date" />
          </label>
          <button>Lọc địa điểm</button>
          <button type="button" onClick={clear}>
            Xóa bộ lọc
          </button>
        </form>
        <section>
          {error && (
            <p role="alert">
              {error}{" "}
              <button
                onClick={() => {
                  resetPage(offset);
                  reload((n) => n + 1);
                }}
              >
                Tải lại
              </button>
            </p>
          )}
          {!result && !error && <p role="status">Đang tải…</p>}
          {result && (
            <>
              <h2>{result.count} địa điểm phù hợp</h2>
              <button
                disabled={picking || !result.count}
                onClick={() => void pick()}
              >
                Chọn ngẫu nhiên
              </button>
              {!result.count && (
                <p>Không có địa điểm phù hợp. Hãy đổi hoặc xóa bộ lọc.</p>
              )}
              {picked && (
                <article>
                  <h3>Đã chọn · {picked.name}</h3>
                  <p>
                    {picked.categories.map((c) => categories[c]).join(" · ")}
                  </p>
                  <Link href={"/places?id=" + picked.id}>Xem địa điểm</Link>{" "}
                  <button onClick={() => void pick()} disabled={picking}>
                    Chọn lại
                  </button>{" "}
                  <button
                    onClick={() => {
                      if (confirm("Mở biểu mẫu lập kế hoạch cho địa điểm này?"))
                        router.push("/places/plans?place=" + picked.id);
                    }}
                  >
                    Lập kế hoạch
                  </button>
                </article>
              )}
              {result.places.map((p) => (
                <article key={p.id}>
                  <h3>
                    <Link href={"/places?id=" + p.id}>{p.name}</Link>
                  </h3>
                  <p>{p.categories.map((c) => categories[c]).join(" · ")}</p>
                  <p>
                    {p.visits} lần ghé · {p.lastVisited ?? "Chưa ghi ngày"} ·{" "}
                    {p.rating === null
                      ? "Chưa có điểm"
                      : p.rating.toFixed(2) + "/5"}
                  </p>
                </article>
              ))}
              {offset > 0 && (
                <button
                  onClick={() => resetPage(Math.max(0, offset - result.size))}
                >
                  Trang trước
                </button>
              )}
              {offset + result.size < result.count && (
                <button onClick={() => resetPage(offset + result.size)}>
                  Trang sau
                </button>
              )}
              <section>
                <h2>Thống kê trong phạm vi được xem</h2>
                <p>
                  Đã lưu {result.insights.saved} · Địa điểm đã ghé{" "}
                  {result.insights.distinctVisited} · Tổng lần ghé{" "}
                  {result.insights.totalVisits}
                </p>
                <p>
                  Đã ghé lại {result.insights.revisited} · Yêu thích của tôi{" "}
                  {result.insights.favorites} · Mục Wishlist{" "}
                  {result.insights.wishlistEntries}
                </p>
                <h3>Lần ghé theo tháng</h3>
                {result.insights.months.map((m) => (
                  <p key={m.month}>
                    {m.month} · {m.total}
                  </p>
                ))}
                <h3>Nhóm chính của địa điểm</h3>
                {result.insights.categoryMix.map((m) => (
                  <p key={m.category}>
                    {categories[m.category as keyof typeof categories] ??
                      m.category}{" "}
                    · {m.total}
                  </p>
                ))}
                <h3>Chi tiêu thực tế</h3>
                {result.insights.spending.length === 0 && <p>Chưa có chi phí được xem.</p>}
                {result.insights.spending.map((s) => (
                  <p key={s.currency}>{s.amount} {s.currency}</p>
                ))}
                <h3>Ghé nhiều nhất</h3>
                {result.insights.mostVisited.map((p) => (
                  <p key={p.id}>
                    <Link href={"/places?id=" + p.id}>{p.name}</Link> ·{" "}
                    {p.visits}
                  </p>
                ))}
              </section>
            </>
          )}
        </section>
      </div>
    </main>
  );
}
