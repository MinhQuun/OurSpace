import { LinkedProgress } from "@/modules/budget-savings/linked-progress";
import { InspirationBoard } from "../inspiration/board";
import { CalendarControl } from "./calendar";
import { LinkedFields, linkedLabel } from "./linked";
import { useState, type FormEvent } from "react";
import { canEdit, type Item, type Save } from "../model";
import styles from "../workspace.module.css";
import InteractionPanel from "@/modules/couple-interaction/features/panel/interaction-panel";
import {
  canConfirmGoal,
  checklistSummary,
  confirmedRole,
  confirmationModes,
  localDate,
  methods,
  milestoneStatuses,
  overdue,
  parseNumber,
  progress,
  states,
  taskStatuses,
  type Achievement,
  type Goal,
  type Task,
} from "./model";

function numberField(value: string) {
  const parsed = parseNumber(value);
  return parsed !== null && Number.isNaN(parsed) ? value : parsed;
}

function metricLabel(metric: Goal["metric"]) {
  if (metric === "places") return "Số địa điểm khác nhau";
  if (metric === "visits") return "Số lần ghé thăm";
  if (metric === "trip") return "Trạng thái chuyến đi";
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
    if (!goal.linked || goal.linked.unavailable)
      return <span>Nguồn không khả dụng</span>;
    const value = progress(goal.linked.value, goal.target);
    if (goal.metric === "trip") return <span>{linkedLabel(goal)}</span>;
    return (
      <span>
        {value
          ? `${value.label} · ${metricLabel(goal.metric)}`
          : `${goal.linked.value} · ${metricLabel(goal.metric)}`}
      </span>
    );
  }
  const summary = checklistSummary(goal);
  return (
    <span>
      {summary
        ? `${summary.done}/${summary.eligible} công việc`
        : "Chưa có công việc để tính tiến độ"}
    </span>
  );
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
        const preserveSource =
          !creating &&
          goal?.method === "linked" &&
          method === "linked" &&
          text("metric") === goal.metric &&
          (text("sourceId") === "missing" || !!text("sourcePending"));
        if (
          !preserveSource &&
          (text("sourcePending") || text("sourceId") === "missing")
        ) {
          setInvalid("Hãy kiểm tra nguồn liên kết trước khi lưu.");
          return;
        }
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
          ...(preserveSource
            ? {}
            : {
                sourceId: method === "linked" ? text("sourceId") || null : null,
              }),
          metric: method === "linked" ? text("metric") || null : null,
          from: method === "linked" ? text("from") || null : null,
          until: method === "linked" ? text("until") || null : null,
          deadline: text("deadline") || null,
          participant: method === "linked" ? text("participant") : "visible",
          confirmationMode: text("confirmationMode") || "owner",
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
        <label>
          Cách xác nhận hoàn thành
          <select
            name="confirmationMode"
            defaultValue={goal?.confirmation_mode ?? "owner"}
          >
            {Object.entries(confirmationModes).map(([value, label]) => (
              <option key={value} value={value}>
                {label}
              </option>
            ))}
          </select>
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
      {method === "linked" && <LinkedFields goal={goal} />}
      {method === "checklist" && (
        <p>
          Tiến độ checklist được tính từ Task hợp lệ trong phạm vi mục tiêu.
          Thêm Task sau khi lưu mục tiêu.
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

function assigneeChoices(item: Item) {
  const choices = new Map<string, string>();
  if (item.ownerId) choices.set(item.ownerId, "Chủ mục tiêu");
  if (
    item.grant?.recipientId &&
    ["editor", "contributor"].includes(item.grant.role)
  )
    choices.set(item.grant.recipientId, item.grant.recipientName);
  if (item.role === "editor" && item.actorId) choices.set(item.actorId, "Bạn");
  return [...choices.entries()];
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
  const unfinished = !["completed", "cancelled"].includes(goal.state);
  const editable = canEdit(item) && unfinished;
  const contributor =
    unfinished && item.role === "contributor" && !item.archived && !item.frozen;
  const owner = item.role === "owner" && canEdit(item);
  const [current, setCurrent] = useState(
    goal.current_value == null ? "" : String(goal.current_value),
  );
  const [editingTask, setEditingTask] = useState<string>();
  const [removingMilestone, setRemovingMilestone] = useState<string>();
  const late = overdue(goal, localDate());
  const numeric = progress(goal.current_value, goal.target);
  const checklist = checklistSummary(goal);
  const milestones = [...(goal.milestones ?? [])].sort(
    (a, b) => a.position - b.position,
  );
  const tasks = [...(goal.tasks ?? [])].sort(
    (a, b) =>
      (a.milestoneId ?? "").localeCompare(b.milestoneId ?? "") ||
      a.position - b.position,
  );
  const [milestoneLimit, setMilestoneLimit] = useState(20);
  const [taskLimits, setTaskLimits] = useState<Record<string, number>>({});
  const grouped = new Map<string, Task[]>();
  for (const task of tasks) {
    const key = task.milestoneId ?? "direct";
    const group = grouped.get(key) ?? [];
    group.push(task);
    grouped.set(key, group);
  }
  const direct = grouped.get("direct") ?? [];
  const choices = assigneeChoices(item);
  const ready = !!goal.ready && goal.state === "active";
  const confirmable = canConfirmGoal(item, goal);
  const myRole = item.role === "owner" ? "owner" : "partner";
  const alreadyConfirmed = confirmedRole(goal, myRole);

  function reorderMilestones(index: number, direction: -1 | 1) {
    const next = milestones.map((milestone) => milestone.id);
    const other = index + direction;
    if (other < 0 || other >= next.length) return;
    [next[index], next[other]] = [next[other], next[index]];
    void save({ op: "milestone.reorder", ids: next });
  }
  function reorderTasks(group: Task[], index: number, direction: -1 | 1) {
    const next = group.map((task) => task.id);
    const other = index + direction;
    if (other < 0 || other >= next.length) return;
    [next[index], next[other]] = [next[other], next[index]];
    void save({
      op: "task.reorder",
      milestone: group[0]?.milestoneId ?? null,
      ids: next,
    });
  }
  function renderGroup(key: string, group: Task[]) {
    const limit = taskLimits[key] ?? 20;
    return (
      <>
        <ul className={styles.stack}>
          {group
            .slice(0, limit)
            .map((task, index) => renderTask(task, group, index))}
        </ul>
        {group.length > limit && (
          <button
            type="button"
            onClick={() =>
              setTaskLimits((limits) => ({ ...limits, [key]: limit + 20 }))
            }
          >
            Xem thêm công việc ({limit}/{group.length})
          </button>
        )}
      </>
    );
  }
  function renderTask(task: Task, group: Task[], index: number) {
    return (
      <li key={task.id} className={styles.card}>
        <strong>{task.title}</strong>
        <span>
          {taskStatuses[task.status]} ·{" "}
          {task.completedBy ? "có người cập nhật" : "chưa cập nhật"}
          {task.outOfScope ? " · ngoài phạm vi" : ""}
          {task.dueDate ? ` · hạn ${task.dueDate}` : ""}
          {task.assignees.length
            ? " · giao cho " + task.assignees.map((p) => p.name).join(", ")
            : " · chưa giao"}
        </span>
        {task.notes && <span>{task.notes}</span>}
        <div className={styles.row}>
          {(editable || (contributor && task.assignedToMe)) &&
            task.status === "todo" && (
              <button
                type="button"
                onClick={() =>
                  save({
                    op: "task.status",
                    task: task.id,
                    status: "in_progress",
                  })
                }
              >
                Bắt đầu {task.title}
              </button>
            )}
          {(editable || (contributor && task.assignedToMe)) &&
            !["done", "cancelled"].includes(task.status) && (
              <button
                type="button"
                onClick={() =>
                  save({ op: "task.status", task: task.id, status: "done" })
                }
              >
                Hoàn thành {task.title}
              </button>
            )}
          {editable &&
            task.status !== "done" &&
            task.status !== "cancelled" && (
              <button
                type="button"
                onClick={() =>
                  save({ op: "task.status", task: task.id, status: "skipped" })
                }
              >
                Bỏ qua {task.title}
              </button>
            )}
          {owner && task.status !== "done" && task.status !== "cancelled" && (
            <button
              type="button"
              onClick={() =>
                save({
                  op: "task.status",
                  task: task.id,
                  status: "skipped",
                  outOfScope: true,
                })
              }
            >
              Ngoài phạm vi {task.title}
            </button>
          )}
          {editable && task.status !== "cancelled" && (
            <button
              type="button"
              onClick={() =>
                save({ op: "task.status", task: task.id, status: "cancelled" })
              }
            >
              Hủy {task.title}
            </button>
          )}
          {task.status === "done" &&
            (editable || (contributor && task.assignedToMe)) && (
              <button
                type="button"
                onClick={() =>
                  save({
                    op: "task.status",
                    task: task.id,
                    status: "todo",
                    reason: "Hoàn tác hoàn thành",
                  })
                }
              >
                Hoàn tác {task.title}
              </button>
            )}
          {editable && (
            <>
              <button
                type="button"
                disabled={index === 0}
                onClick={() => reorderTasks(group, index, -1)}
              >
                Lên {task.title}
              </button>
              <button
                type="button"
                disabled={index === group.length - 1}
                onClick={() => reorderTasks(group, index, 1)}
              >
                Xuống {task.title}
              </button>
              <button
                type="button"
                onClick={() =>
                  setEditingTask(editingTask === task.id ? undefined : task.id)
                }
              >
                Sửa {task.title}
              </button>
              <button
                type="button"
                onClick={() => {
                  if (confirm("Xóa công việc này?"))
                    void save({ op: "task.delete", task: task.id });
                }}
              >
                Xóa {task.title}
              </button>
            </>
          )}
        </div>
        {editingTask === task.id && editable && (
          <form
            onSubmit={(event) => {
              event.preventDefault();
              const data = new FormData(event.currentTarget);
              const text = (name: string) =>
                String(data.get(name) ?? "").trim();
              void save({
                op: "task.edit",
                task: task.id,
                title: text("title"),
                notes: text("notes"),
                due: text("due") || null,
                description: text("description"),
                priority: text("priority"),
                milestone: text("milestone") || null,
                assignees: data
                  .getAll("assignees")
                  .map((value) => String(value)),
              });
            }}
          >
            <label>
              Tên công việc
              <input name="title" defaultValue={task.title} />
            </label>
            <label>
              Mô tả công việc
              <input name="description" defaultValue={task.description} />
            </label>
            <label>
              Ưu tiên công việc
              <input name="priority" defaultValue={task.priority} />
            </label>
            <label>
              Ghi chú công việc
              <input name="notes" defaultValue={task.notes} />
            </label>
            <div className={styles.grid}>
              <label>
                Hạn công việc
                <input
                  type="date"
                  name="due"
                  defaultValue={task.dueDate ?? ""}
                />
              </label>
              <label>
                Mốc công việc
                <select name="milestone" defaultValue={task.milestoneId ?? ""}>
                  <option value="">Không thuộc mốc</option>
                  {milestones.map((milestone) => (
                    <option key={milestone.id} value={milestone.id}>
                      {milestone.title}
                    </option>
                  ))}
                </select>
              </label>
            </div>
            <fieldset>
              <legend>Người phụ trách {task.title}</legend>
              {choices.map(([id, name]) => (
                <label key={id} className={styles.check}>
                  <input
                    type="checkbox"
                    name="assignees"
                    value={id}
                    defaultChecked={task.assignees.some((p) => p.id === id)}
                  />
                  {name}
                </label>
              ))}
            </fieldset>
            <button className={styles.primary}>Lưu công việc</button>
          </form>
        )}
      </li>
    );
  }

  return (
    <section>
      <p>
        {states[goal.state]} · {methods[goal.method]} · phiên bản định nghĩa{" "}
        {goal.definition} · {confirmationModes[goal.confirmation_mode]}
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
            <p>
              Đã đạt chỉ tiêu. Cần xác nhận hoàn thành theo quy tắc mục tiêu.
            </p>
          )}
        </>
      )}
      {goal.method === "outcome" && (
        <p>
          {goal.state === "completed"
            ? "Kết quả đã được xác nhận."
            : goal.outcome_met
              ? "Kết quả đã được đánh dấu đạt; cần xác nhận hoàn thành."
              : "Kết quả chưa đạt hoặc chưa được xác nhận."}
        </p>
      )}
      {goal.method === "checklist" && (
        <>
          <p>
            {checklist
              ? `Tiến độ: ${checklist.done}/${checklist.eligible} công việc`
              : "Chưa có công việc để tính tiến độ."}
          </p>
          {checklist && (
            <progress
              aria-label="Tiến độ danh sách công việc"
              max={100}
              value={checklist.percent ?? 0}
            />
          )}
          <p>
            Tổng {goal.checklist?.total ?? 0} · Đang làm{" "}
            {goal.checklist?.inProgress ?? 0} · Bỏ qua{" "}
            {goal.checklist?.skipped ?? 0} · Đã hủy{" "}
            {goal.checklist?.cancelled ?? 0}
            {goal.checklist?.outOfScope
              ? ` · Ngoài phạm vi ${goal.checklist.outOfScope}`
              : ""}
          </p>
        </>
      )}
      {goal.method === "linked" && (
        <p>
          {goal.linked?.name && goal.metric !== "trip" && (
            <>{goal.linked.name} · </>
          )}
          {goal.linked && !goal.linked.unavailable
            ? `${linkedLabel(
                goal,
              )} · ${metricLabel(goal.metric)} · nguồn ${goal.linked.source} · cập nhật ${new Date(
                goal.linked.checked,
              ).toLocaleString("vi")}`
            : "Chưa cập nhật được từ nguồn liên kết hoặc không có quyền xem nguồn. Không hiển thị số liệu như đã đồng bộ."}
        </p>
      )}
      {goal.deadline_date ? (
        <p>Hạn: {goal.deadline_date}</p>
      ) : (
        <p>Không đặt hạn.</p>
      )}
      <CalendarControl
        item={item}
        save={save}
        owner={owner}
        due={goal.deadline_date}
      />
      {goal.criteria && <p>Tiêu chí: {goal.criteria}</p>}

      {goal.state === "active" && (
        <div>
          {ready && (
            <p>
              Đủ điều kiện xác nhận hoàn thành.{" "}
              {alreadyConfirmed
                ? "Bạn đã xác nhận phiên bản định nghĩa này."
                : "Cần xác nhận theo quy tắc mục tiêu."}
            </p>
          )}
          {confirmable && !alreadyConfirmed && (
            <button
              className={styles.primary}
              type="button"
              onClick={() => save({ op: "goal.confirm" })}
            >
              Xác nhận hoàn thành
            </button>
          )}
          {goal.confirmation_mode === "both" && (
            <p>
              Đã xác nhận:{" "}
              {(goal.confirmations ?? [])
                .filter((entry) => entry.definition === goal.definition)
                .map((entry) =>
                  entry.role === "owner" ? "Chủ mục tiêu" : entry.name,
                )
                .join(", ") || "chưa có ai"}
            </p>
          )}
        </div>
      )}

      {owner && goal.state === "completed" && (
        <form
          onSubmit={(event) => {
            event.preventDefault();
            const data = new FormData(event.currentTarget);
            const text = (name: string) => String(data.get(name) ?? "").trim();
            const fields: Record<string, unknown> = {
              op: "goal.reopen",
              reason: text("reason"),
            };
            if (goal.method === "numeric" || goal.method === "linked") {
              fields.target =
                goal.metric === "trip" ? 1 : numberField(text("target"));
            } else if (text("criteria")) {
              fields.criteria = text("criteria");
            }
            if (data.get("deadline")) fields.deadline = text("deadline");
            void save(fields);
          }}
        >
          <h3>Mở lại / Gia hạn mục tiêu</h3>
          <p>
            Mở lại tăng phiên bản định nghĩa và giữ toàn bộ thành tựu, xác nhận
            cũ trong lịch sử.
          </p>
          {(goal.method === "numeric" ||
            (goal.method === "linked" && goal.metric !== "trip")) && (
            <label>
              Mục tiêu mới
              <input
                inputMode="decimal"
                name="target"
                defaultValue={goal.target ?? ""}
              />
            </label>
          )}
          {(goal.method === "outcome" || goal.method === "checklist") && (
            <label>
              Tiêu chí mới (tùy chọn)
              <textarea name="criteria" defaultValue={goal.criteria} />
            </label>
          )}
          <label>
            Hạn mới (tùy chọn)
            <input
              type="date"
              name="deadline"
              defaultValue={goal.deadline_date ?? ""}
            />
          </label>
          <label>
            Lý do mở lại
            <input name="reason" />
          </label>
          <button className={styles.primary}>Mở lại mục tiêu</button>
        </form>
      )}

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
      {owner && editable && (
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

      <section>
        <h3>Mốc và công việc</h3>
        {!milestones.length && <p>Chưa có mốc nào.</p>}
        {milestones.slice(0, milestoneLimit).map((milestone, index) => {
          const group = grouped.get(milestone.id) ?? [];
          return (
            <div key={milestone.id} className={styles.panel}>
              <h4>
                {milestone.title} · {milestoneStatuses[milestone.status]}
              </h4>
              {milestone.criteria && <p>Tiêu chí mốc: {milestone.criteria}</p>}
              <CalendarControl
                item={item}
                save={save}
                owner={owner}
                due={milestone.dueDate}
                milestone={milestone.id}
              />
              {milestone.dueDate && <p>Hạn mốc: {milestone.dueDate}</p>}
              {editable && (
                <details>
                  <summary>Sửa mốc {milestone.title}</summary>
                  <form
                    onSubmit={(e) => {
                      e.preventDefault();
                      const data = Object.fromEntries(
                        new FormData(e.currentTarget),
                      );
                      void save({
                        op: "milestone.edit",
                        milestone: milestone.id,
                        ...data,
                      });
                    }}
                  >
                    <label>
                      Tên mốc mới
                      <input
                        name="title"
                        required
                        defaultValue={milestone.title}
                      />
                    </label>
                    <label>
                      Tiêu chí mới
                      <input
                        name="criteria"
                        defaultValue={milestone.criteria}
                      />
                    </label>
                    <label>
                      Ngày dự kiến
                      <input
                        name="due"
                        type="date"
                        defaultValue={milestone.dueDate ?? ""}
                      />
                    </label>
                    <label>
                      Trạng thái mốc
                      <select name="status" defaultValue={milestone.status}>
                        {Object.entries(milestoneStatuses).map(([v, l]) => (
                          <option key={v} value={v}>
                            {l}
                          </option>
                        ))}
                      </select>
                    </label>
                    <label>
                      Phụ trách mốc
                      <select
                        name="owner"
                        defaultValue={milestone.ownerId ?? ""}
                      >
                        <option value="">Chưa giao</option>
                        {choices.map(([id, name]) => (
                          <option key={id} value={id}>
                            {name}
                          </option>
                        ))}
                      </select>
                    </label>
                    <button>Lưu mốc</button>
                  </form>
                </details>
              )}
              {editable && (
                <div className={styles.row}>
                  {milestone.status === "not_started" && (
                    <button
                      type="button"
                      onClick={() =>
                        save({
                          op: "milestone.edit",
                          milestone: milestone.id,
                          status: "in_progress",
                        })
                      }
                    >
                      Bắt đầu mốc {milestone.title}
                    </button>
                  )}
                  {milestone.status !== "completed" && (
                    <button
                      type="button"
                      onClick={() =>
                        save({
                          op: "milestone.edit",
                          milestone: milestone.id,
                          status: "completed",
                        })
                      }
                    >
                      Hoàn thành mốc {milestone.title}
                    </button>
                  )}
                  <button
                    type="button"
                    disabled={index === 0}
                    onClick={() => reorderMilestones(index, -1)}
                  >
                    Lên mốc {milestone.title}
                  </button>
                  <button
                    type="button"
                    disabled={index === milestones.length - 1}
                    onClick={() => reorderMilestones(index, 1)}
                  >
                    Xuống mốc {milestone.title}
                  </button>
                  <button
                    type="button"
                    onClick={() =>
                      setRemovingMilestone(
                        removingMilestone === milestone.id
                          ? undefined
                          : milestone.id,
                      )
                    }
                  >
                    Xóa mốc {milestone.title}
                  </button>
                </div>
              )}
              {editable && removingMilestone === milestone.id && (
                <form
                  onSubmit={(event) => {
                    event.preventDefault();
                    const data = new FormData(event.currentTarget);
                    const taskAction = String(
                      data.get("taskAction") ?? "detach",
                    );
                    void save({
                      op: "milestone.delete",
                      milestone: milestone.id,
                      taskAction: group.length ? taskAction : undefined,
                      moveTo:
                        taskAction === "move"
                          ? String(data.get("moveTo") ?? "")
                          : undefined,
                    });
                  }}
                >
                  {group.length > 0 && (
                    <>
                      <p>
                        Mốc còn {group.length} công việc. Hãy chọn cách xử lý.
                      </p>
                      <label>
                        Xử lý công việc trong mốc
                        <select name="taskAction" defaultValue="detach">
                          <option value="detach">
                            Chuyển lên trực tiếp dưới mục tiêu
                          </option>
                          <option value="move">Chuyển sang mốc khác</option>
                          <option value="delete">Xóa cùng mốc</option>
                        </select>
                      </label>
                      <label>
                        Chuyển đến mốc
                        <select name="moveTo">
                          {milestones
                            .filter(
                              (candidate) => candidate.id !== milestone.id,
                            )
                            .map((candidate) => (
                              <option key={candidate.id} value={candidate.id}>
                                {candidate.title}
                              </option>
                            ))}
                        </select>
                      </label>
                    </>
                  )}
                  <button>Xác nhận xóa mốc</button>
                </form>
              )}
              {group.length ? (
                renderGroup(milestone.id, group)
              ) : (
                <p>Mốc chưa có công việc.</p>
              )}
            </div>
          );
        })}
        {milestones.length > milestoneLimit && (
          <button
            type="button"
            onClick={() => setMilestoneLimit(milestoneLimit + 20)}
          >
            Xem thêm mốc
          </button>
        )}
        {editable && (
          <div className={styles.grid}>
            <form
              className={styles.panel}
              onSubmit={(event) => {
                event.preventDefault();
                const data = new FormData(event.currentTarget);
                const text = (name: string) =>
                  String(data.get(name) ?? "").trim();
                void save({
                  op: "milestone.create",
                  title: text("title"),
                  criteria: text("criteria"),
                  due: text("due") || null,
                });
              }}
            >
              <h4>Thêm mốc</h4>
              <label>
                Tên mốc
                <input name="title" />
              </label>
              <label>
                Tiêu chí mốc
                <input name="criteria" />
              </label>
              <label>
                Hạn mốc
                <input type="date" name="due" />
              </label>
              <button className={styles.primary}>Thêm mốc</button>
            </form>
          </div>
        )}
        <h4>Công việc trực tiếp</h4>
        {direct.length ? (
          renderGroup("direct", direct)
        ) : (
          <p>Chưa có công việc trực tiếp.</p>
        )}
        {editable && (
          <details>
            <summary>Thêm công việc</summary>
            <form
              onSubmit={(event) => {
                event.preventDefault();
                const data = new FormData(event.currentTarget);
                const text = (name: string) =>
                  String(data.get(name) ?? "").trim();
                void save({
                  op: "task.create",
                  title: text("title"),
                  notes: text("notes"),
                  description: text("description"),
                  priority: text("priority"),
                  due: text("due") || null,
                  milestone: text("milestone") || null,
                  assignees: data
                    .getAll("assignees")
                    .map((value) => String(value)),
                });
              }}
            >
              <label>
                Tên công việc
                <input name="title" />
              </label>
              <label>
                Ghi chú
                <input name="notes" />
              </label>
              <label>
                Mô tả công việc
                <input name="description" />
              </label>
              <label>
                Ưu tiên công việc
                <input name="priority" />
              </label>
              <div className={styles.grid}>
                <label>
                  Hạn công việc
                  <input type="date" name="due" />
                </label>
                <label>
                  Thuộc mốc
                  <select name="milestone">
                    <option value="">Không thuộc mốc</option>
                    {milestones.map((milestone) => (
                      <option key={milestone.id} value={milestone.id}>
                        {milestone.title}
                      </option>
                    ))}
                  </select>
                </label>
              </div>
              <fieldset>
                <legend>Người phụ trách</legend>
                {choices.map(([id, name]) => (
                  <label key={id} className={styles.check}>
                    <input type="checkbox" name="assignees" value={id} />
                    {name}
                  </label>
                ))}
              </fieldset>
              <button className={styles.primary}>Thêm công việc</button>
            </form>
          </details>
        )}
      </section>

      <section>
        <h3>Thành tựu</h3>
        {!item.achievements?.length && <p>Chưa có thành tựu nào.</p>}
        {item.achievements?.map((achievement: Achievement) => (
          <div key={achievement.id} className={styles.panel}>
            <strong>{achievement.title}</strong>
            <InspirationBoard
              item={item}
              save={save}
              evidence={achievement.id}
            />
            <p>
              Ngày đạt {achievement.achievedOn}
              {achievement.goalDefinition
                ? ` · phiên bản định nghĩa ${achievement.goalDefinition}`
                : ""}
              {achievement.method
                ? ` · ${methods[achievement.method as Goal["method"]] ?? achievement.method}`
                : ""}
            </p>
            {achievement.method === "numeric" && (
              <p>
                Kết quả đã đạt · {String(achievement.condition.current)}/
                {String(achievement.condition.target)}{" "}
                {String(achievement.condition.unit)}
              </p>
            )}
            {achievement.note && <p>{achievement.note}</p>}
            {canEdit(item) && (
              <button
                type="button"
                onClick={() =>
                  save({
                    op: "achievement.delete",
                    achievement: achievement.id,
                  })
                }
              >
                Xóa thành tựu {achievement.title}
              </button>
            )}
            <InteractionPanel
              key={`m09-achievement-${achievement.id}`}
              sourceModule="M06"
              targetType="achievement"
              targetId={achievement.id}
              defaultExpanded={false}
            />
          </div>
        ))}
        {canEdit(item) && goal.state === "completed" && (
          <form
            onSubmit={(event) => {
              event.preventDefault();
              const data = new FormData(event.currentTarget);
              const text = (name: string) =>
                String(data.get(name) ?? "").trim();
              void save({
                op: "achievement.create",
                achievedOn: text("achievedOn"),
                title: text("title"),
                note: text("note"),
              });
            }}
          >
            <h4>Tạo thành tựu</h4>
            <div className={styles.grid}>
              <label>
                Ngày đạt
                <input type="date" name="achievedOn" required />
              </label>
              <label>
                Tên thành tựu
                <input name="title" />
              </label>
            </div>
            <label>
              Ghi chú thành tựu
              <input name="note" />
            </label>
            <button className={styles.primary}>Lưu thành tựu</button>
          </form>
        )}
      </section>

      <LinkedProgress key={item.id} source={item.id} owner={owner} />

      <h3>Ước muốn nguồn</h3>
      {!item.sourceIds?.length && <p>Chưa liên kết ước muốn nào.</p>}
      {item.sourceIds?.map((id) => {
        const wish = items.find(
          (candidate) => candidate.id === id && !candidate.deleted,
        );
        return wish ? (
          <button key={id} type="button" onClick={() => open(id)}>
            {wish.title}
          </button>
        ) : null;
      })}
      <InteractionPanel
        key={`m09-goal-${item.id}`}
        sourceModule="M06"
        targetType="goal"
        targetId={item.id}
        defaultExpanded={false}
        disclaimer="Cảm xúc và bình luận không thay đổi tiến độ, không tạo công việc hay xác nhận hoàn thành mục tiêu."
      />
    </section>
  );
}

