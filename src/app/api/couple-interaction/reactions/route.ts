import type { NextRequest } from "next/server";
import { interactionHandler } from "@/server/couple-interaction/interaction-route.server";

export const POST = (request: NextRequest) =>
  interactionHandler().REACTIONS_POST(request);
