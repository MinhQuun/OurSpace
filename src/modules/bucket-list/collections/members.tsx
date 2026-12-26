import { canEdit, type Item, type Save } from "../model";
import styles from "../workspace.module.css";
export function Members({
  item,
  items,
  save,
  open,
}: {
  item: Item;
  items: Item[];
  save: Save;
  open: (id: string) => void;
}) {
  const ids = item.members ?? [];
  const editable = canEdit(item);
  const options = items.filter(
    (i) => i.kind === "wish" && !i.deleted && !ids.includes(i.id),
  );
  const change = (op: string, wishes: string[], swap?: string) =>
    save({ op, wishes, swap });
  return (
    <section>
      <h3>Ước muốn trong bộ sưu tập</h3>
      {!ids.length && <p>Chưa có ước muốn để hiển thị.</p>}
      {ids.map((id, i) => {
        const wish = items.find((w) => w.id === id);
        return wish && !wish.deleted ? (
          <div key={id} className={styles.row}>
            <button onClick={() => open(id)}>{wish.title}</button>
            {editable && (
              <>
                <button
                  disabled={!i}
                  aria-label={"Đưa lên " + wish.title}
                  onClick={() => change("swap", [id], ids[i - 1])}
                >
                  ↑
                </button>
                <button
                  disabled={i === ids.length - 1}
                  aria-label={"Đưa xuống " + wish.title}
                  onClick={() => change("swap", [id], ids[i + 1])}
                >
                  ↓
                </button>
                <button onClick={() => change("remove", [id])}>
                  Gỡ {wish.title}
                </button>
              </>
            )}
          </div>
        ) : null;
      })}
      {editable && options.length > 0 && (
        <form
          onSubmit={(e) => {
            e.preventDefault();
            const values = new FormData(e.currentTarget)
              .getAll("wish")
              .map(String);
            if (values.length) void change("add", values);
          }}
        >
          <p>Chọn để thêm. Quyền của từng ước muốn được giữ riêng.</p>
          {options.map((w) => (
            <label className={styles.check} key={w.id}>
              <input name="wish" type="checkbox" value={w.id} />
              {w.title}
            </label>
          ))}
          <button>Thêm vào bộ sưu tập</button>
        </form>
      )}
    </section>
  );
}
