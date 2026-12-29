"use client";

import { ExpenseLinks, type LinkOptions } from "./expense-links";
import { useMemo, useRef, useState } from "react";
import { displayAmount, states, type MoneySpace } from "../model";
import { computeExactSplit, type SplitMethod } from "./split";
import styles from "../workspace.module.css";
import InteractionPanel from "@/modules/couple-interaction/features/panel/interaction-panel";

export type MoneyContext = {
  actorId: string;
  partner: {
    id: string;
    spaceId: string;
    spaceState: string;
    name: string;
  } | null;
};

export type MoneyCategory = {
  id: string;
  label: string;
  isBuiltin: boolean;
  isArchived: boolean;
};

export type ExpenseParty = {
  accountId: string;
  mine: boolean;
  amount: string;
};

export type ExpenseAllocation = ExpenseParty & {
  approval: {
    decision: string;
    reason: string;
    decidedAt: string | null;
    expenseVersion: number;
  } | null;
};

export type ExpenseItem = {
  id: string;
  title: string;
  amount: string;
  netAmount: string;
  currency: string;
  spentOn: string;
  tripIds: string[];
  status: string;
  notes: string;
  spaceId: string | null;
  categoryId: string | null;
  categoryLabel: string | null;
  splitConfig: {
    participants?: { accountId: string; value?: string }[];
    remainderAssignee?: string;
  };
  splitMethod: SplitMethod;
  version: number;
  updatedAt: string;
  confirmedAt: string | null;
  owner: boolean;
  editable: boolean;
  shared: boolean;
  grantId: string | null;
  partner: { recipient: string; space: string; name: string } | null;
  receipt: { id?: string; accessible: boolean } | null;
  payments: ExpenseParty[];
  allocations: ExpenseAllocation[];
  sources: { sourceId: string; kind: string; accessible: boolean }[];
  unavailableSourceCount: number;
  duplicateWarning: boolean;
  myPendingApproval: boolean;
  history: {
    commandId: string;
    action: string;
    at: string;
    mine: boolean;
    reason: string;
  }[];
};

export const expenseStatusLabels: Record<string, string> = {
  draft: "Bản nháp",
  pending: "Chờ duyệt",
  confirmed: "Đã xác nhận",
  rejected: "Đã từ chối",
  void: "Đã hủy (Void)",
  approved: "Đã duyệt",
};

const splitLabels: Record<SplitMethod, string> = {
  equal: "Chia đều (Equal)",
  fixed: "Số tiền cố định (Fixed)",
  percentage: "Phần trăm (Percentage)",
  weighted: "Trọng số (Weighted)",
};

