"use client";

import { usePreferences } from "@/modules/account-platform/features/preference-runtime";
import Link from "next/link";
import { useRouter } from "next/navigation";
import { useEffect, useRef, useState } from "react";
import type { CalendarEventDetail } from "../../service.server";
import { possibleOffsetMinutes, resolveLocalDateTime } from "../../time";
import { checkConflicts, ConflictWarning, type Warning } from "../conflicts/conflict-warning";
import SharingPanel from "@/modules/account-platform/features/account/permissions/sharing-panel";
import { choices } from "../search/calendar-search";
import { useCalendarDisplay } from "../display/use-calendar-display";
import PatternFields, { previewPattern } from "./pattern-fields";
import type { RecurrenceRule } from "../recurrence/recurrence";
import ReminderSettings from "./reminder-settings";
import BusySettings from "./busy-settings";
import EventMedia from "./event-media";
import EventDiaryReferences from "./event-diary-references";
import EventHistory from "./event-history";
import styles from "./event-detail.module.css";
import InteractionPanel from "@/modules/couple-interaction/features/panel/interaction-panel";

const responses = [
  ["going", "Sẽ tham gia"],
  ["maybe", "Có thể"],
  ["not_going", "Không tham gia"],
  ["no_response", "Chưa phản hồi"],
] as const;

const responseLabels: Record<
  CalendarEventDetail["attendees"][number]["response"],
  string
> = Object.fromEntries(responses) as Record<
  CalendarEventDetail["attendees"][number]["response"],
  string
>;

function dateLabel(value: string, timeZone?: string | null) {
  const date = new Date(`${value.slice(0, 10)}T12:00:00.000Z`);
  return new Intl.DateTimeFormat("vi-VN", {
    dateStyle: "full",
    ...(timeZone ? { timeZone } : { timeZone: "UTC" }),
  }).format(date);
}

type TimingView = {
  is_all_day: boolean;
  start_date: string;
  end_date: string | null;
  time_zone: string | null;
  start_at: Date | string | null;
  end_at: Date | string | null;
  start_local: string | null;
};

function timingLabel(event: TimingView) {
  if (event.is_all_day) {
    return event.end_date && event.end_date !== event.start_date
      ? `${dateLabel(event.start_date)} – ${dateLabel(event.end_date)}`
      : dateLabel(event.start_date);
  }
  const formatter = new Intl.DateTimeFormat("vi-VN", {
    dateStyle: "full",
    timeStyle: "short",
    timeZone: event.time_zone ?? "UTC",
  });
  const start = event.start_at
    ? formatter.format(new Date(event.start_at))
    : event.start_local;
  const end = event.end_at ? formatter.format(new Date(event.end_at)) : null;
  return `${start}${end ? ` – ${end}` : ""}${event.time_zone ? ` · ${event.time_zone}` : ""}`;
}

function requestError(status: number) {
  if (status === 401) return "Đăng nhập để xem sự kiện này.";
  if (status === 403 || status === 404)
    return "Bạn không có quyền xem sự kiện này.";
  return "Không thể tải sự kiện. Hãy thử lại.";
}

function offsetLabel(offset: number) {
  const sign = offset < 0 ? "−" : "+";
  const absolute = Math.abs(offset);
  return `UTC${sign}${String(Math.floor(absolute / 60)).padStart(2, "0")}:${String(absolute % 60).padStart(2, "0")}`;
}

function localOffsetChoices(local: string, timeZone: string) {
  try {
    return possibleOffsetMinutes(local, timeZone);
  } catch {
    return [];
  }
}

