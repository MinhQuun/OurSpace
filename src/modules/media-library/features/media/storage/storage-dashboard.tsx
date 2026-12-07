"use client";

import { useEffect, useState } from "react";
import styles from "./storage.module.css";

type Dashboard = {
  scope: "owned";
  counts: {
    photos: string;
    videos: string;
    logicalAssets: string;
    trashAssets: string;
  };
  storage: {
    originalBytes: string;
    previewVariantBytes: string;
    trashBytes: string;
    totalBytes: string;
  };
  recentUploads: Array<{
    id: string;
    title: string;
    mimeType: string;
    createdAt: string;
  }>;
};

function formatCount(value: string) {
  return new Intl.NumberFormat("vi-VN").format(BigInt(value));
}

function formatBytes(value: string) {
  let bytes = BigInt(value);
  const units = ["B", "KiB", "MiB", "GiB", "TiB"];
  let unit = 0;
  while (bytes >= 1024n && unit < units.length - 1) {
    bytes /= 1024n;
    unit += 1;
  }
  if (unit === 0) return `${formatCount(value)} ${units[unit]}`;
  const divisor = 1024n ** BigInt(unit);
  const whole = BigInt(value) / divisor;
  const decimal = ((BigInt(value) % divisor) * 10n) / divisor;
  return `${formatCount(whole.toString())},${decimal} ${units[unit]}`;
}

export default function StorageDashboard() {
  const [data, setData] = useState<Dashboard | null>(null);
  const [error, setError] = useState("");
  const [loading, setLoading] = useState(true);

  useEffect(() => {
    const controller = new AbortController();
    void fetch("/api/media/storage", {
      cache: "no-store",
      credentials: "same-origin",
      signal: controller.signal,
    })
      .then(async (response) => {
        const result = await response.json();
        if (!response.ok) throw new Error(result.error ?? "unavailable");
        return result as Dashboard;
      })
      .then(setData)
      .catch((cause: unknown) => {
        if (!controller.signal.aborted)
          setError(cause instanceof Error ? cause.message : "unavailable");
      })
      .finally(() => {
        if (!controller.signal.aborted) setLoading(false);
      });
    return () => controller.abort();
  }, []);

  if (loading) return <p role="status">Đang tải số liệu lưu trữ…</p>;
  if (error)
    return (
      <section aria-label="Lỗi dung lượng lưu trữ">
        <p role="alert">
          {error === "unauthenticated"
            ? "Hãy đăng nhập để xem dung lượng của bạn."
            : "Chưa thể tải số liệu lưu trữ. Hãy thử làm mới trang."}
        </p>
      </section>
    );
  if (!data) return null;

  return (
    <div className={styles.dashboard}>
      <section aria-labelledby="storage-counts-title" className={styles.panel}>
        <h2 id="storage-counts-title">Thư viện của tôi</h2>
        <dl className={styles.metrics}>
          <div>
            <dt>Ảnh</dt>
            <dd>{formatCount(data.counts.photos)}</dd>
          </div>
          <div>
            <dt>Video</dt>
            <dd>{formatCount(data.counts.videos)}</dd>
          </div>
          <div>
            <dt>Media đang hoạt động</dt>
            <dd>{formatCount(data.counts.logicalAssets)}</dd>
          </div>
          <div>
            <dt>Media trong Thùng rác</dt>
            <dd>{formatCount(data.counts.trashAssets)}</dd>
          </div>
        </dl>
      </section>

      <section aria-labelledby="storage-bytes-title" className={styles.panel}>
        <h2 id="storage-bytes-title">Dung lượng đã lưu</h2>
        <dl className={styles.metrics}>
          <div>
            <dt>File gốc</dt>
            <dd>{formatBytes(data.storage.originalBytes)}</dd>
          </div>
          <div>
            <dt>Preview và phiên bản đã lưu</dt>
            <dd>{formatBytes(data.storage.previewVariantBytes)}</dd>
          </div>
          <div>
            <dt>Thuộc media trong Thùng rác</dt>
            <dd>{formatBytes(data.storage.trashBytes)}</dd>
          </div>
          <div>
            <dt>Tổng file đang lưu</dt>
            <dd>{formatBytes(data.storage.totalBytes)}</dd>
          </div>
        </dl>
        <p>Chưa có quota lưu trữ được phê duyệt cho phạm vi này.</p>
      </section>

      <section aria-labelledby="recent-uploads-title" className={styles.panel}>
        <h2 id="recent-uploads-title">Tải lên gần đây</h2>
        {data.recentUploads.length ? (
          <ul className={styles.recentUploads}>
            {data.recentUploads.map((upload) => (
              <li key={upload.id}>
                <span>{upload.title}</span>
                <span>{upload.mimeType}</span>
                <time dateTime={upload.createdAt}>
                  {new Date(upload.createdAt).toLocaleString("vi-VN")}
                </time>
              </li>
            ))}
          </ul>
        ) : (
          <p>Chưa có media đang hoạt động.</p>
        )}
      </section>
    </div>
  );
}
