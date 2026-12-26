import { useState } from "react";
import { canEdit, type Item, type Save } from "../model";
import styles from "../workspace.module.css";
import {
  localDate,
  methods,
  overdue,
  parseNumber,
  progress,
  states,
  type Goal,
} from "./model";

function numberField(value: string) {
  const parsed = parseNumber(value);
  return parsed !== null && Number.isNaN(parsed) ? value : parsed;
}

function metricLabel(metric: Goal["metric"]) {
  if (metric === "places") return "Số địa điểm khác nhau";
  if (metric === "visits") return "Số lần ghé thăm";
  return "Chưa chọn phép đo";
}

export function GoalSummary({ goal }: { goal: Goal }) {
  if (goal.method === "numeric") {
    const value = progress(goal.current_value, goal.target);
    return (
      <span>
        {value
          ? `${value.label} ${goal.unit ?? ""}${value.ready ? " · Đã đạt chỉ tiêu" : ""}`
          : "Chưa có tiến độ"}
      </span>
    );
  }
  if (goal.method === "outcome") {
    return (
      <span>{goal.outcome_met ? "Đã đạt kết quả" : "Chưa đạt kết quả"}</span>
    );
  }
  if (goal.method === "linked") {
    if (!goal.linked) return <span>Chưa có dữ liệu nguồn</span>;
    const value = progress(goal.linked.value, goal.target);
    return (
      <span>
        {value
          ? `${value.label} · ${metricLabel(goal.metric)}`
          : `${goal.linked.value} · ${metricLabel(goal.metric)}`}
      </span>
    );
  }
  return <span>{goal.criteria || "Chưa có tiêu chí"}</span>;
}

