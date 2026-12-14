"use client";

import { useEffect, useState } from "react";
import styles from "./jobs.module.css";

type Job = {
  id: string;
  scope: "selection" | "album" | "library";
  status:
    | "queued"
    | "processing"
    | "completed"
    | "failed"
    | "cancelled"
    | "expired";
  item_count: number;
  exported_count: number;
  skipped_count: number;
  created_at: string;
  completed_at: string | null;
  expires_at: string | null;
  parts: Array<{ partNumber: number; expiresAt: string }>;
};

const labels: Record<Job["status"], string> = {
  queued: "Đang chờ xử lý",
  processing: "Đang tạo gói ZIP",
  completed: "Đã sẵn sàng",
  failed: "Không thể tạo gói",
  cancelled: "Đã hủy",
  expired: "Đã hết hạn",
};

export default function MediaExportJobs({
  mediaIds,
  albumId,
  library = false,
}: {
  mediaIds?: string[];
  albumId?: string;
  library?: boolean;
}) {
  const [jobs, setJobs] = useState<Job[]>([]);
  const [busy, setBusy] = useState(false);
  const [cancelling, setCancelling] = useState<string | null>(null);
  const [error, setError] = useState("");
  const [message, setMessage] = useState("");
  const [refresh, setRefresh] = useState(0);
  const [variantItems, setVariantItems] = useState<
    Array<{
      id: string;
      title: string;
      variants: Array<{ id: string; mimeType: string; byteSize: number }>;
    }>
  >([]);
  const [variantChoices, setVariantChoices] = useState<Record<string, string>>(
    {},
  );
  const [variantsLoading, setVariantsLoading] = useState(false);
  const [variantsOpen, setVariantsOpen] = useState(false);
  const canCreate =
    library || (albumId ? true : !!mediaIds?.length && mediaIds.length <= 100);
  const canChooseVariants = !library && (!!albumId || !!mediaIds?.length);

  useEffect(() => {
    const controller = new AbortController();
    let timer: ReturnType<typeof setTimeout> | undefined;
    const load = async () => {
      try {
        const response = await fetch("/api/media/export", {
          credentials: "same-origin",
          cache: "no-store",
          signal: controller.signal,
        });
        if (!response.ok) throw new Error();
        const data = (await response.json()) as { jobs: Job[] };
        setJobs(data.jobs);
        if (
          data.jobs.some(
            (job) => job.status === "queued" || job.status === "processing",
          )
        )
          timer = setTimeout(() => void load(), 2500);
      } catch {
        if (!controller.signal.aborted)
          setError("Không tải được trạng thái gói xuất.");
      }
    };
    void load();
    return () => {
      controller.abort();
      if (timer) clearTimeout(timer);
    };
  }, [refresh]);

  async function loadVariantChoices() {
    if (variantsLoading) return;
    setVariantsLoading(true);
    setError("");
    try {
      const pages: Array<{
        id: string;
        title: string;
        variants: Array<{ id: string; mimeType: string; byteSize: number }>;
      }> = [];
      if (albumId) {
        let after: string | null = null;
        for (let page = 0; page < 20; page++) {
          const params = new URLSearchParams({ album: albumId });
          if (after) params.set("after", after);
          const response = await fetch(`/api/media/picker?${params}`, {
            credentials: "same-origin",
            cache: "no-store",
          });
          if (!response.ok) throw new Error();
          const data = (await response.json()) as {
            media: Array<{
              id: string;
              title: string;
              variants?: Array<{
                id: string;
                mimeType: string;
                byteSize: number;
              }>;
            }>;
            nextCursor: string | null;
          };
          pages.push(
            ...data.media.map((item) => ({
              id: item.id,
              title: item.title,
              variants: item.variants ?? [],
            })),
          );
          after = data.nextCursor;
          if (!after) break;
          if (page === 19) throw new Error();
        }
      } else {
        const params = new URLSearchParams();
        for (const id of mediaIds ?? []) params.append("mediaId", id);
        const response = await fetch(`/api/media/picker?${params}`, {
          credentials: "same-origin",
          cache: "no-store",
        });
        if (!response.ok) throw new Error();
        const data = (await response.json()) as {
          variantOptions: Array<{
            mediaId: string;
            title: string;
            variants: Array<{ id: string; mimeType: string; byteSize: number }>;
          }>;
        };
        pages.push(
          ...data.variantOptions.map((item) => ({
            id: item.mediaId,
            title: item.title,
            variants: item.variants,
          })),
        );
      }
      setVariantItems(pages);
      setVariantsOpen(true);
    } catch {
      setError("Không tải được các phiên bản có thể xuất. Hãy thử lại.");
    } finally {
      setVariantsLoading(false);
    }
  }

  async function createExport() {
    if (!canCreate || busy) return;
    setBusy(true);
    setError("");
    setMessage("");
    try {
      const choices = Object.entries(variantChoices).map(
        ([mediaId, variantId]) => ({
          mediaId,
          variantId,
        }),
      );
      const body = library
        ? { commandId: crypto.randomUUID(), scope: "library" }
        : albumId
          ? {
              commandId: crypto.randomUUID(),
              scope: "album",
              albumId,
              variantChoices: choices,
            }
          : {
              commandId: crypto.randomUUID(),
              scope: "selection",
              mediaIds,
              variantChoices: choices,
            };
      const response = await fetch("/api/media/export", {
        method: "POST",
        credentials: "same-origin",
        cache: "no-store",
        headers: { "Content-Type": "application/json" },
        body: JSON.stringify(body),
      });
      if (!response.ok) throw new Error();
      setMessage(
        "Đã gửi yêu cầu. Gói sẽ xuất hiện ở trạng thái bên dưới khi sẵn sàng.",
      );
      setRefresh((value) => value + 1);
    } catch {
      setError("Không gửi được yêu cầu xuất. Hãy thử lại sau.");
    } finally {
      setBusy(false);
    }
  }

  async function cancelExport(jobId: string) {
    if (cancelling) return;
    setCancelling(jobId);
    setError("");
    setMessage("");
    try {
      const response = await fetch(`/api/media/export/${jobId}/cancel`, {
        method: "POST",
        credentials: "same-origin",
        cache: "no-store",
      });
      if (!response.ok) throw new Error();
      setMessage("Đã hủy gói xuất.");
      setRefresh((value) => value + 1);
    } catch {
      setError("Không thể hủy gói xuất này.");
    } finally {
      setCancelling(null);
    }
  }

  return (
    <section className={styles.panel} aria-label="Xuất media">
      <div className={styles.actions}>
        {canChooseVariants && (
          <button
            type="button"
            disabled={variantsLoading || busy}
            onClick={() =>
              variantsOpen ? setVariantsOpen(false) : void loadVariantChoices()
            }
          >
            {variantsLoading
              ? "Đang tải phiên bản…"
              : variantsOpen
                ? "Ẩn lựa chọn phiên bản"
                : "Chọn phiên bản xuất"}
          </button>
        )}
        <button
          type="button"
          disabled={!canCreate || busy}
          onClick={() => void createExport()}
        >
          {busy
            ? "Đang gửi…"
            : library
              ? "Xuất toàn bộ thư viện"
              : albumId
                ? "Tạo gói ZIP album"
                : "Tạo gói ZIP media đã chọn"}
        </button>
        {!albumId && mediaIds && mediaIds.length > 100 && (
          <span role="note">
            Mỗi gói chọn tối đa 100 media. Album có thể xuất tối đa 1.000 mục.
          </span>
        )}
        {library && (
          <span role="note">
            Thư viện lớn được chia thành nhiều gói ZIP. Mỗi gói có thể tải trong
            24 giờ sau khi hoàn tất.
          </span>
        )}
      </div>
      {variantsOpen && (
        <div className={styles.variants} aria-label="Phiên bản cho gói xuất">
          <p>
            Bản gốc có thể chứa EXIF/GPS. Chọn một bản đã xử lý nếu muốn xuất
            bản đó.
          </p>
          {variantItems.map((item) => (
            <label className={styles.variant} key={item.id}>
              <span>{item.title || item.id}</span>
              <select
                aria-label={`Phiên bản xuất cho ${item.title || item.id}`}
                value={variantChoices[item.id] ?? ""}
                onChange={(event) =>
                  setVariantChoices((current) => {
                    const next = { ...current };
                    if (event.target.value) next[item.id] = event.target.value;
                    else delete next[item.id];
                    return next;
                  })
                }
              >
                <option value="">Bản gốc</option>
                {item.variants.map((variant) => (
                  <option key={variant.id} value={variant.id}>
                    Bản đã xử lý · {variant.mimeType} · {variant.byteSize} byte
                  </option>
                ))}
              </select>
            </label>
          ))}
          {variantItems.length === 0 && (
            <p role="status">Không có media được phép tải trong mục này.</p>
          )}
        </div>
      )}
      {message && <p role="status">{message}</p>}
      {error && <p role="alert">{error}</p>}
      {jobs.length > 0 && (
        <ul className={styles.jobs} aria-label="Các gói xuất gần đây">
          {jobs.slice(0, 5).map((job) => (
            <li key={job.id}>
              <span>
                {job.scope === "library"
                  ? "Toàn bộ thư viện"
                  : job.scope === "album"
                    ? "Album"
                    : "Media đã chọn"}
                : {labels[job.status]}
              </span>
              <span>
                {job.exported_count}/{job.item_count} đã đóng gói ·{" "}
                {job.skipped_count} bỏ qua
              </span>
              {(job.status === "queued" || job.status === "processing") && (
                <button
                  type="button"
                  disabled={cancelling !== null}
                  onClick={() => void cancelExport(job.id)}
                >
                  {cancelling === job.id ? "Đang hủy…" : "Hủy gói xuất"}
                </button>
              )}
              {job.status === "completed" &&
                (job.parts ?? [])
                  .filter(
                    (part) => new Date(part.expiresAt).getTime() > Date.now(),
                  )
                  .map((part) => (
                    <a
                      key={part.partNumber}
                      href={`/api/media/export/${job.id}${part.partNumber ? `?part=${part.partNumber}` : ""}`}
                      download
                    >
                      {job.scope === "library"
                        ? `Tải gói ZIP ${part.partNumber}`
                        : "Tải gói ZIP"}
                    </a>
                  ))}
            </li>
          ))}
        </ul>
      )}
    </section>
  );
}
