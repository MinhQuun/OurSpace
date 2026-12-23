type Span = { start: string; end: string };

export type Warning = { fingerprint: string; lines: string[] };

export async function checkConflicts(
  request: Span | (Span & { excludeId: string }) | { intervals: Span[] } |
    { move: { eventId: string; originalDate: string; startDate: string;
        timing?: { start: string; end: string | null }; scope?: string;
        pattern?: import("../recurrence/recurrence").RecurrenceRule } },
  timeZone: string,
  fingerprint: string,
): Promise<Warning | null> {
  try {
    const response = await fetch("/api/calendar/conflicts", {
      method: "POST", headers: { "Content-Type": "application/json" },
      body: JSON.stringify(request), cache: "no-store",
    });
    if (!response.ok) throw new Error("Conflict check unavailable");
    const result: { visible: (Span & { title: string })[]; busy: Span[] } = await response.json();
    const format = new Intl.DateTimeFormat("vi-VN", { timeZone, dateStyle: "short", timeStyle: "short" });
    const range = (span: Span) => format.formatRange(new Date(span.start), new Date(span.end));
    const lines = [
      ...(result.visible.length ? [`Số khoảng trùng với sự kiện bạn có quyền xem: ${result.visible.length}`] : []),
      ...result.visible.map((row) => row.title + " · " + range(row)),
      ...result.busy.map((row) => "Khoảng thời gian bận · " + range(row)),
    ];
    return lines.length ? { fingerprint, lines } : null;
  } catch {
    return { fingerprint, lines: ["Không kiểm tra được lịch trùng. Bạn vẫn có thể lưu."] };
  }
}

export function ConflictWarning({ warning, zone }: { warning: Warning; zone: string }) {
  return (
    <section role="alert">
      <strong>Kiểm tra trùng lịch · {zone}</strong>
      <ul>{warning.lines.map((line, index) => <li key={index}>{line}</li>)}</ul>
      Bạn có thể đổi giờ hoặc giữ cả hai sự kiện.
    </section>
  );
}
