import "server-only";
import type { NextRequest } from "next/server";
import { AuthProviderError } from "@/modules/account-platform/auth/provider.server";
import type { CoupleInteractionService } from "@/modules/couple-interaction/service.server";

const json = (value: unknown, status = 200) =>
  Response.json(value, {
    status,
    headers: {
      "Cache-Control": "private, no-store",
      "X-Content-Type-Options": "nosniff",
      "Referrer-Policy": "no-referrer",
      Vary: "Cookie, Origin",
    },
  });

async function readJsonBody(request: Request): Promise<unknown> {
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
    const merged = new Uint8Array(size);
    let offset = 0;
    for (const chunk of chunks) {
      merged.set(chunk, offset);
      offset += chunk.byteLength;
    }
    return JSON.parse(new TextDecoder("utf-8", { fatal: true }).decode(merged));
  } catch {
    throw new AuthProviderError("invalid_input");
  }
}

export function coupleInteractionHttpHandler(deps: {
  origin: string;
  sessions: { actor(session: string): Promise<unknown> };
  budgets: {
    consumeRequest(
      session: string,
      category: "couple_interaction_read" | "couple_interaction_write",
    ): Promise<{ allowed: boolean; retry_after?: number }>;
  };
  service: CoupleInteractionService;
}) {
  async function authorize(request: NextRequest, write: boolean) {
    const origin = request.headers.get("origin");
    if (
      request.headers.get("sec-fetch-site") === "cross-site" ||
      (write ? origin !== deps.origin : origin !== null && origin !== deps.origin)
    ) {
      return { response: json({ error: "forbidden" }, 403) } as const;
    }
    const match = /^[0-9a-f-]{36}:([A-Za-z0-9_-]{43})$/.exec(
      request.cookies.get("ourspace_session")?.value ?? "",
    );
    if (!match || !(await deps.sessions.actor(match[1]))) {
      return { response: json({ error: "unauthenticated" }, 401) } as const;
    }
    const budget = await deps.budgets.consumeRequest(
      match[1],
      write ? "couple_interaction_write" : "couple_interaction_read",
    );
    if (!budget.allowed) {
      return { response: json({ error: "rate_limited" }, 429) } as const;
    }
    return { session: match[1] } as const;
  }

  function failure(error: unknown) {
    const reason =
      error instanceof AuthProviderError ? error.kind : "unavailable";
    const status =
      reason === "invalid_input"
        ? 400
        : reason === "denied"
          ? 403
          : reason === "conflict"
            ? 409
            : 503;
    return json({ error: reason }, status);
  }

  return {
    async PANEL(request: NextRequest) {
      try {
        const access = await authorize(request, false);
        if ("response" in access) return access.response;
        return json(
          await deps.service.readPanel(access.session, request.nextUrl.searchParams),
        );
      } catch (error) {
        return failure(error);
      }
    },
    async REACTIONS_POST(request: NextRequest) {
      try {
        const access = await authorize(request, true);
        if ("response" in access) return access.response;
        const input = await readJsonBody(request);
        const reactions = await deps.service.setReaction(access.session, input);
        return json({ reactions });
      } catch (error) {
        return failure(error);
      }
    },
    async SETTINGS_GET(request: NextRequest) {
      try {
        const access = await authorize(request, false);
        if ("response" in access) return access.response;
        return json({
          policy: await deps.service.readPolicy(
            access.session,
            request.nextUrl.searchParams,
          ),
        });
      } catch (error) {
        return failure(error);
      }
    },
    async SETTINGS_POST(request: NextRequest) {
      try {
        const access = await authorize(request, true);
        if ("response" in access) return access.response;
        const input = await readJsonBody(request);
        const policy = await deps.service.updateSettings(access.session, input);
        return json({ policy });
      } catch (error) {
        return failure(error);
      }
    },
    async COMMENTS_GET(request: NextRequest) {
      try {
        const access = await authorize(request, false);
        if ("response" in access) return access.response;
        return json(
          await deps.service.listComments(
            access.session,
            request.nextUrl.searchParams,
          ),
        );
      } catch (error) {
        return failure(error);
      }
    },
    async COMMENTS_POST(request: NextRequest) {
      try {
        const access = await authorize(request, true);
        if ("response" in access) return access.response;
        const input = await readJsonBody(request);
        const comment = await deps.service.mutateComment(access.session, input);
        const isCreate =
          input &&
          typeof input === "object" &&
          (input as { action?: unknown }).action === "create";
        return json({ comment }, isCreate ? 201 : 200);
      } catch (error) {
        return failure(error);
      }
    },
    async MENTIONS_GET(request: NextRequest) {
      try {
        const access = await authorize(request, false);
        if ("response" in access) return access.response;
        const candidates = await deps.service.mentionCandidates(
          access.session,
          request.nextUrl.searchParams,
        );
        return json({ candidates });
      } catch (error) {
        return failure(error);
      }
    },
    async FEED_GET(request: NextRequest) {
      try {
        const access = await authorize(request, false);
        if ("response" in access) return access.response;
        return json(
          await deps.service.activityFeed(
            access.session,
            request.nextUrl.searchParams,
          ),
        );
      } catch (error) {
        return failure(error);
      }
    },
    async SEARCH_GET(request: NextRequest) {
      try {
        const access = await authorize(request, false);
        if ("response" in access) return access.response;
        return json(
          await deps.service.searchComments(
            access.session,
            request.nextUrl.searchParams,
          ),
        );
      } catch (error) {
        return failure(error);
      }
    },
    async OPEN_GET(request: NextRequest) {
      try {
        const access = await authorize(request, false);
        if ("response" in access) return access.response;
        const notificationId =
          request.nextUrl.searchParams.get("notificationId") ?? "";
        return json(
          await deps.service.resolveNotificationLink(
            access.session,
            notificationId,
          ),
        );
      } catch (error) {
        return failure(error);
      }
    },
    async HISTORY_GET(request: NextRequest) {
      try {
        const access = await authorize(request, false);
        if ("response" in access) return access.response;
        return json(
          await deps.service.readHistory(
            access.session,
            request.nextUrl.searchParams,
          ),
        );
      } catch (error) {
        return failure(error);
      }
    },
    async TRASH_GET(request: NextRequest) {
      try {
        const access = await authorize(request, false);
        if ("response" in access) return access.response;
        return json(await deps.service.listTrash(access.session));
      } catch (error) {
        return failure(error);
      }
    },
    async TRASH_POST(request: NextRequest) {
      try {
        const access = await authorize(request, true);
        if ("response" in access) return access.response;
        const input = await readJsonBody(request);
        return json(await deps.service.restoreTrash(access.session, input));
      } catch (error) {
        return failure(error);
      }
    },
    async EXPORT_GET(request: NextRequest) {
      try {
        const access = await authorize(request, false);
        if ("response" in access) return access.response;
        const jobId = request.nextUrl.searchParams.get("job");
        if (jobId) {
          const payload = await deps.service.readExport(access.session, jobId);
          const response = json(payload);
          if (request.nextUrl.searchParams.get("download") === "1") {
            response.headers.set(
              "Content-Disposition",
              'attachment; filename="ourspace-interactions.json"',
            );
          }
          return response;
        }
        return json({ jobs: await deps.service.listExports(access.session) });
      } catch (error) {
        return failure(error);
      }
    },
    async EXPORT_POST(request: NextRequest) {
      try {
        const access = await authorize(request, true);
        if ("response" in access) return access.response;
        const input = await readJsonBody(request);
        return json(
          { job: await deps.service.createExport(access.session, input) },
          201,
        );
      } catch (error) {
        return failure(error);
      }
    },
    async BACKUP_GET(request: NextRequest) {
      try {
        const access = await authorize(request, false);
        if ("response" in access) return access.response;
        return json({
          snapshots: await deps.service.listBackups(access.session),
        });
      } catch (error) {
        return failure(error);
      }
    },
    async BACKUP_POST(request: NextRequest) {
      try {
        const access = await authorize(request, true);
        if ("response" in access) return access.response;
        const input = await readJsonBody(request);
        const body =
          input && typeof input === "object"
            ? (input as Record<string, unknown>)
            : {};
        if (body.action === "restore") {
          return json({
            restored: await deps.service.restoreBackup(access.session, input),
          });
        }
        return json(
          { snapshot: await deps.service.createBackup(access.session, input) },
          201,
        );
      } catch (error) {
        return failure(error);
      }
    },
  };
}
