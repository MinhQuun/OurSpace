export const categories = {
  restaurant: "Nhà hàng · quán ăn",
  cafe: "Cà phê · bánh · đồ uống",
  entertainment: "Giải trí · rạp phim",
  culture: "Nghệ thuật · bảo tàng",
  nature: "Thiên nhiên · công viên",
  shopping: "Mua sắm · dạo phố",
  activity: "Hoạt động · trải nghiệm",
  other: "Khác",
};
export type Category = keyof typeof categories;
export type Access = {
  id: string;
  version: number;
  frozen: boolean;
  role: "owner" | "viewer" | "editor";
  partner: { name: string; space: string; recipient: string } | null;
  grant: { id: string; role: string } | null;
  created: string;
};
export type Place = Access & {
  name: string;
  categories: Category[];
  tags: string[];
  details: Record<string, string>;
  archived: boolean;
  updated: string;
};
export type Directory = { places: Place[]; count: number; size: number };
export function safeUrl(value: string) {
  try {
    const u = new URL(value);
    if (
      !/^https:\/\/[a-z0-9.-]+\.[a-z]+(?:[\/?#]|$)/i.test(value) ||
      u.username ||
      u.password ||
      u.port ||
      /[\s\\]/.test(value) ||
      !u.hostname.includes(".") ||
      /\.(local|localhost|internal)$/.test(u.hostname)
    )
      return;
    return u.href;
  } catch {
    return;
  }
}
export function coordinates(value: string) {
  if (!/^-?\d+(\.\d+)?,\s*-?\d+(\.\d+)?$/.test(value)) return;
  const [lat, lon] = value.split(",").map(Number);
  if (Math.abs(lat) <= 90 && Math.abs(lon) <= 180) return lat + "," + lon;
}
export function suggestion(url: string) {
  const safe = safeUrl(url);
  if (!safe) return;
  const u = new URL(safe);
  if (!/^(www\.|maps\.)?google\.com$/.test(u.hostname)) return;
  try {
    const name =
      decodeURIComponent(
        (u.pathname.match(/^\/maps\/place\/([^/]+)/)?.[1] ?? "").replace(
          /\+/g,
          " ",
        ),
      ) ||
      u.searchParams.get("q") ||
      u.searchParams.get("query");
    if (name && name.trim().length <= 180) return name.trim();
  } catch {
    return;
  }
}
export function directions(d: Record<string, string>) {
  if (d.map) return safeUrl(d.map);
  const location = coordinates(d.coordinates) || d.address;
  if (location)
    return (
      "https://www.google.com/maps/search/?api=1&query=" +
      encodeURIComponent(location)
    );
}
export function placeProblem(q: Record<string, unknown>) {
  if (typeof q.name !== "string" || !q.name.trim() || q.name.length > 180)
    return "Hãy nhập tên địa điểm, tối đa 180 ký tự.";
  if (
    !Array.isArray(q.categories) ||
    !q.categories.length ||
    !q.categories.every(
      (c) => typeof c === "string" && Object.hasOwn(categories, c),
    )
  )
    return "Hãy chọn ít nhất một nhóm.";
  if (
    !Array.isArray(q.tags) ||
    !q.tags.every((t) => typeof t === "string") ||
    !q.details ||
    typeof q.details !== "object"
  )
    return "Kiểm tra lại các thẻ và ghi chú.";
  const d = q.details as Record<string, string>;
  if ([d.map, d.source].some((v) => v && !safeUrl(v)))
    return "Liên kết cần dùng HTTPS và tên miền hợp lệ.";
  if (d.coordinates && !coordinates(d.coordinates))
    return "Kiểm tra vĩ độ và kinh độ.";
}
