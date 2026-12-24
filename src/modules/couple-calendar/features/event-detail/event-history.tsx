"use client";

import { useEffect, useState } from "react";
import { usePreferences } from "@/modules/account-platform/features/preference-runtime";
import type { CalendarEventDetail, CalendarHistoryItem } from "../../service.server";

const actions: Record<string, string> = {
  created: "Tạo sự kiện",
  updated: "Cập nhật sự kiện",
  cancelled: "Hủy sự kiện",
  trashed: "Chuyển vào Thùng rác · có thể khôi phục trong 30 ngày",
  restored: "Khôi phục sự kiện",
  "calendar.participant.invited": "Mời người tham gia",
  "calendar.attendance.responded": "Cập nhật phản hồi tham gia",
  "permission.grant": "Cấp quyền truy cập",
  "permission.revoke": "Thu hồi quyền truy cập",
  "calendar.series.cancelled": "Hủy lịch lặp",
  "calendar.series.moved": "Dời lịch lặp",
  "calendar.event.exception": "Thay đổi một lần lặp",
  "calendar.event.occurrence_edit": "Chỉnh sửa lịch lặp",
  "calendar.event.occurrence_scope": "Dời hoặc hủy lịch lặp",
  "calendar.source.link": "Gắn liên kết nguồn",
  "calendar.source.unlink": "Gỡ liên kết nguồn",
  "calendar.source.schedule.applied": "Áp dụng giờ đề xuất từ nguồn",
  "calendar.source.schedule.conflict": "Phát hiện xung đột giờ với nguồn",
  "calendar.source.schedule.kept": "Giữ giờ sự kiện, từ chối thay đổi nguồn",
  "calendar.source.schedule.confirmed": "Nguồn xác nhận giờ sự kiện",
  "calendar.source.schedule.pending": "Sự kiện đổi giờ, chờ nguồn đồng bộ",
};
const fields: Record<string, string> = {
  title: "tiêu đề", category: "loại", description: "mô tả", status: "trạng thái",
  location: "địa điểm", isAllDay: "cả ngày", timeZone: "múi giờ",
  startDate: "ngày bắt đầu", endDate: "ngày kết thúc",
  startLocal: "giờ bắt đầu", startAt: "giờ bắt đầu", endLocal: "giờ kết thúc", endAt: "giờ kết thúc",
};
const actors = { self: "Bạn", owner: "Chủ sở hữu", partner: "Người đồng hành" };
const kinds = { event: "Sự kiện", permission: "Quyền", source: "Liên kết", series: "Chuỗi", attendance: "Tham gia" };
const scopes: Record<string, string> = {
  this_occurrence: "lần này", occurrence: "một lần", this_and_following: "từ lần này",
  entire_series: "cả chuỗi", series: "cả chuỗi", event: "sự kiện",
};

export default function EventHistory({ event }: { event: CalendarEventDetail }) {
  const { formatDateTime } = usePreferences();
  const [reload, setReload] = useState(0);
  const [result, setResult] = useState<{
    event: CalendarEventDetail;
    reload: number;
    items: CalendarHistoryItem[] | null;
  }>();
  useEffect(() => {
    const controller = new AbortController();
    void fetch(`/api/calendar/events/${event.id}/history`, { cache: "no-store", signal: controller.signal })
      .then(async response => {
        if (!response.ok) throw new Error();
        const { revisions, activities } = await response.json() as {
          revisions: CalendarHistoryItem[];
          activities: CalendarHistoryItem[];
        };
        const items = [...revisions, ...activities].sort((a, b) => Date.parse(b.occurred_at) - Date.parse(a.occurred_at));
        if (!controller.signal.aborted) setResult({ event, reload, items });
      })
      .catch(() => {
        if (!controller.signal.aborted) setResult({ event, reload, items: null });
      });
    return () => controller.abort();
  }, [event, reload]);
  const items = result?.event === event && result.reload === reload ? result.items : undefined;

  return (
    <section aria-labelledby="event-history-title">
      <h2 id="event-history-title">Lịch sử sự kiện</h2>
      {items === undefined ? <p>Đang tải lịch sử…</p> : items === null ? (
        <p>Không thể tải lịch sử. <button type="button" onClick={() => setReload(value => value + 1)}>Thử lại</button></p>
      ) : !items.length ? <p>Chưa có thay đổi được ghi nhận.</p> : (
        <ol>
          {items.map((item, index) => {
            const changed = [...new Set(item.changed_fields.map(field => fields[field]).filter(Boolean))];
            const context = [item.scope && scopes[item.scope], item.occurrence_date, ...changed].filter(Boolean);
            return (
              <li key={item.kind + item.occurred_at + index}>
                <strong>{actors[item.actor_role]}</strong> · {actions[item.action] ?? "Cập nhật lịch"}
                {context.length > 0 && ` (${context.join(", ")})`}
                <div>
                  {kinds[item.kind]}{item.revision !== null && ` · Phiên bản ${item.revision}`} ·{" "}
                  <time dateTime={item.occurred_at}>{formatDateTime(item.occurred_at)}</time>
                </div>
              </li>
            );
          })}
        </ol>
      )}
    </section>
  );
}
