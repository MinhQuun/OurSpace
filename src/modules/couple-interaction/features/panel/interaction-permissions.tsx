"use client";

import { useState } from "react";
import {
  INTERACTION_MODES,
  type InteractionMode,
  type TargetPolicyView,
} from "../../types";
import styles from "./interaction-panel.module.css";

export default function InteractionPermissions({
  policy,
  onSaveMode,
  onSaveCapability,
}: {
  policy: TargetPolicyView;
  onSaveMode: (mode: InteractionMode) => Promise<void>;
  onSaveCapability: (payload: {
    granteeId: string;
    canReact: boolean;
    canComment: boolean;
    expectedVersion: number;
  }) => Promise<void>;
}) {
  const [busy, setBusy] = useState(false);
  const [open, setOpen] = useState(false);

  if (!policy.allowedView) return null;

  const modeLabel =
    INTERACTION_MODES.find((m) => m.id === policy.mode)?.label ?? policy.mode;

  return (
    <div className={styles.permissionsBox}>
      <button
        type="button"
        className={styles.button}
        aria-expanded={open}
        onClick={() => setOpen((v) => !v)}
      >
        Quyền &amp; chế độ tương tác ({modeLabel})
      </button>
      {open && (
        <div className={styles.body}>
          <p className={styles.status}>
            Vai trò nguồn: <strong>{policy.grantRole ?? "owner"}</strong> · Cảm
            xúc: <strong>{policy.canReact ? "Được phép" : "Bị chặn"}</strong> ·
            Bình luận:{" "}
            <strong>{policy.canComment ? "Được phép" : "Bị chặn"}</strong>. Chế
            độ tương tác chỉ thu hẹp quyền, không bao giờ nâng quyền vượt nguồn.
          </p>
          {policy.canManageSettings && (
            <>
              <label>
                Chế độ tương tác cho mục này
                <select
                  className={styles.select}
                  value={policy.mode ?? "both"}
                  disabled={busy}
                  aria-label="Chế độ tương tác"
                  onChange={async (event) => {
                    setBusy(true);
                    try {
                      await onSaveMode(event.target.value as InteractionMode);
                    } finally {
                      setBusy(false);
                    }
                  }}
                >
                  {INTERACTION_MODES.map((m) => (
                    <option key={m.id} value={m.id}>
                      {m.label}
                    </option>
                  ))}
                </select>
              </label>
              {policy.partnerCapability && (
                <div className={styles.permissionsBox}>
                  <strong>Quyền tương tác tường minh cho Partner</strong>
                  <label className={styles.checkboxRow}>
                    <input
                      type="checkbox"
                      checked={policy.partnerCapability.canReact}
                      disabled={busy}
                      onChange={async (event) => {
                        const cap = policy.partnerCapability;
                        if (!cap) return;
                        setBusy(true);
                        try {
                          await onSaveCapability({
                            granteeId: cap.granteeId,
                            canReact: event.target.checked,
                            canComment: cap.canComment,
                            expectedVersion: cap.version,
                          });
                        } finally {
                          setBusy(false);
                        }
                      }}
                    />
                    Cho phép thả cảm xúc
                  </label>
                  <label className={styles.checkboxRow}>
                    <input
                      type="checkbox"
                      checked={policy.partnerCapability.canComment}
                      disabled={busy}
                      onChange={async (event) => {
                        const cap = policy.partnerCapability;
                        if (!cap) return;
                        setBusy(true);
                        try {
                          await onSaveCapability({
                            granteeId: cap.granteeId,
                            canReact: cap.canReact,
                            canComment: event.target.checked,
                            expectedVersion: cap.version,
                          });
                        } finally {
                          setBusy(false);
                        }
                      }}
                    />
                    Cho phép bình luận
                  </label>
                </div>
              )}
            </>
          )}
        </div>
      )}
    </div>
  );
}