export default function EventDetail({ eventId, occurrenceDate }: { eventId: string; occurrenceDate?: string }) {
  const router = useRouter();
  const { formatDateTime, preferences } = usePreferences();
  const { calendarPreferences } = useCalendarDisplay();
  const [event, setEvent] = useState<CalendarEventDetail | null>(null);
  const [error, setError] = useState("");
  const [loading, setLoading] = useState(true);
  const [retry, setRetry] = useState(0);
  const [pending, setPending] = useState<string | null>(null);
  const [editWarning, setEditWarning] = useState<Warning | null>(null);
  const [moveWarning, setMoveWarning] = useState<Warning | null>(null);
  const [feedback, setFeedback] = useState("");
  const [cancelPending, setCancelPending] = useState(false);
  const [trashPending, setTrashPending] = useState(false);
  // Detail refreshes (e.g. after sharing) must not advance an open draft's version.
  const [editBase, setEditBase] = useState<CalendarEventDetail | null>(null);
  const [editConflict, setEditConflict] = useState<CalendarEventDetail | null>(null);
  const [editTitle, setEditTitle] = useState("");
  const [sharingRevision, setSharingRevision] = useState(0);
  const [editLocation, setEditLocation] = useState("");
  const [editCategory, setEditCategory] = useState("");
  const [editStatus, setEditStatus] = useState("");
  const [editDescription, setEditDescription] = useState("");
  const [editStartDate, setEditStartDate] = useState("");
  const [editEndDate, setEditEndDate] = useState("");
  const [editStartTime, setEditStartTime] = useState("");
  const [editEndTime, setEditEndTime] = useState("");
  const [editTimeZone, setEditTimeZone] = useState("");
  const [editStartOffset, setEditStartOffset] = useState("");
  const [editEndOffset, setEditEndOffset] = useState("");
  const [editPending, setEditPending] = useState(false);
  const editCommand = useRef<{ fingerprint: string; commandId: string } | null>(null);
  const sourceCommand = useRef<{ fingerprint: string; commandId: string } | null>(null);
  const [stalePreview, setStalePreview] = useState(false);
  const [occurrenceStartDate, setOccurrenceStartDate] = useState(occurrenceDate ?? "");
  const [cancelThisOccurrence, setCancelThisOccurrence] = useState(false);
  const [editOccurrenceDetails, setEditOccurrenceDetails] = useState(false);
  const [pattern, setPattern] = useState<RecurrenceRule | null>(null);
  const [occurrenceClock, setOccurrenceClock] = useState<{ start: string; end: string | null } | null>(null);
  const [occurrenceTitle, setOccurrenceTitle] = useState("");
  const [occurrenceDescription, setOccurrenceDescription] = useState("");
  const [occurrenceScope, setOccurrenceScope] = useState<"this_occurrence" | "this_and_following" | "entire_series">("this_occurrence");
  const detailUrl = `/api/calendar/events/${encodeURIComponent(eventId)}`;
  const selectedUrl = occurrenceDate
    ? detailUrl + "?occurrence=" + encodeURIComponent(occurrenceDate)
    : detailUrl;
  const occurrenceCommand = useRef<{ fingerprint: string; commandId: string } | null>(null);

  useEffect(() => {
    const controller = new AbortController();
    fetch(selectedUrl, {
      cache: "no-store",
      signal: controller.signal,
    })
      .then(async (response) => {
        if (!response.ok) {
          setEvent(null);
          setError(requestError(response.status));
          return null;
        }
        return (await response.json()) as { event?: CalendarEventDetail };
      })
      .then(async (data) => {
        if (data === null) return;
        if (!data?.event || !Array.isArray(data.event.attendees)) {
          setEvent(null);
          setError("Phản hồi sự kiện không hợp lệ. Hãy tải lại.");
          return;
        }
        setEvent(data.event);
        setPattern(null);
        setOccurrenceClock(null);
        setStalePreview(false);
        setOccurrenceTitle(data.event.title);
        setOccurrenceDescription(data.event.description ?? "");
        if (occurrenceDate) setOccurrenceStartDate(data.event.start_date);
      })
      .catch((cause: unknown) => {
        if (cause instanceof DOMException && cause.name === "AbortError")
          return;
        setEvent(null);
        setError("Không thể tải sự kiện. Hãy thử lại.");
      })
      .finally(() => {
        if (!controller.signal.aborted) setLoading(false);
      });
    return () => controller.abort();
  }, [selectedUrl, occurrenceDate, retry]);

  async function refreshDetail(showRoot = false, savedOccurrence = false) {
    const result = await fetch(
      showRoot ? detailUrl : selectedUrl,
      { cache: "no-store" },
    );
    if (!result.ok) {
      setEvent(null);
      setError(requestError(result.status));
      return false;
    }
    const data = (await result.json()) as { event: CalendarEventDetail };
    const next = data.event;
    const before = event?.occurrence_impact?.this_occurrence;
    const after = next.occurrence_impact?.this_occurrence;
    if (savedOccurrence) {
      setOccurrenceTitle(next.title);
      setOccurrenceDescription(next.description ?? "");
      setOccurrenceStartDate(next.start_date);
      setPattern(null);
      setOccurrenceClock(null);
      occurrenceCommand.current = null;
    } else if (before && after && (before.eventVersion !== after.eventVersion ||
        before.seriesVersion !== after.seriesVersion)) {
      setStalePreview(true);
    }
    setEvent(next);
    return true;
  }

  function refreshImpact() {
    if (occurrenceDate && event?.occurrence_impact)
      void refreshDetail().catch(() => setStalePreview(true));
  }

  async function unlinkSource(link: CalendarEventDetail["source_links"][number], label: string) {
    if (pending || !window.confirm(`Gỡ liên kết với ${label}? Sự kiện và dữ liệu gốc đều được giữ lại.`)) return;
    setPending(link.link_id);
    setFeedback("");
    try {
      const response = await fetch(`${detailUrl}/sources/${link.link_id}`, {
        method: "DELETE",
        headers: { "content-type": "application/json" },
        body: JSON.stringify({ commandId: crypto.randomUUID(), expectedVersion: Number(link.version) }),
      });
      if (await refreshDetail()) {
        setFeedback(response.ok
          ? "Đã gỡ liên kết. Sự kiện và dữ liệu gốc vẫn được giữ."
          : "Không thể gỡ liên kết. Hãy kiểm tra quyền và phiên bản hiện tại.");
      }
    } catch {
      setFeedback("Chưa xác nhận được kết quả. Hãy tải lại để kiểm tra liên kết.");
    } finally {
      setPending(null);
    }
  }

  async function resolveSourceSchedule(
    link: CalendarEventDetail["source_links"][number],
    action: "apply" | "keep",
    label: string,
  ) {
    const review = link.review;
    if (pending || !review) return;
    const message = action === "apply"
      ? `Áp dụng giờ đề xuất từ ${label} cho sự kiện? Thời gian nguồn không bị sửa.`
      : link.state === "pending_sync"
        ? "Xác nhận giữ thời gian sự kiện hiện tại để đồng bộ lại với nguồn?"
        : `Giữ giờ sự kiện hiện tại và từ chối đề xuất từ ${label}?`;
    if (!window.confirm(message)) return;
    setPending(link.link_id);
    setFeedback("");
    const fingerprint = [link.link_id, action, link.version, review.event_version, review.source_version].join("|");
    if (sourceCommand.current?.fingerprint !== fingerprint)
      sourceCommand.current = { fingerprint, commandId: crypto.randomUUID() };
    try {
      const response = await fetch(`${detailUrl}/sources/${link.link_id}`, {
        method: "PATCH",
        headers: { "content-type": "application/json" },
        body: JSON.stringify({
          commandId: sourceCommand.current.commandId,
          action,
          eventVersion: review.event_version,
          linkVersion: Number(link.version),
          sourceVersion: review.source_version,
        }),
      });
      if (!response.ok) {
        if ([401, 403, 404, 409].includes(response.status)) await refreshDetail();
        setFeedback(response.status === 409
          ? "Trạng thái liên kết đã thay đổi. Hãy kiểm tra đề xuất hiện tại trước khi đồng bộ."
          : response.status === 403
            ? "Quyền đồng bộ đã thay đổi. Tải lại để kiểm tra quyền hiện tại."
            : response.status === 400
              ? "Không thể áp dụng thời gian này. Kiểm tra lại đề xuất từ nguồn."
              : "Chưa đồng bộ được với nguồn. Hãy thử lại; lệnh sẽ an toàn khi gửi lại.");
        return;
      }
      if (await refreshDetail()) {
        sourceCommand.current = null;
        setFeedback(action === "apply"
          ? "Đã áp dụng giờ nguồn và xác nhận đồng bộ."
          : link.state === "pending_sync"
            ? "Đã xác nhận giữ giờ sự kiện và đồng bộ lại với nguồn."
            : "Đã giữ giờ sự kiện và từ chối đề xuất của nguồn.");
      }
    } catch {
      setFeedback("Chưa xác nhận được đồng bộ với nguồn. Hãy thử lại; lệnh sẽ an toàn khi gửi lại.");
    } finally {
      setPending(null);
    }
  }

  async function invite(participantId: string) {
    if (pending) return;
    setPending(participantId);
    setFeedback("");
    try {
      const result = await fetch(
        `/api/calendar/events/${encodeURIComponent(eventId)}/participants`,
        {
          method: "POST",
          headers: { "Content-Type": "application/json" },
          body: JSON.stringify({ participantId, confirmed: true }),
        },
      );
      if (!result.ok) {
        setFeedback(
          "Chưa gửi được lời mời. Kiểm tra quyền chia sẻ và thử lại.",
        );
        if (result.status === 401 || result.status === 403)
          await refreshDetail();
        return;
      }
      const data = (await result.json()) as { event: CalendarEventDetail };
      setEvent(data.event);
      setFeedback("Đã thêm người tham gia. Phản hồi ban đầu là Chưa phản hồi.");
    } catch {
      setFeedback("Chưa xác nhận được lời mời. Bạn có thể thử lại.");
    } finally {
      setPending(null);
    }
  }

  async function respond(response: (typeof responses)[number][0]) {
    if (!event || pending) return;
    setPending(response);
    setFeedback("");
    try {
      const result = await fetch(
        `/api/calendar/events/${encodeURIComponent(eventId)}/attendance`,
        {
          method: "PATCH",
          headers: { "Content-Type": "application/json" },
          body: JSON.stringify({ response }),
        },
      );
      if (!result.ok) {
        if (result.status === 401 || result.status === 403)
          await refreshDetail();
        setFeedback(
          result.status === 403
            ? "Quyền đã thay đổi. Tải lại sự kiện để kiểm tra quyền hiện tại."
            : result.status === 401
              ? "Phiên đăng nhập đã hết hạn. Đăng nhập lại để phản hồi."
              : "Không lưu được phản hồi. Hãy thử lại.",
        );
        return;
      }
      if (await refreshDetail()) setFeedback("Đã lưu phản hồi của bạn.");
    } catch {
      setFeedback("Không lưu được phản hồi do lỗi kết nối. Hãy thử lại.");
    } finally {
      setPending(null);
    }
  }

  const impactScope = cancelThisOccurrence || editOccurrenceDetails || occurrenceClock || pattern ? occurrenceScope : "this_occurrence";
  const preview = event?.occurrence_impact?.[impactScope];
  const anchor = impactScope === "entire_series" ? event?.series_start : occurrenceDate;
  const invalidPattern = !!pattern && (!anchor || !previewPattern(anchor, pattern, event?.recurrence_rule?.endDate).length ||
    !!(pattern.endDate && event?.recurrence_rule?.endDate && pattern.endDate > event.recurrence_rule.endDate));

  async function saveOccurrence() {
    if (!event || !occurrenceDate || pending) return;
    const scope = cancelThisOccurrence || editOccurrenceDetails || occurrenceClock || pattern ? occurrenceScope : "this_occurrence";
    const impact = event.occurrence_impact?.[scope];
    if (!impact || impact.originalDate !== occurrenceDate || stalePreview) return;
    const scopeMessages = {
      this_occurrence: "Chỉ cập nhật lần lặp ngày " + occurrenceDate + ".",
      this_and_following: "Cập nhật lần lặp ngày " + occurrenceDate + " và mọi lần sau. Những lần trước không đổi.",
      entire_series: "Cập nhật toàn bộ chuỗi.",
    };
    if (cancelThisOccurrence) {
      const message = {
        this_occurrence: "Chỉ hủy lần lặp ngày " + occurrenceDate + "?",
        this_and_following: "Hủy từ ngày " + occurrenceDate + " và mọi lần sau, kể cả những lần đã dời? Các lần trước đó vẫn được giữ.",
        entire_series: "Hủy toàn bộ chuỗi, kể cả những lần đã chỉnh riêng? Lịch sử và dữ liệu nguồn vẫn được giữ.",
      };
      if (!window.confirm(message[scope])) return;
    } else if (pattern) {
      if (invalidPattern || scope === "this_occurrence" || !window.confirm(scopeMessages[scope] +
          " Thay quy tắc lặp từ " + anchor + "? Ngày bị bỏ sẽ ngừng nhắc. Ngoại lệ và liên kết vẫn được lưu theo ngày gốc.")) return;
    } else if (occurrenceClock) {
      if (!window.confirm(scopeMessages[scope] + " Thay giờ trong phạm vi này và tính lại lời nhắc đang chờ? Ngày đã dời và các lần đã hủy vẫn được giữ.")) return;
    } else if (editOccurrenceDetails && scope !== "this_occurrence" && !window.confirm(
      scopeMessages[scope] + " Thay đổi tiêu đề hoặc mô tả đã lưu trong phạm vi này sẽ bị thay thế. Lần đã dời hoặc hủy vẫn giữ nguyên.",
    )) return;
    const fingerprint = `${occurrenceDate}|${occurrenceStartDate}|${cancelThisOccurrence}|${editOccurrenceDetails}|${occurrenceTitle}|${occurrenceDescription}|${scope}|${JSON.stringify([occurrenceClock, pattern])}`;
    if (occurrenceCommand.current?.fingerprint !== fingerprint)
      occurrenceCommand.current = { fingerprint, commandId: window.crypto.randomUUID() };
    setPending("occurrence");
    setFeedback("");
    try {
      if (!cancelThisOccurrence && !editOccurrenceDetails && event.time_zone && event.end_local &&
          (pattern || occurrenceClock || event.start_date !== occurrenceStartDate) && moveWarning?.fingerprint !== fingerprint) {
        const next = await checkConflicts({
          move: { eventId, originalDate: occurrenceDate, startDate: occurrenceClock || pattern ? event.start_date : occurrenceStartDate,
            ...(pattern && { pattern, scope }),
            ...(occurrenceClock && { timing: occurrenceClock, scope }) },
        }, event.time_zone, fingerprint);
        if (next) {
          setMoveWarning(next);
          return;
        }
      }
      setMoveWarning(null);
      const result = await fetch(`/api/calendar/events/${encodeURIComponent(eventId)}/occurrences`, {
        method: "POST",
        headers: { "Content-Type": "application/json" },
        body: JSON.stringify({
          commandId: occurrenceCommand.current.commandId,
          scope,
          impact,
          originalDate: occurrenceDate,
          ...(cancelThisOccurrence
            ? { cancelled: true }
            : pattern ? { changes: { pattern } }
            : occurrenceClock ? { changes: { timing: occurrenceClock } }
            : editOccurrenceDetails
              ? { changes: { title: occurrenceTitle.trim(), description: occurrenceDescription.trim() || null } }
              : { cancelled: false, overrideStartDate: occurrenceStartDate }),
        }),
      });
      if (!result.ok) {
        if (result.status === 409) {
          setStalePreview(true);
          return;
        }
        if (result.status === 403 || result.status === 401) await refreshDetail();
        setFeedback(result.status === 403
          ? "Quyền sửa occurrence không còn hiệu lực."
          : result.status === 400
            ? pattern ? "Kiểm tra quy tắc mới. Cần ít nhất một ngày chưa bị hủy." : "Kiểm tra ngày, giờ kết thúc và quy tắc giờ mùa hè của lần lặp."
            : "Chưa lưu được ngoại lệ. Hãy thử lại.");
        return;
      }
      if (pattern && scope === "entire_series" && occurrenceDate !== anchor) {
        setFeedback("Đã lưu quy tắc lặp mới. Mở lịch để xem các lần còn hiệu lực.");
        router.replace("/calendar/events/" + eventId);
        return;
      }
      setFeedback(cancelThisOccurrence
        ? scope === "this_occurrence"
          ? "Đã hủy occurrence này; các lần khác vẫn giữ nguyên."
          : scope === "this_and_following"
            ? "Đã hủy occurrence này và các lần sau; lịch sử trước đó vẫn được giữ."
            : "Đã hủy cả chuỗi sự kiện."
        : pattern ? "Đã lưu quy tắc lặp mới."
        : occurrenceClock ? "Đã cập nhật giờ và tính lại lời nhắc đang chờ."
        : editOccurrenceDetails
          ? scope === "this_occurrence"
            ? "Đã cập nhật occurrence này."
            : scope === "this_and_following"
              ? "Đã cập nhật occurrence này và các lần sau."
              : "Đã cập nhật cả chuỗi sự kiện."
          : "Đã lưu ngày mới cho occurrence này.");
      await refreshDetail(cancelThisOccurrence, true);
    } catch {
      setFeedback("Chưa xác nhận được thay đổi occurrence. Hãy thử lại.");
    } finally {
      setPending(null);
    }
  }

  function beginEventEdit(event: CalendarEventDetail) {
    setEditConflict(null);
    editCommand.current = null;
    setEditTitle(event.title);
    setEditLocation(event.location ?? "");
    setEditCategory(event.category);
    setEditStatus(event.status);
    setEditDescription(event.description ?? "");
    setEditStartDate(event.start_date);
    setEditEndDate(event.end_date ?? event.end_local?.slice(0, 10) ?? "");
    setEditStartTime(event.start_local?.slice(11, 16) ?? "");
    setEditEndTime(event.end_local?.slice(11, 16) ?? "");
    setEditTimeZone(event.time_zone ?? "");
    setEditStartOffset(event.start_offset_minutes?.toString() ?? "");
    setEditEndOffset(event.end_offset_minutes?.toString() ?? "");
    setEditWarning(null);
    setEditBase(event);
    setFeedback("");
  }

  async function saveEventEdit() {
    const event = editBase;
    if (!event || event.id !== eventId || editPending || editConflict) return;
    const startLocal = `${editStartDate}T${editStartTime}`;
    const endLocal = editEndTime ? `${editEndDate || editStartDate}T${editEndTime}` : undefined;
    const startOffsets = event.is_all_day ? [] : localOffsetChoices(startLocal, editTimeZone);
    const endOffsets = endLocal ? localOffsetChoices(endLocal, editTimeZone) : [];
    if (startOffsets.length > 1 && !startOffsets.includes(Number(editStartOffset))) {
      setFeedback("Chọn lần xuất hiện của giờ bắt đầu trong múi giờ này.");
      return;
    }
    if (endOffsets.length > 1 && !endOffsets.includes(Number(editEndOffset))) {
      setFeedback("Chọn lần xuất hiện của giờ kết thúc trong múi giờ này.");
      return;
    }
    const timing = event.is_all_day
      ? { kind: "all_day", startDate: editStartDate, ...(editEndDate ? { endDate: editEndDate } : {}) }
      : {
          kind: "timed",
          startLocal,
          ...(endLocal ? { endLocal } : {}),
          timeZone: editTimeZone,
          ...(startOffsets.length > 1 && editStartOffset !== ""
            ? { startOffsetMinutes: Number(editStartOffset) }
            : {}),
          ...(endOffsets.length > 1 && editEndOffset !== ""
            ? { endOffsetMinutes: Number(editEndOffset) }
            : {}),
        };
    const fingerprint = JSON.stringify([event.version, editTitle, editDescription, editLocation, editCategory, editStatus, timing]);
    if (editStatus === "completed" && !window.confirm("Hoàn thành sự kiện và dừng lời nhắc chưa gửi? Bạn sẽ không thể chỉnh sửa tiếp.")) return;
    if (editCommand.current?.fingerprint !== fingerprint)
      editCommand.current = { fingerprint, commandId: window.crypto.randomUUID() };
    setEditPending(true);
    setFeedback("");
    try {
      if ("startLocal" in timing && endLocal && editWarning?.fingerprint !== fingerprint) {
        const start = resolveLocalDateTime(startLocal, editTimeZone, timing.startOffsetMinutes).instant;
        const end = resolveLocalDateTime(endLocal, editTimeZone, timing.endOffsetMinutes).instant;
        if (!event.start_at || !event.end_at || Date.parse(start) !== +new Date(event.start_at) ||
            Date.parse(end) !== +new Date(event.end_at)) {
          const next = await checkConflicts({ start, end, excludeId: eventId }, editTimeZone, fingerprint);
          if (next) {
            setEditWarning(next);
            return;
          }
        }
      }
      setEditWarning(null);
      const result = await fetch(`/api/calendar/events/${encodeURIComponent(eventId)}`, {
        method: "PATCH",
        headers: { "Content-Type": "application/json" },
        body: JSON.stringify({
          commandId: editCommand.current.commandId,
          expectedVersion: Number(event.version),
          title: editTitle,
          category: editCategory,
          location: editLocation.trim() || null,
          status: editStatus,
          description: editDescription.trim() || null,
          timing,
        }),
      });
      if (!result.ok) {
        if ([401, 403, 404].includes(result.status)) {
          setEditBase(null);
          await refreshDetail();
          setFeedback("Quyền sửa sự kiện đã thay đổi.");
        } else if (result.status === 409) {
          const latest = await fetch(detailUrl, { cache: "no-store" });
          if (!latest.ok) {
            if ([401, 403, 404].includes(latest.status)) {
              setEditBase(null);
              setEvent(null);
              setError(requestError(latest.status));
              return;
            }
            throw new Error("Cannot read the current revision");
          }
          const { event: current } = await latest.json() as { event: CalendarEventDetail };
          setEvent(current);
          if (!current.can_manage || !["tentative", "confirmed"].includes(current.status)) {
            setEditBase(null);
            setFeedback("Sự kiện đã đổi trạng thái hoặc bạn không còn quyền chỉnh sửa. Thay đổi chưa được lưu.");
          } else {
            setEditConflict(current);
          }
        } else {
          setFeedback("Không lưu được thay đổi sự kiện. Hãy kiểm tra các trường và thử lại.");
        }
        return;
      }
      setEditBase(null);
      if (await refreshDetail()) setFeedback("Đã cập nhật sự kiện.");
    } catch {
      setFeedback("Chưa xác nhận được thay đổi. Hãy thử lưu lại.");
    } finally {
      setEditPending(false);
    }
  }
  async function cancelEvent() {
    if (!event || !window.confirm("Hủy sự kiện này? Sự kiện sẽ được giữ trong lịch sử.")) return;
    setCancelPending(true);
    setError("");
    try {
      const response = await fetch(`/api/calendar/events/${encodeURIComponent(eventId)}/cancel`, {
        method: "POST",
        headers: { "Content-Type": "application/json" },
        body: JSON.stringify({ commandId: crypto.randomUUID(), expectedVersion: Number(event.version), scope: "event", confirmed: true }),
      });
      if (!response.ok) {
        setFeedback(response.status === 409 ? "Sự kiện đã đổi. Hãy tải lại trước khi hủy." : "Không thể hủy sự kiện.");
        return;
      }
      await refreshDetail();
      setFeedback("Đã hủy sự kiện.");
    } catch {
      setFeedback("Không thể hủy sự kiện. Hãy thử lại.");
    } finally {
      setCancelPending(false);
    }
  }

  async function trashEvent() {
    if (!event || trashPending) return;
    const scope = event.recurrence_rule ? "series" : "event";
    const label = scope === "series" ? "chuỗi sự kiện" : "sự kiện";
    if (!window.confirm(`Chuyển ${label} vào Thùng rác? Có thể khôi phục trong 30 ngày. Khi xóa vĩnh viễn, các liên kết sẽ được gỡ và dữ liệu nguồn vẫn được giữ.`)) return;
    setTrashPending(true);
    setFeedback("");
    try {
      const response = await fetch(`/api/calendar/events/${encodeURIComponent(eventId)}/trash`, {
        method: "POST",
        headers: { "Content-Type": "application/json" },
        body: JSON.stringify({
          commandId: crypto.randomUUID(),
          expectedVersion: Number(event.version),
          scope,
          confirmed: true,
        }),
      });
      if (!response.ok) {
        if (response.status === 401 || response.status === 403) await refreshDetail();
        setFeedback(response.status === 409
          ? "Sự kiện đã thay đổi. Tải lại trước khi chuyển vào Thùng rác."
          : response.status === 403
            ? "Chỉ chủ sở hữu hiện tại có thể chuyển sự kiện vào Thùng rác."
            : "Không thể chuyển sự kiện vào Thùng rác.");
        return;
      }
      router.push("/account/trash");
    } catch {
      setFeedback("Chưa xác nhận được thao tác. Hãy tải lại chi tiết trước khi thử lại.");
    } finally {
      setTrashPending(false);
    }
  }

  const startOffsets = event && !event.is_all_day
    ? localOffsetChoices(`${editStartDate}T${editStartTime}`, editTimeZone)
    : [];
  const endOffsets = editEndTime
    ? localOffsetChoices(`${editEndDate || editStartDate}T${editEndTime}`, editTimeZone)
    : [];

  return (
    <main className={styles.page} aria-busy={loading}>
      <nav className={styles.breadcrumbs} aria-label="Điều hướng sự kiện">
        <Link href="/calendar">← Quay lại lịch</Link>
      </nav>
      {loading ? (
        <p className={styles.notice} role="status">
          Đang tải chi tiết sự kiện…
        </p>
      ) : error ? (
        <section className={styles.error} role="alert">
          <h1>Không mở được sự kiện</h1>
          <p>{error}</p>
          <button
            type="button"
            onClick={() => {
              setLoading(true);
              setError("");
              setRetry((count) => count + 1);
            }}
          >
            Thử lại
          </button>
        </section>
      ) : event ? (
        <article className={styles.card}>
          <header className={styles.header}>
            <p className={styles.eyebrow}>OUR SPACE · LỊCH</p>
            <h1>{event.title}</h1>
            <p>
              {choices.category[event.category as keyof typeof choices.category]} ·{" "}
              {choices.status[event.status as keyof typeof choices.status]}
            </p>
          </header>
          <dl className={styles.details}>
            <div>
              <dt>Thời gian gốc</dt>
              <dd>{timingLabel(event)}</dd>
            </div>
            <div>
              <dt>Múi giờ</dt>
              <dd>{event.time_zone ?? "Theo ngày địa phương"}</dd>
            </div>
            {!event.is_all_day && event.start_at && (
              <div>
                <dt>Giờ của tôi · {preferences.timezone}</dt>
                <dd>
                  {formatDateTime(event.start_at)}
                  {event.end_at && " – " + formatDateTime(event.end_at)}
                </dd>
              </div>
            )}
            <div>
              <dt>Hiển thị</dt>
              <dd>{event.shared ? "Lịch chung" : "Lịch cá nhân"} · {event.is_owner ? "Chủ sở hữu" : event.can_manage ? "Người chỉnh sửa" : "Người xem"}</dd>
            </div>
            {event.location && <div><dt>Địa điểm</dt><dd>{event.location}</dd></div>}
            {event.description && (
              <div>
                <dt>Mô tả</dt>
                <dd>{event.description}</dd>
              </div>
            )}
          </dl>
          {event.source_links.some(link => link.source_module !== "M01") && (
            <section aria-labelledby="event-sources-title">
              <h2 id="event-sources-title">Kế hoạch và hoạt động liên kết</h2>
              <ul>
                {event.source_links.map(link => {
                  if (link.source_module === "M01") return null;
                  const label = link.source_module === "M03" ? "Kế hoạch hẹn" : "Hoạt động";
                  const scope = link.scope === "series" ? "cả chuỗi"
                    : link.occurrence_key ? dateLabel(link.occurrence_key) : "sự kiện";
                  const review = link.review;
                  const proposal = review?.proposal;
                  return (
                    <li key={link.link_id}>
                      <span>{label} · {scope}</span>
                      {link.state === "pending_sync" && <p>Đang chờ đồng bộ với nguồn.</p>}
                      {link.state === "pending_sync" && <p>Sự kiện đã đổi giờ; nguồn cần xác nhận thời gian mới.</p>}
                      {link.state === "conflict" && <p>Thời gian chưa đồng bộ. Hãy kiểm tra thay đổi ở nguồn.</p>}
                      {proposal && <p>Đề xuất giờ từ nguồn: {timingLabel(proposal)}</p>}
                      {review?.proposal_stale && <p>Nguồn đã thay đổi sau đề xuất. Hãy gửi lại đề xuất trước khi đồng bộ.</p>}
                      {review?.can_resolve && link.state === "conflict" && proposal && (
                        <button type="button" disabled={!!pending} onClick={() => void resolveSourceSchedule(link, "apply", label)}>
                          Áp dụng giờ nguồn
                        </button>
                      )}
                      {review?.can_resolve && (link.state === "conflict" || link.state === "pending_sync") && (
                        <button type="button" disabled={!!pending} onClick={() => void resolveSourceSchedule(link, "keep", label)}>
                          {link.state === "pending_sync" ? "Xác nhận giữ giờ sự kiện" : "Giữ giờ sự kiện"}
                        </button>
                      )}
                      {link.can_unlink && (
                        <button type="button" disabled={!!pending} onClick={() => void unlinkSource(link, label)}>
                          Gỡ liên kết {label}
                        </button>
                      )}
                    </li>
                  );
                })}
              </ul>
            </section>
          )}
          <EventMedia onChanged={refreshImpact} eventId={eventId} canManage={event.can_manage} />
          <EventDiaryReferences onChanged={refreshImpact} eventId={eventId} eventVersion={Number(event.version)} canManage={event.can_manage} />
          <EventHistory event={event} />
          {event.is_owner && (
            <details id="sharing" className={styles.attendance}
              ref={(panel) => {
                if (panel && window.location.hash === "#sharing" && !panel.dataset.opened) {
                  panel.dataset.opened = "true";
                  panel.open = true;
                  panel.scrollIntoView();
                }
              }}>
              <summary>{event.shared ? "Quản lý lịch chung và thu hồi quyền" : "Chuyển sang lịch chung"}</summary>
              <p>Chia sẻ toàn bộ sự kiện, gồm địa điểm và các lần lặp. Lời mời tham gia và nhắc lịch được đặt riêng.</p>
              <p>Thu hồi quyền cuối cùng đưa sự kiện về lịch cá nhân và dừng lời nhắc của người mất quyền.</p>
              <SharingPanel key={eventId + sharingRevision} resourceId={eventId} onChanged={() => {
                setSharingRevision((value) => value + 1);
                void refreshDetail().catch(() => setError("Hãy tải lại để kiểm tra quyền mới."));
              }} />
            </details>
          )}
          {event.can_manage && ["tentative", "confirmed"].includes(event.status) && !event.recurrence_rule && (
            editBase?.id === eventId ? (
              <section className={styles.attendance} aria-labelledby="event-edit-title" onChangeCapture={() => setEditWarning(null)}>
                <h2 id="event-edit-title">Chỉnh sửa sự kiện</h2>
                <label className={styles.responseForm}>
                  Tiêu đề
                  <input value={editTitle} maxLength={160} disabled={editPending} onChange={(change) => setEditTitle(change.target.value)} />
                </label>
                <label className={styles.responseForm}>
                  Mô tả
                  <textarea value={editDescription} maxLength={4000} disabled={editPending} onChange={(change) => setEditDescription(change.target.value)} />
                </label>
                <label className={styles.responseForm}>
                  Địa điểm
                  <input value={editLocation} maxLength={300} disabled={editPending} onChange={(e) => setEditLocation(e.target.value)} />
                </label>
                <label className={styles.responseForm}>
                  Danh mục
                  <select value={editCategory} disabled={editPending} onChange={(e) => setEditCategory(e.target.value)}>
                    {Object.entries(choices.category).map(([id, label]) => <option key={id} value={id}>{label}</option>)}
                  </select>
                </label>
                <label className={styles.responseForm}>
                  Trạng thái
                  <select value={editStatus} disabled={editPending} onChange={(e) => setEditStatus(e.target.value)}>
                    <option value="tentative">Dự kiến</option>
                    <option value="confirmed">Đã xác nhận</option>
                    {event.is_owner && <option value="completed">Đã hoàn thành</option>}
                  </select>
                </label>
                <label className={styles.responseForm}>
                  Ngày bắt đầu mới
                  <input type="date" value={editStartDate} disabled={editPending} onChange={(change) => setEditStartDate(change.target.value)} />
                </label>
                {event.is_all_day ? (
                  <label className={styles.responseForm}>
                    Ngày kết thúc mới (không bắt buộc)
                    <input type="date" value={editEndDate} disabled={editPending} onChange={(change) => setEditEndDate(change.target.value)} />
                  </label>
                ) : (
                  <>
                    <label className={styles.responseForm}>
                      Giờ bắt đầu mới
                      <input type="time" value={editStartTime} disabled={editPending} onChange={(change) => setEditStartTime(change.target.value)} />
                    </label>
                    {startOffsets.length > 1 && (
                      <label className={styles.responseForm}>
                        Lần xuất hiện của giờ bắt đầu
                        <select value={startOffsets.includes(Number(editStartOffset)) ? editStartOffset : ""} disabled={editPending} onChange={(change) => setEditStartOffset(change.target.value)}>
                          <option value="">Chọn offset múi giờ</option>
                          {startOffsets.map((offset) => (
                            <option key={offset} value={offset}>
                              {offsetLabel(offset)} · offset {offset} phút
                            </option>
                          ))}
                        </select>
                      </label>
                    )}
                    <label className={styles.responseForm}>
                      Giờ kết thúc mới (không bắt buộc)
                      <input
                        type="time"
                        value={editEndTime}
                        disabled={editPending}
                        onChange={(change) => {
                          setEditEndTime(change.target.value);
                          if (!change.target.value) {
                            setEditEndDate("");
                            setEditEndOffset("");
                          }
                        }}
                      />
                    </label>
                    {editEndTime && (
                      <label className={styles.responseForm}>
                        Ngày kết thúc mới
                        <input
                          type="date"
                          value={editEndDate || editStartDate}
                          disabled={editPending}
                          onChange={(change) => setEditEndDate(change.target.value)}
                        />
                      </label>
                    )}
                    {endOffsets.length > 1 && (
                      <label className={styles.responseForm}>
                        Lần xuất hiện của giờ kết thúc
                        <select value={endOffsets.includes(Number(editEndOffset)) ? editEndOffset : ""} disabled={editPending} onChange={(change) => setEditEndOffset(change.target.value)}>
                          <option value="">Chọn offset múi giờ</option>
                          {endOffsets.map((offset) => (
                            <option key={offset} value={offset}>
                              {offsetLabel(offset)} · offset {offset} phút
                            </option>
                          ))}
                        </select>
                      </label>
                    )}
                    <label className={styles.responseForm}>
                      Múi giờ sự kiện
                      <input value={editTimeZone} maxLength={64} disabled={editPending} onChange={(change) => setEditTimeZone(change.target.value)} />
                    </label>
                  </>
                )}
                {editWarning && <ConflictWarning warning={editWarning} zone={editTimeZone} />}
                {editConflict && (
                  <div role="alert" className={styles.responseForm}>
                    <strong>Sự kiện đã thay đổi. Bản nháp của bạn chưa được lưu.</strong>
                    <p>Bản đã lưu: {editConflict.title} · {timingLabel(editConflict)}</p>
                    <p>{choices.category[editConflict.category as keyof typeof choices.category]} · {editConflict.status === "confirmed" ? "Đã xác nhận" : "Dự kiến"}</p>
                    <p>Địa điểm: {editConflict.location || "Chưa có"}</p>
                    <p>Mô tả: {editConflict.description || "Chưa có"}</p>
                    <button type="button" onClick={() => beginEventEdit(editConflict)}>
                      Bỏ bản nháp và sửa từ bản đã lưu
                    </button>
                  </div>
                )}
                <button type="button" disabled={editPending || Boolean(editConflict)} onClick={() => void saveEventEdit()}>
                  {editPending ? "Đang lưu…" : editWarning ? "Vẫn lưu thay đổi" : "Lưu thay đổi"}
                </button>
                <button type="button" disabled={editPending} onClick={() => { setEditBase(null); setEditConflict(null); }}>Bỏ chỉnh sửa</button>
              </section>
            ) : (
              <button type="button" onClick={() => beginEventEdit(event)}>Chỉnh sửa sự kiện</button>
            )
          )}
          {!event.recurrence_rule && event.can_manage && ["tentative", "confirmed"].includes(event.status) && (
            <button type="button" disabled={cancelPending} onClick={() => void cancelEvent()}>
              {cancelPending ? "Đang hủy…" : "Hủy sự kiện"}
            </button>
          )}
          {event.is_owner && event.can_manage && event.status !== "completed" && (
            <button type="button" disabled={trashPending} onClick={() => void trashEvent()}>
              {trashPending ? "Đang chuyển vào Thùng rác…" : "Chuyển vào Thùng rác"}
            </button>
          )}
          {event.is_owner && event.end_at && ["tentative","confirmed"].includes(event.status) &&
            <BusySettings key={eventId + (occurrenceDate ?? event.start_date) + feedback}
              eventId={eventId} date={occurrenceDate ?? event.start_date} />}
          {event.status !== "cancelled" && event.status !== "completed" && (event.is_all_day || event.end_at) && (
            <ReminderSettings onChanged={refreshImpact}
              key={eventId + (occurrenceDate ?? event.start_date) + calendarPreferences.default_reminder_offsets.join(",") + (event.occurrence_impact?.this_occurrence.seriesVersion ?? "")}
              eventId={eventId} date={occurrenceDate ?? event.start_date} allDay={event.is_all_day}
              defaultOffsets={calendarPreferences.default_reminder_offsets} />
          )}
          {!occurrenceDate && event.recurrence_rule && event.can_manage && ["tentative", "confirmed"].includes(event.status) && (
            <p>Để sửa hoặc hủy lịch lặp, hãy mở một lần lặp trên lịch và chọn phạm vi thay đổi.</p>
          )}
          {occurrenceDate && event.occurrence_impact && event.recurrence_rule && event.can_manage && ["tentative", "confirmed"].includes(event.status) && (
            <section className={styles.attendance} aria-labelledby="occurrence-edit-title" onChangeCapture={() => setMoveWarning(null)}>
              <h2 id="occurrence-edit-title">Occurrence của chuỗi lặp</h2>
              <p>Ngày đang chọn: {occurrenceDate}. Khi đổi ngày, thao tác chỉ áp dụng cho occurrence này.</p>
              <label className={styles.responseForm}>
                Ngày mới cho occurrence
                <input type="date" value={occurrenceStartDate} disabled={cancelThisOccurrence || editOccurrenceDetails || !!pattern || !!occurrenceClock || pending !== null} onChange={(change) => setOccurrenceStartDate(change.target.value)} />
              </label>
              <label className={styles.responseForm + " " + styles.occurrenceToggle}>
                <input type="checkbox" checked={cancelThisOccurrence} disabled={pending !== null} onChange={(change) => { setCancelThisOccurrence(change.target.checked); setPattern(null); setEditOccurrenceDetails(false); setOccurrenceClock(null); setOccurrenceScope("this_occurrence"); }} />
                Hủy recurrence
              </label>
              <label className={styles.responseForm + " " + styles.occurrenceToggle}>
                <input type="checkbox" checked={editOccurrenceDetails} disabled={pending !== null || cancelThisOccurrence || !!pattern || !!occurrenceClock} onChange={(change) => setEditOccurrenceDetails(change.target.checked)} />
                Chỉnh sửa tiêu đề và mô tả
              </label>
              {!event.is_all_day && event.start_local && (
                <label className={styles.responseForm + " " + styles.occurrenceToggle}>
                  <input type="checkbox" checked={!!occurrenceClock} disabled={pending !== null || cancelThisOccurrence || editOccurrenceDetails || !!pattern}
                    onChange={change => setOccurrenceClock(change.target.checked
                      ? { start: event.start_local!.slice(11, 16), end: event.end_local?.slice(11, 16) ?? null }
                      : null)} />
                  Đổi giờ lặp
                </label>
              )}
              <label className={styles.responseForm + " " + styles.occurrenceToggle}>
                <input type="checkbox" checked={!!pattern}
                  disabled={pending !== null || cancelThisOccurrence || editOccurrenceDetails || !!occurrenceClock}
                  onChange={change => {
                    setOccurrenceScope(change.target.checked ? "this_and_following" : "this_occurrence");
                    setPattern(change.target.checked ? { frequency: "weekly", interval: 1, count: 0 } : null);
                  }} />
                Đổi quy tắc lặp
              </label>
              {occurrenceClock && (
                <>
                  <label className={styles.responseForm}>
                    Giờ bắt đầu mới
                    <input type="time" value={occurrenceClock.start} disabled={pending !== null}
                      onChange={change => setOccurrenceClock({ ...occurrenceClock, start: change.target.value })} />
                  </label>
                  {occurrenceClock.end !== null && (
                    <label className={styles.responseForm}>
                      Giờ kết thúc mới
                      <input type="time" value={occurrenceClock.end} disabled={pending !== null}
                        onChange={change => setOccurrenceClock({ ...occurrenceClock, end: change.target.value })} />
                    </label>
                  )}
                  <p>Giữ múi giờ {event.time_zone} và số đêm. Khi đổi giờ mùa hè, giờ không tồn tại sẽ
                    {event.recurrence_rule.dstGapPolicy === "shift_forward" ? " dịch về sau theo khoảng chuyển giờ" : " bị bỏ qua"}.
                    Giờ lặp lại dùng lần {event.recurrence_rule.dstFoldPolicy === "later" ? "sau" : "đầu"}.</p>
                </>
              )}
              {editOccurrenceDetails && (
                <>
                  <label className={styles.responseForm}>
                    Tiêu đề
                    <input value={occurrenceTitle} maxLength={160} disabled={pending !== null} onChange={(change) => setOccurrenceTitle(change.target.value)} />
                  </label>
                  <label className={styles.responseForm}>
                    Mô tả
                    <textarea value={occurrenceDescription} maxLength={4000} disabled={pending !== null} onChange={(change) => setOccurrenceDescription(change.target.value)} />
                  </label>
                </>
              )}
              <label className={styles.field}>
                Phạm vi thay đổi
                <select
                  value={occurrenceScope}
                  disabled={(!cancelThisOccurrence && !editOccurrenceDetails && !pattern && !occurrenceClock) || pending !== null}
                  onChange={(change) => setOccurrenceScope(change.target.value as typeof occurrenceScope)}
                >
                  <option value="this_occurrence" disabled={!!pattern}>Chỉ occurrence này</option>
                  <option value="this_and_following">Occurrence này và các lần sau</option>
                  <option value="entire_series">Cả chuỗi</option>
                </select>
              </label>
              {pattern && anchor && (
                <PatternFields event={event} pattern={pattern} anchor={anchor} cutoff={event.recurrence_rule.endDate}
                  onChange={setPattern} disabled={pending !== null} />
              )}
              {preview && !stalePreview && (
                <div aria-live="polite" role="group" aria-label="Ảnh hưởng của thay đổi">
                  <strong>Ảnh hưởng trong phạm vi đã chọn</strong>
                  <p>{preview.moved} lần đã dời · {preview.cancelled} lần đã hủy · {preview.edited} lần đã sửa riêng</p>
                  <p>
                    Bạn có {preview.reminders} lời nhắc đang chờ trong phạm vi này.{" "}
                    {cancelThisOccurrence
                      ? "Các lời nhắc của những lần bị hủy sẽ dừng."
                      : pattern ? "Giữ lời nhắc cho những ngày gốc vẫn thuộc lịch mới."
                      : editOccurrenceDetails
                        ? "Sửa tiêu đề và mô tả không đổi giờ nhắc."
                        : "Các lời nhắc đang chờ sẽ được tính lại theo lịch mới. Lần đã gửi sẽ không nhắc lại."}
                  </p>
                  <p>
                    Liên kết bạn có thể xem gồm {preview.plans} kế hoạch hẹn, {preview.activities} hoạt động
                    và {preview.references} mục nhật ký hoặc media. Dữ liệu nguồn và phản hồi tham gia được giữ lại.
                  </p>
                </div>
              )}
              {stalePreview && (
                <div role="alert">
                  Lịch hoặc dữ liệu liên quan đã thay đổi. Hãy tải lại để xem ảnh hưởng trước khi sửa.
                  <button type="button" onClick={() => window.location.reload()}>Tải lại lịch</button>
                </div>
              )}
              {moveWarning && <ConflictWarning warning={moveWarning} zone={event.time_zone ?? "UTC"} />}
              {occurrenceClock && (
                <p role="status">Chỉ thay giờ trong phạm vi đã chọn, kể cả giờ đã sửa riêng. Giữ nguyên ngày đã dời,
                  các lần đã hủy và nội dung. Hệ thống kiểm tra trùng giờ cho tối đa 12 lần lặp.</p>
              )}
              {(cancelThisOccurrence || editOccurrenceDetails) && (
                <p role="status">
                  {occurrenceScope === "this_occurrence"
                    ? "Phạm vi là lần lặp đang mở."
                    : occurrenceScope === "this_and_following"
                      ? "Phạm vi bắt đầu từ lần đang mở. Các lần trước không đổi; sửa tiêu đề hoặc mô tả trước đó trong phạm vi sẽ bị thay thế. Ngày đã dời hoặc hủy vẫn giữ nguyên."
                      : "Phạm vi là toàn bộ chuỗi. Thay đổi tiêu đề hoặc mô tả đã lưu cho từng lần sẽ bị thay thế; ngày đã dời hoặc hủy vẫn giữ nguyên."}
                </p>
              )}
              <button type="button" disabled={!preview || stalePreview || invalidPattern || pending !== null || (!!occurrenceClock && (!occurrenceClock.start || occurrenceClock.end === "")) || (!cancelThisOccurrence && !editOccurrenceDetails && !pattern && !occurrenceClock && !occurrenceStartDate) || (editOccurrenceDetails && !occurrenceTitle.trim())} onClick={() => void saveOccurrence()}>
                {pending === "occurrence" ? "Đang lưu…" : moveWarning ? "Vẫn dời lịch" : "Lưu thay đổi occurrence"}
              </button>
            </section>
          )}
          <section
            className={styles.attendance}
            aria-labelledby="attendance-title"
          >
            <h2 id="attendance-title">Người tham gia và phản hồi</h2>
            {event.is_owner && (
              <div className={styles.responseForm}>
                <p>Mời tham gia</p>
                <p>
                  Chọn người tham gia sự kiện. Mỗi người tự quyết định phản hồi
                  của mình.
                </p>
                <div className={styles.responseOptions}>
                  {event.invitation_options
                    .filter(
                      (option) =>
                        !event.attendees.some(
                          (attendee) =>
                            attendee.participant_id === option.participant_id,
                        ),
                    )
                    .map((option) => (
                      <button
                        key={option.participant_id}
                        type="button"
                        disabled={pending !== null}
                        onClick={() => void invite(option.participant_id)}
                      >
                        {option.is_self
                          ? "Thêm tôi vào người tham gia"
                          : "Mời người được chia sẻ tham gia"}
                      </button>
                    ))}
                </div>
                <Link href={`/account/permissions/${eventId}`}>
                  Quản lý quyền chia sẻ sự kiện
                </Link>
              </div>
            )}
            {!event.attendees.length && <p>Chưa có người tham gia được mời.</p>}
            <ul className={styles.attendeeList}>
              {event.attendees.map((attendee) => (
                <li key={attendee.participant_id}>
                  <span>
                    {attendee.display_name ??
                      (attendee.is_self
                        ? "Bạn"
                        : attendee.is_owner
                          ? "Chủ sự kiện"
                          : "Người được mời")}
                    {attendee.is_self && attendee.is_owner
                      ? " · chủ sự kiện"
                      : ""}
                  </span>
                  <strong>{responseLabels[attendee.response]}</strong>
                </li>
              ))}
            </ul>
            <div className={styles.responseForm} aria-label="Phản hồi lời mời">
              <p>Phản hồi của bạn</p>
              {!event.attendees.some((attendee) => attendee.is_self) && (
                <p>Bạn chưa được mời tham gia sự kiện này.</p>
              )}
              <div className={styles.responseOptions}>
                {responses.map(([value, label]) => {
                  const current = event.attendees.find(
                    (attendee) => attendee.is_self,
                  )?.response;
                  return (
                    <button
                      key={value}
                      type="button"
                      aria-pressed={current === value}
                      disabled={
                        pending !== null ||
                        !event.attendees.some((attendee) => attendee.is_self)
                      }
                      onClick={() => void respond(value)}
                    >
                      {pending === value ? "Đang lưu…" : label}
                    </button>
                  );
                })}
              </div>
              <p className={styles.feedback} role="status" aria-live="polite">
                {feedback}
              </p>
            </div>
          </section>
          <InteractionPanel
            key={`m09-event-${eventId}`}
            sourceModule="M05"
            targetType="event"
            targetId={eventId}
            defaultExpanded={false}
            disclaimer="Bình luận không thay đổi phản hồi RSVP hay thêm người tham gia."
          />
        </article>
      ) : null}
    </main>
  );
}
