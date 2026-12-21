import { beforeEach, describe, expect, it, vi } from "vitest";
import { createHash } from "node:crypto";

vi.mock("server-only", () => ({}));

import { DiaryService } from "./diary.service.server";
import { DatabaseUnavailableError } from "@/server/shared/database.server";

const token = "A".repeat(43);
const entryId = "20000000-0000-4000-8000-000000000001";
const commandId = "10000000-0000-4000-8000-000000000001";

describe("DiaryService", () => {
  const query = vi.fn();
  const service = new DiaryService({ query } as never);

  beforeEach(() => query.mockReset());

  it("uses a precise server cursor and never accepts owner or partner identifiers", async () => {
    const rows = Array.from({ length: 26 }, (_, i) => ({
      entry: {
        id: entryId,
        sortKey: `2023-03-08T08:00:00.0000${String(i).padStart(2, "0")}+00:00`,
      },
    }));
    query.mockResolvedValueOnce({ rows });
    const page = await service.browse(token, {
      query: "summer",
      sort: "created",
      author: "partner",
    });
    expect(page.entries).toHaveLength(25);
    expect(page.nextCursor).toEqual({
      before: rows[24].entry.sortKey,
      beforeId: entryId,
    });
    query.mockResolvedValueOnce({ rows: [] });
    await service.browse(token, { ...page.nextCursor, sort: "created" });
    expect(query.mock.calls[1][1][0]).toBe(
      createHash("sha256").update(token).digest("hex"),
    );
    for (const input of [
      { ownerId: entryId },
      { beforeId: entryId },
      { sort: "random" },
      { from: "2023-02-29" },
      { from: "2024-01-01", to: "2022-01-01" },
      { entryId, query: "x" },
      { entryId, history: true },
    ]) {
      await expect(service.browse(token, input)).rejects.toMatchObject({
        kind: "invalid_input",
      });
    }
    expect(query).toHaveBeenCalledTimes(2);
  });

  it("binds sharing to an explicit space, confirmation and version and rejects overposting", async () => {
    const action = {
      entryId,
      commandId,
      action: "share",
      expectedVersion: 3,
      spaceId: commandId,
      confirmed: true,
    };
    for (const candidate of [
      { ...action, confirmed: false },
      { ...action, spaceId: undefined },
      { ...action, role: "editor" },
      { ...action, action: "archive" },
      { ...action, expectedVersion: 0 },
      { ...action, recipientId: entryId },
    ]) {
      await expect(
        service.changeAccess(token, candidate),
      ).rejects.toMatchObject({ kind: "invalid_input" });
    }
    expect(query).not.toHaveBeenCalled();
    query.mockResolvedValueOnce({ rows: [{ id: entryId }] });
    await expect(service.changeAccess(token, action)).resolves.toEqual({
      id: entryId,
      commandId,
    });
    expect(query.mock.calls[0][1].slice(1)).toEqual([
      commandId,
      entryId,
      3,
      "share",
      commandId,
      null,
      true,
    ]);
    query.mockRejectedValueOnce({ code: "40001" });
    await expect(service.changeAccess(token, action)).rejects.toMatchObject({
      kind: "conflict",
    });
    await expect(service.history(token, entryId, -1)).rejects.toMatchObject({
      kind: "invalid_input",
    });
  });

  it("requires a bound preview and explicit consent for existing and new Pages", async () => {
    const target = {
      bookId: entryId,
      pageId: null,
      mediaUsageIds: [commandId],
    };
    const confirmation = "d".repeat(64);
    const insert = {
      ...target,
      commandId,
      confirmation,
      confirmedSharedSnapshot: true,
    };
    for (const change of [
      { confirmedSharedSnapshot: false },
      { confirmation: "" },
      { pageId: "forged" },
      { pageId: undefined },
      { readers: [] },
      { mediaUsageIds: [commandId, commandId] },
    ]) {
      await expect(
        service.createPhotobookSnapshot(token, entryId, {
          ...insert,
          ...change,
        }),
      ).rejects.toMatchObject({ kind: "invalid_input" });
    }
    await expect(
      service.previewPhotobookSnapshot(token, entryId, insert),
    ).rejects.toMatchObject({ kind: "invalid_input" });
    expect(query).not.toHaveBeenCalled();
    query.mockResolvedValueOnce({ rows: [{ preview: { confirmation } }] });
    await expect(
      service.previewPhotobookSnapshot(token, entryId, target),
    ).resolves.toEqual({ confirmation });
    query.mockResolvedValueOnce({
      rows: [{ snapshot_id: commandId, page_id: entryId, page_version: "2" }],
    });
    await expect(
      service.createPhotobookSnapshot(token, entryId, insert),
    ).resolves.toEqual({
      snapshotId: commandId,
      pageId: entryId,
      pageVersion: 2,
    });
    expect(query).toHaveBeenLastCalledWith(
      "SELECT * FROM app_internal.insert_confirmed_diary_snapshot($1,$2,$3,$4,$5,$6::uuid[],$7)",
      [
        createHash("sha256").update(token).digest("hex"),
        commandId,
        entryId,
        entryId,
        null,
        [commandId],
        confirmation,
      ],
    );
    query.mockRejectedValueOnce({ code: "40001" });
    await expect(
      service.createPhotobookSnapshot(token, entryId, {
        ...insert,
        pageId: entryId,
      }),
    ).rejects.toMatchObject({ kind: "conflict" });
  });

  it("creates a private diary entry using an active-session digest and Event Date", async () => {
    query.mockResolvedValue({ rows: [{ id: entryId }] });
    await expect(
      service.create(token, {
        commandId,
        eventDate: "2026-06-18",
        title: "  Anniversary  ",
        body: "A memory",
        mood: "  Joyful  ",
        tags: [" anniversary ", "trip"],
      }),
    ).resolves.toEqual({ id: entryId });
    expect(query).toHaveBeenCalledWith(
      "SELECT app_internal.create_diary_entry_with_metadata($1,$2,$3,$4,$5,$6,$7) AS id",
      [
        createHash("sha256").update(token).digest("hex"),
        commandId,
        "2026-06-18",
        "Anniversary",
        "A memory",
        "Joyful",
        ["anniversary", "trip"],
      ],
    );
  });

  it("converts PostgreSQL DATE values to calendar-date strings", async () => {
    query.mockResolvedValue({
      rows: [
        {
          id: entryId,
          event_date: new Date(2020, 1, 14, 0, 0, 0),
          title: null,
          body: "An old memory",
          status: "draft",
          published_at: null,
          created_at: new Date("2026-12-06T00:00:00.000Z"),
          updated_at: new Date("2026-12-06T00:00:00.000Z"),
          version: "1",
        },
      ],
    });
    await expect(service.list(token)).resolves.toMatchObject({
      entries: [{ id: entryId, event_date: "2020-02-14", version: 1 }],
      nextCursor: null,
    });
    expect(query).toHaveBeenCalledWith(
      "SELECT id,event_date::text AS event_date,title,body,mood,tags,status,published_at,created_at,updated_at,version FROM app_internal.list_diary_entries_editor_page($1,$2,$3,$4)",
      [createHash("sha256").update(token).digest("hex"), null, null, 100],
    );
  });

  it("uses the date and ID cursor to fetch one extra row and continue without gaps", async () => {
    const rows = Array.from({ length: 101 }, (_, index) => ({
      id: `20000000-0000-4000-8000-${String(index + 1).padStart(12, "0")}`,
      event_date: "2026-06-18",
      title: null,
      body: "Memory",
      status: "draft" as const,
      published_at: null,
      created_at: new Date("2026-06-18T00:00:00Z"),
      updated_at: new Date("2026-06-18T00:00:00Z"),
      version: 1,
    }));
    query.mockResolvedValue({ rows });
    const page = await service.list(token, {
      eventDate: "2026-06-19",
      id: "20000000-0000-4000-8000-000000000999",
    });
    expect(page.entries).toHaveLength(100);
    expect(page.nextCursor).toEqual({
      eventDate: "2026-06-18",
      id: rows[99].id,
    });
    expect(query).toHaveBeenCalledWith(
      "SELECT id,event_date::text AS event_date,title,body,mood,tags,status,published_at,created_at,updated_at,version FROM app_internal.list_diary_entries_editor_page($1,$2,$3,$4)",
      [
        createHash("sha256").update(token).digest("hex"),
        "2026-06-19",
        "20000000-0000-4000-8000-000000000999",
        100,
      ],
    );
  });

  it("rejects malformed Diary cursors before querying", async () => {
    await expect(
      service.list(token, { eventDate: "2026-02-30", id: entryId }),
    ).rejects.toMatchObject({ kind: "invalid_input" });
    expect(query).not.toHaveBeenCalled();
  });

  it("rejects invalid Event Dates, oversized bodies and client-owned fields before querying", async () => {
    await expect(
      service.create(token, {
        commandId,
        eventDate: "2026-02-30",
        body: "text",
      }),
    ).rejects.toMatchObject({ kind: "invalid_input" });
    await expect(
      service.create(token, {
        commandId,
        eventDate: "2026-06-18",
        body: "text",
        ownerId: entryId,
      }),
    ).rejects.toMatchObject({ kind: "invalid_input" });
    await expect(
      service.create(token, {
        commandId,
        eventDate: "2026-06-18",
        body: "text",
        tags: ["trip", " Trip "],
      }),
    ).rejects.toMatchObject({ kind: "invalid_input" });
    await expect(
      service.update(token, entryId, {
        commandId,
        expectedVersion: 1,
        eventDate: "2026-06-18",
        body: "text",
        mood: "x".repeat(201),
        tags: [],
      }),
    ).rejects.toMatchObject({ kind: "invalid_input" });
    expect(query).not.toHaveBeenCalled();
  });

  it("passes expected versions for update and publish and maps stale writes to conflict", async () => {
    query.mockResolvedValueOnce({ rows: [{ version: "2" }] });
    await expect(
      service.update(token, entryId, {
        commandId,
        expectedVersion: 1,
        eventDate: "2026-06-18",
        title: null,
        body: "Edited",
        mood: "Peaceful",
        tags: ["home"],
      }),
    ).resolves.toEqual({ version: 2 });
    expect(query).toHaveBeenLastCalledWith(
      "SELECT app_internal.update_diary_entry_with_metadata($1,$2,$3,$4,$5,$6,$7,$8,$9) AS version",
      [
        createHash("sha256").update(token).digest("hex"),
        commandId,
        entryId,
        1,
        "2026-06-18",
        null,
        "Edited",
        "Peaceful",
        ["home"],
      ],
    );

    query.mockRejectedValueOnce({ code: "40001" });
    await expect(
      service.publish(token, entryId, { commandId, expectedVersion: 1 }),
    ).rejects.toMatchObject({ kind: "conflict" });

    query.mockRejectedValueOnce(new DatabaseUnavailableError("conflict"));
    await expect(
      service.update(token, entryId, {
        commandId,
        expectedVersion: 1,
        eventDate: "2026-06-18",
        body: "Edited",
      }),
    ).rejects.toMatchObject({ kind: "conflict" });
  });

  it("reads, attaches and unlinks Diary media using owner-scoped versioned commands", async () => {
    const mediaLink = {
      id: commandId,
      media_id: entryId,
      variant_id: null,
      media_title: "Trip photo",
      mime_type: "image/jpeg",
      byte_size: 42,
      created_at: new Date("2026-12-06T00:00:00Z"),
    };
    query.mockResolvedValueOnce({ rows: [mediaLink] });
    await expect(service.mediaLinks(token, entryId)).resolves.toEqual([
      mediaLink,
    ]);
    expect(query).toHaveBeenLastCalledWith(
      "SELECT id,media_id,variant_id,media_title,mime_type,byte_size,created_at FROM app_internal.read_diary_media_usage_links($1,$2)",
      [createHash("sha256").update(token).digest("hex"), entryId],
    );

    query.mockResolvedValueOnce({
      rows: [{ usage_id: commandId, version: "2" }],
    });
    await expect(
      service.attachMedia(token, entryId, {
        commandId,
        expectedVersion: 1,
        mediaId: entryId,
        variantId: null,
      }),
    ).resolves.toEqual({ usageId: commandId, version: 2 });
    expect(query).toHaveBeenLastCalledWith(
      "SELECT usage_id,version FROM app_internal.attach_diary_media($1,$2,$3,$4,$5,$6)",
      [
        createHash("sha256").update(token).digest("hex"),
        commandId,
        entryId,
        1,
        entryId,
        null,
      ],
    );

    query.mockRejectedValueOnce({ code: "40001" });
    await expect(
      service.unlinkMedia(token, entryId, {
        commandId,
        expectedVersion: 2,
        usageId: commandId,
      }),
    ).rejects.toMatchObject({ kind: "conflict" });
    expect(query).toHaveBeenLastCalledWith(
      "SELECT app_internal.unlink_diary_media($1,$2,$3,$4,$5) AS version",
      [
        createHash("sha256").update(token).digest("hex"),
        commandId,
        entryId,
        2,
        commandId,
      ],
    );
  });
});