export function GoalForm({
  item,
  items,
  save,
  cancel,
}: {
  item?: Item;
  items: Item[];
  save: Save;
  cancel: () => void;
}) {
  const creating = item?.kind !== "goal";
  const goal = item?.goal;
  const converting = item?.kind === "wish";
  const [title, setTitle] = useState(item?.title ?? "");
  const [method, setMethod] = useState<Goal["method"]>(
    goal?.method ?? "numeric",
  );
  const [invalid, setInvalid] = useState("");
  const linkedGoals = converting
    ? items.filter(
        (candidate) =>
          !candidate.deleted &&
          candidate.goal &&
          candidate.sourceIds?.includes(item.id),
      )
    : [];
  const canUpdateWish = converting && canEdit(item);
  return (
    <form
      className={styles.panel}
      onSubmit={async (event) => {
        event.preventDefault();
        const trimmed = title.trim();
        if (!trimmed) {
          setInvalid("Cần nhập tên mục tiêu.");
          return;
        }
        const data = new FormData(event.currentTarget);
        const text = (name: string) => String(data.get(name) ?? "").trim();
        const target =
          method === "numeric" || method === "linked"
            ? numberField(text("target"))
            : null;
        const current =
          creating || method === "numeric"
            ? numberField(text("current"))
            : null;
        const fields: Record<string, unknown> = {
          op: creating ? "goal.create" : "goal.edit",
          title: trimmed,
          description: text("description"),
          method,
          criteria: text("criteria"),
          target,
          unit: method === "numeric" ? text("unit") : null,
          current,
          metric: method === "linked" ? text("metric") || null : null,
          from: method === "linked" ? text("from") || null : null,
          until: method === "linked" ? text("until") || null : null,
          deadline: text("deadline") || null,
          participant: method === "linked" ? text("participant") : "visible",
          activate: data.get("activate") === "on",
          acceptChange: data.get("acceptChange") === "on",
          reason: text("reason"),
        };
        if (converting) {
          fields.wish = item.id;
          fields.wishVersion = item.version;
          fields.plan = canUpdateWish && data.get("plan") === "on";
          fields.another = data.get("another") === "on";
        }
        const saved = await save(fields);
        if (!saved) setInvalid("");
      }}
    >
      <h2>
        {creating
          ? converting
            ? "Tạo mục tiêu từ ước muốn"
            : "Tạo mục tiêu"
          : "Chỉnh sửa mục tiêu"}
      </h2>
      {creating && (
        <p>Mục tiêu mới mặc định riêng tư. Ước muốn gốc không bị thay thế.</p>
      )}
      <label>
        Tên mục tiêu
        <input
          autoFocus
          aria-invalid={!!invalid}
          name="title"
          value={title}
          onChange={(event) => {
            setTitle(event.target.value);
            setInvalid("");
          }}
        />
      </label>
      {invalid && <p role="alert">{invalid}</p>}
      <label>
        Mô tả
        <textarea name="description" defaultValue={item?.description} />
      </label>
      <div className={styles.grid}>
        <label>
          Phương pháp đo
          <select
            name="method"
            value={method}
            onChange={(event) =>
              setMethod(event.target.value as Goal["method"])
            }
          >
            {Object.entries(methods).map(([value, label]) => (
              <option key={value} value={value}>
                {label}
              </option>
            ))}
          </select>
        </label>
        <label>
          Hạn mục tiêu (tùy chọn)
          <input
            type="date"
            name="deadline"
            defaultValue={goal?.deadline_date ?? ""}
          />
        </label>
      </div>
      {(method === "numeric" ||
        method === "outcome" ||
        method === "checklist") && (
        <label>
          Tiêu chí hoàn thành
          <textarea name="criteria" defaultValue={goal?.criteria ?? ""} />
        </label>
      )}
      {method === "numeric" && (
        <div className={styles.grid}>
          <label>
            Mục tiêu
            <input
              inputMode="decimal"
              name="target"
              defaultValue={goal?.target ?? ""}
            />
          </label>
          <label>
            Đơn vị đo
            <input name="unit" defaultValue={goal?.unit ?? ""} />
          </label>
          <label>
            Giá trị hiện tại
            <input
              inputMode="decimal"
              name="current"
              defaultValue={goal?.current_value ?? ""}
            />
          </label>
        </div>
      )}
      {method === "linked" && (
        <>
          <div className={styles.grid}>
            <label>
              Nguồn dữ liệu
              <select name="metric" defaultValue={goal?.metric ?? "places"}>
                <option value="places">Địa điểm khác nhau (M03)</option>
                <option value="visits">Số lần ghé thăm (M03)</option>
              </select>
            </label>
            <label>
              Mục tiêu
              <input
                inputMode="decimal"
                name="target"
                defaultValue={goal?.target ?? ""}
              />
            </label>
            <label>
              Từ ngày
              <input
                type="date"
                name="from"
                defaultValue={goal?.from_date ?? ""}
              />
            </label>
            <label>
              Đến ngày
              <input
                type="date"
                name="until"
                defaultValue={goal?.until_date ?? ""}
              />
            </label>
            <label>
              Phạm vi người tham gia
              <select
                name="participant"
                defaultValue={goal?.participant ?? "visible"}
              >
                <option value="visible">Mọi dữ liệu được phép xem</option>
                <option value="owner">Chỉ người tham gia xác nhận</option>
              </select>
            </label>
          </div>
          <p>Chỉ tính các bản ghi nguồn mà tài khoản hiện tại được phép đọc.</p>
        </>
      )}
      {method === "checklist" && (
        <p>
          Tiến độ checklist được tính từ Task hợp lệ trong phạm vi mục tiêu. Thêm
          Task sau khi lưu mục tiêu.
        </p>
      )}
      {goal && goal.state !== "draft" && (
        <label className={styles.check}>
          <input type="checkbox" name="acceptChange" />
          Tôi hiểu thay đổi định nghĩa sẽ tăng phiên bản và không tự hoàn thành
          mục tiêu
        </label>
      )}
      {(creating || goal?.state === "draft") && (
        <label className={styles.check}>
          <input type="checkbox" name="activate" />
          Kích hoạt ngay sau khi lưu
        </label>
      )}
      {converting && (
        <fieldset>
          {canUpdateWish && (
            <label className={styles.check}>
              <input type="checkbox" name="plan" />
              Chuyển ước muốn sang trạng thái Đã lên kế hoạch
            </label>
          )}
          {linkedGoals.length > 0 && (
            <label className={styles.check}>
              <input type="checkbox" name="another" />
              Vẫn tạo thêm mục tiêu khác (hiện đã có {linkedGoals.length} mục
              tiêu liên kết)
            </label>
          )}
        </fieldset>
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

export function GoalPanel({
  item,
  goal,
  save,
  items,
  open,
}: {
  item: Item;
  goal: Goal;
  save: Save;
  items: Item[];
  open: (id: string) => void;
}) {
  const editable = canEdit(item);
  const [current, setCurrent] = useState(
    goal.current_value == null ? "" : String(goal.current_value),
  );
  const late = overdue(goal, localDate());
  const numeric = progress(goal.current_value, goal.target);
  return (
    <section>
      <p>
        {states[goal.state]} · {methods[goal.method]} · phiên bản định nghĩa{" "}
        {goal.definition}
      </p>
      {late && (
        <p>Quá hạn dự kiến. Mục tiêu vẫn đang thực hiện, không tự thất bại.</p>
      )}
      {goal.method === "numeric" && (
        <>
          <p>
            Tiến độ:{" "}
            {numeric
              ? `${numeric.label} ${goal.unit ?? ""}`
              : "Chưa có tiến độ"}
          </p>
          {numeric && (
            <progress
              aria-label="Tiến độ mục tiêu"
              max={100}
              value={numeric.percent}
            />
          )}
          {numeric?.ready && goal.state === "active" && (
            <p>Đã đạt chỉ tiêu. Cần xác nhận hoàn thành theo quy tắc mục tiêu.</p>
          )}
        </>
      )}
      {goal.method === "outcome" && (
        <p>
          {goal.outcome_met
            ? "Kết quả đã được đánh dấu đạt; cần xác nhận hoàn thành."
            : "Kết quả chưa đạt hoặc chưa được xác nhận."}
        </p>
      )}
      {goal.method === "checklist" && (
        <p>Chưa có công việc để tính tiến độ.</p>
      )}
      {goal.method === "linked" && (
        <p>
          {goal.linked
            ? `${goal.linked.value}/${goal.target ?? "?"} · ${metricLabel(
                goal.metric,
              )} · nguồn ${goal.linked.source} · cập nhật ${new Date(
                goal.linked.checked,
              ).toLocaleString("vi")}`
            : "Chưa cập nhật được từ nguồn liên kết. Không hiển thị số liệu như đã đồng bộ."}
        </p>
      )}
      {goal.deadline_date ? (
        <p>Hạn: {goal.deadline_date}</p>
      ) : (
        <p>Không đặt hạn.</p>
      )}
      {goal.criteria && <p>Tiêu chí: {goal.criteria}</p>}
      {item.description && <p>{item.description}</p>}
      {editable && goal.state === "active" && goal.method === "numeric" && (
        <form
          onSubmit={(event) => {
            event.preventDefault();
            const data = new FormData(event.currentTarget);
            void save({
              op: "goal.progress",
              current: numberField(String(data.get("current") ?? "")),
              reason: String(data.get("reason") ?? ""),
            });
          }}
        >
          <div className={styles.grid}>
            <label>
              Giá trị hiện tại
              <input
                inputMode="decimal"
                name="current"
                value={current}
                onChange={(event) => setCurrent(event.target.value)}
              />
            </label>
            <label>
              Lý do (tùy chọn)
              <input name="reason" />
            </label>
          </div>
          <button className={styles.primary}>Cập nhật tiến độ</button>
        </form>
      )}
      {editable && goal.state === "active" && goal.method === "outcome" && (
        <div className={styles.row}>
          <button
            className={styles.primary}
            type="button"
            onClick={() => save({ op: "goal.progress", met: true })}
          >
            Đánh dấu đạt kết quả
          </button>
          {goal.outcome_met && (
            <button
              type="button"
              onClick={() => save({ op: "goal.progress", met: false })}
            >
              Bỏ đánh dấu kết quả
            </button>
          )}
        </div>
      )}
      {editable && (
        <div className={styles.row}>
          {goal.state === "active" && (
            <button type="button" onClick={() => save({ op: "goal.pause" })}>
              Tạm dừng
            </button>
          )}
          {goal.state === "paused" && (
            <button type="button" onClick={() => save({ op: "goal.resume" })}>
              Tiếp tục thực hiện
            </button>
          )}
          {["draft", "active", "paused"].includes(goal.state) && (
            <button type="button" onClick={() => save({ op: "goal.cancel" })}>
              Hủy mục tiêu
            </button>
          )}
        </div>
      )}
      <h3>Ước muốn nguồn</h3>
      {!item.sourceIds?.length && <p>Chưa liên kết ước muốn nào.</p>}
      {item.sourceIds?.map((id) => {
        const wish = items.find((candidate) => candidate.id === id && !candidate.deleted);
        return wish ? (
          <button key={id} type="button" onClick={() => open(id)}>
            {wish.title}
          </button>
        ) : null;
      })}
    </section>
  );
}
