import { NextResponse, type NextRequest } from "next/server";
import { AuthProviderError } from "@/modules/account-platform/auth/provider.server";
import type { DiaryService } from "@/modules/photobooks/diary.service.server";
import type { PairingService } from "@/modules/account-platform/pairing/service.server";
import type { SessionService } from "@/modules/account-platform/auth/session.server";

const json = (value: unknown, status = 200) =>
  NextResponse.json(value, {
    status,
    headers: {
      "Cache-Control": "no-store",
      Vary: "Cookie",
      "X-Content-Type-Options": "nosniff",
      "Referrer-Policy": "no-referrer",
    },
  });

async function body(request: NextRequest): Promise<unknown> {
  if (
    request.headers.get("content-type")?.split(";")[0].trim() !==
    "application/json"
  )
    throw new AuthProviderError("invalid_input");
  const reader = request.body?.getReader();
  if (!reader) throw new AuthProviderError("invalid_input");
  const chunks: Uint8Array[] = [];
  let size = 0;
  try {
    for (;;) {
      const part = await reader.read();
      if (part.done) break;
      size += part.value.byteLength;
      if (size > 24_000) {
        await reader.cancel();
        throw new Error("request body too large");
      }
      chunks.push(part.value);
    }
    const value: unknown = JSON.parse(
      new TextDecoder("utf-8", { fatal: true }).decode(Buffer.concat(chunks)),
    );
    if (!value || typeof value !== "object" || Array.isArray(value))
      throw new Error("request must be an object");
    return value;
  } catch {
    throw new AuthProviderError("invalid_input");
  } finally {
    reader.releaseLock();
  }
}

