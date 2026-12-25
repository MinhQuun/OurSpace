import { useState } from "react";
import Image from "next/image";
import styles from "../travel.module.css";
import type { Save } from "./recap-panel";

type Option = { id: string; title: string | null; event_date?: string };
export function Preview({ id, title }: { id: string; title: string }) {
  const [failed, setFailed] = useState(false);
  return failed ? (
    <span>Ảnh không khả dụng</span>
  ) : (
    <Image
      unoptimized
      width={144}
      height={104}
      src={"/api/media/preview/" + id}
      alt={title}
      onError={() => setFailed(true)}
      style={{ maxWidth: "100%", objectFit: "cover", borderRadius: 8 }}
    />
  );
}

export function MemoryPicker({
  save,
  activities,
  tripId,
}: {
  save: Save;
  activities: Option[];
  tripId: string;
}) {
  const [next, setNext] = useState("");
  const [photos, setPhotos] = useState<Option[]>([]);
  const [diaries, setDiaries] = useState<Option[]>([]);
  const [message, setMessage] = useState("");
  const [target, setTarget] = useState(tripId);
  async function pick(url: string, photo: boolean) {
    setMessage("Đang tải…");
    setNext("");
    setPhotos([]);
    setDiaries([]);
    try {
      const res = await fetch(url, { cache: "no-store" });
      if (!res.ok) throw Error();
      const payload = await res.json();
      const items: Option[] = photo ? payload.media : payload.entries;
      if (photo) {
        setPhotos(items);
        if (payload.nextCursor) {
          const nextUrl = new URL(url, window.location.origin);
          nextUrl.searchParams.set("after", payload.nextCursor);
          setNext(nextUrl.pathname + nextUrl.search);
        }
      } else setDiaries(items);
      setMessage(items.length ? "" : "Chưa có nội dung phù hợp.");
    } catch {
      setMessage("Không thể tải thư viện. Vui lòng thử lại.");
    }
  }
  return (
    <div className={styles.twoCol}>
      <section className={styles.card}>
        <h3>Chọn từ thư viện</h3>
        <p>Chỉ gắn liên kết. Người xem vẫn cần quyền với từng nguồn.</p>
        <form
          onSubmit={(e) => {
            e.preventDefault();
            const text = String(
              new FormData(e.currentTarget).get("query") ?? "",
            );
            void pick(
              text.trim()
                ? "/api/media/picker?q=" + encodeURIComponent(text.trim())
                : "/api/media/picker",
              true,
            );
          }}
        >
          <label className={styles.field}>
            Tìm trong thư viện ảnh
            <input name="query" placeholder="Tên ảnh" />
          </label>
          <div className={styles.actions}>
            <button className={styles.btn}>Chọn Media</button>
            <button
              type="button"
              className={styles.btn}
              onClick={() => pick("/api/diary", false)}
            >
              Chọn nhật ký đã có
            </button>
          </div>
        </form>
        {message && <p role="status">{message}</p>}
        {photos.length > 0 && (
          <label className={styles.field}>
            Gắn vào
            <select value={target} onChange={(e) => setTarget(e.target.value)}>
              <option value={tripId}>Chuyến đi</option>
              {activities.map((a) => (
                <option key={a.id} value={a.id}>
                  {a.title}
                </option>
              ))}
            </select>
          </label>
        )}
        {photos.map((p) => (
          <div key={p.id} className={styles.listItem}>
            <Preview id={p.id} title={p.title || "Ảnh"} />
            <button
              className={styles.btn}
              onClick={async () => {
                if (
                  window.confirm(
                    "Gắn liên kết này, giữ nguyên quyền xem trong thư viện?",
                  ) &&
                  (await save("attach", { source: p.id, target }))
                )
                  setPhotos([]);
              }}
            >
              Gắn {p.title || "ảnh"}
            </button>
          </div>
        ))}
        {next && (
          <button className={styles.btn} onClick={() => pick(next, true)}>
            Xem trang tiếp
          </button>
        )}
        {diaries.map((d) => (
          <button
            key={d.id}
            className={styles.btn}
            onClick={async () => {
              if (
                window.confirm(
                  "Liên kết nhật ký này, giữ nguyên quyền riêng tư?",
                ) &&
                (await save("diary", { source: d.id }))
              )
                setDiaries([]);
            }}
          >
            Gắn {d.title || d.event_date}
          </button>
        ))}
      </section>
      <section className={styles.card}>
        <h3>Viết nhật ký chuyến đi</h3>
        <form
          onSubmit={async (e) => {
            e.preventDefault();
            const form = e.currentTarget;
            if (await save("write", Object.fromEntries(new FormData(form))))
              form.reset();
          }}
        >
          <label className={styles.field}>
            Ngày kỷ niệm
            <input type="date" name="date" required />
          </label>
          <label className={styles.field}>
            Tiêu đề nhật ký
            <input name="title" maxLength={300} required />
          </label>
          <label className={styles.field}>
            Cảm nghĩ
            <textarea name="body" rows={4} maxLength={20000} required />
          </label>
          <button className={styles.btn}>Lưu nhật ký riêng tư</button>
        </form>
      </section>
    </div>
  );
}
