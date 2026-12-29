import type { NextRequest } from "next/server";
import { interactionHandler } from "@/server/couple-interaction/interaction-route.server";

export const GET = (request: NextRequest) =>
  interactionHandler().COMMENTS_GET(request);
export const POST = (request: NextRequest) =>
  interactionHandler().COMMENTS_POST(request);
