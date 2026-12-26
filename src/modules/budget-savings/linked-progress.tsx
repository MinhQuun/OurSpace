"use client";
import { useCallback } from "react";
import { readMoney, useMoney } from "./client";
import type { Choice, Progress } from "./model";
import { ProgressSummary } from "./progress";

export function LinkedProgress({
  source,
  owner,
}: {
  source: string;
  owner: boolean;
}) {
  const load = useCallback(async () => {
    const progress = await readMoney<Progress | null>(
      "?view=progress&source=" + encodeURIComponent(source),
    );
    const choices = owner ? await readMoney<Choice[]>("?view=choices") : [];
    return { progress, choices };
  }, [source, owner]);
  const { data, busy, save, error, refresh } = useMoney(load);
  const linkedFund = data?.progress
    ? data.choices.find((f) => f.id === data.progress?.fundId)
    : undefined;
  return (
    <section aria-label="Tiến độ tiết kiệm">
      <h3>Ngân sách &amp; tiết kiệm (M07)</h3>
      {error && <p role="alert">{error}</p>}
      {data?.progress ? (
        <ProgressSummary value={data.progress} />
      ) : data ? (
        <p>Chưa liên kết quỹ tiết kiệm hoặc bạn không có quyền xem.</p>
      ) : (
        <p>Chưa có dữ liệu đồng bộ.</p>
      )}
      {owner && linkedFund ? (
        <button
          type="button"
          disabled={busy}
          onClick={() =>
            void save({
              op: "fund.unlink",
              id: linkedFund.id,
              version: linkedFund.version,
              source,
            })
          }
        >
          Gỡ liên kết quỹ
        </button>
      ) : owner && !data?.progress && data?.choices.length ? (
        <form
          onSubmit={(event) => {
            event.preventDefault();
            const fund = data.choices.find(
              (f) => f.id === new FormData(event.currentTarget).get("fund"),
            );
            if (fund)
              void save({
                op: "fund.link",
                id: fund.id,
                version: fund.version,
                source,
              });
          }}
        >
          <label>
            Quỹ của tôi
            <select required name="fund" defaultValue="">
              <option disabled value="">
                Chọn quỹ
              </option>
              {data.choices.map((f) => (
                <option key={f.id} value={f.id}>
                  {f.title}
                </option>
              ))}
            </select>
          </label>
          <button disabled={busy}>Liên kết quỹ</button>
        </form>
      ) : null}
      <button type="button" disabled={busy} onClick={() => void refresh()}>
        Cập nhật tiến độ quỹ
      </button>
      <a href="/budget-savings">Quản lý quỹ tại M07</a>
    </section>
  );
}
