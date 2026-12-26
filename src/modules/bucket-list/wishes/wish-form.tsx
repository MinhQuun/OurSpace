import { useState } from "react";
import { kinds, normalize, statuses, type Item, type Save } from "../model";
import styles from "../workspace.module.css";

export function WishForm({
  item,
  kind,
  items,
  save,
  cancel,
}: {
  item?: Item;
  kind: keyof typeof kinds;
  items: Item[];
  save: Save;
  cancel: () => void;
}) {
  const [title, setTitle] = useState(item?.title ?? "");
  const [status, setStatus] = useState(item?.status ?? "wishlisted");
  const similar = items.some(
    (x) =>
      !x.deleted &&
      x.id !== item?.id &&
      x.kind === kind &&
      normalize(x.title) === normalize(title),
  );
  const [invalid, setInvalid] = useState(false);
  return (
    <form
      onSubmit={async (event) => {
        event.preventDefault();
        if (!title.trim()) {
          setInvalid(true);
          return;
        }
        const data = Object.fromEntries(new FormData(event.currentTarget));
        await save({
          ...data,
          kind,
          title: title.trim(),
          tags: String(data.tags ?? "")
            .split(",")
            .map((s) => s.trim())
            .filter(Boolean),
          op: item ? "edit" : "create",
        });
      }}
    >
      <h2>
        {item ? "Chỉnh sửa" : "Thêm"} {kinds[kind].toLowerCase()}
      </h2>
      {!item && <p>Riêng tư · Bạn có thể chia sẻ sau khi lưu.</p>}
      <label>
        Tên {kinds[kind].toLowerCase()}
        <input
          autoFocus
          value={title}
          aria-invalid={invalid}
          onChange={(e) => {
            setTitle(e.target.value);
            setInvalid(false);
          }}
        />
      </label>
      {invalid && <p role="alert">Cần nhập tên.</p>}
      {similar && <p>Đã có mục cùng tên. Lưu để tạo một mục riêng.</p>}
      <label>
        Ghi chú
        <textarea name="description" defaultValue={item?.description} />
      </label>
      {kind === "wish" && (
        <>
          <div className={styles.grid}>
            <label>
              Trạng thái ước muốn
              <select
                name="status"
                value={status}
                onChange={(e) =>
                  setStatus(e.target.value as keyof typeof statuses)
                }
              >
                {Object.entries(statuses).map(([v, l]) => (
                  <option key={v} value={v}>
                    {l}
                  </option>
                ))}
              </select>
            </label>
            <label>
              Danh mục
              <input name="category" defaultValue={item?.category} />
            </label>
            <label>
              Thẻ, cách nhau bằng dấu phẩy
              <input name="tags" defaultValue={item?.tags.join(", ")} />
            </label>
            <label>
              Ưu tiên
              <input name="priority" defaultValue={item?.priority} />
            </label>
            <label>
              Thời gian mong muốn
              <input
                name="timeframe"
                placeholder="Ví dụ, mùa thu"
                defaultValue={item?.timeframe}
              />
            </label>
          </div>
          {status === "fulfilled" && (
            <>
              <label>
                Ngày thực hiện nếu biết
                <input
                  type="date"
                  name="fulfilledDate"
                  defaultValue={item?.fulfilledDate ?? ""}
                />
              </label>
              <label>
                Cảm nhận
                <textarea
                  name="fulfillmentNote"
                  defaultValue={item?.fulfillmentNote}
                />
              </label>
            </>
          )}
        </>
      )}
      <div className={styles.row}>
        <button className={styles.primary}>Lưu</button>
        <button type="button" onClick={cancel}>
          Hủy
        </button>
      </div>
    </form>
  );
}
