export class PlaceError extends Error {
  constructor(public status: number) {
    super(
      (
        {
          400: "Kiểm tra lại dữ liệu đã nhập.",
          401: "Hãy đăng nhập lại.",
          403: "Bạn không còn quyền hoặc nội dung không khả dụng.",
          409: "Dữ liệu đã thay đổi. Kiểm tra trước khi lưu lại.",
          429: "Bạn thao tác quá nhanh. Hãy thử lại sau.",
        } as Record<number, string>
      )[status] ?? "Chưa nhận được xác nhận. Hãy thử lại.",
    );
  }
}
export async function request<T>(
  query: Record<string, string>,
  body?: Record<string, unknown>,
): Promise<T> {
  const response = await fetch("/api/places?" + new URLSearchParams(query), {
    cache: "no-store",
    ...(body
      ? {
          method: "POST",
          headers: { "Content-Type": "application/json" },
          body: JSON.stringify(body),
        }
      : {}),
  }).catch(() => {
    throw new PlaceError(503);
  });
  if (!response.ok) throw new PlaceError(response.status);
  return response.json();
}
export type Write = (
  fields: Record<string, unknown>,
  open?: boolean,
) => Promise<string>;
