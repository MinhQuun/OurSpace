import { useRef } from "react";

export type Row = Record<string, unknown>;
export type Act = (
  action: () => Promise<unknown>,
  success: string | ((response: unknown) => string),
) => Promise<boolean>;
export type Dates = { id: string; name: string; day: string; elapsed: number };
export type Workspace = {
  actor: string;
  partner: string | null;
  anniversaries: Dates[];
};
export async function call(url: string, body?: Record<string, unknown>) {
  const response = await fetch(
    url,
    body
      ? {
          method: "POST",
          headers: { "Content-Type": "application/json" },
          body: JSON.stringify(body),
          cache: "no-store",
        }
      : { cache: "no-store" },
  );
  const data = await response.json().catch(() => null);
  if (!data || typeof data !== "object") throw new Error("unavailable");
  if (!response.ok)
    throw new Error(
      typeof data?.error === "string" ? data.error : "unavailable",
    );
  return data as Record<string, unknown>;
}

export function today() {
  const now = new Date();
  return new Date(now.getTime() - now.getTimezoneOffset() * 60000)
    .toISOString()
    .slice(0, 10);
}

export function list(value: unknown): Row[] {
  return Array.isArray(value)
    ? value.filter((item): item is Row => !!item && typeof item === "object")
    : [];
}

export const errorText: Record<string, string> = {
  invalid_input: "Dữ liệu chưa hợp lệ.",
  denied: "Bạn không có quyền thực hiện thao tác này.",
  conflict: "Dữ liệu đã thay đổi, hãy tải lại.",
  unauthenticated: "Bạn cần đăng nhập.",
  rate_limited: "Thao tác quá nhanh, vui lòng thử lại.",
  unavailable: "Chưa xác nhận được kết quả. Kiểm tra kết nối rồi thử lại.",
};

// Keep the original command and entity IDs when a response was lost.
export function useCommand() {
  const pending = useRef<{ key: string; request: Row } | null>(null);
  return async (url: string, data: Row) => {
    const key = JSON.stringify([url, data]);
    if (pending.current?.key !== key) {
      const request = {
        ...data,
        commandId: crypto.randomUUID(),
        ...(data.action === "create" && !data.id
          ? { id: crypto.randomUUID() }
          : {}),
      };
      pending.current = { key, request };
    }
    const result = await call(url, pending.current.request);
    if (pending.current?.key === key) pending.current = null;
    return result;
  };
}
