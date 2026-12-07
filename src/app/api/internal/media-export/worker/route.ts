import { mediaExportWorkerRuntime } from "@/server/media-library/exports/media-export-worker-runtime.server";

export const runtime = "nodejs";
export async function POST(request: Request) {
  try {
    return await mediaExportWorkerRuntime()(request);
  } catch (error) {
    console.error(
      "Media export worker runtime unavailable",
      error instanceof Error ? error.name : "UnknownError",
    );
    return Response.json(
      { error: "unavailable" },
      {
        status: 503,
        headers: {
          "Cache-Control": "no-store",
          "X-Content-Type-Options": "nosniff",
          "Retry-After": "5",
        },
      },
    );
  }
}
