import "server-only";
import { createHash, createHmac } from "node:crypto";
import type { createDatabase } from "@/server/shared/database.server";
import { AuthProviderError } from "./provider.server";

type Database = ReturnType<typeof createDatabase>;

export type AuthRateLimitAction =
  | "login_fail"
  | "signup"
  | "password_recovery"
  | "password_prepare"
  | "password_complete"
  | "mfa_fail"
  | "mfa_reauth"
  | "mfa_resume_removal"
  | "auth_ip"
  | "security_activity_list";

export type SecurityEventType =
  | "login_succeeded"
  | "login_failed"
  | "login_rate_limited"
  | "logout"
  | "session_revoked"
  | "other_sessions_revoked"
  | "password_recovery_requested"
  | "password_changed"
  | "mfa_setup_started"
  | "mfa_verified"
  | "mfa_failed"
  | "mfa_recovery_issued"
  | "mfa_recovery_replaced"
  | "mfa_enabled"
  | "mfa_cancelled"
  | "mfa_removal_started"
  | "mfa_removed"
  | "mfa_rate_limited";

export type SecurityEventOutcome = "allowed" | "denied" | "rate_limited";

export type SecurityActivityItem = {
  id: string;
  source: "security" | "audit";
  event_type: string;
  outcome: SecurityEventOutcome;
  summary: string;
  created_at: Date;
};

function rateLimitKey() {
  const configured =
    process.env.AUTH_RATE_LIMIT_KEY ?? process.env.RECOVERY_COOKIE_KEY;
  if (configured && configured.length >= 16) {
    return createHash("sha256").update(`rl:${configured}`, "utf8").digest();
  }
  if (process.env.NODE_ENV === "production" && !process.env.APP_ORIGIN?.startsWith("http://127.0.0.1")) {
    throw new AuthProviderError("unavailable");
  }
  return createHash("sha256")
    .update(`rl:${process.env.DATABASE_URL ?? "ourspace-local"}`, "utf8")
    .digest();
}

function subjectDigest(action: AuthRateLimitAction, value: string) {
  return createHmac("sha256", rateLimitKey())
    .update(`${action}:${value.trim().toLowerCase()}`, "utf8")
    .digest("hex");
}

function tokenDigest(token: string) {
  if (!/^[A-Za-z0-9_-]{43}$/.test(token)) throw new AuthProviderError("denied");
  return createHash("sha256").update(token).digest("hex");
}

/** Handles hashed-subject auth rate limiting and redacted own-account ST-24 activity. */
export class SecurityActivityService {
  constructor(private readonly db: Database) {}

  async checkRateLimit(action: AuthRateLimitAction, subjectKey: string) {
    const result = await this.db.query<{
      allowed: boolean;
      retry_after: number;
    }>("SELECT * FROM app_internal.check_auth_rate_limit($1,$2)", [
      action,
      subjectDigest(action, subjectKey),
    ]);
    return result.rows[0] ?? { allowed: true, retry_after: 0 };
  }

  async consumeRateLimit(action: AuthRateLimitAction, subjectKey: string) {
    const result = await this.db.query<{
      allowed: boolean;
      retry_after: number;
      just_blocked: boolean;
    }>("SELECT * FROM app_internal.consume_auth_rate_limit($1,$2)", [
      action,
      subjectDigest(action, subjectKey),
    ]);
    return (
      result.rows[0] ?? { allowed: true, retry_after: 0, just_blocked: false }
    );
  }

  async resetRateLimit(action: AuthRateLimitAction, subjectKey: string) {
    await this.db.query("SELECT app_internal.reset_auth_rate_limit($1,$2)", [
      action,
      subjectDigest(action, subjectKey),
    ]);
  }

  async record(
    sessionToken: string,
    eventType: SecurityEventType,
    outcome: SecurityEventOutcome = "allowed",
  ) {
    await this.db.query(
      "SELECT app_internal.record_my_security_event($1,$2,$3)",
      [tokenDigest(sessionToken), eventType, outcome],
    );
  }

  async list(sessionToken: string, limit = 50): Promise<SecurityActivityItem[]> {
    const safeLimit = Number.isSafeInteger(limit)
      ? Math.min(Math.max(limit, 1), 100)
      : 50;
    return (
      await this.db.query<SecurityActivityItem>(
        "SELECT * FROM app_internal.list_my_security_activity($1,$2)",
        [tokenDigest(sessionToken), safeLimit],
      )
    ).rows;
  }
}