export function ExpensesPanel({
  options,
  context,
  categories,
  expenses,
  spaces,
  busy,
  save,
}: {
  options: LinkOptions;
  context: MoneyContext;
  categories: MoneyCategory[];
  expenses: ExpenseItem[];
  spaces: MoneySpace[];
  busy: boolean;
  save: (fields: Record<string, unknown>) => Promise<boolean>;
}) {
  const [grantEditor, setGrantEditor] = useState<Record<string, boolean>>({});
  const formRef = useRef<HTMLDetailsElement>(null);
  const [editing, setEditing] = useState<{ id: string; version: number }>();
  const [title, setTitle] = useState("");
  const [amount, setAmount] = useState("");
  const [currency, setCurrency] = useState("VND");
  const [spentOn, setSpentOn] = useState(() =>
    new Date().toISOString().slice(0, 10),
  );
  const [categoryId, setCategoryId] = useState("");
  const [spaceId, setSpaceId] = useState("");
  const [notes, setNotes] = useState("");
  const [includePartner, setIncludePartner] = useState(false);
  const [splitMethod, setSplitMethod] = useState<SplitMethod>("equal");
  const [myPaid, setMyPaid] = useState("");
  const [partnerPaid, setPartnerPaid] = useState("0");
  const [mySplitVal, setMySplitVal] = useState("");
  const [partnerSplitVal, setPartnerSplitVal] = useState("");
  const [remainderAssignee, setRemainderAssignee] = useState("");
  const [statusFilter, setStatusFilter] = useState("");
  const [currencyFilter, setCurrencyFilter] = useState("");
  const [newCatLabel, setNewCatLabel] = useState("");
  const [rejectReason, setRejectReason] = useState<Record<string, string>>({});

  const partner = context.partner;
  const activeCategories = categories.filter((c) => !c.isArchived);
  const ownSpaces = spaces.filter((s) => s.owner && s.state === "active");

  const participants = useMemo(() => {
    const base = [
      { accountId: context.actorId, label: "Bạn", value: mySplitVal },
    ];
    if (includePartner && partner) {
      base.push({
        accountId: partner.id,
        label: partner.name,
        value: partnerSplitVal,
      });
    }
    return base;
  }, [context.actorId, includePartner, mySplitVal, partner, partnerSplitVal]);

  const splitPreview = useMemo(() => {
    if (!amount.trim()) return null;
    return computeExactSplit(
      amount,
      currency,
      splitMethod,
      participants,
      remainderAssignee || undefined,
    );
  }, [amount, currency, participants, remainderAssignee, splitMethod]);

  const filtered = expenses.filter(
    (e) =>
      (!statusFilter || e.status === statusFilter) &&
      (!currencyFilter || e.currency === currencyFilter),
  );

  function edit(item?: ExpenseItem) {
    setEditing(item ? { id: item.id, version: item.version } : undefined);
    setAmount(item?.amount ?? "");
    setCurrency(item?.currency ?? "VND");
    setTitle(item?.title ?? "");
    setSpentOn(item?.spentOn ?? new Date().toISOString().slice(0, 10));
    setNotes(item?.notes ?? "");
    setSpaceId(item?.spaceId ?? "");
    setCategoryId(item?.categoryId ?? "");
    setSplitMethod(item?.splitMethod ?? "equal");
    setIncludePartner(
      !!item && [...item.payments, ...item.allocations].some((p) => !p.mine),
    );
    setMyPaid(item ? (item.payments.find((p) => p.mine)?.amount ?? "0") : "");
    setPartnerPaid(item?.payments.find((p) => !p.mine)?.amount ?? "0");
    setMySplitVal(
      item?.splitConfig?.participants?.find(
        (p) => p.accountId === context.actorId,
      )?.value ?? "",
    );
    setPartnerSplitVal(
      item?.splitConfig?.participants?.find((p) => p.accountId === partner?.id)
        ?.value ?? "",
    );
    setRemainderAssignee(item?.splitConfig?.remainderAssignee ?? "");
  }
  const stale =
    editing &&
    !expenses.some(
      (e) => e.id === editing.id && e.version === editing.version && e.editable,
    );
  if (
    editing &&
    !expenses.some((item) => item.id === editing.id && item.editable)
  ) {
    edit();
  }
  async function submitExpense(draft: boolean) {
    const effectiveMyPaid = (includePartner && myPaid.trim()) || amount.trim();
    const payments = /^0+([.]0+)?$/.test(effectiveMyPaid)
      ? []
      : [{ accountId: context.actorId, amount: effectiveMyPaid }];
    if (
      includePartner &&
      partner &&
      !/^0+([.]0+)?$/.test(partnerPaid.trim() || "0")
    ) {
      payments.push({ accountId: partner.id, amount: partnerPaid.trim() });
    }
    const ok = await save({
      op: editing ? "expense.edit" : "expense.create",
      ...editing,
      title,
      amount,
      currency,
      spentOn,
      categoryId: editing ? categoryId : categoryId || undefined,
      spaceId: spaceId || undefined,
      notes,
      splitMethod,
      payments,
      participants: participants.map((p) => ({
        accountId: p.accountId,
        ...(splitMethod !== "equal" ? { value: p.value } : {}),
      })),
      remainderAssignee: remainderAssignee || undefined,
      draft,
    });
    if (ok) {
      if (editing) edit();
      setTitle("");
      setAmount("");
      setMyPaid("");
      setPartnerPaid("0");
      setMySplitVal("");
      setPartnerSplitVal("");
      setRemainderAssignee("");
      setNotes("");
    }
  }

  return (
    <section aria-label="Chi tiêu và chia tiền">
      <details ref={formRef} className={styles.create}>
        <summary>{editing ? "Sửa khoản chi" : "Thêm khoản chi mới"}</summary>
        {editing && (
          <button type="button" onClick={() => edit()}>
            Dừng sửa
          </button>
        )}
        {stale && (
          <p role="alert">
            Phiên bản hoặc quyền đã thay đổi. Mở lại khoản chi để tiếp tục.
          </p>
        )}
        <form
          onSubmit={(event) => {
            event.preventDefault();
            void submitExpense(false);
          }}
        >
          <label>
            Tiêu đề khoản chi
            <input
              value={title}
              onChange={(e) => setTitle(e.target.value)}
              maxLength={200}
              required
            />
          </label>
          <label>
            Số tiền gốc
            <input
              value={amount}
              onChange={(e) => setAmount(e.target.value)}
              inputMode="decimal"
              required
            />
          </label>
          <label>
            Tiền tệ
            <select
              value={currency}
              onChange={(e) => setCurrency(e.target.value)}
            >
              {["VND", "JPY", "USD", "EUR"].map((c) => (
                <option key={c}>{c}</option>
              ))}
            </select>
          </label>
          <label>
            Ngày phát sinh
            <input
              type="date"
              value={spentOn}
              onChange={(e) => setSpentOn(e.target.value)}
              required
            />
          </label>
          <label>
            Danh mục
            <select
              value={categoryId}
              onChange={(e) => setCategoryId(e.target.value)}
            >
              <option value="">Chọn danh mục</option>
              {activeCategories.map((c) => (
                <option key={c.id} value={c.id}>
                  {c.label}
                </option>
              ))}
            </select>
          </label>
          <label>
            Không gian
            <select
              value={spaceId}
              onChange={(e) => setSpaceId(e.target.value)}
            >
              <option value="">Mặc định (Riêng tư)</option>
              {ownSpaces.map((s) => (
                <option key={s.id} value={s.id}>
                  {s.title}
                </option>
              ))}
            </select>
          </label>
          <label>
            Ghi chú
            <input
              value={notes}
              onChange={(e) => setNotes(e.target.value)}
              maxLength={4000}
            />
          </label>
          {partner && (
            <label>
              <span>
                <input
                  type="checkbox"
                  checked={includePartner}
                  onChange={(e) => setIncludePartner(e.target.checked)}
                />{" "}
                Chia với {partner.name} (cần {partner.name} chấp thuận)
              </span>
            </label>
          )}
          {includePartner && partner && (
            <>
              <label>
                Bạn đã trả ({currency})
                <input
                  value={myPaid}
                  onChange={(e) => setMyPaid(e.target.value)}
                  placeholder={amount || "0"}
                  inputMode="decimal"
                />
              </label>
              <label>
                {partner.name} đã trả ({currency})
                <input
                  value={partnerPaid}
                  onChange={(e) => setPartnerPaid(e.target.value)}
                  inputMode="decimal"
                />
              </label>
              <label>
                Cách chia
                <select
                  value={splitMethod}
                  onChange={(e) =>
                    setSplitMethod(e.target.value as SplitMethod)
                  }
                >
                  {(Object.keys(splitLabels) as SplitMethod[]).map((m) => (
                    <option key={m} value={m}>
                      {splitLabels[m]}
                    </option>
                  ))}
                </select>
              </label>
              {splitMethod !== "equal" && (
                <>
                  <label>
                    Phần của bạn (
                    {splitMethod === "percentage"
                      ? "%"
                      : splitMethod === "weighted"
                        ? "tỷ trọng"
                        : currency}
                    )
                    <input
                      value={mySplitVal}
                      onChange={(e) => setMySplitVal(e.target.value)}
                      inputMode="decimal"
                      required
                    />
                  </label>
                  <label>
                    Phần của {partner.name} (
                    {splitMethod === "percentage"
                      ? "%"
                      : splitMethod === "weighted"
                        ? "tỷ trọng"
                        : currency}
                    )
                    <input
                      value={partnerSplitVal}
                      onChange={(e) => setPartnerSplitVal(e.target.value)}
                      inputMode="decimal"
                      required
                    />
                  </label>
                </>
              )}
            </>
          )}
          {splitPreview && includePartner && (
            <div
              className={styles.panel}
              role="region"
              aria-label="Xem trước chia tiền"
            >
              {splitPreview.error ? (
                <p role="alert">{splitPreview.error}</p>
              ) : (
                <>
                  <p>
                    Xem trước phân bổ:{" "}
                    {splitPreview.shares
                      .map(
                        (s) =>
                          `${s.accountId === context.actorId ? "Bạn" : (partner?.name ?? "Partner")}: ${displayAmount(s.amount)} ${currency}`,
                      )
                      .join(" · ")}
                  </p>
                  {splitPreview.remainder !== "0" && (
                    <label>
                      Phần dư {displayAmount(splitPreview.remainder)} {currency}{" "}
                      (OP-04: cần chọn người chịu phần dư)
                      <select
                        value={remainderAssignee}
                        onChange={(e) => setRemainderAssignee(e.target.value)}
                        required
                      >
                        <option value="">Chọn người chịu phần dư</option>
                        <option value={context.actorId}>Bạn</option>
                        {partner && (
                          <option value={partner.id}>{partner.name}</option>
                        )}
                      </select>
                    </label>
                  )}
                </>
              )}
            </div>
          )}
          <div>
            <button
              type="button"
              disabled={busy || !!stale}
              onClick={() => void submitExpense(true)}
            >
              Lưu nháp
            </button>
            <button
              type="submit"
              className={styles.primary}
              disabled={
                busy ||
                !!stale ||
                (includePartner &&
                  (!!splitPreview?.error ||
                    !!splitPreview?.needsRemainderChoice))
              }
            >
              {editing
                ? "Lưu thay đổi khoản chi"
                : includePartner
                  ? "Tạo & chờ xác nhận"
                  : "Xác nhận khoản chi"}
            </button>
          </div>
        </form>
      </details>

      <details className={styles.panel}>
        <summary>Danh mục ({activeCategories.length})</summary>
        <form
          onSubmit={async (e) => {
            e.preventDefault();
            if (await save({ op: "category.create", label: newCatLabel })) {
              setNewCatLabel("");
            }
          }}
        >
          <label>
            Thêm danh mục riêng
            <input
              value={newCatLabel}
              onChange={(e) => setNewCatLabel(e.target.value)}
              maxLength={80}
              required
            />
          </label>
          <button type="submit" disabled={busy}>
            Tạo danh mục
          </button>
        </form>
        <p>{activeCategories.map((c) => c.label).join(" · ")}</p>
      </details>

      <div className={styles.filters}>
        <label>
          Trạng thái chi
          <select
            value={statusFilter}
            onChange={(e) => setStatusFilter(e.target.value)}
          >
            <option value="">Tất cả</option>
            {["draft", "pending", "confirmed", "rejected", "void"].map((s) => (
              <option key={s} value={s}>
                {expenseStatusLabels[s]}
              </option>
            ))}
          </select>
        </label>
        <label>
          Tiền tệ
          <select
            value={currencyFilter}
            onChange={(e) => setCurrencyFilter(e.target.value)}
          >
            <option value="">Tất cả</option>
            {["VND", "JPY", "USD", "EUR"].map((c) => (
              <option key={c}>{c}</option>
            ))}
          </select>
        </label>
      </div>

      {filtered.length === 0 && <p>Chưa có khoản chi nào trong phạm vi này.</p>}
      {filtered.map((e) => (
        <article key={e.id}>
          <header>
            <h2>{e.title}</h2>
            <span>
              {expenseStatusLabels[e.status] ?? e.status} ·{" "}
              {e.shared ? "Chia sẻ" : "Riêng tư"}
            </span>
          </header>
          <p>
            <strong>
              {displayAmount(e.amount)} {e.currency}
            </strong>{" "}
            · Ngày {e.spentOn}
            {e.categoryLabel ? ` · ${e.categoryLabel}` : ""} ·{" "}
            {splitLabels[e.splitMethod]}
          </p>
          {e.editable &&
            ["pending", "rejected", "draft"].includes(e.status) && (
              <button
                type="button"
                onClick={() => {
                  edit(e);
                  if (formRef.current) {
                    formRef.current.open = true;
                    formRef.current.scrollIntoView({ block: "start" });
                  }
                }}
              >
                Sửa khoản chi
              </button>
            )}
          <p>
            Chi ròng · {displayAmount(e.netAmount)} {e.currency}
          </p>
          <ExpenseLinks options={options} expense={e} save={save} />
          {e.duplicateWarning && (
            <p role="note">
              Cảnh báo: có khoản chi khác cùng tên, ngày và số tiền. Kiểm tra
              trước khi chốt.
            </p>
          )}
          <p>
            Người trả (Payer):{" "}
            {e.payments
              .map(
                (p) =>
                  `${p.mine ? "Bạn" : "Người đồng hành"} ${displayAmount(p.amount)} ${e.currency}`,
              )
              .join(" · ") || "Chưa khai báo"}
          </p>
          <p>
            Người chịu (Allocation):{" "}
            {e.allocations
              .map(
                (al) =>
                  `${al.mine ? "Bạn" : "Người đồng hành"} ${displayAmount(al.amount)} ${e.currency} (${expenseStatusLabels[al.approval?.decision ?? "pending"] ?? "Chờ duyệt"})`,
              )
              .join(" · ") || "Chưa chia"}
          </p>
          {e.receipt && (
            <p>
              Chứng từ M02:{" "}
              {e.receipt.accessible
                ? "Có thể xem theo quyền M02."
                : "Chứng từ riêng tư — bạn không có quyền truy cập."}
            </p>
          )}
          {e.unavailableSourceCount > 0 && (
            <p role="note">
              Có {e.unavailableSourceCount} liên kết nguồn không khả dụng hoặc
              ngoài quyền xem.
            </p>
          )}
          {e.owner && e.partner && (
            <label>
              <input
                type="checkbox"
                checked={grantEditor[e.id] ?? false}
                onChange={(event) =>
                  setGrantEditor({
                    ...grantEditor,
                    [e.id]: event.target.checked,
                  })
                }
              />
              Cho phép sửa bản nháp và liên kết
            </label>
          )}
          {e.owner && e.partner && (
            <button
              type="button"
              disabled={busy}
              onClick={() =>
                void save({
                  op: "expense.grant",
                  id: e.id,
                  version: e.version,
                  recipient: e.partner?.recipient,
                  space: e.partner?.space,
                  role: grantEditor[e.id] ? "editor" : "viewer",
                })
              }
            >
              Chia sẻ khoản này với {e.partner.name}
            </button>
          )}
          {e.owner && e.grantId && (
            <button
              type="button"
              disabled={busy}
              onClick={() =>
                void save({
                  op: "expense.revoke",
                  id: e.id,
                  version: e.version,
                  grant: e.grantId,
                })
              }
            >
              Thu hồi chia sẻ khoản chi
            </button>
          )}
          {e.myPendingApproval && (
            <div>
              <button
                type="button"
                className={styles.primary}
                disabled={busy}
                onClick={() =>
                  void save({
                    op: "expense.approve",
                    id: e.id,
                    version: e.version,
                  })
                }
              >
                Chấp thuận phần của tôi
              </button>
              <input
                aria-label="Lý do từ chối"
                placeholder="Lý do từ chối (tùy chọn)"
                value={rejectReason[e.id] ?? ""}
                onChange={(ev) =>
                  setRejectReason((prev) => ({
                    ...prev,
                    [e.id]: ev.target.value,
                  }))
                }
              />
              <button
                type="button"
                disabled={busy}
                onClick={() =>
                  void save({
                    op: "expense.reject",
                    id: e.id,
                    version: e.version,
                    reason: rejectReason[e.id] ?? "",
                  })
                }
              >
                Từ chối
              </button>
            </div>
          )}
          {e.owner && e.status === "draft" && (
            <button
              type="button"
              disabled={busy}
              onClick={() =>
                void save({
                  op: "expense.submit",
                  id: e.id,
                  version: e.version,
                })
              }
            >
              Gửi xác nhận
            </button>
          )}
          <details>
            <summary>Lịch sử ({e.history.length})</summary>
            {e.history.map((h) => (
              <p key={h.commandId}>
                {new Date(h.at).toLocaleString("vi-VN")} ·{" "}
                {h.mine ? "Bạn" : "Người đồng hành"} ·{" "}
                {states[h.action] ?? h.action}{" "}
                {h.reason && h.reason !== h.action ? `— ${h.reason}` : ""}
              </p>
            ))}
          </details>
          <InteractionPanel
            key={`m09-expense-${e.id}`}
            sourceModule="M07"
            targetType="expense"
            targetId={e.id}
            defaultExpanded={false}
            disclaimer='Bình luận "đồng ý" không phải phê duyệt chi tiêu, đối soát hay giao dịch quỹ.'
          />
        </article>
      ))}
    </section>
  );
}
