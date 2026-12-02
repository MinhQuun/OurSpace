import { mediaExportWorkerRuntime } from "../../../../../server/media-export-worker-runtime.server";

export const runtime = "nodejs";
export const POST = (request: Request) => mediaExportWorkerRuntime()(request);
