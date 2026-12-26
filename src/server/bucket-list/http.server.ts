import {
  previewRuntime,
  mediaVideoRuntime,
} from "@/server/media-library/delivery/media-preview-runtime.server";
import { type NextRequest, NextResponse } from "next/server";
import { authRuntime } from "@/server/account-platform/auth-runtime.server";
import { DatabaseUnavailableError } from "@/server/shared/database.server";

const UUID_RE =
  /^[a-f0-9]{8}-[a-f0-9]{4}-[a-f0-9]{4}-[a-f0-9]{4}-[a-f0-9]{12}$/i;

export function bucketHeaders() {
  return {
    "Cache-Control": "private, no-store",
    Vary: "Cookie",
    "X-Content-Type-Options": "nosniff",
    "Referrer-Policy": "no-referrer",
  };
}

const respond = (value: unknown, status = 200) =>
  NextResponse.json(value, {
    status,
    headers: bucketHeaders(),
  });

const fail = (error: string, status: number) => respond({ error }, status);

async function parseBody(req: NextRequest) {
  if (
    req.headers.get("content-type")?.split(";")[0]?.trim() !==
    "application/json"
  ) {
    return undefined;
  }
  const reader = req.body?.getReader();
  if (!reader) return undefined;
  const chunks: Uint8Array[] = [];
  let size = 0;
  try {
    for (;;) {
      const part = await reader.read();
      if (part.done) break;
      size += part.value.length;
      if (size > 64_000) {
        await reader.cancel();
        return undefined;
      }
      chunks.push(part.value);
    }
    const parsed: unknown = JSON.parse(
      new TextDecoder("utf-8", { fatal: true }).decode(Buffer.concat(chunks)),
    );
    if (parsed && typeof parsed === "object" && !Array.isArray(parsed)) {
      return parsed as Record<string, unknown>;
    }
  } catch {
    return undefined;
  } finally {
    reader.releaseLock();
  }
  return undefined;
}

export async function bucketRequest(req: NextRequest) {
  try {
    const auth = authRuntime();
    const write = req.method === "POST";
    const origin = req.headers.get("origin");
    if (
      req.headers.get("sec-fetch-site") === "cross-site" ||
      ((write || origin !== null) && origin !== auth.origin)
    )
      return fail("denied", 403);
    const token = /^[0-9a-f-]{36}:([A-Za-z0-9_-]{43})$/.exec(
      req.cookies.get("ourspace_session")?.value ?? "",
    )?.[1];
    if (!token || !(await auth.sessions.actor(token)))
      return fail("unauthenticated", 401);
    const budget = await auth.pairing.consumeRequest(
      token,
      write ? "bucket_write" : "bucket_read",
    );
    if (!budget.allowed) return fail("limit", 429);
    if (!write) {
      const query = Object.fromEntries(req.nextUrl.searchParams);
      if (query.view === "boardMedia") {
        if (!UUID_RE.test(query.id ?? "") || !UUID_RE.test(query.pin ?? ""))
          return fail("not_found", 404);
        const media = await auth.bucketList.execute(token, query);
        if (typeof media !== "string" || !UUID_RE.test(media))
          return fail("not_found", 404);
        const incoming = new Request(
          auth.origin + "/api/media/preview/" + media,
          { headers: req.headers, signal: req.signal },
        );
        const response =
          query.size === "video"
            ? await mediaVideoRuntime()(incoming, media)
            : await previewRuntime(
                query.size === "viewer" ? "viewer" : "thumbnail",
              )(incoming, media);
        // Permission may have changed while M02 was reading or rendering the asset.
        if (
          response.ok &&
          (await auth.bucketList.execute(token, query)) !== media
        ) {
          await response.body?.cancel();
          return fail("not_found", 404);
        }
        return response;
      }
      if (query.view === "export") {
        if (query.job) {
          if (!UUID_RE.test(query.job)) return fail("invalid_input", 400);
          const payload = await auth.bucketList.execute(token, {
            view: "export_read",
            job: query.job,
          });
          return NextResponse.json(payload, {
            headers: {
              ...bucketHeaders(),
              "Content-Disposition": 'attachment; filename="ourspace-m06.json"',
            },
          });
        }
        const items = await auth.bucketList.execute(
          token,
          query.id ? { id: query.id } : {},
        );
        return NextResponse.json(
          {
            schema: "ourspace.m06.v1",
            exportedAt: new Date().toISOString(),
            items,
          },
          {
            headers: {
              ...bucketHeaders(),
              "Content-Disposition": 'attachment; filename="ourspace-m06.json"',
            },
          },
        );
      }
      return respond(await auth.bucketList.execute(token, query));
    }
    const body = await parseBody(req);
    if (!body) return fail("invalid_input", 400);
    const { commandId, ...payload } = body;
    if (typeof commandId !== "string" || !UUID_RE.test(commandId))
      return fail("invalid_input", 400);
    return respond({
      id: await auth.bucketList.execute(token, payload, commandId),
    });
  } catch (error) {
    const reason =
      error instanceof DatabaseUnavailableError ? error.reason : "unavailable";
    return fail(
      reason,
      { conflict: 409, invalid_input: 400, denied: 403, unavailable: 503 }[
        reason
      ],
    );
  }
}
