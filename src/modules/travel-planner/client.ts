export class TripApiError extends Error {
  constructor(
    public status: number,
    public code = "unavailable",
  ) {
    super(
      (
        {
          400: "Kiểm tra lại dữ liệu đã nhập.",
          401: "Vui lòng đăng nhập lại.",
          403: "Bạn không còn quyền hoặc nội dung không khả dụng.",
          409: "Dữ liệu đã thay đổi ở phiên khác (xung đột). Hãy tải lại để đối chiếu trước khi lưu.",
          429: "Bạn thao tác quá nhanh. Vui lòng thử lại sau.",
        } as Record<number, string>
      )[status] ?? "Chưa nhận được xác nhận từ máy chủ. Thay đổi chưa được lưu.",
    );
  }
}

export async function tripsRequest<T>(
  query: Record<string, string>,
  body?: Record<string, unknown>,
): Promise<T> {
  const url =
    Object.keys(query).length > 0
      ? "/api/trips?" + new URLSearchParams(query)
      : "/api/trips";
  const response = await fetch(url, {
    cache: "no-store",
    ...(body
      ? {
          method: "POST",
          headers: { "Content-Type": "application/json" },
          body: JSON.stringify(body),
        }
      : {}),
  }).catch(() => {
    throw new TripApiError(503, "network");
  });
  if (!response.ok) {
    let code = "unavailable";
    try {
      const json = (await response.json()) as { error?: unknown };
      if (typeof json?.error === "string") code = json.error;
    } catch {
      // Ignore non-JSON error body
    }
    throw new TripApiError(response.status, code);
  }
  return response.json() as Promise<T>;
}

export function newCommandId(): string {
  return crypto.randomUUID();
}
