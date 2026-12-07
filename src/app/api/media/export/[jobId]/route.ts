import { mediaExportArtifactRuntime } from "@/server/media-library/exports/media-export-artifact-runtime.server";

export const runtime = "nodejs";
export async function GET(
  request: Request,
  context: { params: Promise<{ jobId: string }> },
) {
  const { jobId } = await context.params;
  return mediaExportArtifactRuntime()(request, jobId);
}
