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
  normalizeCommentBody,
  parseTargetRef,
} from "./sanitize";
import type {
  ActivityFeedPayload,
  BackupSnapshotItem,
  CommentItem,
  ExportJobItem,
  HistoryPayload,
  MentionCandidate,
  PanelPayload,
  ReactionSummary,
  ResolvedNotificationLink,
  SearchCommentsPayload,
  TargetPolicyView,
  TrashCommentItem,
} from "./types";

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

  /**
   * Dispatch pending M09 notifications AFTER the interaction mutation has committed.
   * Failures are intentionally isolated so notification errors NEVER roll back a saved Comment/Reaction (BR-M09-42).
   */
  async dispatchNotificationsQuietly(limit = 20): Promise<void> {
    try {
      await this.db.query(
        "SELECT app_internal.m09_dispatch_notifications($1)",
        [Math.max(1, Math.min(limit, 100))],
      );
    } catch {
      // Decoupled channel: outbox entry remains pending for retry without failing the interaction.
    }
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
    const commentRows = await this.run<{
      page: {
        comments: CommentItem[];
        nextCursor: { createdAt: string; id: string } | null;
      };
    }>(
      "SELECT app_internal.m09_list_comments($1,$2,$3,$4,NULL,NULL,20) AS page",
      [h, target.sourceModule, target.targetType, target.targetId],
    );
    return {
      policy,
      reactions: reactionRows[0]?.summary ?? null,
      comments: commentRows[0]?.page.comments ?? [],
      nextCursor: commentRows[0]?.page.nextCursor ?? null,
    };
  }

  async listComments(session: string, query: URLSearchParams) {
    const target = parseTargetRef(
      query.get("sourceModule"),
      query.get("targetType"),
      query.get("targetId"),
    );
    if (!target) throw new AuthProviderError("invalid_input");
    const cursorAt = query.get("cursorCreatedAt");
    const cursorId = query.get("cursorId");
    if ((cursorAt && !cursorId) || (!cursorAt && cursorId)) {
      throw new AuthProviderError("invalid_input");
    }
    if (cursorId && !isUuid(cursorId)) {
      throw new AuthProviderError("invalid_input");
    }
    if (cursorAt && !Number.isFinite(Date.parse(cursorAt))) {
      throw new AuthProviderError("invalid_input");
    }
    const rawLimit = query.get("limit");
    const limit =
      rawLimit && /^[0-9]+$/.test(rawLimit)
        ? Math.max(1, Math.min(Number(rawLimit), 100))
        : 20;
    const rows = await this.run<{
      page: {
        comments: CommentItem[];
        nextCursor: { createdAt: string; id: string } | null;
      };
    }>(
      "SELECT app_internal.m09_list_comments($1,$2,$3,$4,$5::timestamptz,$6::uuid,$7) AS page",
      [
        sessionDigest(session),
        target.sourceModule,
        target.targetType,
        target.targetId,
        cursorAt || null,
        cursorId || null,
        limit,
      ],
    );
    return rows[0]?.page ?? { comments: [], nextCursor: null };
  }

  async mutateComment(session: string, input: unknown): Promise<CommentItem> {
    const body = asRecord(input);
    if (!isUuid(body.commandId)) throw new AuthProviderError("invalid_input");
    const h = sessionDigest(session);

    const parseMentions = (raw: unknown): string[] => {
      if (raw == null) return [];
      if (!Array.isArray(raw) || raw.length > 5) {
        throw new AuthProviderError("invalid_input");
      }
      for (const item of raw) {
        if (!isUuid(item)) throw new AuthProviderError("invalid_input");
      }
      return raw;
    };

    if (body.action === "create") {
      const target = parseTargetRef(
        body.sourceModule,
        body.targetType,
        body.targetId,
      );
      const text = normalizeCommentBody(body.body);
      if (!target || !text) throw new AuthProviderError("invalid_input");
      const replyTo = body.replyToCommentId ?? null;
      if (replyTo !== null && !isUuid(replyTo)) {
        throw new AuthProviderError("invalid_input");
      }
      const mentions = parseMentions(body.mentionedAccountIds);
      const rows = await this.run<{ comment: CommentItem }>(
        "SELECT app_internal.m09_create_comment($1,$2,$3,$4,$5,$6,$7::uuid,$8::uuid[]) AS comment",
        [
          h,
          body.commandId,
          target.sourceModule,
          target.targetType,
          target.targetId,
          text,
          replyTo,
          mentions,
        ],
      );
      await this.dispatchNotificationsQuietly(20);
      return rows[0].comment;
    }

    if (body.action === "edit") {
      const text = normalizeCommentBody(body.body);
      if (
        !isUuid(body.commentId) ||
        !text ||
        !Number.isSafeInteger(body.expectedVersion) ||
        Number(body.expectedVersion) < 1
      ) {
        throw new AuthProviderError("invalid_input");
      }
      const mentions = parseMentions(body.mentionedAccountIds);
      const rows = await this.run<{ comment: CommentItem }>(
        "SELECT app_internal.m09_edit_comment($1,$2,$3,$4,$5,$6::uuid[]) AS comment",
        [
          h,
          body.commandId,
          body.commentId,
          body.expectedVersion,
          text,
          mentions,
        ],
      );
      await this.dispatchNotificationsQuietly(20);
      return rows[0].comment;
    }

    if (body.action === "delete") {
      if (
        !isUuid(body.commentId) ||
        !Number.isSafeInteger(body.expectedVersion) ||
        Number(body.expectedVersion) < 1
      ) {
        throw new AuthProviderError("invalid_input");
      }
      const rows = await this.run<{ comment: CommentItem }>(
        "SELECT app_internal.m09_delete_comment($1,$2,$3,$4) AS comment",
        [h, body.commandId, body.commentId, body.expectedVersion],
      );
      return rows[0].comment;
    }

    throw new AuthProviderError("invalid_input");
  }

  async mentionCandidates(
    session: string,
    query: URLSearchParams,
  ): Promise<MentionCandidate[]> {
    const target = parseTargetRef(
      query.get("sourceModule"),
      query.get("targetType"),
      query.get("targetId"),
    );
    if (!target) throw new AuthProviderError("invalid_input");
    const rows = await this.run<{ candidates: MentionCandidate[] }>(
      "SELECT app_internal.m09_mention_candidates($1,$2,$3,$4) AS candidates",
      [
        sessionDigest(session),
        target.sourceModule,
        target.targetType,
        target.targetId,
      ],
    );
    return rows[0]?.candidates ?? [];
  }

  async activityFeed(
    session: string,
    query: URLSearchParams,
  ): Promise<ActivityFeedPayload> {
    const mod = query.get("sourceModule");
    if (mod && !/^M0[1-8]$/.test(mod)) {
      throw new AuthProviderError("invalid_input");
    }
    const cursorAt = query.get("cursorOccurredAt");
    const cursorId = query.get("cursorId");
    if ((cursorAt && !cursorId) || (!cursorAt && cursorId)) {
      throw new AuthProviderError("invalid_input");
    }
    if (cursorId && !isUuid(cursorId)) {
      throw new AuthProviderError("invalid_input");
    }
    if (cursorAt && !Number.isFinite(Date.parse(cursorAt))) {
      throw new AuthProviderError("invalid_input");
    }
    const rawLimit = query.get("limit");
    const limit =
      rawLimit && /^[0-9]+$/.test(rawLimit)
        ? Math.max(1, Math.min(Number(rawLimit), 50))
        : 20;
    const rows = await this.run<{ feed: ActivityFeedPayload }>(
      "SELECT app_internal.m09_activity_feed($1,$2::timestamptz,$3::uuid,$4,$5) AS feed",
      [
        sessionDigest(session),
        cursorAt || null,
        cursorId || null,
        limit,
        mod || null,
      ],
    );
    return rows[0]?.feed ?? { items: [], nextCursor: null };
  }

  async searchComments(
    session: string,
    query: URLSearchParams,
  ): Promise<SearchCommentsPayload> {
    const q = query.get("q") ?? "";
    if (q.length > 200) throw new AuthProviderError("invalid_input");
    const mod = query.get("sourceModule");
    if (mod && !/^M0[1-8]$/.test(mod)) {
      throw new AuthProviderError("invalid_input");
    }
    const authorId = query.get("authorId");
    if (authorId && !isUuid(authorId)) {
      throw new AuthProviderError("invalid_input");
    }
    const dateFrom = query.get("dateFrom");
    const dateTo = query.get("dateTo");
    const isoDate = /^\d{4}-\d{2}-\d{2}$/;
    if ((dateFrom && !isoDate.test(dateFrom)) || (dateTo && !isoDate.test(dateTo))) {
      throw new AuthProviderError("invalid_input");
    }
    const cursorAt = query.get("cursorCreatedAt");
    const cursorId = query.get("cursorId");
    if ((cursorAt && !cursorId) || (!cursorAt && cursorId)) {
      throw new AuthProviderError("invalid_input");
    }
    if (cursorId && !isUuid(cursorId)) {
      throw new AuthProviderError("invalid_input");
    }
    if (cursorAt && !Number.isFinite(Date.parse(cursorAt))) {
      throw new AuthProviderError("invalid_input");
    }
    const rawLimit = query.get("limit");
    const limit =
      rawLimit && /^[0-9]+$/.test(rawLimit)
        ? Math.max(1, Math.min(Number(rawLimit), 50))
        : 20;
    const rows = await this.run<{ result: SearchCommentsPayload }>(
      "SELECT app_internal.m09_search_comments($1,$2,$3,$4::uuid,$5::date,$6::date,$7::timestamptz,$8::uuid,$9) AS result",
      [
        sessionDigest(session),
        q,
        mod || null,
        authorId || null,
        dateFrom || null,
        dateTo || null,
        cursorAt || null,
        cursorId || null,
        limit,
      ],
    );
    return (
      rows[0]?.result ?? { items: [], total: 0, facets: {}, nextCursor: null }
    );
  }

  async resolveNotificationLink(
    session: string,
    notificationId: string,
  ): Promise<ResolvedNotificationLink> {
    if (!isUuid(notificationId)) return { available: false };
    const rows = await this.run<{ link: ResolvedNotificationLink }>(
      "SELECT app_internal.m09_resolve_notification_link($1,$2::uuid) AS link",
      [sessionDigest(session), notificationId],
    );
    return rows[0]?.link ?? { available: false };
  }

  async readHistory(
    session: string,
    query: URLSearchParams,
  ): Promise<HistoryPayload> {
    const mod = query.get("sourceModule");
    const targetType = query.get("targetType");
    const targetId = query.get("targetId");
    const commentId = query.get("commentId");
    if (mod && !/^M0[1-8]$/.test(mod)) {
      throw new AuthProviderError("invalid_input");
    }
    if (targetId && !isUuid(targetId)) {
      throw new AuthProviderError("invalid_input");
    }
    if (commentId && !isUuid(commentId)) {
      throw new AuthProviderError("invalid_input");
    }
    const rows = await this.run<{ history: HistoryPayload }>(
      "SELECT app_internal.m09_read_history($1,$2,$3,$4::uuid,$5::uuid) AS history",
      [
        sessionDigest(session),
        mod || null,
        targetType || null,
        targetId || null,
        commentId || null,
      ],
    );
    return rows[0]?.history ?? { events: [], revisions: [] };
  }

  async listTrash(session: string): Promise<{ items: TrashCommentItem[] }> {
    const rows = await this.run<{ trash: { items: TrashCommentItem[] } }>(
      "SELECT app_internal.m09_list_trash($1) AS trash",
      [sessionDigest(session)],
    );
    return rows[0]?.trash ?? { items: [] };
  }

  async restoreTrash(session: string, input: unknown): Promise<{ commentId: string }> {
    const body = asRecord(input);
    if (!isUuid(body.commandId) || !isUuid(body.trashId)) {
      throw new AuthProviderError("invalid_input");
    }
    const rows = await this.run<{ id: string }>(
      "SELECT app_internal.m09_restore_comment($1,$2,$3) AS id",
      [sessionDigest(session), body.commandId, body.trashId],
    );
    return { commentId: rows[0].id };
  }

  async listExports(session: string): Promise<ExportJobItem[]> {
    const rows = await this.run<{ jobs: ExportJobItem[] }>(
      "SELECT app_internal.m09_list_exports($1) AS jobs",
      [sessionDigest(session)],
    );
    return rows[0]?.jobs ?? [];
  }

  async createExport(session: string, input: unknown) {
    const body = asRecord(input);
    if (!isUuid(body.commandId)) throw new AuthProviderError("invalid_input");
    const rows = await this.run<{ job: Record<string, unknown> }>(
      "SELECT app_internal.m09_create_export($1,$2) AS job",
      [sessionDigest(session), body.commandId],
    );
    return rows[0].job;
  }

  async readExport(session: string, jobId: string) {
    if (!isUuid(jobId)) throw new AuthProviderError("invalid_input");
    const rows = await this.run<{ payload: Record<string, unknown> }>(
      "SELECT app_internal.m09_read_export($1,$2::uuid) AS payload",
      [sessionDigest(session), jobId],
    );
    return rows[0].payload;
  }

  async listBackups(session: string): Promise<BackupSnapshotItem[]> {
    const rows = await this.run<{ snapshots: BackupSnapshotItem[] }>(
      "SELECT app_internal.m09_list_backups($1) AS snapshots",
      [sessionDigest(session)],
    );
    return rows[0]?.snapshots ?? [];
  }

  async createBackup(session: string, input: unknown) {
    const body = asRecord(input);
    if (!isUuid(body.commandId)) throw new AuthProviderError("invalid_input");
    const rows = await this.run<{ snapshot: Record<string, unknown> }>(
      "SELECT app_internal.m09_backup_create($1,$2) AS snapshot",
      [sessionDigest(session), body.commandId],
    );
    return rows[0].snapshot;
  }

  async restoreBackup(session: string, input: unknown) {
    const body = asRecord(input);
    if (!isUuid(body.commandId) || !isUuid(body.snapshotId)) {
      throw new AuthProviderError("invalid_input");
    }
    const rows = await this.run<{ restored: Record<string, unknown> }>(
      "SELECT app_internal.m09_restore_backup($1,$2,$3) AS restored",
      [sessionDigest(session), body.commandId, body.snapshotId],
    );
    return rows[0].restored;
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
    await this.dispatchNotificationsQuietly(20);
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