export function diaryHttpHandler(deps: {
  origin: string;
  sessions: Pick<SessionService, "actor">;
  budgets: Pick<PairingService, "consumeRequest">;
  diary: Pick<
    DiaryService,
    | "browse"
    | "changeAccess"
    | "history"
    | "create"
    | "list"
    | "detail"
    | "update"
    | "publish"
    | "mediaLinks"
    | "attachMedia"
    | "unlinkMedia"
    | "previewPhotobookSnapshot"
    | "createPhotobookSnapshot"
  >;
}) {
  type Access =
    | { kind: "denied"; response: NextResponse }
    | { kind: "authorized"; session: string };

  async function authorize(
    request: NextRequest,
    action: string,
    write: boolean,
  ): Promise<Access> {
    const origin = request.headers.get("origin");
    if (
      request.headers.get("sec-fetch-site") === "cross-site" ||
      (write
        ? origin !== deps.origin
        : origin !== null && origin !== deps.origin)
    )
      return { kind: "denied", response: json({ error: "forbidden" }, 403) };
    const match = /^[0-9a-f-]{36}:([A-Za-z0-9_-]{43})$/.exec(
      request.cookies.get("ourspace_session")?.value ?? "",
    );
    if (!match || !(await deps.sessions.actor(match[1])))
      return {
        kind: "denied",
        response: json({ error: "unauthenticated" }, 401),
      };
    const budget = await deps.budgets.consumeRequest(match[1], action);
    if (!budget.allowed) {
      const response = json(
        { error: "rate_limited", retryAfter: budget.retry_after },
        429,
      );
      response.headers.set("Retry-After", String(budget.retry_after));
      return { kind: "denied", response };
    }
    return { kind: "authorized", session: match[1] };
  }

  function failure(error: unknown) {
    const reason =
      error instanceof AuthProviderError ? error.kind : "unavailable";
    return json(
      { error: reason },
      reason === "invalid_input"
        ? 400
        : reason === "denied"
          ? 403
          : reason === "conflict"
            ? 409
            : 503,
    );
  }

  return {
    async browsePOST(request: NextRequest) {
      try {
        const access = await authorize(request, "diary_entry_read", true);
        if (access.kind === "denied") return access.response;
        if (request.nextUrl.search)
          return json({ error: "invalid_input" }, 400);
        const input = (await body(request)) as Record<string, unknown>;
        if (input.history === true) {
          if (
            Object.keys(input).some(
              (k) => !["history", "entryId", "beforeVersion"].includes(k),
            ) ||
            typeof input.entryId !== "string" ||
            (input.beforeVersion !== undefined &&
              typeof input.beforeVersion !== "number")
          )
            return json({ error: "invalid_input" }, 400);
          return json(
            await deps.diary.history(
              access.session,
              input.entryId,
              input.beforeVersion,
            ),
          );
        }
        const result = await deps.diary.browse(access.session, input);
        if (input.entryId && !result.entries.length)
          return json({ error: "not_found" }, 404);
        return json(result);
      } catch (error) {
        return failure(error);
      }
    },
    async accessPATCH(request: NextRequest) {
      try {
        const access = await authorize(request, "diary_entry_edit", true);
        if (access.kind === "denied") return access.response;
        if (request.nextUrl.search)
          return json({ error: "invalid_input" }, 400);
        return json(
          await deps.diary.changeAccess(access.session, await body(request)),
        );
      } catch (error) {
        return failure(error);
      }
    },
    async GET(request: NextRequest) {
      try {
        const access = await authorize(request, "diary_entry_read", false);
        if (access.kind === "denied") return access.response;
        const params = request.nextUrl.searchParams;
        const keys = [...params.keys()];
        const allowed = keys.every(
          (key) => key === "beforeEventDate" || key === "beforeId",
        );
        const beforeEventDate = params.get("beforeEventDate");
        const beforeId = params.get("beforeId");
        if (
          !allowed ||
          (beforeEventDate === null) !== (beforeId === null) ||
          (beforeEventDate !== null &&
            params.getAll("beforeEventDate").length !== 1) ||
          (beforeId !== null && params.getAll("beforeId").length !== 1)
        )
          return json({ error: "invalid_input" }, 400);
        const cursor =
          beforeEventDate !== null && beforeId !== null
            ? { eventDate: beforeEventDate, id: beforeId }
            : undefined;
        return json(await deps.diary.list(access.session, cursor));
      } catch (error) {
        return failure(error);
      }
    },
    async POST(request: NextRequest) {
      try {
        const access = await authorize(request, "diary_entry_create", true);
        if (access.kind === "denied") return access.response;
        if (request.nextUrl.search)
          return json({ error: "invalid_input" }, 400);
        return json(
          await deps.diary.create(access.session, await body(request)),
          201,
        );
      } catch (error) {
        return failure(error);
      }
    },
    async detailGET(request: NextRequest, entryId: string) {
      try {
        const access = await authorize(request, "diary_entry_read", false);
        if (access.kind === "denied") return access.response;
        if (request.nextUrl.search)
          return json({ error: "invalid_input" }, 400);
        const entry = await deps.diary.detail(access.session, entryId);
        return entry ? json({ entry }) : json({ error: "not_found" }, 404);
      } catch (error) {
        return failure(error);
      }
    },
    async detailPATCH(request: NextRequest, entryId: string) {
      try {
        const access = await authorize(request, "diary_entry_edit", true);
        if (access.kind === "denied") return access.response;
        if (request.nextUrl.search)
          return json({ error: "invalid_input" }, 400);
        return json(
          await deps.diary.update(access.session, entryId, await body(request)),
        );
      } catch (error) {
        return failure(error);
      }
    },
    async publishPOST(request: NextRequest, entryId: string) {
      try {
        const access = await authorize(request, "diary_entry_publish", true);
        if (access.kind === "denied") return access.response;
        if (request.nextUrl.search)
          return json({ error: "invalid_input" }, 400);
        return json(
          await deps.diary.publish(
            access.session,
            entryId,
            await body(request),
          ),
        );
      } catch (error) {
        return failure(error);
      }
    },

    async mediaGET(request: NextRequest, entryId: string) {
      try {
        const access = await authorize(request, "diary_entry_read", false);
        if (access.kind === "denied") return access.response;
        if (request.nextUrl.search)
          return json({ error: "invalid_input" }, 400);
        return json({
          media: await deps.diary.mediaLinks(access.session, entryId),
        });
      } catch (error) {
        return failure(error);
      }
    },
    async mediaPOST(request: NextRequest, entryId: string) {
      try {
        const access = await authorize(request, "diary_entry_edit", true);
        if (access.kind === "denied") return access.response;
        if (request.nextUrl.search)
          return json({ error: "invalid_input" }, 400);
        return json(
          await deps.diary.attachMedia(
            access.session,
            entryId,
            await body(request),
          ),
          201,
        );
      } catch (error) {
        return failure(error);
      }
    },
    async mediaDELETE(request: NextRequest, entryId: string) {
      try {
        const access = await authorize(request, "diary_entry_edit", true);
        if (access.kind === "denied") return access.response;
        if (request.nextUrl.search)
          return json({ error: "invalid_input" }, 400);
        return json(
          await deps.diary.unlinkMedia(
            access.session,
            entryId,
            await body(request),
          ),
        );
      } catch (error) {
        return failure(error);
      }
    },

    async snapshotPreviewPOST(request: NextRequest, entryId: string) {
      try {
        const access = await authorize(request, "diary_entry_read", true);
        if (access.kind === "denied") return access.response;
        if (request.nextUrl.search)
          return json({ error: "invalid_input" }, 400);
        return json(
          await deps.diary.previewPhotobookSnapshot(
            access.session,
            entryId,
            await body(request),
          ),
        );
      } catch (error) {
        return failure(error);
      }
    },

    async snapshotPOST(request: NextRequest, entryId: string) {
      try {
        const access = await authorize(request, "diary_entry_edit", true);
        if (access.kind === "denied") return access.response;
        if (request.nextUrl.search)
          return json({ error: "invalid_input" }, 400);
        return json(
          await deps.diary.createPhotobookSnapshot(
            access.session,
            entryId,
            await body(request),
          ),
          201,
        );
      } catch (error) {
        return failure(error);
      }
    },
  };
}
