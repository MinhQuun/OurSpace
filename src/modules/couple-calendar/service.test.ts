import { beforeEach, describe, expect, it, vi } from "vitest";
vi.mock("server-only", () => ({}));
import { AuthProviderError } from "@/modules/account-platform/auth/provider.server";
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
    expect(sql).toContain("app_internal.register_calendar_event");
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
    expect(values.slice(13)).toEqual([null, null, null]);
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
});
