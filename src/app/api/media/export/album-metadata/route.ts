import { NextRequest, NextResponse } from "next/server";
import { AuthProviderError } from "../../../../../modules/m10/auth/provider.server";
import { DatabaseUnavailableError } from "../../../../../server/database.server";
import { authRuntime } from "../../../../../server/auth-runtime.server";

export const runtime = "nodejs";

const json = (value: unknown, status = 200) =>
  NextResponse.json(value, {
    status,
    headers: {
      "Cache-Control": "private, no-store, max-age=0",
      Vary: "Cookie",
      "X-Content-Type-Options": "nosniff",
      "Referrer-Policy": "no-referrer",
      "Cross-Origin-Resource-Policy": "same-origin",
    },
  });

export async function GET(request: NextRequest) {
  try {
    const auth = authRuntime();
    const origin = request.headers.get("origin");
    if (
      request.headers.get("sec-fetch-site") === "cross-site" ||
      (origin !== null && origin !== auth.origin)
    )
      return json({ error: "forbidden" }, 403);

    const params = request.nextUrl.searchParams;
    if (
      [...params.keys()].some((key) => key !== "albumId") ||
      params.getAll("albumId").length !== 1 ||
      !params.get("albumId")
    )
      return json({ error: "invalid_input" }, 400);

    const cookies = (request.headers.get("cookie") ?? "")
      .split(";")
      .map((value) => value.trim())
      .filter((value) => value.startsWith("ourspace_session="));
    const match =
      cookies.length === 1
        ? /^ourspace_session=[0-9a-f-]{36}:([A-Za-z0-9_-]{43})$/.exec(
            cookies[0],
          )
        : null;
    if (!match || !(await auth.sessions.actor(match[1])))
      return json({ error: "unauthenticated" }, 401);

    const budget = await auth.pairing.consumeRequest(
      match[1],
      "media_album_export_metadata",
    );
    if (!budget.allowed) {
      const response = json(
        { error: "rate_limited", retryAfter: budget.retry_after },
        429,
      );
      response.headers.set("Retry-After", String(budget.retry_after));
      return response;
    }

    const albumId = params.get("albumId")!;
    const album = await auth.album.detail(match[1], albumId);
    if (!album) return json({ error: "not_found" }, 404);

    const items = await auth.media.albumMetadata(match[1], albumId);
    const currentAlbum = await auth.album.detail(match[1], albumId);
    if (!currentAlbum) return json({ error: "not_found" }, 404);
    const currentItems = await auth.media.albumMetadata(match[1], albumId);
    if (
      currentAlbum.title !== album.title ||
      JSON.stringify(currentItems) !== JSON.stringify(items)
    )
      return json({ error: "conflict" }, 409);

    return NextResponse.json(
      {
        format: "our-space.media-album-metadata",
        version: 1,
        exportedAt: new Date().toISOString(),
        album: { id: currentAlbum.id, title: currentAlbum.title },
        media: currentItems,
      },
      {
        headers: {
          "Cache-Control": "private, no-store, max-age=0",
          Vary: "Cookie",
          "X-Content-Type-Options": "nosniff",
          "Referrer-Policy": "no-referrer",
          "Cross-Origin-Resource-Policy": "same-origin",
          "Content-Disposition": `attachment; filename="our-space-album-metadata-${albumId}.json"`,
        },
      },
    );
  } catch (error) {
    const reason =
      error instanceof AuthProviderError
        ? error.kind
        : error instanceof DatabaseUnavailableError
          ? error.reason
          : "unavailable";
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
}
