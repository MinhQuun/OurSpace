"use client";

import { useCallback, useEffect, useRef, useState } from "react";
import Link from "next/link";

type StorageOverviewData = {
  accountId: string;
  media: {
    photoCount: number;
    videoCount: number;
    logicalAssetCount: number;
    trashAssetCount: number;
    originalBytes: number;
    previewVariantBytes: number;
    trashBytes: number;
    totalBytes: number;
  };
  moduleCounts: Record<string, number>;
  trashCount: number;
  excludesPartnerPrivate: boolean;
  excludesUnopenedSecrets: boolean;
};

const MODULE_LABELS: Record<string, string> = {
  M01: "M01 · Photobook & Nhật ký",
  M02: "M02 · Thư viện Media",
  M03: "M03 · Địa điểm & Hẹn hò",
  M04: "M04 · Du lịch & Hành trình",
  M05: "M05 · Lịch & Kỷ niệm",
  M06: "M06 · Ước muốn & Mục tiêu",
  M07: "M07 · Ngân sách & Tiết kiệm",
  M08: "M08 · Khoảnh khắc (không gồm Secret chưa mở)",
  M09: "M09 · Bình luận của bạn trên nguồn hợp lệ",
};

function formatBytes(bytes: number): string {
  if (!Number.isFinite(bytes) || bytes <= 0) return "0 B";
  if (bytes < 1024) return `${bytes} B`;
  if (bytes < 1024 * 1024) return `${(bytes / 1024).toFixed(1)} KB`;
  if (bytes < 1024 * 1024 * 1024)
    return `${(bytes / (1024 * 1024)).toFixed(2)} MB`;
  return `${(bytes / (1024 * 1024 * 1024)).toFixed(2)} GB`;
}

export default function StoragePanel() {
  const [data, setData] = useState<StorageOverviewData | null>(null);
  const [loading, setLoading] = useState(true);
  const [expired, setExpired] = useState(false);
  const [message, setMessage] = useState("");
  const seqRef = useRef(0);
  const abortRef = useRef<AbortController | null>(null);

  const load = useCallback(async () => {
    abortRef.current?.abort();
    const controller = new AbortController();
    abortRef.current = controller;
    const seq = ++seqRef.current;
    setLoading(true);
    setMessage("");
    try {
      const response = await fetch("/api/storage/overview", {
        cache: "no-store",
        signal: controller.signal,
      });
      if (seq !== seqRef.current) return;
      if (response.status === 401) {
        setExpired(true);
        setData(null);
        return;
      }
      if (response.status === 429) {
        setMessage("Quá nhiều yêu cầu. Vui lòng chờ rồi thử lại.");
        return;
      }
      if (!response.ok) {
        setMessage("Không thể tải tổng quan dung lượng. Hãy thử lại.");
        return;
      }
      const json = (await response.json()) as { overview: StorageOverviewData };
      if (seq !== seqRef.current) return;
      setData(json.overview);
    } catch {
      if (!controller.signal.aborted && seq === seqRef.current) {
        setMessage("Không thể kết nối máy chủ. Hãy thử lại.");
      }
    } finally {
      if (seq === seqRef.current) setLoading(false);
    }
  }, []);

  const invalidate = useCallback(() => {
    seqRef.current++;
    abortRef.current?.abort();
  }, []);

  useEffect(() => {
    void Promise.resolve().then(() => load());
    return invalidate;
  }, [load, invalidate]);

  if (expired) {
    return (
      <section className="account-card">
        <p className="form-message form-error" role="alert">
          Phiên đăng nhập đã kết thúc.
        </p>
        <Link href="/account">Đăng nhập lại</Link>
      </section>
    );
  }

  return (
    <section className="account-card" aria-busy={loading}>
      <h1>Tổng quan lưu trữ</h1>
      <p className="intro">
        Chỉ thống kê dữ liệu bạn có quyền truy cập hợp lệ. Không bao gồm dung
        lượng hay số lượng mục Private của Partner và nội dung Secret/Sealed chưa
        được mở.
      </p>
      <div className="session-actions">
        <button
          type="button"
          className="button"
          disabled={loading}
          onClick={() => void load()}
        >
          Tải lại
        </button>
        <Link className="button" href="/media/storage">
          Chi tiết dung lượng M02
        </Link>
        <Link className="button" href="/account/trash">
          Mở thùng rác
        </Link>
      </div>
      {message && (
        <p className="form-message form-error" role="alert">
          {message}
        </p>
      )}
      {loading && !data ? (
        <p>Đang tải tổng quan lưu trữ…</p>
      ) : data ? (
        <>
          <h2>Dung lượng media của bạn (M02)</h2>
          <ul>
            <li>Ảnh: {data.media.photoCount}</li>
            <li>Video: {data.media.videoCount}</li>
            <li>Tệp gốc: {formatBytes(Number(data.media.originalBytes))}</li>
            <li>
              Bản xem trước &amp; biến thể:{" "}
              {formatBytes(Number(data.media.previewVariantBytes))}
            </li>
            <li>
              Trong thùng rác: {data.media.trashAssetCount} mục (
              {formatBytes(Number(data.media.trashBytes))})
            </li>
            <li>
              <strong>
                Tổng cộng: {formatBytes(Number(data.media.totalBytes))}
              </strong>
            </li>
          </ul>
          <h2>Số mục được phép thấy theo phân hệ</h2>
          <ul>
            {Object.entries(MODULE_LABELS).map(([key, label]) => (
              <li key={key}>
                {label}: <strong>{data.moduleCounts[key] ?? 0}</strong>
              </li>
            ))}
            <li>
              M10 · Mục đang trong thùng rác (30 ngày):{" "}
              <strong>{data.trashCount}</strong>
            </li>
          </ul>
        </>
      ) : null}
    </section>
  );
}
