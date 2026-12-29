"use client";

import Link from "next/link";
import { useEffect, useState } from "react";
import { isSafeInternalHref } from "../../sanitize";
import type { ResolvedNotificationLink } from "../../types";
import styles from "./interactions-hub.module.css";

export default function NotificationOpen({
  notificationId,
}: {
  notificationId: string;
}) {
  const [loading, setLoading] = useState(true);
  const [result, setResult] = useState<ResolvedNotificationLink | null>(null);

  useEffect(() => {
    let active = true;
    fetch(
      `/api/couple-interaction/open?notificationId=${encodeURIComponent(notificationId)}`,
      { cache: "no-store" },
    )
      .then(async (response) => {
        if (!active) return;
        if (!response.ok) {
          setResult({ available: false });
          return;
        }
        setResult(await response.json());
      })
      .catch(() => {
        if (active) setResult({ available: false });
      })
      .finally(() => {
        if (active) setLoading(false);
      });
    return () => {
      active = false;
    };
  }, [notificationId]);

  return (
    <main className={styles.page}>
      <section className={styles.card}>
        <h1>Mở tương tác</h1>
        {loading ? (
          <p className={styles.status} role="status">
            Đang kiểm tra quyền truy cập hiện tại…
          </p>
        ) : result && result.available && isSafeInternalHref(result.href) ? (
          <>
            <p className={styles.status}>
              Nguồn còn khả dụng: <strong>{result.safeLabel}</strong> (
              {result.sourceModule}). Việc mở thông báo không đánh dấu Thư tình
              hay Hộp thời gian là đã mở.
            </p>
            <div className={styles.row}>
              <Link
                href={result.href}
                className={`${styles.button} ${styles.buttonPrimary}`}
              >
                Mở nguồn
              </Link>
              <Link href="/account/notifications" className={styles.button}>
                Quay lại thông báo
              </Link>
            </div>
          </>
        ) : (
          <>
            <p className={styles.status} role="status">
              Nội dung không khả dụng hoặc bạn không có quyền truy cập.
            </p>
            <Link href="/account/notifications" className={styles.button}>
              Quay lại thông báo
            </Link>
          </>
        )}
      </section>
    </main>
  );
}
