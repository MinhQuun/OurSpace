"use client";

import { useState } from "react";
import { newCommandId, tripsRequest, TripApiError } from "../client";
import { TRIP_ROLE_LABELS, type TripDetail } from "../model";
import styles from "../travel.module.css";

type Props = {
  trip: TripDetail;
  onChanged: () => void;
};

export function PermissionsPanel({ trip, onChanged }: Props) {
  const [role, setRole] = useState<"editor" | "commenter" | "viewer">("editor");
  const [confirmed, setConfirmed] = useState(false);
  const [busy, setBusy] = useState(false);
  const [error, setError] = useState<string | null>(null);
  const [notice, setNotice] = useState<string | null>(null);

  async function handleGrant() {
    if (!trip.partner || !confirmed) return;
    setError(null);
    setNotice(null);
    setBusy(true);
    try {
      await tripsRequest(
        {},
        {
          commandId: newCommandId(),
          op: "trip.grant",
          id: trip.id,
          version: trip.version,
          space: trip.partner.space,
          recipient: trip.partner.recipient,
          role,
          confirmed: true,
        },
      );
      setConfirmed(false);
      setNotice("Đã chia sẻ chuyến đi.");
      onChanged();
    } catch (err) {
      setError(
        err instanceof TripApiError ? err.message : "Không thể chia sẻ chuyến đi.",
      );
    } finally {
      setBusy(false);
    }
  }

  async function handleRevoke() {
    if (!trip.grant) return;
    if (
      !window.confirm(
        "Thu hồi quyền truy cập của người đồng hành ngay lập tức?",
      )
    ) {
      return;
    }
    setError(null);
    setNotice(null);
    setBusy(true);
    try {
      await tripsRequest(
        {},
        {
          commandId: newCommandId(),
          op: "trip.revoke",
          id: trip.id,
          version: trip.version,
          grant: trip.grant.id,
          confirmed: true,
        },
      );
      setNotice("Đã thu hồi quyền truy cập.");
      onChanged();
    } catch (err) {
      setError(
        err instanceof TripApiError ? err.message : "Không thể thu hồi quyền.",
      );
    } finally {
      setBusy(false);
    }
  }

  return (
    <section className={styles.card}>
      <h2>Quyền truy cập &amp; cộng tác</h2>
      <p className={styles.muted}>
        Vai trò hiện tại của bạn:{" "}
        <strong>{TRIP_ROLE_LABELS[trip.role]}</strong>
        {trip.frozen ? " · Space đang đóng băng (chỉ đọc)" : ""}
      </p>
      <p className={styles.muted}>
        Chia sẻ Trip không tự chia sẻ tài liệu đặt chỗ hạn chế (PDF/mã vé),
        ảnh M02 Riêng tư, Place M03 Riêng tư hay chi phí M07 Riêng tư.
      </p>

      {error && (
        <div role="alert" className={styles.alert}>
          {error}
        </div>
      )}
      {notice && (
        <div role="status" className={styles.notice}>
          {notice}
        </div>
      )}

      {trip.role === "owner" ? (
        trip.grant ? (
          <div className={styles.listItem}>
            <p>
              Đang chia sẻ với{" "}
              <strong>{trip.grant.recipientName}</strong> — vai trò:{" "}
              <strong>{TRIP_ROLE_LABELS[trip.grant.role]}</strong>
            </p>
            <div className={styles.actions}>
              <button
                type="button"
                className={`${styles.btn} ${styles.btnDanger}`}
                disabled={busy}
                onClick={handleRevoke}
              >
                Thu hồi quyền
              </button>
            </div>
          </div>
        ) : trip.partner ? (
          <div className={styles.listItem}>
            <p>
              Chia sẻ với <strong>{trip.partner.name}</strong>
            </p>
            <div className={styles.formGrid}>
              <label className={styles.field}>
                <span>Vai trò</span>
                <select
                  value={role}
                  onChange={(e) =>
                    setRole(
                      e.target.value as "editor" | "commenter" | "viewer",
                    )
                  }
                >
                  <option value="editor">Người chỉnh sửa (Editor)</option>
                  <option value="commenter">Người bình luận (Commenter)</option>
                  <option value="viewer">Người xem (Viewer)</option>
                </select>
              </label>
            </div>
            <label className={styles.checkboxLabel}>
              <input
                type="checkbox"
                checked={confirmed}
                onChange={(e) => setConfirmed(e.target.checked)}
              />
              <span>
                Tôi xác nhận cấp quyền {TRIP_ROLE_LABELS[role]} cho chuyến đi
                này
              </span>
            </label>
            <div className={styles.actions}>
              <button
                type="button"
                className={`${styles.btn} ${styles.btnPrimary}`}
                disabled={busy || !confirmed || trip.frozen}
                onClick={handleGrant}
              >
                Cấp quyền chia sẻ
              </button>
            </div>
          </div>
        ) : (
          <p className={styles.muted}>
            Chưa liên kết với tài khoản đồng hành hoặc Space không hoạt động.
          </p>
        )
      ) : (
        <p className={styles.muted}>
          Chỉ chủ sở hữu mới có thể thay đổi danh sách chia sẻ của chuyến đi.
        </p>
      )}
    </section>
  );
}
