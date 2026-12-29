import "server-only";
import { createHash } from "node:crypto";
import { AuthProviderError } from "@/modules/account-platform/auth/provider.server";
import {
  DatabaseUnavailableError,
  type createDatabase,
} from "@/server/shared/database.server";
import {
  isInteractionMode,
  isReactionType,
  isUuid,
  parseTargetRef,
} from "./sanitize";
import type { PanelPayload, ReactionSummary, TargetPolicyView } from "./types";

function sessionDigest(session: string) {
  if (
    !/^[A-Za-z0-9_-]{43}$/.test(session) ||
    Buffer.from(session, "base64url").toString("base64url") !== session
  ) {
    throw new AuthProviderError("denied");
  }
  return createHash("sha256").update(session).digest("hex");
}

function mapError(error: unknown): never {
  if (error instanceof AuthProviderError) throw error;
  if (error instanceof DatabaseUnavailableError) {
    throw new AuthProviderError(error.reason);
  }
  const code = (error as { code?: string } | null)?.code;
  if (code === "22023") throw new AuthProviderError("invalid_input");
  if (code === "42501") throw new AuthProviderError("denied");
  if (code === "23505" || code === "40001") {
    throw new AuthProviderError("conflict");
  }
  throw error;
}

function asRecord(value: unknown): Record<string, unknown> {
  if (!value || typeof value !== "object" || Array.isArray(value)) {
    throw new AuthProviderError("invalid_input");
  }
  return value as Record<string, unknown>;
}

export class CoupleInteractionService {
  constructor(protected readonly db: ReturnType<typeof createDatabase>) {}

  protected async run<T extends Record<string, unknown>>(
    statement: string,
    params: unknown[],
  ): Promise<T[]> {
    try {
      return (await this.db.query<T>(statement, params)).rows;
    } catch (error) {
      mapError(error);
    }
  }

  protected digest(session: string): string {
    return sessionDigest(session);
  }

  async readPolicy(
    session: string,
    query: URLSearchParams,
  ): Promise<TargetPolicyView> {
    const target = parseTargetRef(
      query.get("sourceModule"),
      query.get("targetType"),
      query.get("targetId"),
    );
    if (!target) throw new AuthProviderError("invalid_input");
    const rows = await this.run<{ policy: TargetPolicyView }>(
      "SELECT app_internal.m09_read_target_policy($1,$2,$3,$4) AS policy",
      [sessionDigest(session), target.sourceModule, target.targetType, target.targetId],
    );
    return rows[0]?.policy ?? { allowedView: false };
  }

  async readPanel(
    session: string,
    query: URLSearchParams,
  ): Promise<PanelPayload> {
    const target = parseTargetRef(
      query.get("sourceModule"),
      query.get("targetType"),
      query.get("targetId"),
    );
    if (!target) throw new AuthProviderError("invalid_input");
    const h = sessionDigest(session);
    const policyRows = await this.run<{ policy: TargetPolicyView }>(
      "SELECT app_internal.m09_read_target_policy($1,$2,$3,$4) AS policy",
      [h, target.sourceModule, target.targetType, target.targetId],
    );
    const policy = policyRows[0]?.policy ?? { allowedView: false };
    if (!policy.allowedView) {
      return { policy: { allowedView: false }, reactions: null };
    }
    const reactionRows = await this.run<{ summary: ReactionSummary }>(
      "SELECT app_internal.m09_list_reactions($1,$2,$3,$4) AS summary",
      [h, target.sourceModule, target.targetType, target.targetId],
    );
    return {
      policy,
      reactions: reactionRows[0]?.summary ?? null,
    };
  }

  async setReaction(session: string, input: unknown): Promise<ReactionSummary> {
    const body = asRecord(input);
    const target = parseTargetRef(
      body.sourceModule,
      body.targetType,
      body.targetId,
    );
    if (!target || !isUuid(body.commandId)) {
      throw new AuthProviderError("invalid_input");
    }
    const rawType = body.reactionType ?? null;
    if (rawType !== null && !isReactionType(rawType)) {
      throw new AuthProviderError("invalid_input");
    }
    const rows = await this.run<{ summary: ReactionSummary }>(
      "SELECT app_internal.m09_set_reaction($1,$2,$3,$4,$5,$6) AS summary",
      [
        sessionDigest(session),
        body.commandId,
        target.sourceModule,
        target.targetType,
        target.targetId,
        rawType,
      ],
    );
    return rows[0].summary;
  }

  async updateSettings(
    session: string,
    input: unknown,
  ): Promise<TargetPolicyView> {
    const body = asRecord(input);
    const target = parseTargetRef(
      body.sourceModule,
      body.targetType,
      body.targetId,
    );
    if (!target || !isUuid(body.commandId)) {
      throw new AuthProviderError("invalid_input");
    }
    const h = sessionDigest(session);
    if (body.action === "mode") {
      if (
        !isInteractionMode(body.mode) ||
        !Number.isSafeInteger(body.expectedVersion) ||
        Number(body.expectedVersion) < 0
      ) {
        throw new AuthProviderError("invalid_input");
      }
      const rows = await this.run<{ policy: TargetPolicyView }>(
        "SELECT app_internal.m09_set_target_mode($1,$2,$3,$4,$5,$6,$7) AS policy",
        [
          h,
          body.commandId,
          target.sourceModule,
          target.targetType,
          target.targetId,
          body.mode,
          body.expectedVersion,
        ],
      );
      return rows[0].policy;
    }
    if (body.action === "capability") {
      if (
        !isUuid(body.granteeId) ||
        typeof body.canReact !== "boolean" ||
        typeof body.canComment !== "boolean" ||
        !Number.isSafeInteger(body.expectedVersion) ||
        Number(body.expectedVersion) < 0
      ) {
        throw new AuthProviderError("invalid_input");
      }
      const rows = await this.run<{ policy: TargetPolicyView }>(
        "SELECT app_internal.m09_set_source_capability($1,$2,$3,$4,$5,$6,$7,$8,$9) AS policy",
        [
          h,
          body.commandId,
          target.sourceModule,
          target.targetType,
          target.targetId,
          body.granteeId,
          body.canReact,
          body.canComment,
          body.expectedVersion,
        ],
      );
      return rows[0].policy;
    }
    throw new AuthProviderError("invalid_input");
  }
}
