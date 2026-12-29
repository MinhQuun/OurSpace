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
        const input = await body(request);
        if (input && typeof input === "object" && "action" in input)
          return json({ surprise: await deps.service.planSurprise(access.session, input) });
        const surprise = await deps.service.schedule(access.session, input);
        return json({ surprise }, 201);
      } catch (error) { return failure(error); }
    },
    async ASSET(request: NextRequest, id: string, position: string) {
      try {
        const access = await authorize(request, false);
        if ("response" in access) return access.response;
        if (request.nextUrl.search || !/^(0|[1-9][0-9]?)$/.test(position))
          return json({ error: "denied" }, 403);
        const file = await deps.service.capsuleAsset(access.session, id, Number(position), request.signal);
        return new Response(new Uint8Array(file.bytes), {
          headers: {
            "Content-Type": file.mimeType,
            "Cache-Control": "private, no-store",
            "X-Content-Type-Options": "nosniff",
            "Referrer-Policy": "no-referrer",
            Vary: "Cookie, Origin",
          },
        });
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
        if (id) return json(await deps.service.capsuleAction(access.session, id, input, request.signal));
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
    async WORKSPACE(request: NextRequest, kind: string) {
      try {
        const write = request.method === "POST";
        const access = await authorize(request, write);
        if ("response" in access) return access.response;
        const service = deps.service;
        const query = request.nextUrl.searchParams;
        if (!write) {
          if (kind === "sources") return json({ sources: await service.pickSources(access.session,query) });
          if (kind === "workspace") return json({ context: await service.workspace(access.session) });
          if (kind === "moments") {
            const momentId = query.get("momentId");
            if (momentId) return json({ perspectives: await service.listPerspectives(access.session, momentId) });
            return json(await service.timeline(access.session, query));
          }
          if (kind === "collections") {
            const collectionId = query.get("collectionId");
            if (collectionId) return json({ moments: await service.listCollectionMoments(access.session, collectionId) });
            return json({ collections: await service.listCollections(access.session) });
          }
          if (kind === "milestones") return json({ milestones: await service.listMilestones(access.session) });
          if (kind === "letters") return json({ letters: await service.listLetters(access.session) });
          if (kind === "capsule-builder") {
            if (query.get("cancellation") === "1") return json({ cards: await service.cancellationCards(access.session) });
            if (query.get("inbox") === "1") return json({ cards: await service.capsuleInbox(access.session) });
            const id = query.get("id");
            const search = query.get("media");
            const revision = query.get("review");
            if (id && revision !== null) return json({ capsule: await service.reviewCapsule(access.session, {id,revision:Number(revision)}) });
            if (id && search !== null) return json({ sources: await service.capsuleChoices(access.session, id, search) });
            if (id) return json({ capsule: await service.readMyCapsule(access.session, id) });
            return json({ capsules: await service.listMyCapsules(access.session) });
          }
          if (kind === "reconnect") return json({ pending: await service.pendingResume(access.session) });
          if (kind === "trash") return json({ items: await service.listTrash(access.session) });
          if (kind === "export") {
            const job = query.get("job");
            if (job) {
              const payload = await service.readExport(access.session, job);
              if (query.get("download") !== "1") return json({ payload });
              const response = json(payload);
              response.headers.set("Content-Disposition", 'attachment; filename="ourspace-moments.json"');
              return response;
            }
            if (query.get("history") === "1") return json({ history: await service.personalHistory(access.session) });
            return json({ jobs: await service.listExports(access.session) });
          }
          if (kind === "deletion-requests") return json(await service.deletionRequests(access.session,null));
          if (kind === "backup") return json({ snapshots: await service.listBackups(access.session) });
          return json({ error: "invalid_input" }, 400);
        }
        const input = await body(request);
        if (!input || typeof input !== "object" || Array.isArray(input)) throw new AuthProviderError("invalid_input");
        const value = input as Record<string, unknown>;
        const action = typeof value.action === "string" ? value.action : "";
        if (kind === "sources") return json({ story: await service.changeSource(access.session,value) });
        if (kind === "deletion-requests" && action === "search" && typeof value.media === "string")
          return json(await service.deletionRequests(access.session,value.media));
        if (kind === "deletion-requests" && action === "request") return json({ ticket: await service.requestDeletion(access.session,value) }, 201);
        if (kind === "moments") {
          if (action === "create") return json({ moment: await service.createMoment(access.session, value) }, 201);
          if (action === "update") return json({ moment: await service.updateMoment(access.session, value) });
          if (action === "share") return json({ moment: await service.shareMoment(access.session, value) });
          if (action === "perspective") return json(await service.addPerspective(access.session, value));
        }
        if (kind === "collections") {
          if (action === "create") return json({ collection: await service.createCollection(access.session, value) }, 201);
          if (action === "add") return json(await service.addCollectionMoment(access.session, value));
          if (action === "remove") return json(await service.removeCollectionMoment(access.session, value));
        }
        if (kind === "milestones") {
          if (action === "create") return json({ milestone: await service.createMilestone(access.session, value) }, 201);
          if (action === "update") return json({ milestone: await service.updateMilestone(access.session, value) });
        }
        if (kind === "letters") {
          if (action === "create") return json({ letter: await service.createLetter(access.session, value) }, 201);
          if (action === "update") return json({ letter: await service.updateLetter(access.session, value) });
          if (action === "schedule") return json({ letter: await service.scheduleLetter(access.session, value) });
          if (action === "cancel") return json({ letter: await service.cancelLetter(access.session, value) });
          if (action === "open") return json({ letter: await service.openLetter(access.session, value) });
          if (action === "send" || action === "retry" || action === "archive" || action === "unschedule")
            return json({ letter: await service.letterAction(access.session, value) });
          if (action === "process") return json(await service.processDueLetters(access.session));
        }
        if (kind === "capsule-builder") {
          if (action === "decideCancellation") return json(await service.decideCancellation(access.session,value));
          if (action === "archive") return json(await service.archiveCapsule(access.session,value));
          if (action === "create") return json({ capsule: await service.createCapsuleDraft(access.session, value) }, 201);
          if (action === "update") return json({ capsule: await service.updateCapsuleDraft(access.session, value) });
          if (action === "item" || action === "removeItem" || action === "recipients" || action === "collaborator")
            return json({ capsule: await service.changeCapsule(access.session, action, value) });
          if (action === "cover" || action === "swap") return json({ capsule: await service.layoutCapsule(access.session, action, value) });
          if (action === "confirm") return json(await service.confirmCapsule(access.session, value));
          if (action === "seal") return json({ capsule: await service.sealCapsuleFull(access.session, value) });
        }
        if (kind === "reconnect" && action === "consent") return json({ reconnect: await service.consentReconnect(access.session, value) });
        if (kind === "trash") {
          if (action === "trash") return json({ trash: await service.trashResource(access.session, value) });
          if (action === "restore") return json({ restored: await service.restoreTrash(access.session, value) });
          if (action === "purge") return json({ purged: await service.purgeTrash(access.session, value) });
        }
        if (kind === "export" && action === "create") return json({ job: await service.createExport(access.session, value) }, 201);
        if (kind === "backup") {
          if (action === "create") return json({ snapshot: await service.createBackup(access.session, value) }, 201);
          if (action === "restore") return json({ restored: await service.restoreBackup(access.session, value) });
        }
        return json({ error: "invalid_input" }, 400);
      } catch (error) { return failure(error); }
    },
  };
}
