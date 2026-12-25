import { useState } from "react";
import styles from "../travel.module.css";
import type { TripDetail } from "../model";
import type { Recap, Save } from "./recap-panel";

export function TravelBook({
  data,
  trip,
  save,
}: {
  data: Recap;
  trip: TripDetail;
  save: Save;
}) {
  const [role, setRole] = useState("private");
  const [error, setError] = useState("");
  const items = [
    ...data.media
      .filter((m) => m.mime.startsWith("image/"))
      .map((m) => ({
        label: "Ảnh · " + m.title,
        source: { kind: "media", id: m.usage_id },
      })),
    ...data.diaries.map((d) => ({
      label: "Nhật ký · " + (d.title || d.event_date),
      source: { kind: "diary", id: d.id, version: d.version },
    })),
    ...data.visits.map((v) => ({
      label: "Lượt ghé · " + v.name + " · " + v.visited_on,
      source: { kind: "visit", id: v.id, name: v.name, date: v.visited_on },
    })),
  ];
  return (
    <section className={styles.card}>
      <h3>Tạo sách ảnh du lịch</h3>
      <p>
        Chọn nội dung để tạo bản nháp mới. Ảnh giữ liên kết gốc. Nhật ký được
        chép thành văn bản. Lượt ghé chỉ ghi tên nơi đến và ngày.
      </p>
      {items.length === 0 ? (
        <p>Hãy gắn ảnh, nhật ký hoặc lượt ghé trước.</p>
      ) : (
        <form
          onSubmit={async (e) => {
            e.preventDefault();
            const form = e.currentTarget;
            const input = new FormData(form);
            const selected = items
              .filter((i) => input.getAll("source").includes(i.source.id))
              .map((i) => i.source);
            if (!selected.length) {
              setError("Vui lòng chọn ít nhất một nguồn.");
              return;
            }
            setError("");
            if (
              !window.confirm(
                role === "private"
                  ? "Tạo bản nháp riêng tư từ các mục đã chọn?"
                  : "Cho phép người nhận xem bản sao nội dung đã chọn trong sách?",
              )
            )
              return;
            if (
              await save("book", {
                title: input.get("title"),
                items: selected,
                role,
                shareConfirmed: input.has("consent"),
                recipient:
                  role === "private" ? undefined : trip.partner?.recipient,
              })
            ) {
              form.reset();
              setRole("private");
            }
          }}
        >
          <label className={styles.field}>
            Tên sách
            <input
              name="title"
              required
              maxLength={150}
              defaultValue={trip.title.slice(0, 150)}
            />
          </label>
          {items.map((i) => (
            <label
              key={JSON.stringify(i.source)}
              className={styles.checkboxLabel}
            >
              <input type="checkbox" name="source" value={i.source.id} />
              {i.label}
            </label>
          ))}
          {trip.partner && (
            <label className={styles.field}>
              Quyền của {trip.partner.name} với sách
              <select value={role} onChange={(e) => setRole(e.target.value)}>
                <option value="private">Riêng tư</option>
                <option value="editor">Cùng chỉnh sửa</option>
                <option value="commenter">Bình luận</option>
                <option value="viewer">Xem</option>
              </select>
            </label>
          )}
          {role !== "private" && (
            <>
              <p>
                Ảnh và địa điểm cần được chia sẻ trước ở nguồn. Sách có thể giữ
                nội dung văn bản sau khi nguồn thay đổi.
              </p>
              <label className={styles.checkboxLabel}>
                <input required type="checkbox" name="consent" />
                Tôi đồng ý chia sẻ sách và bản sao nhật ký, lượt ghé đã chọn với{" "}
                {trip.partner?.name}.
              </label>
            </>
          )}
          {error && <p role="alert">{error}</p>}
          <button className={styles.btn}>Tạo bản nháp sách ảnh</button>
        </form>
      )}
    </section>
  );
}
