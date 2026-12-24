import { beforeEach, describe, expect, it, vi } from "vitest";
vi.mock("server-only", () => ({}));
import { AuthProviderError } from "@/modules/account-platform/auth/provider.server";
import type { RecurrenceRule } from "./features/recurrence/recurrence";
import { CoupleCalendarService } from "./service.server";

const eventId = "20000000-0000-4000-8000-000000000001";
const commandId = "30000000-0000-4000-8000-000000000001";

function setup() {
  const query = vi.fn(async (sql: string, values: unknown[] = []) => {
    void sql;
    void values;
    return { rows: [{ id: eventId } as Record<string, unknown>] };
  });
  const service = new CoupleCalendarService({ query } as never);
  return { query, service };
}

describe("M05 canonical Event service", () => {
  let query: ReturnType<typeof setup>["query"];
  let service: CoupleCalendarService;

  beforeEach(() => {
    ({ query, service } = setup());
  });

  it("creates an all-day event with a date-only contract and idempotency key", async () => {
    const result = await service.create("A".repeat(43), {
      commandId,
      title: "  Our anniversary  ",
      category: "anniversary",
      timing: { kind: "all_day", startDate: "2026-02-28" },
    });
    expect(result).toEqual({ id: eventId });
    expect(query).toHaveBeenCalledOnce();
    const [sql, values] = query.mock.calls[0]!;
    expect(sql).toContain("app_internal.register_calendar_event_with_recurrence");
    expect(values).toEqual([
      expect.stringMatching(/^[0-9a-f]{64}$/),
      commandId,
      "Our anniversary",
      "anniversary",
      null,
      "tentative",
      true,
      "2026-02-28",
      null,
      null,
      null,
      null,
      null,
      null,
      null,
      null,
      null,
      null,
    ]);
  });

  it("submits a single private source event with resolved timezone and version", async () => {
    const input = {
      commandId, title: "Plan", category: "couple_date",
      source: { resourceId: eventId, version: 3 },
      timing: { kind: "timed", startLocal: "2028-02-29T19:00", timeZone: "Asia/Ho_Chi_Minh" },
    };
    await expect(service.create("A".repeat(43), input)).resolves.toEqual({ id: eventId });
    const [sql, args = []] = query.mock.calls[0]!;
    expect(sql).toContain("app_internal.add_calendar_source_event");
    expect(args.slice(1, 8)).toEqual([commandId, eventId, 3, "Plan", "couple_date", null, "tentative"]);
    const timing = JSON.parse(String(args[8]));
    expect(timing.slice(0, 4)).toEqual([false, "2028-02-29", null, "Asia/Ho_Chi_Minh"]);
    expect(new Date(timing[5]).toISOString()).toBe("2028-02-29T12:00:00.000Z");
    for (const extra of [
      { source: { ...input.source, version: 0 } }, { source: null }, { timing: {} },
      { source: { ...input.source, role: "editor" } }, { status: "cancelled" },
      { recurrenceRule: { frequency: "weekly", interval: 1 } },
    ]) {
      await expect(service.create("A".repeat(43), { ...input, ...extra }))
        .rejects.toMatchObject({ kind: "invalid_input" });
    }
    expect(query).toHaveBeenCalledOnce();
  });

  it("loads only the M02 media links authorized for the current Event and user", async () => {
    query.mockResolvedValueOnce({ rows: [{
      usage_id: "40000000-0000-4000-8000-000000000001",
      media_id: "50000000-0000-4000-8000-000000000001",
      variant_id: null,
      title: "Trip photo",
      mime_type: "image/jpeg",
      created_at: new Date("2028-01-01T00:00:00Z"),
      can_unlink: true,
    }] });
    const result = await service.mediaAttachments("A".repeat(43), eventId);
    expect(result.attachments).toEqual([{
      usageId: "40000000-0000-4000-8000-000000000001",
      mediaId: "50000000-0000-4000-8000-000000000001",
      variantId: null,
      title: "Trip photo",
      mimeType: "image/jpeg",
      createdAt: new Date("2028-01-01T00:00:00Z"),
      canUnlink: true,
    }]);
    expect(query.mock.calls[0]?.[0]).toContain("app_internal.list_calendar_event_media");
    expect(query.mock.calls[0]?.[1]).toEqual([expect.stringMatching(/^[0-9a-f]{64}$/), eventId]);
  });

  it("maps Diary references and available source choices from the M01 ACL projections", async () => {
    query
      .mockResolvedValueOnce({ rows: [{
        link_id: "60000000-0000-4000-8000-000000000001",
        entry_id: "70000000-0000-4000-8000-000000000001",
        title: "Weekend journal",
        event_date: "2028-01-02",
        source_version: "3",
        link_version: "1",
        can_unlink: true,
      }] })
      .mockResolvedValueOnce({ rows: [{
        entry_id: "70000000-0000-4000-8000-000000000002",
        title: null,
        event_date: "2028-01-03",
        source_version: "1",
      }] });
    const result = await service.diaryReferences("A".repeat(43), eventId);
    expect(result).toEqual({
      links: [{
        linkId: "60000000-0000-4000-8000-000000000001",
        entryId: "70000000-0000-4000-8000-000000000001",
        title: "Weekend journal",
        eventDate: "2028-01-02",
        sourceVersion: 3,
        linkVersion: 1,
        canUnlink: true,
      }],
      entries: [{
        id: "70000000-0000-4000-8000-000000000002",
        title: null,
        eventDate: "2028-01-03",
        version: 1,
      }],
    });
    expect(query.mock.calls.map(([sql]) => sql)).toEqual([
      expect.stringContaining("list_calendar_event_diary_links"),
      expect.stringContaining("list_calendar_linkable_diary_entries"),
    ]);
  });

  it("stores chosen timezone offsets and does not invent an end time", async () => {
    await service.create("A".repeat(43), {
      commandId,
      title: "Dinner",
      category: "couple_date",
      timing: {
        kind: "timed",
        startLocal: "2025-11-02T01:30",
        timeZone: "America/New_York",
        startOffsetMinutes: -300,
      },
    });
    const values = query.mock.calls[0]![1]!;
    expect(values[6]).toBe(false);
    expect(values[7]).toBe("2025-11-02");
    expect(values[9]).toBe("America/New_York");
    expect(values[10]).toBe("2025-11-02T01:30:00");
    expect(values[11]).toBe("2025-11-02T06:30:00.000Z");
    expect(values[12]).toBe(-300);
    expect(values.slice(13)).toEqual([null, null, null, null, null]);
  });

  it("rejects DST gaps, invalid timing, and extra fields before database access", async () => {
    const invalid = [
      {
        commandId,
        title: "Gap",
        category: "personal",
        timing: {
          kind: "timed",
          startLocal: "2025-03-09T02:30",
          timeZone: "America/New_York",
        },
      },
      {
        commandId,
        title: "Missing day",
        category: "personal",
        timing: { kind: "all_day", startDate: "2026-02-30" },
      },
      {
        commandId,
        title: "Unapproved field",
        category: "personal",
        timing: { kind: "all_day", startDate: "2026-02-28" },
        visibility: "shared",
      },
      {
        commandId,
        title: "Offset without end",
        category: "personal",
        timing: {
          kind: "timed",
          startLocal: "2026-03-01T09:00",
          timeZone: "UTC",
          endOffsetMinutes: 0,
        },
      },
    ];
    for (const value of invalid)
      await expect(
        service.create("A".repeat(43), value),
      ).rejects.toBeInstanceOf(AuthProviderError);
    expect(query).not.toHaveBeenCalled();
  });

  it("bounds range reads and validates calendar dates", async () => {
    await service.list("A".repeat(43), "2026-01-01", "2026-01-31");
    expect(query).toHaveBeenCalledWith(
      expect.stringContaining("start_date::text AS start_date"),
      [expect.stringMatching(/^[0-9a-f]{64}$/), "2026-01-01", "2026-01-31"],
    );
    await expect(
      service.list("A".repeat(43), "2026-02-30", "2026-03-01"),
    ).rejects.toBeInstanceOf(AuthProviderError);
  });

  it("expands authorized recurring sources into bounded stable calendar occurrences", async () => {
    query.mockResolvedValueOnce({
      rows: [{
        id: eventId,
        title: "Saturday",
        category: "personal",
        description: null,
        status: "confirmed",
        is_all_day: true,
        start_date: "2026-06-06",
        end_date: null,
        time_zone: null,
        start_local: null,
        start_at: null,
        start_offset_minutes: null,
        end_local: null,
        end_at: null,
        end_offset_minutes: null,
        created_at: new Date("2026-01-01T00:00:00Z"),
        updated_at: new Date("2026-01-01T00:00:00Z"),
        version: "1",
      }],
    });
    query.mockResolvedValueOnce({ rows: [{
      event_id: eventId,
      id: eventId,
      recurrence_rule: { frequency: "weekly", interval: 1, weekdays: [6], count: 4 },
      exceptions: { "2026-06-13": { startDate: "2026-06-14" } },
    }] });
    const result = await service.list("A".repeat(43), "2026-06-01", "2026-06-30");
    expect(result.map((item) => item.start_date)).toEqual([
      "2026-06-06", "2026-06-14", "2026-06-20", "2026-06-27",
    ]);
    expect(result.map((item) => item.occurrence_id)).toEqual([
      `${eventId}:2026-06-06`, `${eventId}:2026-06-13`,
      `${eventId}:2026-06-20`, `${eventId}:2026-06-27`,
    ]);
  });

  it("returns future occurrences when their series starts before the requested range", async () => {
    query.mockResolvedValueOnce({ rows: [] });
    query.mockResolvedValueOnce({
      rows: [{
        event_id: eventId,
        id: eventId,
        title: "Month end",
        category: "personal",
        description: null,
        status: "confirmed",
        is_all_day: true,
        start_date: "2026-01-31",
        end_date: null,
        time_zone: null,
        start_local: null,
        start_at: null,
        start_offset_minutes: null,
        end_local: null,
        end_at: null,
        end_offset_minutes: null,
        created_at: new Date("2026-01-01T00:00:00Z"),
        updated_at: new Date("2026-01-01T00:00:00Z"),
        version: "1",
        recurrence_rule: { frequency: "monthly", interval: 1, dayOfMonth: 31, count: 5 },
        exceptions: {},
      }],
    });

    const result = await service.list("A".repeat(43), "2026-02-01", "2026-05-31");

    expect(result.map((event) => event.start_date)).toEqual([
      "2026-02-28", "2026-03-31", "2026-04-30", "2026-05-31",
    ]);
  });

  it.each([
    ["confirmed", "completed", "completed"],
    ["confirmed", "cancelled", "cancelled"],
    ["cancelled", "confirmed", "cancelled"],
    ["completed", "tentative", "completed"],
  ])("projects legacy occurrence status for %s / %s as %s", async (status, previous, expected) => {
    query.mockResolvedValueOnce({ rows: [] });
    query.mockResolvedValueOnce({ rows: [{
      id: eventId, event_id: eventId, status, is_all_day: true, start_date: "2026-06-06",
      recurrence_rule: { frequency: "daily", interval: 1 }, exceptions: {},
    }] });
    query.mockResolvedValueOnce({ rows: [{
      event_id: eventId, scope: "this_occurrence", original_date: "2026-06-06",
      changes: { status: previous }, created_at: new Date(),
    }] });
    const result = await service.list("A".repeat(43), "2026-06-06", "2026-06-07");
    expect(result.map(row => row.status)).toEqual([expected, status]);
  });

  it("includes a multi-day recurring interval that began before the requested day", async () => {
    query.mockResolvedValueOnce({rows:[]});
    query.mockResolvedValueOnce({rows:[{
      id:eventId, event_id:eventId, status:"confirmed", is_all_day:false, title:"Retreat",
      start_date:"2028-02-01", start_local:"2028-02-01 23:00", end_local:"2028-02-06 02:00",
      time_zone:"UTC", recurrence_rule:{frequency:"weekly",interval:1},exceptions:{},
    }]});
    query.mockResolvedValueOnce({rows:[]});
    const result = await service.list("A".repeat(43),"2028-02-13","2028-02-13");
    expect(result).toMatchObject([{original_start_date:"2028-02-08",
      start_at:new Date("2028-02-08T23:00Z"),end_at:new Date("2028-02-13T02:00Z")}]);
  });

  it("keeps timed weekly wall-clock time across a DST boundary", async () => {
    query.mockResolvedValueOnce({ rows: [{
      id: eventId, title: "Sunday", category: "personal", description: null,
      status: "confirmed", is_all_day: false, start_date: "2026-03-01", end_date: null,
      time_zone: "America/New_York", start_local: "2026-03-01T10:00:00",
      start_at: new Date("2026-03-01T15:00:00Z"), start_offset_minutes: -300,
      end_local: null, end_at: null, end_offset_minutes: null,
      created_at: new Date("2026-01-01T00:00:00Z"), updated_at: new Date("2026-01-01T00:00:00Z"), version: "1",
    }] });
    query.mockResolvedValueOnce({ rows: [{
      event_id: eventId, id: eventId,
      recurrence_rule: { frequency: "weekly", interval: 1, weekdays: [0], count: 2, dstGapPolicy: "skip", dstFoldPolicy: "earlier" },
      exceptions: {},
    }] });
    const result = await service.list("A".repeat(43), "2026-03-01", "2026-03-08");
    expect(result.map((item) => item.start_local)).toEqual([
      "2026-03-01T10:00:00", "2026-03-08T10:00:00",
    ]);
    expect(result.map((item) => item.start_at?.toISOString())).toEqual([
      "2026-03-01T15:00:00.000Z", "2026-03-08T14:00:00.000Z",
    ]);
  });

  it("applies explicit gap and fold policies without drifting wall-clock time", async () => {
    const timedEvent = (startDate: string, startLocal: string, startAt: string, offset: number) => ({
      id: eventId, title: "DST series", category: "personal", description: null,
      status: "confirmed", is_all_day: false, start_date: startDate, end_date: null,
      time_zone: "America/New_York", start_local: startLocal.replace("T", " "),
      start_at: new Date(startAt), start_offset_minutes: offset,
      end_local: null, end_at: null, end_offset_minutes: null,
      created_at: new Date("2026-01-01T00:00:00Z"), updated_at: new Date("2026-01-01T00:00:00Z"), version: "1",
    });
    const series = (rule: RecurrenceRule) => ({ event_id: eventId, id: eventId, recurrence_rule: rule, exceptions: {} });

    query.mockResolvedValueOnce({ rows: [timedEvent("2026-03-01", "2026-03-01T02:30:00", "2026-03-01T07:30:00Z", -300)] });
    query.mockResolvedValueOnce({ rows: [series({ frequency: "weekly", interval: 1, weekdays: [0], count: 2, dstGapPolicy: "skip", dstFoldPolicy: "earlier" })] });
    const skipped = await service.list("A".repeat(43), "2026-03-01", "2026-03-08");
    expect(skipped.map((event) => event.start_local)).toEqual(["2026-03-01T02:30:00"]);

    query.mockResolvedValueOnce({ rows: [timedEvent("2026-03-01", "2026-03-01T02:30:00", "2026-03-01T07:30:00Z", -300)] });
    query.mockResolvedValueOnce({ rows: [series({ frequency: "weekly", interval: 1, weekdays: [0], count: 2, dstGapPolicy: "shift_forward", dstFoldPolicy: "earlier" })] });
    const shifted = await service.list("A".repeat(43), "2026-03-01", "2026-03-08");
    expect(shifted.map((event) => event.start_local)).toEqual(["2026-03-01T02:30:00", "2026-03-08T03:30:00"]);

    query.mockResolvedValueOnce({ rows: [timedEvent("2026-10-25", "2026-10-25T01:30:00", "2026-10-25T05:30:00Z", -240)] });
    query.mockResolvedValueOnce({ rows: [series({ frequency: "weekly", interval: 1, weekdays: [0], count: 2, dstGapPolicy: "skip", dstFoldPolicy: "later" })] });
    const folded = await service.list("A".repeat(43), "2026-10-25", "2026-11-01");
    expect(folded.map((event) => event.start_at?.toISOString())).toEqual(["2026-10-25T05:30:00.000Z", "2026-11-01T06:30:00.000Z"]);
  });

  it("uses the saved fold only for the original first occurrence, even when another moves onto it", async () => {
    query.mockResolvedValueOnce({ rows: [] });
    query.mockResolvedValueOnce({ rows: [{
      id: eventId, event_id: eventId, start_date: "2026-11-01", start_local: "2026-11-01 01:30:00",
      start_offset_minutes: -300, end_local: null, is_all_day: false, time_zone: "America/New_York",
      recurrence_rule: { frequency: "weekly", interval: 1, count: 2, dstFoldPolicy: "earlier", dstGapPolicy: "skip" },
      exceptions: { "2026-11-08": { startDate: "2026-11-01" } },
    }] });
    query.mockResolvedValueOnce({ rows: [] });
    const rows = await service.list("A".repeat(43), "2026-11-01", "2026-11-01");
    expect(rows.map(row => [row.original_start_date, row.start_at?.toISOString()])).toEqual([
      ["2026-11-01", "2026-11-01T06:30:00.000Z"],
      ["2026-11-08", "2026-11-01T05:30:00.000Z"],
    ]);
  });

  it("retains the chosen start fold when only the end clock changes", async () => {
    query.mockResolvedValueOnce({ rows: [] });
    query.mockResolvedValueOnce({ rows: [{
      id: eventId, event_id: eventId, start_date: "2032-11-07", start_local: "2032-11-07 01:30:00",
      start_offset_minutes: -300, end_local: "2032-11-07 02:30:00", end_offset_minutes: -300,
      is_all_day: false, time_zone: "America/New_York",
      recurrence_rule: { frequency: "weekly", interval: 1, count: 3, dstFoldPolicy: "earlier", dstGapPolicy: "skip" },
      exceptions: {},
    }] });
    query.mockResolvedValueOnce({ rows: [{
      event_id: eventId, scope: "this_occurrence", original_date: "2032-11-07",
      changes: { timing: { start: "01:30", end: "03:00" } }, created_at: new Date(),
    }] });
    const rows = await service.list("A".repeat(43), "2032-11-07", "2032-11-07");
    expect(rows[0]).toMatchObject({
      start_at: new Date("2032-11-07T06:30Z"), end_at: new Date("2032-11-07T08:00Z"),
    });
  });

  it("reads a permission-filtered Event detail with its participant responses", async () => {
    const attendee = {
      participant_id: "10000000-0000-4000-8000-000000000001",
      display_name: "Synthetic attendee",
      response: "no_response",
      responded_at: null,
      is_self: true,
      is_owner: true,
    };
    query.mockResolvedValueOnce({
      rows: [
        {
          id: eventId,
          title: "Dinner",
          attendees: [attendee],
        },
      ],
    });

    const result = await service.detail("A".repeat(43), eventId);

    expect(result).toMatchObject({
      id: eventId,
      title: "Dinner",
      attendees: [attendee],
    });
    expect(query).toHaveBeenCalledWith(
      expect.stringContaining("app_internal.read_calendar_event_detail"),
      [expect.stringMatching(/^[0-9a-f]{64}$/), eventId],
    );
    expect(result.attendees[0]?.display_name).toBe("Synthetic attendee");
  });

  it("writes only an allowed response for a valid Event reference", async () => {
    query.mockResolvedValueOnce({ rows: [{ response: "maybe" }] });

    await expect(
      service.respond("A".repeat(43), eventId, "maybe"),
    ).resolves.toEqual({ response: "maybe" });
    expect(query).toHaveBeenCalledWith(
      expect.stringContaining("app_internal.set_calendar_event_attendance"),
      [expect.stringMatching(/^[0-9a-f]{64}$/), eventId, "maybe"],
    );

    await expect(
      service.respond("A".repeat(43), eventId, "owner_is_going"),
    ).rejects.toBeInstanceOf(AuthProviderError);
    expect(query).toHaveBeenCalledOnce();
  });

  it("supports explicit occurrence scopes and writes a stable scope command", async () => {
    query.mockResolvedValueOnce({
      rows: [{
        start_date: "2026-06-06",
        recurrence_rule: { frequency: "weekly", interval: 1, weekdays: [6], count: 4 },
      }],
    } as never);
    await expect(service.setOccurrenceException("A".repeat(43), eventId, {
      commandId, impact: { seriesVersion: "2" },
      scope: "this_occurrence",
      originalDate: "2026-06-13",
      overrideStartDate: "2026-06-14",
      cancelled: false,
    })).resolves.toEqual({ saved: true });
    expect(query.mock.calls[1]?.[0]).toContain(
      "apply_calendar_occurrence_change",
    );
    expect(query.mock.calls[1]?.[1]).toEqual(
      [expect.stringMatching(/^[0-9a-f]{64}$/), commandId, eventId, "2026-06-13", "this_occurrence", '{"seriesVersion":"2"}', null, "2026-06-14", false],
    );
    query.mockResolvedValueOnce({
      rows: [{
        start_date: "2026-06-06",
        recurrence_rule: { frequency: "weekly", interval: 1, weekdays: [6], count: 4 },
      }],
    } as never);
    await expect(service.setOccurrenceException("A".repeat(43), eventId, {
      commandId, impact: { seriesVersion: "2" },
      scope: "entire_series",
      originalDate: "2026-06-13",
      cancelled: true,
    })).resolves.toEqual({ saved: true });
    expect(query.mock.calls[3]?.[0]).toContain("apply_calendar_occurrence_change");
    expect(query.mock.calls[3]?.[1]).toEqual(
      [expect.stringMatching(/^[0-9a-f]{64}$/), commandId, eventId, "2026-06-13", "entire_series", '{"seriesVersion":"2"}', null, null, true],
    );
    expect(query).toHaveBeenCalledTimes(4);
  });

  it("reserves lifecycle changes for the dedicated command", async () => {
    await expect(service.setOccurrenceException("A".repeat(43), eventId, {
      commandId, scope: "entire_series", originalDate: "2026-06-13",
      changes: { status: "confirmed" }, impact: {},
    })).rejects.toBeInstanceOf(AuthProviderError);
    expect(query).not.toHaveBeenCalled();
  });

  it("stores an Anniversary source date and its date-only rules without changing its year", async () => {
    const result = await service.createAnniversary("A".repeat(43), {
      commandId,
      name: "Together",
      type: "relationship",
      originalDate: "2024-02-29",
      referenceTimezone: "Asia/Ho_Chi_Minh",
      yearly: true,
      feb29Policy: "mar_1",
      counterMode: "ordinal",
    });
    expect(result).toEqual({ id: eventId });
    expect(query).toHaveBeenCalledWith(
      expect.stringContaining("app_internal.register_anniversary"),
      [
        expect.stringMatching(/^[0-9a-f]{64}$/),
        commandId,
        "Together",
        "relationship",
        "2024-02-29",
        "Asia/Ho_Chi_Minh",
        true,
        "mar_1",
        "ordinal",
      ],
    );
  });

  it("lists authorized Anniversary date counters and rejects invalid source dates before querying", async () => {
    query.mockResolvedValueOnce({
      rows: [
        {
          id: eventId,
          original_date: "2024-02-29",
          local_today: "2026-02-28",
          days_elapsed: 730,
        },
      ],
    });
    await expect(service.anniversaries("A".repeat(43))).resolves.toMatchObject([
      { original_date: "2024-02-29", local_today: "2026-02-28", days_elapsed: 730 },
    ]);
    expect(query).toHaveBeenCalledWith(
      expect.stringContaining("app_internal.list_anniversaries"),
      [expect.stringMatching(/^[0-9a-f]{64}$/)],
    );
    await expect(
      service.createAnniversary("A".repeat(43), {
        commandId,
        name: "Invalid",
        type: "relationship",
        originalDate: "2025-02-29",
        referenceTimezone: "UTC",
        yearly: true,
        feb29Policy: "feb_28",
        counterMode: "elapsed",
      }),
    ).rejects.toBeInstanceOf(AuthProviderError);
    expect(query).toHaveBeenCalledOnce();
  });

  it("rejects an invalid Anniversary timezone as client input before SQL", async () => {
    await expect(service.createAnniversary("A".repeat(43), {
      commandId,
      name: "Together",
      type: "relationship",
      originalDate: "2024-02-29",
      referenceTimezone: "Not/A_Timezone",
      yearly: false,
      feb29Policy: "mar_1",
      counterMode: "elapsed",
    })).rejects.toMatchObject({ kind: "invalid_input" });
    expect(query).not.toHaveBeenCalled();
  });

  it("updates only a valid original date with an optimistic version", async () => {
    query.mockResolvedValueOnce({ rows: [{ version: "2" }] });
    await expect(service.updateAnniversaryOriginalDate("A".repeat(43), eventId, {
      commandId,
      expectedVersion: 1,
      originalDate: "2024-03-01",
    })).resolves.toEqual({ version: 2 });
    expect(query).toHaveBeenCalledWith(
      expect.stringContaining("app_internal.update_anniversary_original_date"),
      [expect.stringMatching(/^[0-9a-f]{64}$/), commandId, eventId, 1, "2024-03-01"],
    );
    await expect(service.updateAnniversaryOriginalDate("A".repeat(43), eventId, {
      commandId,
      expectedVersion: 1,
      originalDate: "2025-02-29",
    })).rejects.toBeInstanceOf(AuthProviderError);
    expect(query).toHaveBeenCalledOnce();
  });

  it("reads and maps the linked-source schedule review with conflict proposals", async () => {
    const linkId = "40000000-0000-4000-8000-000000000009";
    query.mockResolvedValueOnce({ rows: [{ review: {
      state: "conflict",
      linkVersion: "2",
      eventVersion: "1",
      sourceVersion: "1",
      lastConfirmedEventVersion: "1",
      lastConfirmedSourceVersion: "1",
      proposal: [false, "2026-11-01", null, "America/New_York", "2026-11-01T01:30:00",
        "2026-11-01T05:30:00.000Z", -240, "2026-11-01T02:30:00", "2026-11-01T07:30:00.000Z", -300],
      proposalStale: false,
      canPropose: true,
      canResolve: true,
    } }] });
    await expect(service.sourceSchedule("A".repeat(43), eventId, linkId)).resolves.toEqual({
      review: {
        state: "conflict",
        link_version: 2,
        event_version: 1,
        source_version: 1,
        last_confirmed_event_version: 1,
        last_confirmed_source_version: 1,
        proposal: {
          is_all_day: false,
          start_date: "2026-11-01",
          end_date: null,
          time_zone: "America/New_York",
          start_local: "2026-11-01T01:30:00",
          start_at: "2026-11-01T05:30:00.000Z",
          start_offset_minutes: -240,
          end_local: "2026-11-01T02:30:00",
          end_at: "2026-11-01T07:30:00.000Z",
          end_offset_minutes: -300,
        },
        proposal_stale: false,
        can_propose: true,
        can_resolve: true,
      },
    });
    expect(query).toHaveBeenCalledWith(
      expect.stringContaining("app_internal.calendar_source_review"),
      [expect.stringMatching(/^[0-9a-f]{64}$/), eventId, linkId],
    );
    query.mockResolvedValueOnce({ rows: [{ review: null }] });
    await expect(service.sourceSchedule("A".repeat(43), eventId, linkId))
      .rejects.toMatchObject({ kind: "denied" });
    await expect(service.sourceSchedule("A".repeat(43), eventId, "not-a-link"))
      .rejects.toMatchObject({ kind: "invalid_input" });
  });

  it("validates source schedule proposals and preserves fold offsets for idempotent sync", async () => {
    const linkId = "40000000-0000-4000-8000-000000000009";
    query.mockResolvedValueOnce({ rows: [{ result: {
      state: "conflict", outcome: "conflict", version: "2", eventVersion: "1",
    } }] });
    await expect(service.syncSourceSchedule("A".repeat(43), eventId, linkId, {
      commandId,
      action: "propose",
      eventVersion: 1,
      linkVersion: 1,
      sourceVersion: 1,
      timing: {
        kind: "timed",
        startLocal: "2026-11-01T01:30",
        endLocal: "2026-11-01T02:30",
        timeZone: "America/New_York",
        startOffsetMinutes: -240,
        endOffsetMinutes: -300,
      },
    })).resolves.toEqual({ state: "conflict", outcome: "conflict", version: 2, eventVersion: 1 });
    const [sql, values] = query.mock.calls[0]!;
    expect(sql).toContain("app_internal.sync_calendar_source_time");
    expect(values?.slice(0, 8)).toEqual([
      expect.stringMatching(/^[0-9a-f]{64}$/), commandId, eventId, linkId, 1, 1, 1, "propose",
    ]);
    expect(JSON.parse(values?.[8] as string)).toEqual([
      false, "2026-11-01", null, "America/New_York", "2026-11-01T01:30:00",
      "2026-11-01T05:30:00.000Z", -240, "2026-11-01T02:30:00",
      "2026-11-01T07:30:00.000Z", -300,
    ]);

    query.mockResolvedValueOnce({ rows: [{ result: {
      state: "linked", outcome: "confirmed", version: "3", eventVersion: "2",
    } }] });
    await expect(service.syncSourceSchedule("A".repeat(43), eventId, linkId, {
      commandId: "30000000-0000-4000-8000-000000000002",
      action: "confirm",
      eventVersion: 2,
      linkVersion: 2,
      sourceVersion: 1,
    })).resolves.toEqual({ state: "linked", outcome: "confirmed", version: 3, eventVersion: 2 });
    expect(query.mock.calls[1]?.[1]?.slice(7)).toEqual(["confirm", null]);
  });

  it("rejects malformed source sync payloads and ambiguous DST times before querying", async () => {
    const linkId = "40000000-0000-4000-8000-000000000009";
    const base = { commandId, action: "apply", eventVersion: 1, linkVersion: 1, sourceVersion: 1 };
    const invalid = [
      { ...base, action: "unknown" },
      { ...base, action: "apply", timing: { kind: "all_day", startDate: "2026-01-01" } },
      { ...base, eventVersion: 0 },
      { ...base, linkVersion: 1.5 },
      { ...base, sourceVersion: "1" },
      { ...base, commandId: "bad" },
      { ...base, extra: true },
      { ...base, action: "propose" },
      { ...base, action: "propose", timing: { kind: "timed", startLocal: "2026-11-01T01:30",
        timeZone: "America/New_York" } },
      { ...base, action: "propose", timing: { kind: "all_day", startDate: "2026-02-30" } },
      { ...base, action: "propose", timing: { kind: "all_day", startDate: "2026-02-02", endDate: "2026-02-01" } },
    ];
    for (const payload of invalid) {
      await expect(service.syncSourceSchedule("A".repeat(43), eventId, linkId, payload))
        .rejects.toMatchObject({ kind: "invalid_input" });
    }
    expect(query).not.toHaveBeenCalled();

    query.mockRejectedValueOnce(Object.assign(new Error("denied"), { code: "42501" }));
    await expect(service.syncSourceSchedule("A".repeat(43), eventId, linkId, base))
      .rejects.toMatchObject({ kind: "denied" });
  });
});
