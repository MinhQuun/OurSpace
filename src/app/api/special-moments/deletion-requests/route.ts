import { workspaceRoute } from "@/server/special-moments/workspace-route.server";
export const runtime = "nodejs";
export const { GET, POST } = workspaceRoute("deletion-requests");
