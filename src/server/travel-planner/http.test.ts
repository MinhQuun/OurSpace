import { NextRequest } from "next/server";
import { beforeEach, describe, expect, it, vi } from "vitest";

vi.mock("server-only", () => ({}));

import { DatabaseUnavailableError } from "@/server/shared/database.server";

const execute = vi.fn();
const actor = vi.fn();
const consumeRequest = vi.fn();

vi.mock("@/server/account-platform/auth-runtime.server", () => ({
  authRuntime: () => ({
    origin: "http://127.0.0.1:3103",
    sessions: { actor },
    pairing: { consumeRequest },
    trips: { execute },
  }),
}));

import { tripsRequest } from "./http.server";

const sessionCookie =
  "ourspace_session=11111111-1111-4111-8111-111111111111:" + "a".repeat(43);

describe("travel-planner http handler", () => {
  beforeEach(() => {
    vi.clearAllMocks();
    actor.mockResolvedValue("acct-1");
    consumeRequest.mockResolvedValue({ allowed: true });
    execute.mockResolvedValue("trip-1");
  });

  it("rejects unauthenticated and cross-site requests", async () => {
    const unauth = await tripsRequest(
      new NextRequest("http://127.0.0.1:3103/api/trips"),
    );
    expect(unauth.status).toBe(401);

    const crossSite = await tripsRequest(
      new NextRequest("http://127.0.0.1:3103/api/trips", {
        headers: {
          cookie: sessionCookie,
          origin: "https://evil.example",
          "sec-fetch-site": "cross-site",
        },
      }),
    );
    expect(crossSite.status).toBe(403);
  });

  it("maps database conflict, denied, invalid_input and unavailable accurately", async () => {
    const makePost = () =>
      new NextRequest("http://127.0.0.1:3103/api/trips", {
        method: "POST",
        headers: {
          cookie: sessionCookie,
          origin: "http://127.0.0.1:3103",
          "content-type": "application/json",
        },
        body: JSON.stringify({
          commandId: "22222222-2222-4222-8222-222222222222",
          op: "trip.create",
          title: "Đà Lạt",
          dateCertainty: "unknown",
        }),
      });

    for (const [reason, status] of [
      ["conflict", 409],
      ["denied", 403],
      ["invalid_input", 400],
      ["unavailable", 503],
    ] as const) {
      execute.mockRejectedValueOnce(new DatabaseUnavailableError(reason));
      const res = await tripsRequest(makePost());
      expect(res.status).toBe(status);
    }
  });
});
