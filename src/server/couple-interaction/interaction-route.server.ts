import { authRuntime } from "@/server/account-platform/auth-runtime.server";
import { coupleInteractionHttpHandler } from "@/server/couple-interaction/couple-interaction-http.server";

export function interactionHandler() {
  const auth = authRuntime();
  return coupleInteractionHttpHandler({
    origin: auth.origin,
    sessions: auth.sessions,
    budgets: auth.pairing,
    service: auth.coupleInteraction,
  });
}
