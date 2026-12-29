"use client";

import { useState } from "react";
import { tokenizeSafeText } from "../../sanitize";
import type { CommentItem, InteractionSourceModule } from "../../types";
import CommentComposer from "./comment-composer";
import styles from "./interaction-panel.module.css";

function SafeBody({ text }: { text: string }) {
  const segments = tokenizeSafeText(text);
  return (
    <p className={styles.commentBody}>
      {segments.map((seg, idx) =>
        seg.kind === "link" ? (
          <a
            key={idx}
            href={seg.href}
            className={styles.link}
            target="_blank"
            rel="noopener noreferrer nofollow"
          >
            {seg.value}
          </a>
        ) : (
          <span key={idx}>{seg.value}</span>
        ),
      )}
    </p>
  );
}

export default function CommentThread({
  viewerAccountId,
  sourceModule,
  targetType,
  targetId,
  comments,
  canComment,
  hasMore,
  loadingMore,
  onLoadMore,
  onReply,
  onEdit,
  onDelete,
}: {
  viewerAccountId?: string;
  sourceModule: InteractionSourceModule;
  targetType: string;
  targetId: string;
  comments: CommentItem[];
  canComment: boolean;
  hasMore: boolean;
  loadingMore: boolean;
  onLoadMore: () => Promise<void>;
  onReply: (payload: {
    replyToCommentId: string;
    body: string;
    mentionedAccountIds: string[];
    commandId: string;
  }) => Promise<"ok" | "conflict" | "denied" | "network">;
  onEdit: (payload: {
    commentId: string;
    expectedVersion: number;
    body: string;
    mentionedAccountIds: string[];
    commandId: string;
  }) => Promise<"ok" | "conflict" | "denied" | "network">;
  onDelete: (payload: {
    commentId: string;
    expectedVersion: number;
    commandId: string;
  }) => Promise<void>;
}) {
  const [replyTarget, setReplyTarget] = useState<CommentItem | null>(null);
  const [editing, setEditing] = useState<CommentItem | null>(null);
  const [confirmDelete, setConfirmDelete] = useState<string | null>(null);
  const [copiedId, setCopiedId] = useState<string | null>(null);

  function copyLink(commentId: string) {
    if (typeof window === "undefined") return;
    const url = `${window.location.origin}/interactions?sourceModule=${sourceModule}&targetType=${targetType}&targetId=${targetId}&commentId=${commentId}`;
    if (navigator.clipboard?.writeText) {
      void navigator.clipboard.writeText(url).then(() => {
        setCopiedId(commentId);
        window.setTimeout(() => setCopiedId(null), 2000);
      });
    }
  }

  function renderItem(item: CommentItem, isReply: boolean) {
    const isEditing = editing?.id === item.id;
    return (
      <div className={styles.commentCard} data-comment-id={item.id}>
        <div className={styles.commentMeta}>
          <strong>{item.authorLabel}</strong>
          {isReply && item.replyToAuthorLabel && (
            <span>↳ Trả lời {item.replyToAuthorLabel}</span>
          )}
          <time dateTime={item.createdAt}>
            {new Date(item.createdAt).toLocaleString("vi-VN")}
          </time>
          {item.isEdited && !item.isTombstone && <span>• Đã chỉnh sửa</span>}
        </div>
        {item.isTombstone ? (
          <p className={styles.tombstone}>
            {item.tombstoneLabel ?? "Bình luận đã được xóa"}
          </p>
        ) : isEditing ? (
          <CommentComposer
            sourceModule={sourceModule}
            targetType={targetType}
            targetId={targetId}
            initialBody={item.body ?? ""}
            submitLabel="Lưu chỉnh sửa"
            onSubmit={async ({ body, mentionedAccountIds, commandId }) => {
              const res = await onEdit({
                commentId: item.id,
                expectedVersion: item.version,
                body,
                mentionedAccountIds,
                commandId,
              });
              if (res === "ok") setEditing(null);
              return res;
            }}
            onCancel={() => setEditing(null)}
          />
        ) : (
          <SafeBody text={item.body ?? ""} />
        )}
        <div className={styles.actionsRow}>
          {canComment && item.state !== "purged" && (
            <button
              type="button"
              className={styles.button}
              onClick={() => {
                setEditing(null);
                setReplyTarget(item);
              }}
            >
              Trả lời
            </button>
          )}
          {item.isSelf && !item.isTombstone && canComment && (
            <>
              <button
                type="button"
                className={styles.button}
                onClick={() => {
                  setReplyTarget(null);
                  setEditing(item);
                }}
              >
                Sửa
              </button>
              {confirmDelete === item.id ? (
                <>
                  <button
                    type="button"
                    className={`${styles.button} ${styles.buttonPrimary}`}
                    onClick={() => {
                      setConfirmDelete(null);
                      void onDelete({
                        commentId: item.id,
                        expectedVersion: item.version,
                        commandId: crypto.randomUUID(),
                      });
                    }}
                  >
                    Xác nhận xóa
                  </button>
                  <button
                    type="button"
                    className={styles.button}
                    onClick={() => setConfirmDelete(null)}
                  >
                    Hủy
                  </button>
                </>
              ) : (
                <button
                  type="button"
                  className={styles.button}
                  onClick={() => setConfirmDelete(item.id)}
                >
                  Xóa
                </button>
              )}
            </>
          )}
          {!item.isTombstone && (
            <button
              type="button"
              className={styles.button}
              onClick={() => copyLink(item.id)}
            >
              {copiedId === item.id ? "Đã sao chép" : "Sao chép liên kết"}
            </button>
          )}
        </div>
      </div>
    );
  }

  if (comments.length === 0) {
    return (
      <p className={styles.status} role="status">
        Chưa có bình luận nào.
      </p>
    );
  }

  return (
    <div>
      <ul className={styles.threadList}>
        {comments.map((root) => (
          <li key={root.id}>
            {renderItem(root, false)}
            {root.replies && root.replies.length > 0 && (
              <ul className={styles.replyList}>
                {root.replies.map((reply) => (
                  <li key={reply.id}>{renderItem(reply, true)}</li>
                ))}
              </ul>
            )}
            {replyTarget &&
              (replyTarget.id === root.id ||
                replyTarget.rootId === root.id) && (
                <div style={{ marginTop: "0.5rem", marginLeft: "0.75rem" }}>
                  <CommentComposer
                    viewerAccountId={viewerAccountId}
                    sourceModule={sourceModule}
                    targetType={targetType}
                    targetId={targetId}
                    replyToCommentId={replyTarget.id}
                    replyToAuthorLabel={replyTarget.authorLabel}
                    submitLabel="Gửi phản hồi"
                    onSubmit={async ({
                      body,
                      mentionedAccountIds,
                      commandId,
                    }) => {
                      const res = await onReply({
                        replyToCommentId: replyTarget.id,
                        body,
                        mentionedAccountIds,
                        commandId,
                      });
                      if (res === "ok") setReplyTarget(null);
                      return res;
                    }}
                    onCancel={() => setReplyTarget(null)}
                  />
                </div>
              )}
          </li>
        ))}
      </ul>
      {hasMore && (
        <div className={styles.actionsRow} style={{ marginTop: "0.75rem" }}>
          <button
            type="button"
            className={styles.button}
            disabled={loadingMore}
            onClick={() => void onLoadMore()}
          >
            {loadingMore ? "Đang tải…" : "Tải thêm bình luận"}
          </button>
        </div>
      )}
    </div>
  );
}
