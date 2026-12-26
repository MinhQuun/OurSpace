"use client";
import { useCallback, useEffect, useRef, useState } from "react";

const api = "/api/budget-savings";
export async function readMoney<T>(query: string): Promise<T> {
  const response = await fetch(api + query, { cache: "no-store" });
  if (!response.ok)
    throw new Error("Không thể đọc dữ liệu hoặc quyền đã thay đổi.");
  return response.json();
}

export function useMoney<T>(load: () => Promise<T>) {
  const [data, setData] = useState<T>();
  const [error, setError] = useState("");
  const [busy, setBusy] = useState(false);
  const [saved, setSaved] = useState(false);
  const revision = useRef(0);
  const sending = useRef(false);
  const retry = useRef<{ key: string; id: string } | null>(null);
  const refresh = useCallback(async () => {
    const serial = ++revision.current;
    try {
      const result = await load();
      if (serial === revision.current) {
        setData(result);
        setError((previous) => previous.startsWith("Chưa đồng bộ.") ? "" : previous);
        return true;
      }
    } catch {
      if (serial === revision.current) {
        setData(undefined);
        setSaved(false);
        setError("Chưa đồng bộ. Hãy kiểm tra kết nối và quyền truy cập.");
      }
    }
    return false;
  }, [load]);
  useEffect(() => {
    function update() {
      if (!document.hidden && !sending.current) void refresh();
    }
    function visibility() {
      if (document.hidden) {
        revision.current++;
        setData(undefined);
        setSaved(false);
      } else update();
    }
    const timer = window.setInterval(update, 5000);
    window.addEventListener("focus", update);
    window.addEventListener("pageshow", update);
    document.addEventListener("visibilitychange", visibility);
    update();
    return () => {
      clearInterval(timer);
      window.removeEventListener("focus", update);
      window.removeEventListener("pageshow", update);
      document.removeEventListener("visibilitychange", visibility);
    };
  }, [refresh]);
  async function save(fields: Record<string, unknown>) {
    if (sending.current) return false;
    sending.current = true;
    revision.current++;
    setBusy(true);
    setError("");
    setSaved(false);
    const key = JSON.stringify(fields);
    if (retry.current?.key !== key)
      retry.current = { key, id: crypto.randomUUID() };
    try {
      const response = await fetch(api, {
        method: "POST",
        headers: { "Content-Type": "application/json" },
        body: JSON.stringify({ ...fields, commandId: retry.current.id }),
      });
      if (!response.ok) {
        if (response.status < 500) retry.current = null;
        setError(
          response.status === 409
            ? "Dữ liệu đã thay đổi. Kiểm tra phiên bản mới trước khi gửi lại."
            : response.status === 400
              ? "Kiểm tra số tiền, số dư khả dụng và trạng thái quỹ."
              : "Chưa xác nhận lưu. Kiểm tra quyền và kết nối.",
        );
        await refresh();
        return false;
      }
      await response.json();
      if (!(await refresh())) return false;
      retry.current = null;
      setSaved(true);
      return true;
    } catch {
      setError(
        "Chưa xác nhận lưu. Gửi lại cùng nội dung để kiểm tra giao dịch.",
      );
      return false;
    } finally {
      sending.current = false;
      setBusy(false);
    }
  }
  return { data, error, busy, saved, save, refresh };
}
