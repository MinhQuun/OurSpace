import { beforeEach, describe, expect, it, vi } from "vitest";
import { createHash } from "node:crypto";

vi.mock("server-only", () => ({}));

import { PhotobookService } from "./service.server";
import { getPhotobookTemplate } from "./features/books/templates/catalog";
import { AuthProviderError } from "@/modules/account-platform/auth/provider.server";
import { DatabaseUnavailableError } from "@/server/shared/database.server";

const token = "A".repeat(43);
const commandId = "10000000-0000-4000-8000-000000000001";
const bookId = "20000000-0000-4000-8000-000000000001";

describe("PhotobookService", () => {
  const query = vi.fn();
  const service = new PhotobookService({ query } as never);

  beforeEach(() => {
    query.mockReset();
  });

  it("only accepts a confirmed photo selection or a reversal receipt for a slot", async () => {
    const pageId = "30000000-0000-4000-8000-000000000001";
    const elementId = "40000000-0000-4000-8000-000000000001";
    const mediaId = "50000000-0000-4000-8000-000000000001";
    const variantId = "60000000-0000-4000-8000-000000000001";
    const command = {
      commandId,
      elementId,
      expectedVersion: 7,
      confirmed: true,
      leaseToken: "A".repeat(43),
    };
    const photo = { ...command, mediaId, variantId };
    const submit = (value: unknown) =>
      service.replaceSlotPhoto(token, bookId, pageId, value);
    query.mockResolvedValue({ rows: [{ replace_photobook_slot_photo: pageId }] });
    await expect(submit(photo)).resolves.toEqual({ pageId, commandId });
    const signature =
      "SELECT app_internal.replace_photobook_slot_photo($1,$2,$3,$4,$5,$6,$7,$8,$9,$10,$11)";
    const prefix = [
      createHash("sha256").update(token).digest("hex"),
      commandId, bookId, pageId, 7, elementId,
    ];
    const digest = createHash("sha256").update(command.leaseToken).digest("hex");
    expect(query).toHaveBeenCalledWith(signature, [
      ...prefix, mediaId, variantId, null, true, digest,
    ]);
    await submit({ ...command, reverseCommandId: variantId });
    expect(query).toHaveBeenLastCalledWith(signature, [
      ...prefix, null, null, variantId, true, digest,
    ]);
    query.mockClear();
    for (const input of [
      command,
      { ...command, mediaId },
      { ...photo, reverseCommandId: bookId },
      { ...photo, expectedVersion: 0 },
      { ...photo, confirmed: false },
      { ...photo, elementId: "bad" },
      { ...photo, leaseToken: "" },
      { ...photo, layout: {} },
      { ...photo, actorId: bookId },
    ]) {
      await expect(submit(input)).rejects.toMatchObject({ kind: "invalid_input" });
    }
    expect(query).not.toHaveBeenCalled();
    for (const reason of ["denied", "conflict", "invalid_input"] as const) {
      query.mockRejectedValueOnce(new DatabaseUnavailableError(reason));
      await expect(submit(photo)).rejects.toMatchObject({ kind: reason });
    }
  });

  it("scopes copy history to frozen server records and hashes its live lease", async () => {
    const pageId = "30000000-0000-4000-8000-000000000001";
    const input = {
      commandId,
      expectedVersion: 8,
      copyCommandId: bookId,
      expectedHistoryVersion: 2,
      isPresent: true,
      confirmed: true,
      leaseToken: "A".repeat(43),
    };
    query.mockResolvedValue({
      rows: [{ set_photobook_copy_presence: pageId }],
    });
    await expect(
      service.setCopyPresence(token, bookId, pageId, input),
    ).resolves.toEqual({ pageId, commandId });
    expect(query).toHaveBeenCalledWith(
      "SELECT app_internal.set_photobook_copy_presence($1,$2,$3,$4,$5,$6,$7,$8,$9,$10)",
      [
        createHash("sha256").update(token).digest("hex"),
        commandId,
        bookId,
        pageId,
        8,
        bookId,
        2,
        true,
        true,
        createHash("sha256").update(input.leaseToken).digest("hex"),
      ],
    );
    for (const change of [
      { expectedVersion: 0 },
      { expectedHistoryVersion: Infinity },
      { expectedHistoryVersion: 1.5 },
      { copyCommandId: "invalid" },
      { isPresent: "true" },
      { confirmed: false },
      { leaseToken: "short" },
      { element: { text: "client payload" } },
      { actorId: bookId },
      { elementId: pageId },
    ]) {
      query.mockClear();
      await expect(
        service.setCopyPresence(token, bookId, pageId, { ...input, ...change }),
      ).rejects.toMatchObject({ kind: "invalid_input" });
      expect(query).not.toHaveBeenCalled();
    }
    for (const reason of ["denied", "conflict", "invalid_input"] as const) {
      query.mockRejectedValueOnce(new DatabaseUnavailableError(reason));
      await expect(
        service.setCopyPresence(token, bookId, pageId, input),
      ).rejects.toMatchObject({ kind: reason });
    }
    query.mockResolvedValueOnce({
      rows: [{ set_photobook_copy_presence: bookId }],
    });
    await expect(
      service.setCopyPresence(token, bookId, pageId, input),
    ).rejects.toMatchObject({ kind: "denied" });
  });

  it("copies only a versioned source reference and preserves stable target and command IDs", async () => {
    const pageId = "30000000-0000-4000-8000-000000000001";
    const elementId = "40000000-0000-4000-8000-000000000001";
    const sourceElementId = "40000000-0000-4000-8000-000000000002";
    const input = {
      commandId,
      expectedVersion: 8,
      elementId,
      sourceBookId: bookId,
      sourcePageId: pageId,
      sourceElementId,
      expectedSourceVersion: 7,
      confirmed: true,
    };
    query.mockResolvedValue({
      rows: [{ copy_photobook_canvas_element: pageId }],
    });
    await expect(
      service.copyPageCanvasElement(token, bookId, pageId, input),
    ).resolves.toEqual({ pageId, elementId, commandId });
    expect(query).toHaveBeenCalledWith(
      "SELECT app_internal.copy_photobook_canvas_element($1,$2,$3,$4,$5,$6,$7,$8,$9,$10,$11)",
      [
        createHash("sha256").update(token).digest("hex"),
        commandId,
        bookId,
        pageId,
        8,
        elementId,
        bookId,
        pageId,
        sourceElementId,
        7,
        true,
      ],
    );
    for (const change of [
      { expectedVersion: 0 },
      { expectedSourceVersion: 1.5 },
      { expectedSourceVersion: Infinity },
      { confirmed: false },
      { sourcePageId: "unknown" },
      { elementId: sourceElementId },
      { element: { text: "untrusted content" } },
      { mediaId: elementId },
    ]) {
      query.mockClear();
      await expect(
        service.copyPageCanvasElement(token, bookId, pageId, {
          ...input,
          ...change,
        }),
      ).rejects.toMatchObject({ kind: "invalid_input" });
      expect(query).not.toHaveBeenCalled();
    }
    for (const reason of ["denied", "conflict", "invalid_input"] as const) {
      query.mockRejectedValueOnce(new DatabaseUnavailableError(reason));
      await expect(
        service.copyPageCanvasElement(token, bookId, pageId, input),
      ).rejects.toMatchObject({ kind: reason });
    }
    query.mockResolvedValueOnce({
      rows: [{ copy_photobook_canvas_element: bookId }],
    });
    await expect(
      service.copyPageCanvasElement(token, bookId, pageId, input),
    ).rejects.toMatchObject({ kind: "denied" });
  });

  it("validates image appearance, hashes the lease and preserves database denial/conflict results", async () => {
    const pageId = "30000000-0000-4000-8000-000000000001";
    const elementId = "40000000-0000-4000-8000-000000000001";
    const leaseToken = Buffer.alloc(32, 12).toString("base64url");
    const input = {
      commandId,
      expectedVersion: 8,
      opacity: 0,
      borderColor: "#aabbcc",
      borderWidth: 24,
      confirmed: true,
      leaseToken,
    };
    query.mockResolvedValue({
      rows: [{ set_photobook_canvas_image_style: pageId }],
    });
    await expect(
      service.setPageImageStyle(token, bookId, pageId, elementId, input),
    ).resolves.toEqual({ pageId });
    expect(query).toHaveBeenCalledWith(
      "SELECT app_internal.set_photobook_canvas_image_style($1,$2,$3,$4,$5,$6,$7,$8,$9,$10,$11)",
      [
        createHash("sha256").update(token).digest("hex"),
        commandId,
        bookId,
        pageId,
        8,
        elementId,
        0,
        "#aabbcc",
        24,
        true,
        createHash("sha256").update(leaseToken).digest("hex"),
      ],
    );
    for (const change of [
      { opacity: -0.1 },
      { opacity: 1.1 },
      { opacity: NaN },
      { opacity: Infinity },
      { borderWidth: -1 },
      { borderWidth: 25 },
      { borderWidth: 0.5 },
      { borderColor: "url(https://example.test)" },
      { borderColor: "#abc" },
      { confirmed: false },
      { expectedVersion: 0 },
      { leaseToken: "" },
      { crop: { zoom: 2 } },
      { mediaId: elementId },
    ]) {
      query.mockClear();
      await expect(
        service.setPageImageStyle(token, bookId, pageId, elementId, {
          ...input,
          ...change,
        }),
      ).rejects.toMatchObject({ kind: "invalid_input" });
      expect(query).not.toHaveBeenCalled();
    }
    for (const [code, kind] of [
      ["42501", "denied"],
      ["40001", "conflict"],
      ["22023", "invalid_input"],
    ] as const) {
      query.mockRejectedValue({ code });
      await expect(
        service.setPageImageStyle(token, bookId, pageId, elementId, input),
      ).rejects.toMatchObject({ kind });
    }
    for (const reason of ["denied", "conflict", "invalid_input"] as const) {
      const failure = new DatabaseUnavailableError(reason);
      expect(failure.reason).toBe(reason);
      query.mockRejectedValueOnce(failure);
      await expect(
        service.setPageImageStyle(token, bookId, pageId, elementId, input),
      ).rejects.toMatchObject({ kind: reason });
    }
  });

  it("hashes the active session and creates a trimmed private-book command", async () => {
    query.mockResolvedValue({ rows: [{ id: bookId }] });

    await expect(
      service.create(token, {
        commandId,
        title: "  First memories  ",
        description: "A book",
        orientation: "landscape",
        theme: "warm",
        templateId: "minimal-magazine",
      }),
    ).resolves.toEqual({ id: bookId });

    expect(query).toHaveBeenCalledWith(
      "SELECT app_internal.register_photobook_with_presentation($1,$2,$3,$4,$5,$6,$7,$8,$9::jsonb,$10::uuid) AS id",
      [
        createHash("sha256").update(token).digest("hex"),
        commandId,
        "First memories",
        "A book",
        "landscape",
        "warm",
        "minimal-magazine",
        "private",
        JSON.stringify(getPhotobookTemplate("minimal-magazine")?.elements),
        null,
      ],
    );

    query.mockClear();
    await expect(
      service.create(token, {
        commandId,
        title: "Book",
        orientation: "landscape",
        templateId: "one-hero-photo",
      }),
    ).rejects.toMatchObject({ kind: "invalid_input" });
    expect(query).not.toHaveBeenCalled();
  });

  it("checks cover identity and preserves sanitized authorization errors", async () => {
    const pageId = "30000000-0000-4000-8000-000000000001";
    const input = { commandId, title: "Book", orientation: "portrait" };
    for (const extra of [{ coverMediaId: "x" }, { coverMediaId: 0 }, { partnerId: bookId }]) {
      await expect(service.create(token, { ...input, ...extra })).rejects.toMatchObject({ kind: "invalid_input" });
    }
    expect(query).not.toHaveBeenCalled();
    for (const reason of ["denied", "invalid_input"]) {
      query.mockRejectedValueOnce({ reason });
      await expect(service.create(token, { ...input, coverMediaId: pageId })).rejects.toMatchObject({ kind: reason });
      expect(query.mock.calls.at(-1)?.[1]?.at(-1)).toBe(pageId);
    }
  });

  it("duplicates only a versioned source reference with an idempotent command ID", async () => {
    query.mockResolvedValue({ rows: [{ id: bookId }] });
    await expect(service.duplicate(token, bookId, {
      commandId,
      expectedVersion: "8",
    })).resolves.toEqual({ id: bookId });
    expect(query).toHaveBeenCalledWith(
      "SELECT app_internal.duplicate_photobook($1,$2,$3,$4) AS id",
      [createHash("sha256").update(token).digest("hex"), commandId, bookId, "8"],
    );

    for (const invalid of [
      { commandId, expectedVersion: 0 },
      { commandId, expectedVersion: "01" },
      { commandId, expectedVersion: "9223372036854775808" },
      { commandId, expectedVersion: 2, ownerId: bookId },
    ]) {
      query.mockClear();
      await expect(service.duplicate(token, bookId, invalid)).rejects.toMatchObject({ kind: "invalid_input" });
      expect(query).not.toHaveBeenCalled();
    }
    query.mockRejectedValueOnce({ code: "40001" });
    await expect(service.duplicate(token, bookId, { commandId, expectedVersion: 8 }))
      .rejects.toMatchObject({ kind: "conflict" });
    query.mockRejectedValueOnce({ code: "42501" });
    await expect(service.duplicate(token, bookId, { commandId, expectedVersion: 8 }))
      .rejects.toMatchObject({ kind: "denied" });
    for (const reason of ["denied", "conflict", "invalid_input"] as const) {
      query.mockRejectedValueOnce(new DatabaseUnavailableError(reason));
      await expect(service.duplicate(token, bookId, { commandId, expectedVersion: 8 }))
        .rejects.toMatchObject({ kind: reason });
    }
  });

  it("rejects client-supplied owner or access fields before touching the database", async () => {
    await expect(
      service.create(token, {
        commandId,
        title: "Private",
        orientation: "portrait",
        ownerId: bookId,
      }),
    ).rejects.toMatchObject({ kind: "invalid_input" });
    expect(query).not.toHaveBeenCalled();
  });

  it("rejects blank titles, invalid orientation and invalid session capabilities", async () => {
    await expect(
      service.create(token, {
        commandId,
        title: "  ",
        orientation: "portrait",
      }),
    ).rejects.toBeInstanceOf(AuthProviderError);
    await expect(
      service.create(token, {
        commandId,
        title: "Book",
        orientation: "square",
      }),
    ).rejects.toMatchObject({ kind: "invalid_input" });
    await expect(
      service.list("not-a-session-capability"),
    ).rejects.toMatchObject({
      kind: "denied",
    });
    expect(query).not.toHaveBeenCalled();
  });

  it("lists, previews and restores authorized Draft revisions", async () => {
    const revisionId = "30000000-0000-4000-8000-000000000001";
    const snapshot = {
      id: revisionId,
      revision_number: "3",
      reason: "before_restore",
      created_at: new Date("2026-12-14T12:00:00.000Z"),
      created_by: bookId,
      source_publication_id: bookId,
      title: "Saved Draft",
      description: "Earlier text",
      orientation: "portrait",
      pages: [{ id: bookId, pageOrder: 1, title: "Page", content: { elements: [] }, version: 2 }],
    };
    query.mockResolvedValueOnce({
      rows: [{
        id: revisionId,
        revision_number: "3",
        reason: "before_restore",
        created_at: snapshot.created_at,
        created_by: bookId,
        source_publication_id: bookId,
      }],
    });
    await expect(
      service.draftRevisionHistory(token, bookId, null),
    ).resolves.toMatchObject({
      revisions: [expect.objectContaining({ id: revisionId, revision_number: "3" })],
      nextBefore: null,
    });
    expect(query).toHaveBeenLastCalledWith(
      "SELECT id,revision_number::text,reason,created_at,created_by,source_publication_id FROM app_internal.list_owned_photobook_draft_revisions($1,$2,$3)",
      [createHash("sha256").update(token).digest("hex"), bookId, null],
    );

    query.mockResolvedValueOnce({ rows: [snapshot] });
    await expect(
      service.draftRevisionPreview(token, bookId, revisionId),
    ).resolves.toMatchObject({ id: revisionId, title: "Saved Draft" });

    query.mockResolvedValueOnce({ rows: [{ revision_id: revisionId }] });
    await expect(
      service.restoreDraftRevision(token, bookId, revisionId, {
        commandId,
        expectedVersion: 7,
        confirmed: true,
      }),
    ).resolves.toEqual({ revisionId });
    expect(query).toHaveBeenLastCalledWith(
      "SELECT app_internal.restore_photobook_draft_revision($1,$2,$3,$4,$5,$6) AS revision_id",
      [createHash("sha256").update(token).digest("hex"), commandId, bookId, revisionId, 7, true],
    );

    query.mockReset();
    await expect(
      service.draftRevisionHistory(token, bookId, "0"),
    ).rejects.toMatchObject({ kind: "invalid_input" });
    await expect(
      service.restoreDraftRevision(token, bookId, revisionId, {
        commandId,
        expectedVersion: 7,
        confirmed: false,
      }),
    ).rejects.toMatchObject({ kind: "invalid_input" });
    expect(query).not.toHaveBeenCalled();
  });
  it("publishes an explicitly confirmed version through the actor-scoped command", async () => {
    const publicationId = "30000000-0000-4000-8000-000000000001";
    query.mockResolvedValue({ rows: [{ publication_id: publicationId }] });

    await expect(
      service.publish(token, bookId, {
        commandId,
        version: 7,
        confirmed: true,
      }),
    ).resolves.toEqual({ publicationId });

    expect(query).toHaveBeenCalledWith(
      "SELECT app_internal.publish_photobook($1,$2,$3,$4,$5) AS publication_id",
      [
        createHash("sha256").update(token).digest("hex"),
        commandId,
        bookId,
        7,
        true,
      ],
    );

    query.mockReset();
    await expect(
      service.publish(token, bookId, {
        commandId,
        version: 7,
        confirmed: false,
      }),
    ).rejects.toMatchObject({ kind: "invalid_input" });
    expect(query).not.toHaveBeenCalled();
  });

  it("maps publication authorization and stale-version database results", async () => {
    for (const [reason, kind] of [
      ["denied", "denied"],
      ["conflict", "conflict"],
    ] as const) {
      query.mockRejectedValueOnce(new DatabaseUnavailableError(reason));
      await expect(
        service.publish(token, bookId, {
          commandId,
          version: 7,
          confirmed: true,
        }),
      ).rejects.toMatchObject({ kind });
    }
  });
  it("validates Book orientation change and recovery commands", async () => {
    const recoveryId = "30000000-0000-4000-8000-000000000001";
    const changeInput = {
      commandId,
      expectedVersion: "7",
      orientation: "landscape",
      confirmed: true,
    };
    query.mockResolvedValueOnce({
      rows: [
        {
          orientation: "landscape",
          book_version: 8,
          recovery_id: recoveryId,
        },
      ],
    });
    await expect(
      service.changeOrientation(token, bookId, changeInput),
    ).resolves.toEqual({
      orientation: "landscape",
      version: "8",
      recoveryId,
    });
    expect(query).toHaveBeenLastCalledWith(
      "SELECT * FROM app_internal.set_photobook_orientation($1,$2,$3,$4,$5,$6)",
      [
        createHash("sha256").update(token).digest("hex"),
        commandId,
        bookId,
        "7",
        "landscape",
        true,
      ],
    );

    query.mockReset();
    query.mockResolvedValueOnce({
      rows: [
        {
          id: recoveryId,
          previous_orientation: "portrait",
          applied_orientation: "landscape",
          created_at: new Date("2026-12-15T00:00:00.000Z"),
        },
      ],
    });
    await expect(
      service.orientationRecoveryList(token, bookId),
    ).resolves.toEqual([
      {
        id: recoveryId,
        previous_orientation: "portrait",
        applied_orientation: "landscape",
        created_at: new Date("2026-12-15T00:00:00.000Z"),
      },
    ]);

    query.mockReset();
    query.mockResolvedValueOnce({
      rows: [
        {
          orientation: "portrait",
          book_version: "9",
          recovery_id: recoveryId,
        },
      ],
    });
    await expect(
      service.restoreOrientation(token, bookId, {
        commandId,
        expectedVersion: "8",
        recoveryId,
        confirmed: true,
      }),
    ).resolves.toEqual({
      orientation: "portrait",
      version: "9",
      recoveryId,
    });
    expect(query).toHaveBeenLastCalledWith(
      "SELECT * FROM app_internal.restore_photobook_orientation($1,$2,$3,$4,$5,$6)",
      [
        createHash("sha256").update(token).digest("hex"),
        commandId,
        bookId,
        "8",
        recoveryId,
        true,
      ],
    );

    query.mockReset();
    for (const change of [
      { expectedVersion: 0 },
      { expectedVersion: "7x" },
      { orientation: "square" },
      { confirmed: false },
      { actorId: bookId },
    ]) {
      await expect(
        service.changeOrientation(token, bookId, {
          ...changeInput,
          ...change,
        }),
      ).rejects.toMatchObject({ kind: "invalid_input" });
    }
    await expect(
      service.restoreOrientation(token, bookId, {
        commandId,
        expectedVersion: "8",
        recoveryId: "invalid",
        confirmed: true,
      }),
    ).rejects.toMatchObject({ kind: "invalid_input" });
    expect(query).not.toHaveBeenCalled();

    for (const [code, kind] of [
      ["42501", "denied"],
      ["40001", "conflict"],
      ["22023", "invalid_input"],
    ] as const) {
      query.mockRejectedValueOnce({ code });
      await expect(
        service.changeOrientation(token, bookId, changeInput),
      ).rejects.toMatchObject({ kind });
    }
  });

  it("restores an owner publication through a confirmed versioned database command", async () => {
    const publicationId = "30000000-0000-4000-8000-000000000002";
    const revisionId = "40000000-0000-4000-8000-000000000002";
    query.mockResolvedValue({ rows: [{ revision_id: revisionId }] });

    await expect(
      service.restorePublication(token, bookId, publicationId, {
        commandId,
        expectedVersion: 9,
        confirmed: true,
      }),
    ).resolves.toEqual({ revisionId });
    expect(query).toHaveBeenCalledWith(
      "SELECT app_internal.restore_photobook_publication($1,$2,$3,$4,$5,$6) AS revision_id",
      [
        createHash("sha256").update(token).digest("hex"),
        commandId,
        bookId,
        publicationId,
        9,
        true,
      ],
    );

    query.mockReset();
    await expect(
      service.restorePublication(token, bookId, publicationId, {
        commandId,
        expectedVersion: 9,
        confirmed: false,
      }),
    ).rejects.toMatchObject({ kind: "invalid_input" });
    await expect(
      service.restorePublication(token, bookId, publicationId, {
        commandId,
        expectedVersion: "9",
        confirmed: true,
      }),
    ).rejects.toMatchObject({ kind: "invalid_input" });
    expect(query).not.toHaveBeenCalled();
  });

  it("maps restore conflicts and authorization failures from the database boundary", async () => {
    for (const [reason, kind] of [
      ["conflict", "conflict"],
      ["denied", "denied"],
      ["invalid_input", "invalid_input"],
    ] as const) {
      query.mockRejectedValueOnce(new DatabaseUnavailableError(reason));
      await expect(
        service.restorePublication(
          token,
          bookId,
          "30000000-0000-4000-8000-000000000002",
          {
            commandId,
            expectedVersion: 9,
            confirmed: true,
          },
        ),
      ).rejects.toMatchObject({ kind });
    }
  });

  it("sets a separately confirmed publish permission through the owner-scoped command", async () => {
    query.mockResolvedValue({ rows: [{ set_photobook_publish_grant: true }] });
    const granteeId = "30000000-0000-4000-8000-000000000001";
    await expect(
      service.setPublishGrant(token, {
        commandId,
        bookId,
        granteeId,
        canPublish: true,
        version: 7,
        confirmed: true,
      }),
    ).resolves.toBeUndefined();
    expect(query).toHaveBeenCalledWith(
      "SELECT app_internal.set_photobook_publish_grant($1,$2,$3,$4,$5,$6,$7)",
      [
        createHash("sha256").update(token).digest("hex"),
        commandId,
        bookId,
        granteeId,
        true,
        7,
        true,
      ],
    );

    query.mockReset();
    await expect(
      service.setPublishGrant(token, {
        commandId,
        bookId,
        granteeId,
        canPublish: true,
        version: 7,
        confirmed: false,
      }),
    ).rejects.toMatchObject({ kind: "invalid_input" });
    expect(query).not.toHaveBeenCalled();
  });

  it("reads publish permissions through an owner-scoped state projection", async () => {
    const grants = [
      {
        grantId: "30000000-0000-4000-8000-000000000001",
        granteeId: "30000000-0000-4000-8000-000000000002",
        granteeName: "Partner",
        canPublish: false,
      },
    ];
    query.mockResolvedValue({ rows: [{ book_version: "7", grants }] });
    await expect(service.publishGrantState(token, bookId)).resolves.toEqual({
      version: "7",
      grants,
    });
    expect(query).toHaveBeenCalledWith(
      "SELECT * FROM app_internal.read_photobook_publish_grants($1,$2)",
      [createHash("sha256").update(token).digest("hex"), bookId],
    );

    query.mockReset();
    query.mockResolvedValue({ rows: [] });
    await expect(service.publishGrantState(token, bookId)).resolves.toBeNull();
    await expect(
      service.publishGrantState(token, "not-a-book-id"),
    ).rejects.toMatchObject({ kind: "invalid_input" });
  });

  it("reads a bounded owner-only permission history projection", async () => {
    const entries = [
      {
        eventId: "30000000-0000-4000-8000-000000000001",
        action: "permission.grant",
        actorId: "10000000-0000-4000-8000-000000000001",
        bookId,
        pageId: null,
        pageOrder: null,
        granteeId: "30000000-0000-4000-8000-000000000002",
        granteeName: "Partner",
        granteeRole: "editor",
        recordedAt: "2026-12-15T01:00:00.000Z",
      },
    ];
    query.mockResolvedValueOnce({ rows: [{ total_count: "1", entries }] });
    await expect(
      service.permissionHistory(token, bookId, 10, 20),
    ).resolves.toEqual({ totalCount: 1, entries });
    expect(query).toHaveBeenCalledWith(
      "SELECT * FROM app_internal.read_photobook_permission_history($1,$2,$3,$4)",
      [createHash("sha256").update(token).digest("hex"), bookId, 10, 20],
    );

    query.mockReset();
    query.mockResolvedValueOnce({ rows: [] });
    await expect(service.permissionHistory(token, bookId)).resolves.toBeNull();
    query.mockClear();
    await expect(
      service.permissionHistory(token, bookId, 101, 0),
    ).rejects.toMatchObject({ kind: "invalid_input" });
    expect(query).not.toHaveBeenCalled();

    query.mockReset();
    query.mockRejectedValueOnce({ reason: "denied" });
    await expect(service.permissionHistory(token, bookId)).rejects.toMatchObject({
      kind: "denied",
    });
  });

  it("preserves publish-grant database conflicts and authorization failures", async () => {
    const input = {
      commandId,
      bookId,
      granteeId: "30000000-0000-4000-8000-000000000001",
      canPublish: true,
      version: 7,
      confirmed: true,
    };
    query.mockRejectedValueOnce(new DatabaseUnavailableError("conflict"));
    await expect(service.setPublishGrant(token, input)).rejects.toMatchObject({
      kind: "conflict",
    });
    query.mockRejectedValueOnce(new DatabaseUnavailableError("denied"));
    await expect(service.setPublishGrant(token, input)).rejects.toMatchObject({
      kind: "denied",
    });
  });

  it("issues a random short-lived Book/Page ticket without returning a session token", async () => {
    const expiresAt = new Date("2026-12-04T04:00:00.000Z");
    query.mockResolvedValue({
      rows: [{ expires_at: expiresAt, generation: "1" }],
    });

    const ticket = await service.issueCollaborationTicket(
      token,
      bookId,
      "40000000-0000-4000-8000-000000000002",
    );

    expect(ticket.token).toMatch(/^[A-Za-z0-9_-]{43}$/);
    expect(ticket.token).not.toBe(token);
    expect(ticket.expiresAt).toBe(expiresAt.toISOString());
    expect(ticket.generation).toBe("1");
    expect(query).toHaveBeenCalledWith(
      "SELECT * FROM app_internal.issue_photobook_generation_ticket($1,$2,$3,$4)",
      [
        createHash("sha256").update(token).digest("hex"),
        bookId,
        "40000000-0000-4000-8000-000000000002",
        createHash("sha256").update(ticket.token).digest("hex"),
      ],
    );
  });
  it("issues a random short-lived Book presence ticket and stores only its hash", async () => {
    const expiresAt = new Date("2026-12-04T04:10:00.000Z");
    query.mockResolvedValue({
      rows: [{ issue_photobook_presence_ticket: expiresAt }],
    });

    const ticket = await service.issuePresenceTicket(token, bookId);

    expect(ticket.token).toMatch(/^[A-Za-z0-9_-]{43}$/);
    expect(ticket.token).not.toBe(token);
    expect(ticket.expiresAt).toBe(expiresAt.toISOString());
    expect(query).toHaveBeenCalledWith(
      "SELECT app_internal.issue_photobook_presence_ticket($1,$2,$3)",
      [
        createHash("sha256").update(token).digest("hex"),
        bookId,
        createHash("sha256").update(ticket.token).digest("hex"),
      ],
    );
  });
  it("maps presence ticket denial and invalid input without leaking database errors", async () => {
    query.mockRejectedValueOnce(new DatabaseUnavailableError("denied"));
    await expect(
      service.issuePresenceTicket(token, bookId),
    ).rejects.toMatchObject({ kind: "denied" });
    await expect(
      service.issuePresenceTicket(token, "not-a-book-id"),
    ).rejects.toMatchObject({ kind: "invalid_input" });
  });

  it("validates and stores an image placement without accepting binary fields", async () => {
    const pageId = "40000000-0000-4000-8000-000000000001";
    const elementId = "50000000-0000-4000-8000-000000000001";
    const mediaId = "60000000-0000-4000-8000-000000000001";
    const variantId = "70000000-0000-4000-8000-000000000001";
    query.mockResolvedValue({ rows: [{ place_photobook_page_media: pageId }] });
    const input = {
      commandId,
      expectedVersion: 2,
      elementId,
      mediaId,
      variantId,
      confirmed: true,
    };
    await expect(
      service.placePageMedia(token, bookId, pageId, input),
    ).resolves.toEqual({ pageId });
    expect(query).toHaveBeenCalledWith(
      "SELECT app_internal.place_photobook_page_media($1,$2,$3,$4,$5,$6,$7,$8,$9)",
      [
        createHash("sha256").update(token).digest("hex"),
        commandId,
        bookId,
        pageId,
        2,
        elementId,
        mediaId,
        variantId,
        true,
      ],
    );
    query.mockReset();
    await expect(
      service.placePageMedia(token, bookId, pageId, {
        ...input,
        bucket: "private",
      }),
    ).rejects.toMatchObject({ kind: "invalid_input" });
    expect(query).not.toHaveBeenCalled();
  });
  it("validates and stores a Page image unlink command", async () => {
    const pageId = "40000000-0000-4000-8000-000000000001";
    const elementId = "50000000-0000-4000-8000-000000000001";
    query.mockResolvedValue({
      rows: [{ unlink_photobook_page_media: pageId }],
    });
    const input = { commandId, expectedVersion: 3, confirmed: true };
    await expect(
      service.removePageMedia(token, bookId, pageId, elementId, input),
    ).resolves.toEqual({ pageId });
    expect(query).toHaveBeenCalledWith(
      "SELECT app_internal.unlink_photobook_page_media($1,$2,$3,$4,$5,$6,$7)",
      [
        createHash("sha256").update(token).digest("hex"),
        commandId,
        bookId,
        pageId,
        3,
        elementId,
        true,
      ],
    );
    query.mockReset();
    await expect(
      service.removePageMedia(token, bookId, pageId, elementId, {
        ...input,
        mediaId: elementId,
      }),
    ).rejects.toMatchObject({ kind: "invalid_input" });
    expect(query).not.toHaveBeenCalled();
  });

  it("validates and sends page title/text edits to the versioned command", async () => {
    const pageId = "40000000-0000-4000-8000-000000000001";
    const elementId = "50000000-0000-4000-8000-000000000001";
    query.mockResolvedValue({ rows: [{ edit_photobook_page_text: pageId }] });
    await expect(
      service.updatePageText(token, bookId, pageId, {
        commandId,
        expectedVersion: 2,
        elementId,
        title: "Opening",
        text: "Our first trip",
        confirmed: true,
      }),
    ).resolves.toEqual({ pageId });
    expect(query).toHaveBeenCalledWith(
      "SELECT app_internal.edit_photobook_page_text($1,$2,$3,$4,$5,$6,$7,$8,$9)",
      [
        createHash("sha256").update(token).digest("hex"),
        commandId,
        bookId,
        pageId,
        2,
        elementId,
        "Opening",
        "Our first trip",
        true,
      ],
    );
    query.mockReset();
    await expect(
      service.updatePageText(token, bookId, pageId, {
        commandId,
        expectedVersion: 0,
        elementId,
        title: "Opening",
        text: "Text",
        confirmed: true,
      }),
    ).rejects.toMatchObject({ kind: "invalid_input" });
    await expect(
      service.updatePageText(token, bookId, pageId, {
        commandId,
        expectedVersion: 2,
        elementId,
        title: "   ",
        text: "Text",
        confirmed: true,
      }),
    ).rejects.toMatchObject({ kind: "invalid_input" });
    expect(query).not.toHaveBeenCalled();
  });

  it.each(["denied", "conflict", "invalid_input"] as const)(
    "maps sanitized Page text failure %s",
    async (reason) => {
      const pageId = "40000000-0000-4000-8000-000000000001";
      query.mockRejectedValueOnce(new DatabaseUnavailableError(reason));
      await expect(
        service.updatePageText(token, bookId, pageId, {
          commandId,
          expectedVersion: 2,
          elementId: "50000000-0000-4000-8000-000000000001",
          title: "Opening",
          text: "Text",
          confirmed: true,
        }),
      ).rejects.toMatchObject({ kind: reason });
    },
  );

  it("validates and sends element layouts to the versioned command", async () => {
    const pageId = "40000000-0000-4000-8000-000000000001";
    const elementId = "50000000-0000-4000-8000-000000000001";
    const layout = { x: 0.1, y: 0.2, width: 0.5, height: 0.3 };
    const leaseToken = "A".repeat(43);
    query.mockResolvedValue({
      rows: [{ update_photobook_page_element_layout: pageId }],
    });
    await expect(
      service.updatePageLayout(token, bookId, pageId, {
        commandId,
        expectedVersion: 2,
        elementId,
        layout,
        leaseToken,
        confirmed: true,
      }),
    ).resolves.toEqual({ pageId });
    expect(query).toHaveBeenCalledWith(
      "SELECT app_internal.update_photobook_page_element_layout($1,$2,$3,$4,$5,$6,$7::jsonb,$8,$9)",
      [
        createHash("sha256").update(token).digest("hex"),
        commandId,
        bookId,
        pageId,
        2,
        elementId,
        JSON.stringify(layout),
        true,
        createHash("sha256").update(leaseToken).digest("hex"),
      ],
    );
    query.mockReset();
    await expect(
      service.updatePageLayout(token, bookId, pageId, {
        commandId,
        expectedVersion: 2,
        elementId,
        layout: { ...layout, width: 3 },
        leaseToken,
        confirmed: true,
      }),
    ).rejects.toMatchObject({ kind: "invalid_input" });
    expect(query).not.toHaveBeenCalled();
  });

  it("hashes per-tab lease tokens and never sends raw tokens to PostgreSQL", async () => {
    const pageId = "40000000-0000-4000-8000-000000000001";
    const elementId = "50000000-0000-4000-8000-000000000001";
    const leaseToken = "B".repeat(42) + "A";
    const leaseHash = createHash("sha256").update(leaseToken).digest("hex");
    const expiresAt = new Date("2026-12-09T03:00:00.000Z");
    query.mockResolvedValue({
      rows: [{ acquired: true, expires_at: expiresAt }],
    });
    await expect(
      service.acquirePageElementEditLease(token, bookId, pageId, elementId, {
        leaseToken,
      }),
    ).resolves.toEqual({ acquired: true, expiresAt: expiresAt.toISOString() });
    expect(query).toHaveBeenLastCalledWith(
      "SELECT acquired, expires_at FROM app_internal.acquire_photobook_element_edit_lease($1,$2,$3,$4,$5)",
      [
        createHash("sha256").update(token).digest("hex"),
        bookId,
        pageId,
        elementId,
        leaseHash,
      ],
    );
    expect(JSON.stringify(query.mock.calls)).not.toContain(leaseToken);

    query.mockResolvedValue({ rows: [{ renewed: false }] });
    await expect(
      service.renewPageElementEditLease(token, bookId, pageId, elementId, {
        leaseToken,
      }),
    ).resolves.toEqual({ renewed: false });
    expect(query).toHaveBeenLastCalledWith(
      "SELECT app_internal.renew_photobook_element_edit_lease($1,$2,$3,$4,$5) AS renewed",
      [
        createHash("sha256").update(token).digest("hex"),
        bookId,
        pageId,
        elementId,
        leaseHash,
      ],
    );

    query.mockResolvedValue({ rows: [{ released: true }] });
    await expect(
      service.releasePageElementEditLease(token, bookId, pageId, elementId, {
        leaseToken,
      }),
    ).resolves.toEqual({ released: true });
    expect(query).toHaveBeenLastCalledWith(
      "SELECT app_internal.release_photobook_element_edit_lease($1,$2,$3,$4,$5) AS released",
      [
        createHash("sha256").update(token).digest("hex"),
        bookId,
        pageId,
        elementId,
        leaseHash,
      ],
    );

    query.mockReset();
    await expect(
      service.acquirePageElementEditLease(token, bookId, pageId, elementId, {
        leaseToken: "bad",
      }),
    ).rejects.toMatchObject({ kind: "invalid_input" });
    await expect(
      service.acquirePageElementEditLease(token, bookId, pageId, elementId, {
        leaseToken,
        extra: true,
      }),
    ).rejects.toMatchObject({ kind: "invalid_input" });
    expect(query).not.toHaveBeenCalled();
  });

  it.each(["denied", "invalid_input"] as const)(
    "preserves sanitized %s errors from element lease operations",
    async (reason) => {
      const pageId = "40000000-0000-4000-8000-000000000001";
      const elementId = "50000000-0000-4000-8000-000000000001";

      for (const operation of [
        service.acquirePageElementEditLease.bind(service),
        service.renewPageElementEditLease.bind(service),
        service.releasePageElementEditLease.bind(service),
      ]) {
        query.mockRejectedValueOnce(new DatabaseUnavailableError(reason));
        await expect(
          operation(token, bookId, pageId, elementId, {
            leaseToken: "A".repeat(43),
          }),
        ).rejects.toMatchObject({ kind: reason });
      }
    },
  );

  it("validates and persists a non-destructive image crop command", async () => {
    const pageId = "40000000-0000-4000-8000-000000000001";
    const elementId = "50000000-0000-4000-8000-000000000001";
    const crop = { zoom: 2.25, x: -0.4, y: 0.7 };
    const leaseToken = "A".repeat(43);
    query.mockResolvedValue({
      rows: [{ set_photobook_page_image_crop: pageId }],
    });
    await expect(
      service.updatePageImageCrop(token, bookId, pageId, {
        commandId,
        expectedVersion: 3,
        elementId,
        crop,
        confirmed: true,
        leaseToken,
      }),
    ).resolves.toEqual({ pageId });
    expect(query).toHaveBeenCalledWith(
      "SELECT app_internal.set_photobook_page_image_crop($1,$2,$3,$4,$5,$6,$7::jsonb,$8,$9)",
      [
        createHash("sha256").update(token).digest("hex"),
        commandId,
        bookId,
        pageId,
        3,
        elementId,
        JSON.stringify(crop),
        true,
        createHash("sha256").update(leaseToken).digest("hex"),
      ],
    );
    query.mockReset();
    await expect(
      service.updatePageImageCrop(token, bookId, pageId, {
        commandId,
        expectedVersion: 3,
        elementId,
        crop: { ...crop, zoom: 3.1 },
        confirmed: true,
        leaseToken,
      }),
    ).rejects.toMatchObject({ kind: "invalid_input" });
    expect(query).not.toHaveBeenCalled();
    query.mockResolvedValue({
      rows: [{ set_photobook_page_image_crop: pageId }],
    });
    await expect(
      service.updatePageImageCrop(token, bookId, pageId, {
        commandId,
        expectedVersion: 3,
        elementId,
        crop: null,
        confirmed: true,
        leaseToken,
      }),
    ).resolves.toEqual({ pageId });
    expect(query).toHaveBeenCalledWith(
      "SELECT app_internal.set_photobook_page_image_crop($1,$2,$3,$4,$5,$6,$7::jsonb,$8,$9)",
      [
        createHash("sha256").update(token).digest("hex"),
        commandId,
        bookId,
        pageId,
        3,
        elementId,
        null,
        true,
        createHash("sha256").update(leaseToken).digest("hex"),
      ],
    );
  });

  it("validates rotation and layer commands before using the current Page version", async () => {
    const pageId = "40000000-0000-4000-8000-000000000001";
    const elementId = "50000000-0000-4000-8000-000000000001";
    const leaseToken = "A".repeat(43);
    query.mockResolvedValue({
      rows: [{ update_photobook_page_element_transform: pageId }],
    });
    const input = {
      commandId,
      expectedVersion: 3,
      elementId,
      rotation: -45,
      layerAction: "front",
      confirmed: true,
      leaseToken,
    };
    await expect(
      service.updatePageTransform(token, bookId, pageId, input),
    ).resolves.toEqual({
      pageId,
    });
    await expect(
      service.updatePageTransform(token, bookId, pageId, {
        ...input,
        layerAction: "set:2",
      }),
    ).resolves.toEqual({ pageId });
    expect(query).toHaveBeenCalledWith(
      "SELECT app_internal.update_photobook_page_element_transform($1,$2,$3,$4,$5,$6,$7,$8,$9,$10)",
      [
        createHash("sha256").update(token).digest("hex"),
        commandId,
        bookId,
        pageId,
        3,
        elementId,
        -45,
        "front",
        true,
        createHash("sha256").update(leaseToken).digest("hex"),
      ],
    );
    query.mockReset();
    await expect(
      service.updatePageTransform(token, bookId, pageId, {
        ...input,
        rotation: 181,
      }),
    ).rejects.toMatchObject({ kind: "invalid_input" });
    await expect(
      service.updatePageTransform(token, bookId, pageId, {
        ...input,
        layerAction: "delete",
      }),
    ).rejects.toMatchObject({ kind: "invalid_input" });
    await expect(
      service.updatePageTransform(token, bookId, pageId, {
        ...input,
        layerAction: "set:-1",
      }),
    ).rejects.toMatchObject({ kind: "invalid_input" });
    expect(query).not.toHaveBeenCalled();
  });

  it("validates and sends lock/visibility states to the versioned command", async () => {
    const pageId = "40000000-0000-4000-8000-000000000001";
    const elementId = "50000000-0000-4000-8000-000000000001";
    query.mockResolvedValue({
      rows: [{ set_photobook_page_element_state: pageId }],
    });
    const leaseToken = "A".repeat(43);
    const input = {
      commandId,
      expectedVersion: 4,
      elementId,
      hidden: true,
      locked: true,
      confirmed: true,
      leaseToken,
    };
    await expect(
      service.updatePageElementState(token, bookId, pageId, input),
    ).resolves.toEqual({
      pageId,
    });
    expect(query).toHaveBeenCalledWith(
      "SELECT app_internal.set_photobook_page_element_state($1,$2,$3,$4,$5,$6,$7,$8,$9,$10)",
      [
        createHash("sha256").update(token).digest("hex"),
        commandId,
        bookId,
        pageId,
        4,
        elementId,
        true,
        true,
        true,
        createHash("sha256").update(leaseToken).digest("hex"),
      ],
    );
    query.mockReset();
    await expect(
      service.updatePageElementState(token, bookId, pageId, {
        ...input,
        hidden: "yes",
      }),
    ).rejects.toMatchObject({ kind: "invalid_input" });
    expect(query).not.toHaveBeenCalled();
  });

  it("validates and stores only a built-in photobook sticker", async () => {
    const pageId = "40000000-0000-4000-8000-000000000001";
    const elementId = "50000000-0000-4000-8000-000000000001";
    query.mockResolvedValue({ rows: [{ add_photobook_page_sticker: pageId }] });
    await expect(
      service.addPageSticker(token, bookId, pageId, {
        commandId,
        expectedVersion: 3,
        elementId,
        emoji: "❤️",
        confirmed: true,
      }),
    ).resolves.toEqual({ pageId });
    expect(query).toHaveBeenCalledWith(
      "SELECT app_internal.add_photobook_page_sticker($1,$2,$3,$4,$5,$6,$7,$8)",
      [
        createHash("sha256").update(token).digest("hex"),
        commandId,
        bookId,
        pageId,
        3,
        elementId,
        "❤️",
        true,
      ],
    );
    query.mockReset();
    await expect(
      service.addPageSticker(token, bookId, pageId, {
        commandId,
        expectedVersion: 3,
        elementId,
        emoji: "<script>",
        confirmed: true,
      }),
    ).rejects.toMatchObject({ kind: "invalid_input" });
    expect(query).not.toHaveBeenCalled();
  });

  it("replaces an existing sticker through a versioned scoped command", async () => {
    const pageId = "40000000-0000-4000-8000-000000000001";
    const elementId = "50000000-0000-4000-8000-000000000001";
    query.mockResolvedValue({ rows: [{ replace_photobook_page_sticker: pageId }] });
    await expect(
      service.replacePageSticker(token, bookId, pageId, {
        commandId,
        expectedVersion: 4,
        elementId,
        emoji: "🌸",
        confirmed: true,
      }),
    ).resolves.toEqual({ pageId });
    expect(query).toHaveBeenCalledWith(
      "SELECT app_internal.replace_photobook_page_sticker($1,$2,$3,$4,$5,$6,$7,$8)",
      [createHash("sha256").update(token).digest("hex"), commandId, bookId, pageId, 4, elementId, "🌸", true],
    );
    query.mockReset();
    await expect(
      service.replacePageSticker(token, bookId, pageId, {
        commandId,
        expectedVersion: 4,
        elementId,
        emoji: "<script>",
        confirmed: true,
      }),
    ).rejects.toMatchObject({ kind: "invalid_input" });
    expect(query).not.toHaveBeenCalled();
  });

  it("validates and sends freeform Page text elements to the versioned command", async () => {
    const pageId = "40000000-0000-4000-8000-000000000001";
    const elementId = "50000000-0000-4000-8000-000000000001";
    query.mockResolvedValue({
      rows: [{ add_photobook_page_text_element: pageId }],
    });
    const input = {
      commandId,
      expectedVersion: 3,
      elementId,
      text: "Our first trip",
      confirmed: true,
    };
    await expect(
      service.addPageTextElement(token, bookId, pageId, input),
    ).resolves.toEqual({
      pageId,
    });
    expect(query).toHaveBeenCalledWith(
      "SELECT app_internal.add_photobook_page_text_element($1,$2,$3,$4,$5,$6,$7,$8)",
      [
        createHash("sha256").update(token).digest("hex"),
        commandId,
        bookId,
        pageId,
        3,
        elementId,
        "Our first trip",
        true,
      ],
    );
    query.mockReset();
    await expect(
      service.addPageTextElement(token, bookId, pageId, {
        ...input,
        confirmed: false,
      }),
    ).rejects.toMatchObject({ kind: "invalid_input" });
    expect(query).not.toHaveBeenCalled();
  });

  it("validates basic Page shapes and sends constrained styles to PostgreSQL", async () => {
    const pageId = "40000000-0000-4000-8000-000000000001";
    const elementId = "50000000-0000-4000-8000-000000000001";
    query.mockResolvedValue({ rows: [{ add_photobook_canvas_shape: pageId }] });
    const input = {
      commandId,
      expectedVersion: 3,
      elementId,
      shape: "ellipse",
      fillColor: "#aabbcc",
      borderColor: "#112233",
      borderWidth: 3,
      opacity: 0.75,
      confirmed: true,
    };
    await expect(
      service.addPageShape(token, bookId, pageId, input),
    ).resolves.toEqual({ pageId });
    expect(query).toHaveBeenCalledWith(
      "SELECT app_internal.add_photobook_canvas_shape($1,$2,$3,$4,$5,$6,$7,$8,$9,$10,$11,$12)",
      [
        createHash("sha256").update(token).digest("hex"),
        commandId,
        bookId,
        pageId,
        3,
        elementId,
        "ellipse",
        "#aabbcc",
        "#112233",
        3,
        0.75,
        true,
      ],
    );
    query.mockReset();
    await expect(
      service.addPageShape(token, bookId, pageId, { ...input, opacity: 1.1 }),
    ).rejects.toMatchObject({ kind: "invalid_input" });
    expect(query).not.toHaveBeenCalled();
  });

  it("validates and sends a version-fenced shape style update", async () => {
    const pageId = "40000000-0000-4000-8000-000000000001";
    const elementId = "50000000-0000-4000-8000-000000000001";
    query.mockResolvedValue({
      rows: [{ set_photobook_canvas_shape_style: pageId }],
    });
    const leaseToken = "A".repeat(43);
    const input = {
      commandId,
      expectedVersion: 4,
      fillColor: "#010203",
      borderColor: "#aabbcc",
      borderWidth: 2,
      opacity: 0.6,
      confirmed: true,
      leaseToken,
    };
    await expect(
      service.setPageShapeStyle(token, bookId, pageId, elementId, input),
    ).resolves.toEqual({ pageId });
    expect(query).toHaveBeenCalledWith(
      "SELECT app_internal.set_photobook_canvas_shape_style($1,$2,$3,$4,$5,$6,$7,$8,$9,$10,$11,$12)",
      [
        createHash("sha256").update(token).digest("hex"),
        commandId,
        bookId,
        pageId,
        4,
        elementId,
        "#010203",
        "#aabbcc",
        2,
        0.6,
        true,
        createHash("sha256").update(leaseToken).digest("hex"),
      ],
    );
    query.mockReset();
    await expect(
      service.setPageShapeStyle(token, bookId, pageId, elementId, {
        ...input,
        borderWidth: 25,
      }),
    ).rejects.toMatchObject({ kind: "invalid_input" });
    expect(query).not.toHaveBeenCalled();
  });

  it.each(["denied", "conflict", "invalid_input"] as const)(
    "maps sanitized shape style %s errors to the public mutation result",
    async (reason) => {
      query.mockRejectedValueOnce(new DatabaseUnavailableError(reason));
      await expect(
        service.setPageShapeStyle(
          token,
          bookId,
          "40000000-0000-4000-8000-000000000001",
          "50000000-0000-4000-8000-000000000001",
          {
            commandId,
            expectedVersion: 4,
            fillColor: "#010203",
            borderColor: "#aabbcc",
            borderWidth: 2,
            opacity: 0.6,
            confirmed: true,
            leaseToken: "A".repeat(43),
          },
        ),
      ).rejects.toMatchObject({ kind: reason });
    },
  );

  it("validates and sends a version-fenced Page background set and reset", async () => {
    const pageId = "40000000-0000-4000-8000-000000000001";
    query.mockResolvedValue({
      rows: [{ set_photobook_page_background_choice: pageId }],
    });
    const input = {
      commandId,
      expectedVersion: 5,
      color: "#aabbcc",
      confirmed: true,
    };
    await expect(
      service.setPageBackground(token, bookId, pageId, input),
    ).resolves.toEqual({ pageId });
    expect(query).toHaveBeenCalledWith(
      "SELECT app_internal.set_photobook_page_background_choice($1,$2,$3,$4,$5,$6::jsonb,$7)",
      [
        createHash("sha256").update(token).digest("hex"),
        commandId,
        bookId,
        pageId,
        5,
        JSON.stringify({ type: "background", color: "#AABBCC" }),
        true,
      ],
    );
    query.mockClear();
    await expect(
      service.setPageBackground(token, bookId, pageId, {
        expectedVersion: 5,
        commandId: "50000000-0000-4000-8000-000000000001",
        background: null,
        confirmed: true,
      }),
    ).resolves.toEqual({ pageId });
    expect(query).toHaveBeenCalledWith(
      "SELECT app_internal.set_photobook_page_background_choice($1,$2,$3,$4,$5,$6::jsonb,$7)",
      [
        createHash("sha256").update(token).digest("hex"),
        "50000000-0000-4000-8000-000000000001",
        bookId,
        pageId,
        5,
        null,
        true,
      ],
    );
    query.mockReset();
    await expect(
      service.setPageBackground(token, bookId, pageId, {
        commandId,
        expectedVersion: 5,
        background: { type: "image", mediaId: "not-a-uuid" },
        confirmed: true,
      }),
    ).rejects.toMatchObject({ kind: "invalid_input" });
    expect(query).not.toHaveBeenCalled();
  });

  it("validates lease-backed canvas delete and restore commands before calling PostgreSQL", async () => {
    const pageId = "40000000-0000-4000-8000-000000000001";
    const elementId = "50000000-0000-4000-8000-000000000001";
    const leaseToken = "A".repeat(43);
    query.mockResolvedValue({
      rows: [{ delete_photobook_canvas_element: pageId }],
    });
    const deletion = {
      commandId,
      expectedVersion: 7,
      confirmed: true,
      leaseToken,
    };
    await expect(
      service.deletePageCanvasElement(
        token,
        bookId,
        pageId,
        elementId,
        deletion,
      ),
    ).resolves.toEqual({ pageId, commandId });
    expect(query).toHaveBeenCalledWith(
      "SELECT app_internal.delete_photobook_canvas_element($1,$2,$3,$4,$5,$6,$7,$8)",
      [
        createHash("sha256").update(token).digest("hex"),
        commandId,
        bookId,
        pageId,
        7,
        elementId,
        true,
        createHash("sha256").update(leaseToken).digest("hex"),
      ],
    );
    query.mockReset();
    await expect(
      service.deletePageCanvasElement(token, bookId, pageId, elementId, {
        ...deletion,
        extra: true,
      }),
    ).rejects.toMatchObject({ kind: "invalid_input" });
    await expect(
      service.deletePageCanvasElement(token, bookId, pageId, elementId, {
        commandId,
        expectedVersion: 7,
        confirmed: true,
      }),
    ).rejects.toMatchObject({ kind: "invalid_input" });
    expect(query).not.toHaveBeenCalled();
    const deleteCommandId = "60000000-0000-4000-8000-000000000001";
    query.mockResolvedValue({
      rows: [{ restore_photobook_canvas_element: pageId }],
    });
    const restoration = {
      commandId: "70000000-0000-4000-8000-000000000001",
      expectedVersion: 8,
      deleteCommandId,
      elementId,
      confirmed: true,
      leaseToken,
    };
    await expect(
      service.restorePageCanvasElement(token, bookId, pageId, restoration),
    ).resolves.toEqual({ pageId });
    expect(query).toHaveBeenCalledWith(
      "SELECT app_internal.restore_photobook_canvas_element($1,$2,$3,$4,$5,$6,$7,$8,$9)",
      [
        createHash("sha256").update(token).digest("hex"),
        restoration.commandId,
        bookId,
        pageId,
        8,
        deleteCommandId,
        true,
        elementId,
        createHash("sha256").update(leaseToken).digest("hex"),
      ],
    );
    query.mockReset();
    await expect(
      service.restorePageCanvasElement(token, bookId, pageId, {
        ...restoration,
        elementId: "invalid",
      }),
    ).rejects.toMatchObject({ kind: "invalid_input" });
    await expect(
      service.restorePageCanvasElement(token, bookId, pageId, {
        ...restoration,
        leaseToken: undefined,
      }),
    ).rejects.toMatchObject({ kind: "invalid_input" });
    expect(query).not.toHaveBeenCalled();
  });

  it("validates canvas text edits and sends the selected element to PostgreSQL", async () => {
    const pageId = "40000000-0000-4000-8000-000000000001";
    const elementId = "50000000-0000-4000-8000-000000000001";
    const leaseToken = "A".repeat(43);
    query.mockResolvedValue({ rows: [{ edit_photobook_canvas_text: pageId }] });
    const input = {
      commandId,
      expectedVersion: 3,
      text: "Our first journey",
      confirmed: true,
      leaseToken,
    };
    await expect(
      service.editPageCanvasText(token, bookId, pageId, elementId, input),
    ).resolves.toEqual({ pageId });
    expect(query).toHaveBeenCalledWith(
      "SELECT app_internal.edit_photobook_canvas_text($1,$2,$3,$4,$5,$6,$7,$8,$9)",
      [
        createHash("sha256").update(token).digest("hex"),
        commandId,
        bookId,
        pageId,
        3,
        elementId,
        "Our first journey",
        true,
        createHash("sha256").update(leaseToken).digest("hex"),
      ],
    );
    query.mockReset();
    await expect(
      service.editPageCanvasText(token, bookId, pageId, elementId, {
        ...input,
        extra: true,
      }),
    ).rejects.toMatchObject({ kind: "invalid_input" });
    expect(query).not.toHaveBeenCalled();
  });

  it.each(["denied", "conflict", "invalid_input"] as const)(
    "maps sanitized typography %s errors to the public mutation result",
    async (reason) => {
      query.mockRejectedValueOnce(new DatabaseUnavailableError(reason));
      await expect(
        service.editPageCanvasTypography(
          token,
          bookId,
          "40000000-0000-4000-8000-000000000001",
          "50000000-0000-4000-8000-000000000001",
          {
            commandId,
            expectedVersion: 4,
            fontFamily: "Arial",
            fontSize: 18,
            color: "#010203",
            textAlign: "left",
            confirmed: true,
            leaseToken: "A".repeat(43),
          },
        ),
      ).rejects.toMatchObject({ kind: reason });
    },
  );

  it("validates canvas typography and sends a constrained style command to PostgreSQL", async () => {
    const pageId = "40000000-0000-4000-8000-000000000001";
    const elementId = "50000000-0000-4000-8000-000000000001";
    const leaseToken = "A".repeat(43);
    query.mockResolvedValue({
      rows: [{ edit_photobook_canvas_typography: pageId }],
    });
    const input = {
      commandId,
      expectedVersion: 3,
      fontFamily: "Georgia",
      fontSize: 24,
      color: "#aabbcc",
      textAlign: "center",
      confirmed: true,
      leaseToken,
    };
    await expect(
      service.editPageCanvasTypography(token, bookId, pageId, elementId, input),
    ).resolves.toEqual({ pageId });
    expect(query).toHaveBeenCalledWith(
      "SELECT app_internal.edit_photobook_canvas_typography($1,$2,$3,$4,$5,$6,$7,$8,$9,$10,$11,$12)",
      [
        createHash("sha256").update(token).digest("hex"),
        commandId,
        bookId,
        pageId,
        3,
        elementId,
        "Georgia",
        24,
        "#aabbcc",
        "center",
        true,
        createHash("sha256").update(leaseToken).digest("hex"),
      ],
    );
    query.mockReset();
    await expect(
      service.editPageCanvasTypography(token, bookId, pageId, elementId, {
        ...input,
        color: "red",
      }),
    ).rejects.toMatchObject({ kind: "invalid_input" });
    expect(query).not.toHaveBeenCalled();
  });

  it("sets only inherited or private Page access through the confirmed owner command", async () => {
    const pageId = "40000000-0000-4000-8000-000000000001";
    query.mockResolvedValue({
      rows: [{ set_photobook_page_access_mode: pageId }],
    });
    await expect(
      service.setPageAccessMode(token, bookId, pageId, {
        commandId,
        expectedVersion: 4,
        accessMode: "private",
        confirmed: true,
      }),
    ).resolves.toEqual({ pageId });
    expect(query).toHaveBeenCalledWith(
      "SELECT app_internal.set_photobook_page_access_mode($1,$2,$3,$4,$5,$6,$7)",
      [
        createHash("sha256").update(token).digest("hex"),
        commandId,
        bookId,
        pageId,
        4,
        "private",
        true,
      ],
    );
    query.mockReset();
    await expect(
      service.setPageAccessMode(token, bookId, pageId, {
        commandId,
        expectedVersion: 4,
        accessMode: "public",
        confirmed: true,
      }),
    ).rejects.toMatchObject({ kind: "invalid_input" });
    await expect(
      service.setPageAccessMode(token, bookId, pageId, {
        commandId,
        expectedVersion: 4,
        accessMode: "inherited",
        confirmed: false,
      }),
    ).rejects.toMatchObject({ kind: "invalid_input" });
    expect(query).not.toHaveBeenCalled();
  });

  it("validates add/duplicate Page commands and sends versions to the database command", async () => {
    const pageId = "40000000-0000-4000-8000-000000000001";
    query.mockResolvedValue({ rows: [{ create_photobook_page: pageId }] });
    await expect(
      service.createPage(token, bookId, {
        commandId,
        expectedBookVersion: "12",
      }),
    ).resolves.toEqual({ pageId });
    expect(query).toHaveBeenCalledWith(
      "SELECT app_internal.create_photobook_page($1,$2,$3,$4,$5,$6)",
      [
        createHash("sha256").update(token).digest("hex"),
        commandId,
        bookId,
        "12",
        null,
        null,
      ],
    );

    query.mockReset();
    query.mockResolvedValue({ rows: [{ create_photobook_page: pageId }] });
    await expect(
      service.createPage(token, bookId, {
        commandId,
        expectedBookVersion: "12",
        sourcePageId: pageId,
        expectedPageVersion: 3,
      }),
    ).resolves.toEqual({ pageId });
    expect(query).toHaveBeenCalledWith(
      "SELECT app_internal.create_photobook_page($1,$2,$3,$4,$5,$6)",
      [
        createHash("sha256").update(token).digest("hex"),
        commandId,
        bookId,
        "12",
        pageId,
        3,
      ],
    );

    query.mockReset();
    await expect(
      service.createPage(token, bookId, { commandId, expectedBookVersion: 0 }),
    ).rejects.toMatchObject({ kind: "invalid_input" });
    await expect(
      service.createPage(token, bookId, {
        commandId,
        expectedBookVersion: "1x",
      }),
    ).rejects.toMatchObject({ kind: "invalid_input" });
    await expect(
      service.createPage(token, bookId, {
        commandId,
        expectedBookVersion: "1",
        sourcePageId: pageId,
      }),
    ).rejects.toMatchObject({ kind: "invalid_input" });
    expect(query).not.toHaveBeenCalled();
  });

  it("creates a new Page from a canonical template without accepting template content from the request", async () => {
    const pageId = "40000000-0000-4000-8000-000000000001";
    query.mockResolvedValue({
      rows: [{ create_photobook_page_from_template: pageId }],
    });
    await expect(
      service.createPage(token, bookId, {
        commandId,
        expectedBookVersion: "12",
        templateId: "one-hero-photo",
      }),
    ).resolves.toEqual({ pageId });
    expect(query).toHaveBeenCalledWith(
      "SELECT app_internal.create_photobook_page_from_template($1,$2,$3,$4,$5,$6::jsonb)",
      [
        createHash("sha256").update(token).digest("hex"),
        commandId,
        bookId,
        "12",
        "one-hero-photo",
        JSON.stringify(getPhotobookTemplate("one-hero-photo")?.elements),
      ],
    );

    query.mockReset();
    await expect(
      service.createPage(token, bookId, {
        commandId,
        expectedBookVersion: "12",
        templateId: "user-supplied-content",
        elements: [{ type: "text", text: "forged" }],
      }),
    ).rejects.toMatchObject({ kind: "invalid_input" });
    expect(query).not.toHaveBeenCalled();
  });

  it("validates and sends a complete versioned page order", async () => {
    const pages = [
      { id: "40000000-0000-4000-8000-000000000001", version: 2 },
      { id: "40000000-0000-4000-8000-000000000002", version: 1 },
    ];
    query.mockResolvedValue({ rows: [{ reorder_photobook_pages: true }] });
    await expect(
      service.reorderPages(token, bookId, {
        commandId,
        expectedBookVersion: "12",
        pages,
      }),
    ).resolves.toBeUndefined();
    expect(query).toHaveBeenCalledWith(
      "SELECT app_internal.reorder_photobook_pages($1,$2,$3,$4,$5)",
      [
        createHash("sha256").update(token).digest("hex"),
        commandId,
        bookId,
        "12",
        JSON.stringify(pages),
      ],
    );

    query.mockReset();
    await expect(
      service.reorderPages(token, bookId, {
        commandId,
        expectedBookVersion: "12",
        pages: [pages[0], pages[0]],
      }),
    ).rejects.toMatchObject({ kind: "invalid_input" });
    await expect(
      service.reorderPages(token, bookId, {
        commandId,
        expectedBookVersion: "12",
        pages: [{ ...pages[0], content: { elements: [] } }],
      }),
    ).rejects.toMatchObject({ kind: "invalid_input" });
    expect(query).not.toHaveBeenCalled();
  });
  it("sends confirmed versioned delete and restore commands to their scoped database functions", async () => {
    query.mockResolvedValue({ rows: [{ page_id: bookId }] });
    const input = {
      commandId,
      expectedBookVersion: "7",
      expectedPageVersion: 3,
      confirmed: true,
    };
    await expect(
      service.deletePage(token, bookId, bookId, input),
    ).resolves.toBeUndefined();
    expect(query).toHaveBeenLastCalledWith(
      "SELECT app_internal.delete_photobook_page($1,$2,$3,$4,$5,$6,$7) AS page_id",
      [
        createHash("sha256").update(token).digest("hex"),
        commandId,
        bookId,
        bookId,
        "7",
        3,
        true,
      ],
    );
    query.mockReset();
    query.mockResolvedValue({ rows: [{ page_id: bookId }] });
    await expect(
      service.restorePage(token, bookId, bookId, input),
    ).resolves.toBeUndefined();
    expect(query).toHaveBeenLastCalledWith(
      "SELECT app_internal.restore_photobook_page($1,$2,$3,$4,$5,$6,$7) AS page_id",
      [
        createHash("sha256").update(token).digest("hex"),
        commandId,
        bookId,
        bookId,
        "7",
        3,
        true,
      ],
    );
    query.mockReset();
    await expect(
      service.deletePage(token, bookId, bookId, { ...input, confirmed: false }),
    ).rejects.toMatchObject({ kind: "invalid_input" });
    expect(query).not.toHaveBeenCalled();
  });

  it("validates IDs and combines authorized detail with owner-only page-management state", async () => {
    await expect(service.detail(token, "invalid")).rejects.toMatchObject({
      kind: "invalid_input",
    });
    query
      .mockResolvedValueOnce({
        rows: [
          {
            id: bookId,
            can_edit: true,
            source: "draft",
            publication_id: null,
            has_draft: true,
            has_published: false,

            pages: [
              {
                id: "page-1",
                pageOrder: 1,
                title: "Page 1",
                version: 1,
                canManage: true,
                content: { elements: [] },
              },
            ],
          },
        ],
      })
      .mockResolvedValueOnce({
        rows: [
          {
            can_manage_pages: true,
            can_manage_page_access: true,
            page_access_modes: [{ id: "page-1", accessMode: "private" }],
          },
        ],
      });
    await expect(service.detail(token, bookId)).resolves.toEqual({
      id: bookId,
      can_edit: true,
      can_manage_page_access: true,
      deletedPages: [],
      pages: [
        {
          id: "page-1",
          pageOrder: 1,
          title: "Page 1",
          version: 1,
          canManage: true,
          content: { elements: [] },
          accessMode: "private",
        },
      ],
      can_manage_pages: true,
      source: "draft",
      publicationId: null,
      sourceOptions: { draft: true, published: false },

    });
    expect(query).toHaveBeenNthCalledWith(
      1,
      "SELECT b.*, app_internal.photobook_presentation($1,b.id,b.source) AS presentation FROM app_internal.read_photobook_source($1,$2,$3) b",
      [createHash("sha256").update(token).digest("hex"), bookId, "current"],
    );
    expect(query).toHaveBeenNthCalledWith(
      2,
      "SELECT * FROM app_internal.photobook_page_manager_state($1,$2)",
      [createHash("sha256").update(token).digest("hex"), bookId],
    );
  });
});
