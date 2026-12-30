const labels: Record<string, string> = {
  album: "album",
  variant: "phiên bản đã chỉnh sửa",
  photobook_page: "trang sách",
  diary_entry: "nhật ký",
  place: "địa điểm",
  visit: "lần ghé thăm",
  date_plan: "lịch hẹn",
  trip: "chuyến đi",
  activity: "hoạt động",
  trip_recap: "tổng kết chuyến đi",
  event: "sự kiện",
  anniversary: "ngày kỷ niệm",
  inspiration: "mục tiêu",
  receipt: "hóa đơn",
  moment: "khoảnh khắc",
  capsule: "hộp thời gian",
  avatar: "ảnh đại diện",
  cover: "ảnh bìa",
};

export function describeUsage(types: string[]) {
  return types.map((type) => labels[type] ?? "nội dung liên kết").join(", ");
}
