"use client";
import { useState, useEffect, useRef } from "react";
import { tripsRequest, TripApiError, newCommandId } from "../client";
import styles from "../travel.module.css";
import { Checklists } from "./checklists";
import { Budget } from "./budget";

type Option = { id: string; title: string; visit?: boolean };
export type Item = Option & {
  quantity: number;
  notes: string;
  category: string;
  assignee_id: string | null;
  due_date: string | null;
  version: number;
  is_done: boolean;
  is_deleted: boolean;
  related_id: string | null;
};
export type List = Option & { items: Item[]; kind: "packing" | "preparation" };
type Expense = Option & { amount: string; currency: string };
type Data = {
  today: string;
  people: { id: string; name: string }[];
  lists: List[];
  templates: (Option & { items: Option[] })[];
  targets: Option[];
  expenses: Expense[];
  budget: {
    planned: {
      id: string;
      version: number;
      category: string;
      amount: string;
      currency: string;
    }[];
    actual: (Expense & {
      mine: boolean;
      sources: string[];
      spent_on: string;
    })[];
    totals: {
      currency: string;
      planned: string;
      spent: string;
      remaining: string;
    }[];
  };
};
export type PanelProps = {
  data: Data;
  tripId: string;
  editable: boolean;
  save: (
    fields: Record<string, unknown>,
    form?: HTMLFormElement,
  ) => Promise<boolean>;
};
export function PreparationPanel({
  tripId,
  editable,
  budget,
  changed,
}: {
  tripId: string;
  editable: boolean;
  budget: boolean;
  changed: () => void;
}) {
  const [data, setData] = useState<Data>();
  const [error, setError] = useState("");
  const [busy, setBusy] = useState(false);
  const [notice, setNotice] = useState("");
  const [tick, setTick] = useState(0);
  const pending = useRef(new Map<string, string>());
  const reload = () => setTick((t) => t + 1);
  useEffect(() => {
    let active = true;
    tripsRequest<Data>({ view: "preparation", id: tripId })
      .then((next) => {
        if (active) setData(next);
      })
      .catch((e) => {
        if (active) {
          if (e instanceof TripApiError && [401, 403].includes(e.status))
            setData(undefined);
          setError(e.message);
        }
      });
    return () => {
      active = false;
    };
  }, [tick, tripId]);
  async function save(fields: Record<string, unknown>, form?: HTMLFormElement) {
    const key = JSON.stringify(fields);
    const commandId = pending.current.get(key) ?? newCommandId();
    pending.current.set(key, commandId);
    setBusy(true);
    setNotice("");
    setError("");
    try {
      await tripsRequest({}, { commandId, tripId, ...fields });
      pending.current.delete(key);
      form?.reset();
      setNotice("Đã lưu.");
      reload();
      changed();
      return true;
    } catch (e) {
      setError(
        e instanceof TripApiError ? e.message : "Chưa lưu được thay đổi.",
      );
      return false;
    } finally {
      setBusy(false);
    }
  }
  const Panel = budget ? Budget : Checklists;
  return (
    <section className={styles.card}>
      <div className={styles.topbar}>
        <h2>
          {budget ? "Ngân sách chuyến đi" : "Chuẩn bị hành lý và công việc"}
        </h2>
        <button
          className={styles.btn}
          onClick={() => {
            setNotice("");
            setError("");
            reload();
          }}
        >
          Làm mới
        </button>
      </div>
      {error && (
        <p role="alert" className={styles.alert}>
          {error}
        </p>
      )}
      {(busy || notice) && <p role="status">{busy ? "Đang lưu…" : notice}</p>}
      {!data && !error && <p>Đang tải…</p>}
      {data && (
        <fieldset
          disabled={busy}
          style={{ border: 0, padding: 0, minWidth: 0 }}
        >
          <Panel data={data} tripId={tripId} editable={editable} save={save} />
        </fieldset>
      )}
    </section>
  );
}
