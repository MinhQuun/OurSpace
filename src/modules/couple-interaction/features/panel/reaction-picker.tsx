"use client";

import { useState } from "react";
import {
  REACTION_TYPES,
  type ReactionSummary,
  type ReactionTypeId,
} from "../../types";
import styles from "./interaction-panel.module.css";

export default function ReactionPicker({
  canReact,
  reactions,
  onSelect,
}: {
  canReact: boolean;
  reactions: ReactionSummary | null;
  onSelect: (reactionType: ReactionTypeId) => Promise<void>;
}) {
  const [pending, setPending] = useState<ReactionTypeId | null>(null);

  async function handleTap(typeId: ReactionTypeId) {
    if (!canReact || pending !== null) return;
    setPending(typeId);
    try {
      await onSelect(typeId);
    } finally {
      setPending(null);
    }
  }

  const total = reactions?.total ?? 0;

  return (
    <div role="group" aria-label="Cảm xúc">
      <div className={styles.picker}>
        {REACTION_TYPES.map((item) => {
          const count = reactions?.counts?.[item.id] ?? 0;
          const active = reactions?.myReaction === item.id;
          const isPending = pending === item.id;
          return (
            <button
              key={item.id}
              type="button"
              className={styles.reactionButton}
              aria-pressed={active}
              aria-label={`${item.labelVi} (${item.label})${count > 0 ? `, ${count} lượt` : ""}`}
              disabled={!canReact || pending !== null}
              data-reaction-type={item.id}
              onClick={() => void handleTap(item.id)}
            >
              <span aria-hidden="true">{item.symbol}</span>
              <span>{item.label}</span>
              {count > 0 && <span>({count})</span>}
              {isPending && <span>…</span>}
            </button>
          );
        })}
      </div>
      <p className={styles.reactionSummary} role="status">
        {total === 0
          ? "Chưa có cảm xúc nào."
          : `Tổng cộng ${total} cảm xúc đang hoạt động.`}
      </p>
    </div>
  );
}
