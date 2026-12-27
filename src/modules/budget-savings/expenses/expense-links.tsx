"use client";
import type { ExpenseItem } from "./expenses-panel";

export type LinkOptions = {
  receiptOptions: { id: string; title: string }[];
  sourceOptions: { id: string; kind: string; module: string }[];
  trips: { id: string; title: string }[];
};

export function ExpenseLinks({
  expense,
  options,
  save,
}: {
  expense: ExpenseItem;
  options: LinkOptions;
  save: (q: Record<string, unknown>) => Promise<boolean>;
}) {
  const { id, version, receipt, sources, editable } = expense;
  function change(op: string, fields: Record<string, unknown> = {}) {
    return save({ op: "expense." + op, id, version, ...fields });
  }
  const sourceName = (key: string, kind: string) =>
    options.trips.find((t) => t.id === key)?.title ??
    kind + " · " + key.slice(0, 8);
  const available = options.sourceOptions.filter(
    (s) => !sources.some((link) => link.sourceId === s.id),
  );
  return (
    <details>
      <summary>Chứng từ và liên kết nguồn</summary>
      {receipt?.accessible && (
        <p>
          {options.receiptOptions.find((r) => r.id === receipt.id)?.title ??
            "Chứng từ M02"}
        </p>
      )}
      {editable && receipt?.accessible && (
        <button type="button" onClick={() => void change("receipt.unlink")}>
          Gỡ chứng từ
        </button>
      )}
      {editable && !receipt && (
        <form
          onSubmit={(event) => {
            event.preventDefault();
            void change(
              "receipt.link",
              Object.fromEntries(new FormData(event.currentTarget)),
            );
          }}
        >
          <label>
            Chứng từ từ thư viện M02
            <select name="mediaId" required defaultValue="">
              <option value="">Chọn chứng từ của bạn</option>
              {options.receiptOptions.map((m) => (
                <option key={m.id} value={m.id}>
                  {m.title}
                </option>
              ))}
            </select>
          </label>
          <button disabled={!options.receiptOptions.length}>
            Gắn chứng từ
          </button>
          <p>Chia sẻ khoản chi không tự chia sẻ tệp.</p>
        </form>
      )}
      {sources.map((s) => (
        <p key={s.sourceId}>
          {sourceName(s.sourceId, s.kind)}{" "}
          {editable && (
            <button
              type="button"
              onClick={() =>
                void change("source.unlink", { sourceId: s.sourceId })
              }
            >
              Gỡ liên kết
            </button>
          )}
        </p>
      ))}
      {editable && (
        <form
          onSubmit={(event) => {
            event.preventDefault();
            void change(
              "source.link",
              Object.fromEntries(new FormData(event.currentTarget)),
            );
          }}
        >
          <label>
            Nguồn liên kết
            <select name="sourceId" required defaultValue="">
              <option value="">Chọn nguồn</option>
              {available.map((s) => (
                <option key={s.id} value={s.id}>
                  {s.module} · {sourceName(s.id, s.kind)}
                </option>
              ))}
            </select>
          </label>
          <button disabled={!available.length}>Gắn nguồn</button>
        </form>
      )}
      {expense.owner && expense.status !== "void" && (
        <form
          onSubmit={(event) => {
            event.preventDefault();
            void change(
              "void",
              Object.fromEntries(new FormData(event.currentTarget)),
            );
          }}
        >
          <label>
            Lý do hủy khoản chi
            <input name="reason" required maxLength={500} />
          </label>
          <button>Hủy khoản chi và giữ lịch sử</button>
        </form>
      )}
    </details>
  );
}
