import { describe, expect, it, vi } from "vitest";

vi.mock("server-only", () => ({}));

import { CoupleInteractionService } from "./service.server";

describe("CoupleInteractionService notification failure isolation", () => {
  it("does not roll back or reject a saved comment when notification dispatch fails (BR-M09-42)", async () => {
    const query = vi.fn(async (sql: string) => {
      if (sql.includes("m09_create_comment")) {
        return {
          rows: [
            {
              comment: {
                id: "11111111-1111-4111-8111-111111111111",
                sourceModule: "M08",
                targetType: "moment",
                targetId: "22222222-2222-4222-8222-222222222222",
                rootId: "11111111-1111-4111-8111-111111111111",
                replyToCommentId: null,
                authorId: "33333333-3333-4333-8333-333333333333",
                authorLabel: "Bạn",
                isSelf: true,
                body: "Đã lưu an toàn",
                state: "active",
                isTombstone: false,
                tombstoneLabel: null,
                isEdited: false,
                version: 1,
                createdAt: "2026-12-29T00:00:00Z",
                updatedAt: "2026-12-29T00:00:00Z",
                deletedAt: null,
                replyToAuthorLabel: null,
                mentions: [],
              },
            },
          ],
        };
      }
      if (sql.includes("m09_dispatch_notifications")) {
        throw new Error("simulated notification failure");
      }
      throw new Error("unexpected sql");
    });

    const service = new CoupleInteractionService({
      query,
    } as unknown as ConstructorParameters<typeof CoupleInteractionService>[0]);

    // Valid base64url 43-char synthetic session token.
    const session = Buffer.alloc(32, 7).toString("base64url");
    const comment = await service.mutateComment(session, {
      action: "create",
      commandId: "44444444-4444-4444-8444-444444444444",
      sourceModule: "M08",
      targetType: "moment",
      targetId: "22222222-2222-4222-8222-222222222222",
      body: "Đã lưu an toàn",
      mentionedAccountIds: [],
    });

    expect(comment.body).toBe("Đã lưu an toàn");
    expect(query).toHaveBeenCalledTimes(2);
    expect(query.mock.calls[1][0]).toContain("m09_dispatch_notifications");
  });
});