export function AchievementsSection({
  item,
  save,
}: {
  item: Item;
  save: Save;
}) {
  function submit(event: FormEvent<HTMLFormElement>) {
    event.preventDefault();
    const data = new FormData(event.currentTarget);
    const text = (name: string) => String(data.get(name) ?? "").trim();
    void save({
      op: "achievement.create",
      achievedOn: text("achievedOn"),
      title: text("title"),
      note: text("note"),
    });
  }
  return (
    <section>
      <h3>Thành tựu</h3>
      {!item.achievements?.length && <p>Chưa có thành tựu nào.</p>}
      {item.achievements?.map((achievement) => (
        <div key={achievement.id} className={styles.panel}>
          <strong>{achievement.title}</strong>
          <InspirationBoard item={item} save={save} evidence={achievement.id} />
          <p>
            Ngày đạt {achievement.achievedOn}
            {achievement.note ? ` · ${achievement.note}` : ""}
          </p>
          {canEdit(item) && (
            <button
              type="button"
              onClick={() =>
                save({
                  op: "achievement.delete",
                  achievement: achievement.id,
                })
              }
            >
              Xóa thành tựu {achievement.title}
            </button>
          )}
          <InteractionPanel
            key={`m09-wish-achievement-${achievement.id}`}
            sourceModule="M06"
            targetType="achievement"
            targetId={achievement.id}
            defaultExpanded={false}
          />
        </div>
      ))}
      {canEdit(item) && item.status === "fulfilled" && (
        <form onSubmit={submit}>
          <h4>Tạo thành tựu</h4>
          <div className={styles.grid}>
            <label>
              Ngày đạt
              <input type="date" name="achievedOn" required />
            </label>
            <label>
              Tên thành tựu
              <input name="title" />
            </label>
          </div>
          <label>
            Ghi chú thành tựu
            <input name="note" />
          </label>
          <button className={styles.primary}>Lưu thành tựu</button>
        </form>
      )}
    </section>
  );
}
