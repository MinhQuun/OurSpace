import type { NextRequest } from "next/server";
import { interactionHandler } from "@/server/couple-interaction/interaction-route.server";

export const GET = (request: NextRequest) =>
  interactionHandler().MENTIONS_GET(request);
