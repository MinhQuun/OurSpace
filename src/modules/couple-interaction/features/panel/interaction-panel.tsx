"use client";

import { useCallback, useEffect, useState } from "react";
import type {
  CommentItem,
  InteractionMode,
  InteractionSourceModule,
  ReactionSummary,
  ReactionTypeId,
  TargetPolicyView,
} from "../../types";
import CommentComposer from "./comment-composer";
import CommentThread from "./comment-thread";
import InteractionPermissions from "./interaction-permissions";
import styles from "./interaction-panel.module.css";
import ReactionPicker from "./reaction-picker";

export default function InteractionPanel({
  sourceModule,
  targetType,
  targetId,
  defaultExpanded = false,
  disclaimer,
}: {
  sourceModule: InteractionSourceModule;
  targetType: string;
  targetId: string;
  defaultExpanded?: boolean;
  disclaimer?: string;
}) {
  const [expanded, setExpanded] = useState(defaultExpanded);
  const [loading, setLoading] = useState(false);
  const [loadingMore, setLoadingMore] = useState(false);
  const [error, setError] = useState("");
  const [policy, setPolicy] = useState<TargetPolicyView | null>(null);
  const [reactions, setReactions] = useState<ReactionSummary | null>(null);
  const [comments, setComments] = useState<CommentItem[]>([]);
  const [nextCursor, setNextCursor] = useState<{
    createdAt: string;
    id: string;
  } | null>(null);

  const clearInaccessible = useCallback(() => {
    setPolicy({ allowedView: false });
    setReactions(null);
    setComments([]);
    setNextCursor(null);
  }, []);

  const clearAccountDrafts = useCallback(() => {
    if (typeof window === "undefined") return;
    try {
      for (let i = window.sessionStorage.length - 1; i >= 0; i--) {
        const key = window.sessionStorage.key(i);
        if (key && key.startsWith("m09_draft:")) {
          window.sessionStorage.removeItem(key);
        }
      }
    } catch {
      // ignore storage errors
    }
  }, []);

  const loadPanel = useCallback(async () => {
    setLoading(true);
    setError("");
    try {
      const qs = new URLSearchParams({
        sourceModule,
        targetType,
        targetId,
      });
      const response = await fetch(
        `/api/couple-interaction/panel?${qs.toString()}`,
        { cache: "no-store" },
      );
      if (response.status === 401 || response.status === 403) {
        if (response.status === 401) clearAccountDrafts();
        clearInaccessible();
        return;
      }
      if (!response.ok) {
        setError("Không thể tải tương tác. Vui lòng thử lại.");
        return;
      }
      const data = await response.json();
      if (!data.policy?.allowedView) {
        clearInaccessible();
        return;
      }
      setPolicy(data.policy);
      setReactions(data.reactions ?? null);
      setComments(Array.isArray(data.comments) ? data.comments : []);
      setNextCursor(data.nextCursor ?? null);
    } catch {
      setError("Không thể kết nối. Vui lòng thử lại.");
    } finally {
      setLoading(false);
    }
  }, [sourceModule, targetType, targetId, clearInaccessible, clearAccountDrafts]);

  useEffect(() => {
    if (!expanded) return;
    let active = true;
    const qs = new URLSearchParams({ sourceModule, targetType, targetId });
    fetch(`/api/couple-interaction/panel?${qs.toString()}`, {
      cache: "no-store",
    })
      .then(async (response) => {
        if (!active) return;
        if (response.status === 401 || response.status === 403) {
          if (response.status === 401) clearAccountDrafts();
          clearInaccessible();
          return;
        }
        if (!response.ok) {
          setError("Không thể tải tương tác. Vui lòng thử lại.");
          return;
        }
        const data = await response.json();
        if (!active) return;
        if (!data.policy?.allowedView) {
          clearInaccessible();
          return;
        }
        setError("");
        setPolicy(data.policy);
        setReactions(data.reactions ?? null);
        setComments(Array.isArray(data.comments) ? data.comments : []);
        setNextCursor(data.nextCursor ?? null);
      })
      .catch(() => {
        if (active) setError("Không thể kết nối. Vui lòng thử lại.");
      })
      .finally(() => {
        if (active) setLoading(false);
      });
    return () => {
      active = false;
    };
  }, [expanded, sourceModule, targetType, targetId, clearInaccessible, clearAccountDrafts]);

  async function handleReaction(reactionType: ReactionTypeId) {
    setError("");
    const prev = reactions;
    try {
      const response = await fetch("/api/couple-interaction/reactions", {
        method: "POST",
        headers: {
          "Content-Type": "application/json",
          Origin: window.location.origin,
        },
        body: JSON.stringify({
          commandId: crypto.randomUUID(),
          sourceModule,
          targetType,
          targetId,
          reactionType,
        }),
      });
      if (response.status === 403 || response.status === 401) {
        if (response.status === 401) clearAccountDrafts();
        clearInaccessible();
        return;
      }
      if (!response.ok) {
        setReactions(prev);
        setError("Không thể lưu cảm xúc. Đã hoàn tác trạng thái hiển thị.");
        return;
      }
      const data = await response.json();
      setReactions(data.reactions);
    } catch {
      setReactions(prev);
      setError("Lỗi mạng khi thả cảm xúc. Vui lòng thử lại.");
    }
  }

  async function mutateComment(
    payload: Record<string, unknown>,
  ): Promise<"ok" | "conflict" | "denied" | "network"> {
    try {
      const response = await fetch("/api/couple-interaction/comments", {
        method: "POST",
        headers: {
          "Content-Type": "application/json",
          Origin: window.location.origin,
        },
        body: JSON.stringify(payload),
      });
      if (response.status === 401 || response.status === 403) {
        clearInaccessible();
        return "denied";
      }
      if (response.status === 409) {
        await loadPanel();
        return "conflict";
      }
      if (!response.ok) {
        return "network";
      }
      await loadPanel();
      return "ok";
    } catch {
      return "network";
    }
  }

  async function handleLoadMore() {
    if (!nextCursor || loadingMore) return;
    setLoadingMore(true);
    try {
      const qs = new URLSearchParams({
        sourceModule,
        targetType,
        targetId,
        cursorCreatedAt: nextCursor.createdAt,
        cursorId: nextCursor.id,
        limit: "20",
      });
      const response = await fetch(
        `/api/couple-interaction/comments?${qs.toString()}`,
        { cache: "no-store" },
      );
      if (response.status === 401 || response.status === 403) {
        if (response.status === 401) clearAccountDrafts();
        clearInaccessible();
        return;
      }
      if (!response.ok) {
        setError("Không thể tải thêm bình luận.");
        return;
      }
      const data = await response.json();
      const extra: CommentItem[] = Array.isArray(data.comments)
        ? data.comments
        : [];
      setComments((prev) => {
        const seen = new Set(prev.map((item) => item.id));
        return [...prev, ...extra.filter((item) => !seen.has(item.id))];
      });
      setNextCursor(data.nextCursor ?? null);
    } finally {
      setLoadingMore(false);
    }
  }

  async function handleSaveMode(mode: InteractionMode) {
    if (!policy) return;
    setError("");
    try {
      const response = await fetch("/api/couple-interaction/settings", {
        method: "POST",
        headers: {
          "Content-Type": "application/json",
          Origin: window.location.origin,
        },
        body: JSON.stringify({
          action: "mode",
          commandId: crypto.randomUUID(),
          sourceModule,
          targetType,
          targetId,
          mode,
          expectedVersion: policy.modeVersion ?? 0,
        }),
      });
      if (response.status === 403 || response.status === 401) {
        if (response.status === 401) clearAccountDrafts();
        clearInaccessible();
        return;
      }
      if (!response.ok) {
        setError("Không thể cập nhật chế độ tương tác.");
        await loadPanel();
        return;
      }
      const data = await response.json();
      setPolicy(data.policy);
    } catch {
      setError("Lỗi mạng khi cập nhật chế độ.");
    }
  }

  async function handleSaveCapability(payload: {
    granteeId: string;
    canReact: boolean;
    canComment: boolean;
    expectedVersion: number;
  }) {
    setError("");
    try {
      const response = await fetch("/api/couple-interaction/settings", {
        method: "POST",
        headers: {
          "Content-Type": "application/json",
          Origin: window.location.origin,
        },
        body: JSON.stringify({
          action: "capability",
          commandId: crypto.randomUUID(),
          sourceModule,
          targetType,
          targetId,
          ...payload,
        }),
      });
      if (response.status === 403 || response.status === 401) {
        if (response.status === 401) clearAccountDrafts();
        clearInaccessible();
        return;
      }
      if (!response.ok) {
        setError("Không thể cập nhật quyền tương tác.");
        await loadPanel();
        return;
      }
      const data = await response.json();
      setPolicy(data.policy);
    } catch {
      setError("Lỗi mạng khi cập nhật quyền.");
    }
  }

  return (
    <section
      className={styles.panel}
      aria-label="Tương tác và bình luận"
      data-m09-target={`${sourceModule}:${targetType}:${targetId}`}
    >
      <button
        type="button"
        className={styles.toggle}
        aria-expanded={expanded}
        data-testid="m09-panel-toggle"
        onClick={() => setExpanded((prev) => !prev)}
      >
        <span>Tương tác &amp; bình luận</span>
        <span aria-hidden="true">{expanded ? "▲" : "▼"}</span>
      </button>

      {expanded && (
        <div className={styles.body}>
          {disclaimer && (
            <p className={styles.disclaimer} role="note">
              {disclaimer}
            </p>
          )}
          {loading && (
            <p className={styles.status} role="status">
              Đang tải tương tác…
            </p>
          )}
          {error && (
            <div className={styles.error} role="alert">
              <p style={{ margin: 0 }}>{error}</p>
              <button
                type="button"
                className={styles.button}
                style={{ marginTop: "0.4rem" }}
                onClick={() => void loadPanel()}
              >
                Thử lại
              </button>
            </div>
          )}
          {!loading && policy && !policy.allowedView && (
            <p className={styles.status} role="status">
              Nội dung không khả dụng hoặc bạn không có quyền truy cập.
            </p>
          )}
          {!loading && policy && policy.allowedView && (
            <>
              <ReactionPicker
                canReact={Boolean(policy.canReact)}
                reactions={reactions}
                onSelect={handleReaction}
              />
              <InteractionPermissions
                policy={policy}
                onSaveMode={handleSaveMode}
                onSaveCapability={handleSaveCapability}
              />
              {policy.canComment ? (
                <CommentComposer
                  viewerAccountId={policy.viewerAccountId}
                  sourceModule={sourceModule}
                  targetType={targetType}
                  targetId={targetId}
                  onSubmit={({ body, mentionedAccountIds, commandId }) =>
                    mutateComment({
                      action: "create",
                      commandId,
                      sourceModule,
                      targetType,
                      targetId,
                      body,
                      mentionedAccountIds,
                    })
                  }
                />
              ) : (
                <p className={styles.status} role="status">
                  {policy.mode === "read_only"
                    ? "Chế độ chỉ đọc — không thể gửi bình luận mới."
                    : policy.mode === "reactions_only"
                      ? "Chỉ cho phép thả cảm xúc trên mục này."
                      : "Bạn không có quyền bình luận trên mục này."}
                </p>
              )}
              <CommentThread
                viewerAccountId={policy.viewerAccountId}
                sourceModule={sourceModule}
                targetType={targetType}
                targetId={targetId}
                comments={comments}
                canComment={Boolean(policy.canComment)}
                hasMore={Boolean(nextCursor)}
                loadingMore={loadingMore}
                onLoadMore={handleLoadMore}
                onReply={({
                  replyToCommentId,
                  body,
                  mentionedAccountIds,
                  commandId,
                }) =>
                  mutateComment({
                    action: "create",
                    commandId,
                    sourceModule,
                    targetType,
                    targetId,
                    replyToCommentId,
                    body,
                    mentionedAccountIds,
                  })
                }
                onEdit={({
                  commentId,
                  expectedVersion,
                  body,
                  mentionedAccountIds,
                  commandId,
                }) =>
                  mutateComment({
                    action: "edit",
                    commandId,
                    commentId,
                    expectedVersion,
                    body,
                    mentionedAccountIds,
                  })
                }
                onDelete={async ({ commentId, expectedVersion, commandId }) => {
                  const outcome = await mutateComment({
                    action: "delete",
                    commandId,
                    commentId,
                    expectedVersion,
                  });
                  if (outcome === "conflict") {
                    setError("Bình luận đã thay đổi ở phiên khác. Vui lòng tải lại.");
                  } else if (outcome === "network") {
                    setError("Không thể xóa bình luận do lỗi mạng. Vui lòng thử lại.");
                  }
                }}
              />
            </>
          )}
        </div>
      )}
    </section>
  );
}
