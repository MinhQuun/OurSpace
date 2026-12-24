import { useState } from "react";
import { categories, placeProblem, suggestion, type Place } from "./directory";
import { PlaceError, request, type Write } from "./client";

const fields = {
  brand: "Thương hiệu",
  branch: "Chi nhánh",
  address: "Địa chỉ",
  area: "Khu vực",
  coordinates: "Tọa độ (vĩ độ, kinh độ)",
  map: "Liên kết bản đồ",
  source: "Liên kết nguồn",
};
export function Editor({
  initial,
  save,
  onCancel,
  busy,
}: {
  initial?: Place;
  save: Write;
  onCancel: () => void;
  busy: boolean;
}) {
  const [place, setPlace] = useState(initial);
  const [problem, setProblem] = useState("");
  const [current, setCurrent] = useState<Place>();
  const [name, setName] = useState(initial?.name ?? "");
  const [hint, setHint] = useState("");
  const [distinct, setDistinct] = useState("");
  const [stamp, setStamp] = useState(0);
  return (
    <form
      key={stamp}
      onSubmit={async (e) => {
        e.preventDefault();
        const form = new FormData(e.currentTarget);
        const details = Object.fromEntries(
          [...Object.keys(fields), "note", "price", "menu"].map((k) => [
            k,
            String(form.get(k) ?? "").trim(),
          ]),
        );
        const data = {
          op: "place",
          name: name.trim(),
          id: place?.id,
          version: place?.version,
          categories: form.getAll("groups"),
          tags: String(form.get("tags"))
            .split(",")
            .map((t) => t.trim())
            .filter(Boolean),
          details,
        };
        const issue = placeProblem(data);
        setProblem(issue ?? "");
        if (issue) return;
        if (
          place &&
          (place.details.address ?? "") !== details.address &&
          !confirm(
            "Các lần ghé cũ vẫn liên kết với địa điểm này. Xác nhận đổi địa chỉ?",
          )
        )
          return;
        try {
          await save(
            distinct === JSON.stringify(data)
              ? { ...data, distinctBranch: true }
              : data,
            true,
          );
        } catch (error) {
          if (!(error instanceof PlaceError) || error.status !== 409) return;
          if (!place) {
            if (
              confirm(
                "Có thể địa điểm này đã có trong danh sách của bạn. Vẫn lưu thành địa điểm riêng?",
              )
            ) {
              setDistinct(JSON.stringify(data));
              await save({ ...data, distinctBranch: true }, true).catch(
                () => {},
              );
            }
          } else {
            try {
              setCurrent(await request<Place>({ id: place.id }));
            } catch {
              setProblem("Không thể mở phiên bản hiện tại.");
            }
          }
        }
      }}
    >
      <h2>{place ? "Sửa địa điểm" : "Thêm địa điểm"}</h2>
      <p>
        {!place
          ? "Riêng tư · Bạn có thể chia sẻ sau khi lưu."
          : "Sửa thông tin chung, giữ nguyên lịch sử ghé thăm."}
      </p>
      <label>
        Tên địa điểm
        <input
          required
          maxLength={180}
          value={name}
          onChange={(e) => setName(e.target.value)}
        />
      </label>
      <fieldset>
        <legend>Nhóm địa điểm · chọn ít nhất một</legend>
        {Object.entries(categories).map(([id, label]) => (
          <label key={id}>
            <input
              type="checkbox"
              name="groups"
              value={id}
              defaultChecked={place?.categories.some((c) => c === id)}
            />
            {label}
          </label>
        ))}
      </fieldset>
      <label>
        Thẻ, cách nhau bằng dấu phẩy
        <input name="tags" defaultValue={place?.tags.join(", ")} />
      </label>
      <div data-fields>
        {Object.entries(fields).map(([k, label]) => (
          <label key={k}>
            {label}
            <input
              defaultValue={place?.details[k]}
              name={k}
              onChange={(e) => {
                if (k === "source" || k === "map")
                  setHint(suggestion(e.target.value) ?? "");
              }}
            />
          </label>
        ))}
      </div>
      {hint && (
        <button type="button" onClick={() => setName(hint)}>
          Dùng tên gợi ý từ Google Maps · {hint}
        </button>
      )}
      <label>
        Giá tham khảo
        <select name="price" defaultValue={place?.details.price}>
          <option value="">Chưa rõ</option>
          {["Bình dân", "Vừa phải", "Cao"].map((t) => (
            <option key={t}>{t}</option>
          ))}
        </select>
      </label>
      <label>
        Ghi chú
        <textarea name="note" defaultValue={place?.details.note} />
      </label>
      <label>
        <input
          type="checkbox"
          name="menu"
          defaultChecked={place?.details.menu === "on"}
        />
        Có phục vụ món ăn hoặc đồ uống
      </label>
      {problem && <p role="alert">{problem}</p>}
      {current && (
        <aside>
          <h3>Phiên bản đang lưu</h3>
          <p>
            {current.name} · {current.tags.join(", ")} ·{" "}
            {current.categories.map((k) => categories[k]).join(", ")}
          </p>
          <p>{Object.values(current.details).filter(Boolean).join(" · ")}</p>
          <p>
            Bản nháp ở trên chưa được lưu. Hãy đối chiếu các trường trước khi
            thay thế.
          </p>
          <button
            type="button"
            onClick={() => {
              setPlace(current);
              setName(current.name);
              setCurrent(undefined);
              setStamp(stamp + 1);
            }}
          >
            Nạp bản đang lưu
          </button>
          <button
            type="button"
            onClick={() => {
              setPlace(current);
              setCurrent(undefined);
            }}
          >
            Giữ nháp để chỉnh và lưu lại
          </button>
        </aside>
      )}
      <footer>
        <button type="submit" disabled={busy || !!current}>
          Lưu địa điểm
        </button>
        <button type="button" onClick={onCancel}>
          Quay lại
        </button>
      </footer>
    </form>
  );
}
