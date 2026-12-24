import "server-only";
import type { NextRequest } from "next/server";
import { AuthProviderError } from "@/modules/account-platform/auth/provider.server";
import type { SpecialMomentsService } from "@/modules/special-moments/service.server";

const json = (value: unknown, status = 200) => Response.json(value, {
  status,
  headers: {
    "Cache-Control": "private, no-store",
    "X-Content-Type-Options": "nosniff",
    "Referrer-Policy": "no-referrer",
    Vary: "Cookie, Origin",
  },
});

async function body(request: Request) {
  const reader = request.body?.getReader();
  if (!reader) throw new AuthProviderError("invalid_input");
  const chunks: Uint8Array[] = [];
  let size = 0;
  for (;;) {
    const part = await reader.read();
    if (part.done) break;
    size += part.value.byteLength;
    if (size > 65536) {
      await reader.cancel();
      throw new AuthProviderError("invalid_input");
    }
    chunks.push(part.value);
  }
  try {
    return JSON.parse(new TextDecoder("utf-8", { fatal: true }).decode(
      chunks.reduce((all, part) => {
        const next = new Uint8Array(all.length + part.length);
        next.set(all); next.set(part, all.length); return next;
      }, new Uint8Array()),
    ));
  } catch {
    throw new AuthProviderError("invalid_input");
  }
}

export function specialMomentsHttpHandler(deps: {
  origin: string;
  sessions: { actor(session: string): Promise<unknown> };
  budgets: { consumeRequest(session: string, category: "calendar_event_create" | "calendar_event_read"): Promise<{ allowed: boolean; retry_after?: number }> };
  service: SpecialMomentsService;
}) {
  async function authorize(request: NextRequest, write: boolean) {
    const origin = request.headers.get("origin");
    if (request.headers.get("sec-fetch-site") === "cross-site" ||
      (write ? origin !== deps.origin : origin !== null && origin !== deps.origin))
      return { response: json({ error: "forbidden" }, 403) } as const;
    const match = /^[0-9a-f-]{36}:([A-Za-z0-9_-]{43})$/.exec(
      request.cookies.get("ourspace_session")?.value ?? "",
    );
    if (!match || !(await deps.sessions.actor(match[1])))
      return { response: json({ error: "unauthenticated" }, 401) } as const;
    const budget = await deps.budgets.consumeRequest(match[1], write ? "calendar_event_create" : "calendar_event_read");
    if (!budget.allowed) return { response: json({ error: "rate_limited" }, 429) } as const;
    return { session: match[1] } as const;
  }

  function failure(error: unknown) {
    const reason = error instanceof AuthProviderError ? error.kind : "unavailable";
    const status = reason === "invalid_input" ? 400 : reason === "denied" ? 403 : reason === "conflict" ? 409 : 503;
    return json({ error: reason }, status);
  }

  return {
    async GET(request: NextRequest) {
      try {
        const access = await authorize(request, false);
        if ("response" in access) return access.response;
        if (request.nextUrl.search) return json({ error: "invalid_input" }, 400);
        return json({ surprises: await deps.service.list(access.session) });
      } catch (error) { return failure(error); }
    },
    async POST(request: NextRequest) {
      try {
        const access = await authorize(request, true);
        if ("response" in access) return access.response;
        const surprise = await deps.service.schedule(access.session, await body(request));
        return json({ surprise }, 201);
      } catch (error) { return failure(error); }
    },
    async CAPSULE(request: NextRequest, id?: string) {
      try {
        const write = request.method === "POST";
        const access = await authorize(request, write);
        if ("response" in access) return access.response;
        if (request.nextUrl.search) return json({ error: "invalid_input" }, 400);
        if (!write) {
          const capsules = await deps.service.availableCapsules(access.session, id);
          if (!id) return json({ capsules });
          return capsules.length ? json({ capsule: capsules[0] }) : json({ error: "denied" }, 403);
        }
        const input = await body(request);
        if (id) return json(await deps.service.capsuleAction(access.session, id, input));
        return json({ capsule: await deps.service.sealCapsule(access.session, input) }, 201);
      } catch (error) { return failure(error); }
    },
    async GET_DETAIL(request: NextRequest, id: string) {
      try {
        const access = await authorize(request, false);
        if ("response" in access) return access.response;
        if (request.nextUrl.search) return json({ error: "invalid_input" }, 400);
        return json({ surprise: await deps.service.detail(access.session, id) });
      } catch (error) { return failure(error); }
    },
    async POST_CANCEL(request: NextRequest, id: string) {
      try {
        const access = await authorize(request, true);
        if ("response" in access) return access.response;
        const result = await deps.service.cancel(access.session, id);
        if (!result.cancelled) return json({ error: "denied" }, 403);
        return json(result);
      } catch (error) { return failure(error); }
    },
  };
}
