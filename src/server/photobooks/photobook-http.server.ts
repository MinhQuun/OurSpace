import { NextResponse, type NextRequest } from "next/server";
import { AuthProviderError } from "@/modules/account-platform/auth/provider.server";
import type { PairingService } from "@/modules/account-platform/pairing/service.server";
import type { SessionService } from "@/modules/account-platform/auth/session.server";
import type { PhotobookService } from "@/modules/photobooks/service.server";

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

function collaborationEndpoint(value: string | undefined): string | null {
  if (!value) return null;
  try {
    const endpoint = new URL(value);
    if (
      (endpoint.protocol !== "ws:" && endpoint.protocol !== "wss:") ||
      endpoint.username ||
      endpoint.password ||
      endpoint.search ||
      endpoint.hash
    )
      return null;
    return endpoint.toString();
  } catch {
    return null;
  }
}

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
      if (size > 20_000) {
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

export function photobookHttpHandler(deps: {
  origin: string;
  collaborationWebSocketUrl?: string;
  sessions: Pick<SessionService, "actor">;
  budgets: Pick<PairingService, "consumeRequest">;
  photobooks: Pick<PhotobookService, "create" | "list" | "detail"> &
    Partial<
      Pick<
        PhotobookService,
        | "duplicate"
        | "publicationHistory"
        | "draftRevisionHistory"
        | "draftRevisionPreview"
        | "restoreDraftRevision"
        | "publicationPreview"
        | "restorePublication"
        | "publish"
        | "transitionLifecycle"
        | "setPublishGrant"
        | "publishGrantState"
        | "permissionHistory"
        | "orientationRecoveryList"
        | "changeOrientation"
        | "restoreOrientation"
        | "updatePageText"
        | "updatePageLayout"
        | "acquirePageElementEditLease"
        | "renewPageElementEditLease"
        | "releasePageElementEditLease"
        | "updatePageImageCrop"
        | "updatePageTransform"
        | "deletePageCanvasElement"
        | "restorePageCanvasElement"
        | "updatePageElementState"
        | "addPageSticker"
        | "replacePageSticker"
        | "addPageTextElement"
        | "addPageShape"
        | "setPageShapeStyle"
        | "setPageImageStyle"
        | "copyPageCanvasElement"
        | "replaceSlotPhoto"
        | "setCopyPresence"
        | "setPageBackground"
        | "editPageCanvasText"
        | "editPageCanvasTypography"
        | "placePageMedia"
        | "shareAndPlacePageMedia"
        | "removePageMedia"
        | "setPageAccessMode"
        | "createPage"
        | "applyTemplateToPage"
        | "restoreTemplatePage"
        | "reorderPages"
        | "deletePage"
        | "restorePage"
        | "issueCollaborationTicket"
        | "issuePresenceTicket"
      >
    >;
}) {
  type Access =
    | { kind: "denied"; response: NextResponse }
    | { kind: "authorized"; session: string };

  async function authorize(
    request: NextRequest,
    write: boolean,
    publish = false,
    edit = false,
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

    const budget = await deps.budgets.consumeRequest(
      match[1],
      publish
        ? "photobook_publish"
        : edit
          ? "photobook_edit"
          : write
            ? "photobook_create"
            : "photobook_read",
    );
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
    async GET(request: NextRequest) {
      try {
        const access = await authorize(request, false);
        if (access.kind === "denied") return access.response;
        if (request.nextUrl.search)
          return json({ error: "invalid_input" }, 400);
        return json({ books: await deps.photobooks.list(access.session) });
      } catch (error) {
        return failure(error);
      }
    },
    async POST(request: NextRequest) {
      try {
        const access = await authorize(request, true);
        if (access.kind === "denied") return access.response;
        if (request.nextUrl.search)
          return json({ error: "invalid_input" }, 400);
        const result = await deps.photobooks.create(
          access.session,
          await body(request),
        );
        return json(result, 201);
      } catch (error) {
        return failure(error);
      }
    },
    async duplicatePOST(request: NextRequest, bookId: string) {
      try {
        const access = await authorize(request, true, false, true);
        if (access.kind === "denied") return access.response;
        if (request.nextUrl.search)
          return json({ error: "invalid_input" }, 400);
        if (!deps.photobooks.duplicate)
          return json({ error: "unavailable" }, 503);
        return json(
          await deps.photobooks.duplicate(access.session, bookId, await body(request)),
          201,
        );
      } catch (error) {
        return failure(error);
      }
    },
    async historyGET(request: NextRequest, bookId: string) {
      try {
        const access = await authorize(request, false);
        if (access.kind === "denied") return access.response;
        const params = request.nextUrl.searchParams;
        if (params.size && (params.size !== 1 || !params.has("before")))
          return json({ error: "invalid_input" }, 400);
        if (!deps.photobooks.publicationHistory)
          return json({ error: "unavailable" }, 503);
        return json(
          await deps.photobooks.publicationHistory(
            access.session,
            bookId,
            params.get("before"),
          ),
        );
      } catch (error) {
        return failure(error);
      }
    },
    async draftRevisionHistoryGET(request: NextRequest, bookId: string) {
      try {
        const access = await authorize(request, false);
        if (access.kind === "denied") return access.response;
        const params = request.nextUrl.searchParams;
        if (params.size && (params.size !== 1 || !params.has("before")))
          return json({ error: "invalid_input" }, 400);
        if (!deps.photobooks.draftRevisionHistory)
          return json({ error: "unavailable" }, 503);
        return json(
          await deps.photobooks.draftRevisionHistory(
            access.session,
            bookId,
            params.get("before"),
          ),
        );
      } catch (error) {
        return failure(error);
      }
    },

    async draftRevisionGET(
      request: NextRequest,
      bookId: string,
      revisionId: string,
    ) {
      try {
        const access = await authorize(request, false);
        if (access.kind === "denied") return access.response;
        if (request.nextUrl.search)
          return json({ error: "invalid_input" }, 400);
        if (!deps.photobooks.draftRevisionPreview)
          return json({ error: "unavailable" }, 503);
        const revision = await deps.photobooks.draftRevisionPreview(
          access.session,
          bookId,
          revisionId,
        );
        return revision
          ? json({ revision })
          : json({ error: "not_found" }, 404);
      } catch (error) {
        return failure(error);
      }
    },

    async draftRevisionRestorePOST(
      request: NextRequest,
      bookId: string,
      revisionId: string,
    ) {
      try {
        const access = await authorize(request, true, false, true);
        if (access.kind === "denied") return access.response;
        if (request.nextUrl.search)
          return json({ error: "invalid_input" }, 400);
        if (!deps.photobooks.restoreDraftRevision)
          return json({ error: "unavailable" }, 503);
        return json(
          await deps.photobooks.restoreDraftRevision(
            access.session,
            bookId,
            revisionId,
            await body(request),
          ),
        );
      } catch (error) {
        return failure(error);
      }
    },

    async publicationGET(
      request: NextRequest,
      bookId: string,
      publicationId: string,
    ) {
      try {
        const access = await authorize(request, false);
        if (access.kind === "denied") return access.response;
        if (request.nextUrl.search)
          return json({ error: "invalid_input" }, 400);
        if (!deps.photobooks.publicationPreview)
          return json({ error: "unavailable" }, 503);
        const publication = await deps.photobooks.publicationPreview(
          access.session,
          bookId,
          publicationId,
        );
        return publication
          ? json({ publication })
          : json({ error: "not_found" }, 404);
      } catch (error) {
        return failure(error);
      }
    },

    async publicationRestorePOST(
      request: NextRequest,
      bookId: string,
      publicationId: string,
    ) {
      try {
        const access = await authorize(request, true, false, true);
        if (access.kind === "denied") return access.response;
        if (request.nextUrl.search)
          return json({ error: "invalid_input" }, 400);
        if (!deps.photobooks.restorePublication)
          return json({ error: "unavailable" }, 503);
        return json(
          await deps.photobooks.restorePublication(
            access.session,
            bookId,
            publicationId,
            await body(request),
          ),
        );
      } catch (error) {
        return failure(error);
      }
    },

    async detailGET(request: NextRequest, bookId: string) {
      try {
        const access = await authorize(request, false);
        if (access.kind === "denied") return access.response;
        const params = request.nextUrl.searchParams;
        if (
          [...params.keys()].some((key) => key !== "source") ||
          params.getAll("source").length > 1
        )
          return json({ error: "invalid_input" }, 400);
        const source = params.get("source");
        if (source !== null && source !== "draft" && source !== "published")
          return json({ error: "invalid_input" }, 400);
        const book = source
          ? await deps.photobooks.detail(access.session, bookId, source)
          : await deps.photobooks.detail(access.session, bookId);
        return book ? json({ book }) : json({ error: "not_found" }, 404);
      } catch (error) {
        return failure(error);
      }
    },

    async publishPOST(request: NextRequest, bookId: string) {
      try {
        const access = await authorize(request, true, true);
        if (access.kind === "denied") return access.response;
        if (request.nextUrl.search)
          return json({ error: "invalid_input" }, 400);
        if (!deps.photobooks.publish)
          return json({ error: "unavailable" }, 503);
        const result = await deps.photobooks.publish(
          access.session,
          bookId,
          await body(request),
        );
        return json(result, 201);
      } catch (error) {
        return failure(error);
      }
    },
    async lifecyclePOST(request: NextRequest, bookId: string) {
      try {
        const access = await authorize(request, true, false, true);
        if (access.kind === "denied") return access.response;
        if (request.nextUrl.search)
          return json({ error: "invalid_input" }, 400);
        if (!deps.photobooks.transitionLifecycle)
          return json({ error: "unavailable" }, 503);
        const result = await deps.photobooks.transitionLifecycle(
          access.session,
          bookId,
          await body(request),
        );
        return json(result, 200);
      } catch (error) {
        return failure(error);
      }
    },
    async publishGrantPOST(request: NextRequest, bookId: string) {
      try {
        const access = await authorize(request, true, true);
        if (access.kind === "denied") return access.response;
        if (request.nextUrl.search)
          return json({ error: "invalid_input" }, 400);
        if (!deps.photobooks.setPublishGrant)
          return json({ error: "unavailable" }, 503);
        const value = await body(request);
        await deps.photobooks.setPublishGrant(access.session, {
          ...(value as object),
          bookId,
        });
        return json({ updated: true }, 200);
      } catch (error) {
        return failure(error);
      }
    },
    async publishGrantGET(request: NextRequest, bookId: string) {
      try {
        const access = await authorize(request, false);
        if (access.kind === "denied") return access.response;
        if (request.nextUrl.search)
          return json({ error: "invalid_input" }, 400);
        if (!deps.photobooks.publishGrantState)
          return json({ error: "unavailable" }, 503);
        const state = await deps.photobooks.publishGrantState(
          access.session,
          bookId,
        );
        return state ? json(state) : json({ error: "not_found" }, 404);
      } catch (error) {
        return failure(error);
      }
    },
    async orientationGET(request: NextRequest, bookId: string) {
      try {
        const access = await authorize(request, false);
        if (access.kind === "denied") return access.response;
        if (request.nextUrl.search)
          return json({ error: "invalid_input" }, 400);
        if (!deps.photobooks.orientationRecoveryList)
          return json({ error: "unavailable" }, 503);
        const recoveries = await deps.photobooks.orientationRecoveryList(
          access.session,
          bookId,
        );
        return json({ recoveries });
      } catch (error) {
        return failure(error);
      }
    },
    async orientationPATCH(request: NextRequest, bookId: string) {
      try {
        const access = await authorize(request, true, true);
        if (access.kind === "denied") return access.response;
        if (request.nextUrl.search)
          return json({ error: "invalid_input" }, 400);
        if (!deps.photobooks.changeOrientation)
          return json({ error: "unavailable" }, 503);
        const value = await body(request);
        const result = await deps.photobooks.changeOrientation(
          access.session,
          bookId,
          value,
        );
        return json(result);
      } catch (error) {
        return failure(error);
      }
    },
    async orientationRestorePOST(request: NextRequest, bookId: string) {
      try {
        const access = await authorize(request, true, true);
        if (access.kind === "denied") return access.response;
        if (request.nextUrl.search)
          return json({ error: "invalid_input" }, 400);
        if (!deps.photobooks.restoreOrientation)
          return json({ error: "unavailable" }, 503);
        const value = await body(request);
        const result = await deps.photobooks.restoreOrientation(
          access.session,
          bookId,
          value,
        );
        return json(result);
      } catch (error) {
        return failure(error);
      }
    },
    async permissionHistoryGET(request: NextRequest, bookId: string) {
      try {
        const access = await authorize(request, false);
        if (access.kind === "denied") return access.response;
        const params = request.nextUrl.searchParams;
        if ([...params.keys()].some((key) => key !== "limit" && key !== "offset"))
          return json({ error: "invalid_input" }, 400);
        const limitValue = params.get("limit");
        const offsetValue = params.get("offset");
        const limit = limitValue === null ? 20 : Number(limitValue);
        const offset = offsetValue === null ? 0 : Number(offsetValue);
        if (
          !Number.isSafeInteger(limit) ||
          limit < 1 ||
          limit > 100 ||
          !Number.isSafeInteger(offset) ||
          offset < 0
        )
          return json({ error: "invalid_input" }, 400);
        if (!deps.photobooks.permissionHistory)
          return json({ error: "unavailable" }, 503);
        const state = await deps.photobooks.permissionHistory(
          access.session,
          bookId,
          limit,
          offset,
        );
        return state ? json(state) : json({ error: "not_found" }, 404);
      } catch (error) {
        return failure(error);
      }
    },
    async pageMediaPOST(request: NextRequest, bookId: string, pageId: string) {
      try {
        const access = await authorize(request, true, false, true);
        if (access.kind === "denied") return access.response;
        if (request.nextUrl.search)
          return json({ error: "invalid_input" }, 400);
        if (!deps.photobooks.placePageMedia)
          return json({ error: "unavailable" }, 503);
        const result = await deps.photobooks.placePageMedia(
          access.session,
          bookId,
          pageId,
          await body(request),
        );
        return json(result, 201);
      } catch (error) {
        return failure(error);
      }
    },

    async pageMediaSharePOST(
      request: NextRequest,
      bookId: string,
      pageId: string,
    ) {
      try {
        const access = await authorize(request, true, false, true);
        if (access.kind === "denied") return access.response;
        if (request.nextUrl.search)
          return json({ error: "invalid_input" }, 400);
        if (!deps.photobooks.shareAndPlacePageMedia)
          return json({ error: "unavailable" }, 503);
        const result = await deps.photobooks.shareAndPlacePageMedia(
          access.session,
          bookId,
          pageId,
          await body(request),
        );
        return json(result, 201);
      } catch (error) {
        return failure(error);
      }
    },
    async pageMediaDELETE(
      request: NextRequest,
      bookId: string,
      pageId: string,
      elementId: string,
    ) {
      try {
        const access = await authorize(request, true, false, true);
        if (access.kind === "denied") return access.response;
        if (request.nextUrl.search)
          return json({ error: "invalid_input" }, 400);
        if (!deps.photobooks.removePageMedia)
          return json({ error: "unavailable" }, 503);
        const result = await deps.photobooks.removePageMedia(
          access.session,
          bookId,
          pageId,
          elementId,
          await body(request),
        );
        return json(result);
      } catch (error) {
        return failure(error);
      }
    },
    async pageTextPATCH(request: NextRequest, bookId: string, pageId: string) {
      try {
        const access = await authorize(request, true, false, true);
        if (access.kind === "denied") return access.response;
        if (request.nextUrl.search)
          return json({ error: "invalid_input" }, 400);
        if (!deps.photobooks.updatePageText)
          return json({ error: "unavailable" }, 503);
        const result = await deps.photobooks.updatePageText(
          access.session,
          bookId,
          pageId,
          await body(request),
        );
        return json(result, 200);
      } catch (error) {
        return failure(error);
      }
    },

    async pageLayoutPATCH(
      request: NextRequest,
      bookId: string,
      pageId: string,
      elementId: string,
    ) {
      try {
        const access = await authorize(request, true, false, true);
        if (access.kind === "denied") return access.response;
        if (request.nextUrl.search)
          return json({ error: "invalid_input" }, 400);
        if (!deps.photobooks.updatePageLayout)
          return json({ error: "unavailable" }, 503);
        const result = await deps.photobooks.updatePageLayout(
          access.session,
          bookId,
          pageId,
          {
            ...((await body(request)) as object),
            elementId,
          },
        );
        return json(result, 200);
      } catch (error) {
        return failure(error);
      }
    },

    async pageElementLeasePOST(
      request: NextRequest,
      bookId: string,
      pageId: string,
      elementId: string,
    ) {
      try {
        const access = await authorize(request, true, false, true);
        if (access.kind === "denied") return access.response;
        if (request.nextUrl.search)
          return json({ error: "invalid_input" }, 400);
        if (!deps.photobooks.acquirePageElementEditLease)
          return json({ error: "unavailable" }, 503);
        const result = await deps.photobooks.acquirePageElementEditLease(
          access.session,
          bookId,
          pageId,
          elementId,
          await body(request),
        );
        return json(result, result.acquired ? 200 : 409);
      } catch (error) {
        return failure(error);
      }
    },

    async pageElementLeasePATCH(
      request: NextRequest,
      bookId: string,
      pageId: string,
      elementId: string,
    ) {
      try {
        const access = await authorize(request, true, false, true);
        if (access.kind === "denied") return access.response;
        if (request.nextUrl.search)
          return json({ error: "invalid_input" }, 400);
        if (!deps.photobooks.renewPageElementEditLease)
          return json({ error: "unavailable" }, 503);
        const result = await deps.photobooks.renewPageElementEditLease(
          access.session,
          bookId,
          pageId,
          elementId,
          await body(request),
        );
        return json(result, 200);
      } catch (error) {
        return failure(error);
      }
    },

    async pageElementLeaseDELETE(
      request: NextRequest,
      bookId: string,
      pageId: string,
      elementId: string,
    ) {
      try {
        const access = await authorize(request, true, false, true);
        if (access.kind === "denied") return access.response;
        if (request.nextUrl.search)
          return json({ error: "invalid_input" }, 400);
        if (!deps.photobooks.releasePageElementEditLease)
          return json({ error: "unavailable" }, 503);
        const result = await deps.photobooks.releasePageElementEditLease(
          access.session,
          bookId,
          pageId,
          elementId,
          await body(request),
        );
        return json(result, 200);
      } catch (error) {
        return failure(error);
      }
    },

    async pageImageCropPATCH(
      request: NextRequest,
      bookId: string,
      pageId: string,
      elementId: string,
    ) {
      try {
        const access = await authorize(request, true, false, true);
        if (access.kind === "denied") return access.response;
        if (request.nextUrl.search)
          return json({ error: "invalid_input" }, 400);
        if (!deps.photobooks.updatePageImageCrop)
          return json({ error: "unavailable" }, 503);
        const result = await deps.photobooks.updatePageImageCrop(
          access.session,
          bookId,
          pageId,
          {
            ...((await body(request)) as object),
            elementId,
          },
        );
        return json(result, 200);
      } catch (error) {
        return failure(error);
      }
    },

    async pageTransformPATCH(
      request: NextRequest,
      bookId: string,
      pageId: string,
      elementId: string,
    ) {
      try {
        const access = await authorize(request, true, false, true);
        if (access.kind === "denied") return access.response;
        if (request.nextUrl.search)
          return json({ error: "invalid_input" }, 400);
        if (!deps.photobooks.updatePageTransform)
          return json({ error: "unavailable" }, 503);
        const result = await deps.photobooks.updatePageTransform(
          access.session,
          bookId,
          pageId,
          {
            ...((await body(request)) as object),
            elementId,
          },
        );
        return json(result, 200);
      } catch (error) {
        return failure(error);
      }
    },
    async pageCanvasElementDELETE(
      request: NextRequest,
      bookId: string,
      pageId: string,
      elementId: string,
    ) {
      try {
        const access = await authorize(request, true, false, true);
        if (access.kind === "denied") return access.response;
        if (request.nextUrl.search)
          return json({ error: "invalid_input" }, 400);
        if (!deps.photobooks.deletePageCanvasElement)
          return json({ error: "unavailable" }, 503);
        return json(
          await deps.photobooks.deletePageCanvasElement(
            access.session,
            bookId,
            pageId,
            elementId,
            await body(request),
          ),
        );
      } catch (error) {
        return failure(error);
      }
    },

    async pageCanvasElementRestorePOST(
      request: NextRequest,
      bookId: string,
      pageId: string,
    ) {
      try {
        const access = await authorize(request, true, false, true);
        if (access.kind === "denied") return access.response;
        if (request.nextUrl.search)
          return json({ error: "invalid_input" }, 400);
        if (!deps.photobooks.restorePageCanvasElement)
          return json({ error: "unavailable" }, 503);
        return json(
          await deps.photobooks.restorePageCanvasElement(
            access.session,
            bookId,
            pageId,
            await body(request),
          ),
        );
      } catch (error) {
        return failure(error);
      }
    },
    async pageElementStatePATCH(
      request: NextRequest,
      bookId: string,
      pageId: string,
      elementId: string,
    ) {
      try {
        const access = await authorize(request, true, false, true);
        if (access.kind === "denied") return access.response;
        if (request.nextUrl.search)
          return json({ error: "invalid_input" }, 400);
        if (!deps.photobooks.updatePageElementState)
          return json({ error: "unavailable" }, 503);
        const result = await deps.photobooks.updatePageElementState(
          access.session,
          bookId,
          pageId,
          { ...((await body(request)) as object), elementId },
        );
        return json(result, 200);
      } catch (error) {
        return failure(error);
      }
    },

    async pageStickerPOST(
      request: NextRequest,
      bookId: string,
      pageId: string,
    ) {
      try {
        const access = await authorize(request, true, false, true);
        if (access.kind === "denied") return access.response;
        if (request.nextUrl.search)
          return json({ error: "invalid_input" }, 400);
        if (!deps.photobooks.addPageSticker)
          return json({ error: "unavailable" }, 503);
        const result = await deps.photobooks.addPageSticker(
          access.session,
          bookId,
          pageId,
          await body(request),
        );
        return json(result, 201);
      } catch (error) {
        return failure(error);
      }
    },

    async pageStickerPATCH(
      request: NextRequest,
      bookId: string,
      pageId: string,
    ) {
      try {
        const access = await authorize(request, true, false, true);
        if (access.kind === "denied") return access.response;
        if (request.nextUrl.search)
          return json({ error: "invalid_input" }, 400);
        if (!deps.photobooks.replacePageSticker)
          return json({ error: "unavailable" }, 503);
        const result = await deps.photobooks.replacePageSticker(
          access.session,
          bookId,
          pageId,
          await body(request),
        );
        return json(result, 200);
      } catch (error) {
        return failure(error);
      }
    },
    async pageTextElementPOST(
      request: NextRequest,
      bookId: string,
      pageId: string,
    ) {
      try {
        const access = await authorize(request, true, false, true);
        if (access.kind === "denied") return access.response;
        if (request.nextUrl.search)
          return json({ error: "invalid_input" }, 400);
        if (!deps.photobooks.addPageTextElement)
          return json({ error: "unavailable" }, 503);
        const result = await deps.photobooks.addPageTextElement(
          access.session,
          bookId,
          pageId,
          await body(request),
        );
        return json(result, 201);
      } catch (error) {
        return failure(error);
      }
    },
    async pageShapePOST(request: NextRequest, bookId: string, pageId: string) {
      try {
        const access = await authorize(request, true, false, true);
        if (access.kind === "denied") return access.response;
        if (request.nextUrl.search)
          return json({ error: "invalid_input" }, 400);
        if (!deps.photobooks.addPageShape)
          return json({ error: "unavailable" }, 503);
        const result = await deps.photobooks.addPageShape(
          access.session,
          bookId,
          pageId,
          await body(request),
        );
        return json(result, 201);
      } catch (error) {
        return failure(error);
      }
    },
    async pageShapeStylePATCH(
      request: NextRequest,
      bookId: string,
      pageId: string,
      elementId: string,
    ) {
      try {
        const access = await authorize(request, true, false, true);
        if (access.kind === "denied") return access.response;
        if (request.nextUrl.search)
          return json({ error: "invalid_input" }, 400);
        if (!deps.photobooks.setPageShapeStyle)
          return json({ error: "unavailable" }, 503);
        const result = await deps.photobooks.setPageShapeStyle(
          access.session,
          bookId,
          pageId,
          elementId,
          await body(request),
        );
        return json(result);
      } catch (error) {
        return failure(error);
      }
    },
    async pageSlotPhotoPATCH(
      request: NextRequest,
      bookId: string,
      pageId: string,
    ) {
      try {
        const access = await authorize(request, true, false, true);
        if (access.kind === "denied") return access.response;
        if (request.nextUrl.search)
          return json({ error: "invalid_input" }, 400);
        if (!deps.photobooks.replaceSlotPhoto)
          return json({ error: "unavailable" }, 503);
        return json(
          await deps.photobooks.replaceSlotPhoto(
            access.session,
            bookId,
            pageId,
            await body(request),
          ),
        );
      } catch (error) {
        return failure(error);
      }
    },
    async pageCopyPresencePATCH(
      request: NextRequest,
      bookId: string,
      pageId: string,
    ) {
      try {
        const access = await authorize(request, true, false, true);
        if (access.kind === "denied") return access.response;
        if (request.nextUrl.search)
          return json({ error: "invalid_input" }, 400);
        if (!deps.photobooks.setCopyPresence)
          return json({ error: "unavailable" }, 503);
        return json(
          await deps.photobooks.setCopyPresence(
            access.session,
            bookId,
            pageId,
            await body(request),
          ),
        );
      } catch (error) {
        return failure(error);
      }
    },
    async pageElementCopyPOST(
      request: NextRequest,
      bookId: string,
      pageId: string,
    ) {
      try {
        const access = await authorize(request, true, false, true);
        if (access.kind === "denied") return access.response;
        if (request.nextUrl.search)
          return json({ error: "invalid_input" }, 400);
        if (!deps.photobooks.copyPageCanvasElement)
          return json({ error: "unavailable" }, 503);
        const result = await deps.photobooks.copyPageCanvasElement(
          access.session,
          bookId,
          pageId,
          await body(request),
        );
        return json(result);
      } catch (error) {
        return failure(error);
      }
    },
    async pageImageStylePATCH(
      request: NextRequest,
      bookId: string,
      pageId: string,
      elementId: string,
    ) {
      try {
        const access = await authorize(request, true, false, true);
        if (access.kind === "denied") return access.response;
        if (request.nextUrl.search)
          return json({ error: "invalid_input" }, 400);
        if (!deps.photobooks.setPageImageStyle)
          return json({ error: "unavailable" }, 503);
        const result = await deps.photobooks.setPageImageStyle(
          access.session,
          bookId,
          pageId,
          elementId,
          await body(request),
        );
        return json(result);
      } catch (error) {
        return failure(error);
      }
    },
    async pageBackgroundPATCH(
      request: NextRequest,
      bookId: string,
      pageId: string,
    ) {
      try {
        const access = await authorize(request, true, false, true);
        if (access.kind === "denied") return access.response;
        if (request.nextUrl.search)
          return json({ error: "invalid_input" }, 400);
        if (!deps.photobooks.setPageBackground)
          return json({ error: "unavailable" }, 503);
        const result = await deps.photobooks.setPageBackground(
          access.session,
          bookId,
          pageId,
          await body(request),
        );
        return json(result);
      } catch (error) {
        return failure(error);
      }
    },
    async pageCanvasTextPATCH(
      request: NextRequest,
      bookId: string,
      pageId: string,
      elementId: string,
    ) {
      try {
        const access = await authorize(request, true, false, true);
        if (access.kind === "denied") return access.response;
        if (request.nextUrl.search)
          return json({ error: "invalid_input" }, 400);
        if (!deps.photobooks.editPageCanvasText)
          return json({ error: "unavailable" }, 503);
        const result = await deps.photobooks.editPageCanvasText(
          access.session,
          bookId,
          pageId,
          elementId,
          await body(request),
        );
        return json(result);
      } catch (error) {
        return failure(error);
      }
    },
    async pageCanvasTypographyPATCH(
      request: NextRequest,
      bookId: string,
      pageId: string,
      elementId: string,
    ) {
      try {
        const access = await authorize(request, true, false, true);
        if (access.kind === "denied") return access.response;
        if (request.nextUrl.search)
          return json({ error: "invalid_input" }, 400);
        if (!deps.photobooks.editPageCanvasTypography)
          return json({ error: "unavailable" }, 503);
        const result = await deps.photobooks.editPageCanvasTypography(
          access.session,
          bookId,
          pageId,
          elementId,
          await body(request),
        );
        return json(result);
      } catch (error) {
        return failure(error);
      }
    },
    async collaborationTicketPOST(
      request: NextRequest,
      bookId: string,
      pageId: string,
    ) {
      try {
        const access = await authorize(request, true, false, true);
        if (access.kind === "denied") return access.response;
        if (request.nextUrl.search)
          return json({ error: "invalid_input" }, 400);
        if (!deps.photobooks.issueCollaborationTicket)
          return json({ error: "unavailable" }, 503);
        const websocketUrl = collaborationEndpoint(
          deps.collaborationWebSocketUrl,
        );
        if (!websocketUrl) return json({ error: "unavailable" }, 503);
        const ticket = await deps.photobooks.issueCollaborationTicket(
          access.session,
          bookId,
          pageId,
        );
        return json({ ...ticket, websocketUrl }, 201);
      } catch (error) {
        return failure(error);
      }
    },

    async presenceTicketPOST(request: NextRequest, bookId: string) {
      try {
        const access = await authorize(request, true, false, true);
        if (access.kind === "denied") return access.response;
        if (request.nextUrl.search)
          return json({ error: "invalid_input" }, 400);
        if (!deps.photobooks.issuePresenceTicket)
          return json({ error: "unavailable" }, 503);
        const websocketUrl = collaborationEndpoint(
          deps.collaborationWebSocketUrl,
        );
        if (!websocketUrl) return json({ error: "unavailable" }, 503);
        const ticket = await deps.photobooks.issuePresenceTicket(
          access.session,
          bookId,
        );
        return json({ ...ticket, websocketUrl }, 201);
      } catch (error) {
        return failure(error);
      }
    },
    async pageAccessPATCH(
      request: NextRequest,
      bookId: string,
      pageId: string,
    ) {
      try {
        const access = await authorize(request, true, false, true);
        if (access.kind === "denied") return access.response;
        if (request.nextUrl.search)
          return json({ error: "invalid_input" }, 400);
        if (!deps.photobooks.setPageAccessMode)
          return json({ error: "unavailable" }, 503);
        const result = await deps.photobooks.setPageAccessMode(
          access.session,
          bookId,
          pageId,
          await body(request),
        );
        return json(result, 200);
      } catch (error) {
        return failure(error);
      }
    },
    async pagesReorderPOST(request: NextRequest, bookId: string) {
      try {
        const access = await authorize(request, true, false, true);
        if (access.kind === "denied") return access.response;
        if (request.nextUrl.search)
          return json({ error: "invalid_input" }, 400);
        if (!deps.photobooks.reorderPages)
          return json({ error: "unavailable" }, 503);
        await deps.photobooks.reorderPages(
          access.session,
          bookId,
          await body(request),
        );
        return json({ reordered: true }, 200);
      } catch (error) {
        return failure(error);
      }
    },
    async pagesPOST(request: NextRequest, bookId: string) {
      try {
        const access = await authorize(request, true, false, true);
        if (access.kind === "denied") return access.response;
        if (request.nextUrl.search)
          return json({ error: "invalid_input" }, 400);
        if (!deps.photobooks.createPage)
          return json({ error: "unavailable" }, 503);
        const result = await deps.photobooks.createPage(
          access.session,
          bookId,
          await body(request),
        );
        return json(result, 201);
      } catch (error) {
        return failure(error);
      }
    },

    async pageTemplatePOST(
      request: NextRequest,
      bookId: string,
      pageId: string,
    ) {
      try {
        const access = await authorize(request, true, false, true);
        if (access.kind === "denied") return access.response;
        if (request.nextUrl.search)
          return json({ error: "invalid_input" }, 400);
        if (!deps.photobooks.applyTemplateToPage)
          return json({ error: "unavailable" }, 503);
        return json(
          await deps.photobooks.applyTemplateToPage(
            access.session,
            bookId,
            pageId,
            await body(request),
          ),
        );
      } catch (error) {
        return failure(error);
      }
    },

    async pageTemplateRestorePOST(
      request: NextRequest,
      bookId: string,
      pageId: string,
    ) {
      try {
        const access = await authorize(request, true, false, true);
        if (access.kind === "denied") return access.response;
        if (request.nextUrl.search)
          return json({ error: "invalid_input" }, 400);
        if (!deps.photobooks.restoreTemplatePage)
          return json({ error: "unavailable" }, 503);
        return json(
          await deps.photobooks.restoreTemplatePage(
            access.session,
            bookId,
            pageId,
            await body(request),
          ),
        );
      } catch (error) {
        return failure(error);
      }
    },
    async pageDELETE(request: NextRequest, bookId: string, pageId: string) {
      try {
        const access = await authorize(request, true, false, true);
        if (access.kind === "denied") return access.response;
        if (request.nextUrl.search)
          return json({ error: "invalid_input" }, 400);
        if (!deps.photobooks.deletePage)
          return json({ error: "unavailable" }, 503);
        await deps.photobooks.deletePage(
          access.session,
          bookId,
          pageId,
          await body(request),
        );
        return json({ deleted: true }, 200);
      } catch (error) {
        return failure(error);
      }
    },
    async pageRestorePOST(
      request: NextRequest,
      bookId: string,
      pageId: string,
    ) {
      try {
        const access = await authorize(request, true, false, true);
        if (access.kind === "denied") return access.response;
        if (request.nextUrl.search)
          return json({ error: "invalid_input" }, 400);
        if (!deps.photobooks.restorePage)
          return json({ error: "unavailable" }, 503);
        await deps.photobooks.restorePage(
          access.session,
          bookId,
          pageId,
          await body(request),
        );
        return json({ restored: true }, 200);
      } catch (error) {
        return failure(error);
      }
    },
  };
}
