import { createHash } from "node:crypto";
import { describe, expect, it, vi } from "vitest";
import { AuthProviderError } from "@/modules/account-platform/auth/provider.server";
import { MediaService } from "./service.server";

vi.mock("server-only", () => ({}));

const session = "a".repeat(42) + "Q";

describe("MediaService.page cursor validation", () => {
  it("rejects name sort cursors containing NUL bytes as invalid_input", async () => {
    const query = vi.fn();
    const service = new MediaService({ query } as never);
    const scope = createHash("sha256")
      .update(
        JSON.stringify([
          "media-gallery-v2",
          false,
          "name",
          null,
          null,
          null,
          false,
          null,
          null,
          null,
          null,
          null,
          null,
          "UTC",
          null,
          null,
        ]),
      )
      .digest("hex");
    const cursor = Buffer.from(
      JSON.stringify([
        "name",
        false,
        "photo\u0000bad",
        "2026-12-30 00:00:00+00",
        "10000000-0000-4000-8000-000000000001",
        scope,
      ]),
    ).toString("base64url");

    await expect(
      service.page(
        session,
        cursor,
        false,
        undefined,
        undefined,
        undefined,
        undefined,
        undefined,
        undefined,
        undefined,
        undefined,
        undefined,
        undefined,
        undefined,
        undefined,
        "name",
        false,
      ),
    ).rejects.toMatchObject({ kind: "invalid_input" });
    await expect(
      service.page(
        session,
        cursor,
        false,
        undefined,
        undefined,
        undefined,
        undefined,
        undefined,
        undefined,
        undefined,
        undefined,
        undefined,
        undefined,
        undefined,
        undefined,
        "name",
        false,
      ),
    ).rejects.toBeInstanceOf(AuthProviderError);
    expect(query).not.toHaveBeenCalled();
  });
});
