import type { NextRequest } from "next/server";
import { interactionHandler } from "@/server/couple-interaction/interaction-route.server";

export const GET = (request: NextRequest) =>
  interactionHandler().TRASH_GET(request);
export const POST = (request: NextRequest) =>
  interactionHandler().TRASH_POST(request);
