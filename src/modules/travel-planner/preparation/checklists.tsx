import { useState } from "react";
import styles from "../travel.module.css";
import type { PanelProps, List, Item } from "./preparation-panel";

function Entry({
  data,
  list,
  item,
  save,
  tripId,
  close,
}: PanelProps & { list: List; item?: Item; close?: () => void }) {
  const packing = list.kind === "packing";
  return (
    <form
      className={styles.formGrid}
      onSubmit={async (e) => {
        e.preventDefault();
        const form = e.currentTarget;
        if (
          await save(
            {
              ...Object.fromEntries(new FormData(form)),
              op: "item.save",
              listId: list.id,
              id: item?.id,
              version: item?.version,
            },
            form,
          )
        )
          close?.();
      }}
    >
      <label className={styles.field}>
        Tên mục
        <input
          name="title"
          required
          maxLength={160}
          defaultValue={item?.title}
        />
      </label>
      {packing ? (
        <>
          <label className={styles.field}>
            Nhóm
            <input name="category" defaultValue={item?.category} />
          </label>
          <label className={styles.field}>
            Số lượng
            <input
              name="quantity"
              type="number"
              min="1"
              required
              defaultValue={item?.quantity ?? 1}
            />
          </label>
        </>
      ) : (
        <>
          <label className={styles.field}>
            Hạn chuẩn bị
            <input name="due" type="date" defaultValue={item?.due_date ?? ""} />
          </label>
          <label className={styles.field}>
            Liên kết
            <select name="related" defaultValue={item?.related_id ?? ""}>
              <option value="">Không có</option>
              {data.targets
                .filter((t) => t.id !== tripId && !t.visit)
                .map((t) => (
                  <option key={t.id} value={t.id}>
                    {t.title}
                  </option>
                ))}
            </select>
          </label>
        </>
      )}
      <label className={styles.field}>
        Phân công
        <select name="assignee" defaultValue={item?.assignee_id ?? ""}>
          <option value="">Cùng làm</option>
          {data.people.map((p) => (
            <option key={p.id} value={p.id}>
              {p.name}
            </option>
          ))}
        </select>
      </label>
      <label className={styles.field}>
        Ghi chú
        <input name="notes" maxLength={2000} defaultValue={item?.notes} />
      </label>
      <button className={styles.btn}>{item ? "Lưu mục" : "Thêm mục"}</button>
      {close && (
        <button className={styles.btn} type="button" onClick={close}>
          Hủy
        </button>
      )}
    </form>
  );
}

export function Checklists(props: PanelProps) {
  const { data, editable, save } = props;
  const [editing, setEditing] = useState<Item>();
  const [source, setSource] = useState("");
  const template = data.templates.find((t) => t.id === source);
  return (
    <>
      {editable && (
        <form
          className={styles.formGrid}
          onSubmit={(e) => {
            e.preventDefault();
            const form = e.currentTarget;
            void save(
              { op: "list.create", ...Object.fromEntries(new FormData(form)) },
              form,
            );
          }}
        >
          <label className={styles.field}>
            Tên danh sách
            <input required name="title" maxLength={120} />
          </label>
          <label className={styles.field}>
            Loại danh sách
            <select name="kind">
              <option value="packing">Hành lý</option>
              <option value="preparation">Việc cần làm</option>
            </select>
          </label>
          <button className={styles.btn}>Tạo danh sách</button>
        </form>
      )}
      {editable && data.templates.length > 0 && (
        <details>
          <summary>Sao chép từ chuyến đi</summary>
          <form
            onSubmit={async (e) => {
              e.preventDefault();
              const form = e.currentTarget;
              const input = new FormData(form);
              if (
                window.confirm(
                  "Chỉ sao chép tên, nhóm và số lượng vào chuyến này? Mọi mục sẽ ở trạng thái chưa hoàn thành.",
                ) &&
                (await save(
                  {
                    op: "list.copy",
                    listId: source,
                    title: input.get("title"),
                    items: input.getAll("items"),
                    confirmed: true,
                  },
                  form,
                ))
              )
                setSource("");
            }}
          >
            <label className={styles.field}>
              Danh sách nguồn
              <select
                required
                value={source}
                onChange={(e) => setSource(e.target.value)}
              >
                <option value="">Chọn danh sách</option>
                {data.templates.map((t) => (
                  <option key={t.id} value={t.id}>
                    {t.title}
                  </option>
                ))}
              </select>
            </label>
            <label className={styles.field}>
              Tên bản sao
              <input required name="title" />
            </label>
            {template?.items.map((i) => (
              <label className={styles.checkboxLabel} key={i.id}>
                <input
                  type="checkbox"
                  name="items"
                  defaultChecked
                  value={i.id}
                />
                {i.title}
              </label>
            ))}
            <button className={styles.btn}>Tạo bản sao</button>
          </form>
        </details>
      )}
      {!data.lists.length && <p>Chưa có danh sách.</p>}
      {data.lists.map((list) => {
        const active = list.items.filter((i) => !i.is_deleted);
        const done = active.filter((i) => i.is_done).length;
        return (
          <section className={styles.card} key={list.id}>
            <h3>
              {list.title} · {done}/{active.length}
            </h3>
            <p>{list.kind === "packing" ? "Hành lý" : "Việc cần làm"}</p>
            {list.items.map((i) => {
              const fields = { listId: list.id, id: i.id, version: i.version };
              return (
                <div key={i.id} className={styles.listItem}>
                  {i.is_deleted ? (
                    editable && (
                      <button
                        className={styles.btn}
                        onClick={() => save({ ...fields, op: "item.restore" })}
                      >
                        Khôi phục {i.title}
                      </button>
                    )
                  ) : (
                    <>
                      <label className={styles.checkboxLabel}>
                        <input
                          type="checkbox"
                          disabled={!editable}
                          checked={i.is_done}
                          onChange={(e) =>
                            save({
                              ...fields,
                              op: "item.tick",
                              done: e.target.checked,
                            })
                          }
                        />
                        {i.title}
                      </label>
                      <p>
                        {i.category}{" "}
                        {list.kind === "packing" ? "× " + i.quantity : ""} ·{" "}
                        {data.people.find((p) => p.id === i.assignee_id)
                          ?.name ?? "Cùng làm"}{" "}
                        {i.due_date}{" "}
                        {i.due_date &&
                          i.due_date < data.today &&
                          !i.is_done &&
                          " · Quá hạn"}{" "}
                        {i.notes}
                      </p>
                      {editable && (
                        <div className={styles.actions}>
                          <button
                            className={styles.btn}
                            onClick={() => setEditing(i)}
                          >
                            Sửa mục
                          </button>
                          <button
                            className={styles.btn}
                            onClick={() =>
                              save({ ...fields, op: "item.remove" })
                            }
                          >
                            Xóa mục
                          </button>
                        </div>
                      )}
                      {editable && editing?.id === i.id && (
                        <Entry
                          {...props}
                          list={list}
                          item={editing}
                          close={() => setEditing(undefined)}
                        />
                      )}
                    </>
                  )}
                </div>
              );
            })}
            {editable && <Entry {...props} list={list} />}
          </section>
        );
      })}
    </>
  );
}
