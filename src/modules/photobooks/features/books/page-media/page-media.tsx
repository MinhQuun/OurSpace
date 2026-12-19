"use client";

import { useState } from "react";
import Link from "next/link";
import Image from "next/image";
import styles from "./page-media.module.css";
import { photobookImageFrameStyle } from "../image-style/image-style";
import {
  parsePhotobookImageCrop,
  photobookImageCropStyle,
  type PhotobookImageCrop,
} from "../typography";

type Variant = { id: string; mimeType: string };
type Media = {
  id: string;
  title: string;
  mime_type: string;
  variants: Variant[];
};
type Album = { id: string; title: string };
type PlacementCommand = {
  commandId: string;
  expectedVersion: number;
  elementId: string;
  mediaId: string;
  variantId: string;
  confirmed: true;
};
type ImageElement = {
  id: string;
  type: "image";
  mediaId: string;
  variantId: string | null;
  crop: PhotobookImageCrop;
};

export function pageImageElements(elements: unknown[]): ImageElement[] {
  return elements
    .filter(
      (element): element is ImageElement =>
        !!element &&
        typeof element === "object" &&
        "type" in element &&
        element.type === "image" &&
        (!("hidden" in element) || element.hidden !== true) &&
        "id" in element &&
        typeof element.id === "string" &&
        "mediaId" in element &&
        typeof element.mediaId === "string" &&
        "variantId" in element &&
        (element.variantId === null || typeof element.variantId === "string"),
    )
    .map((element) => ({
      ...element,
      crop: parsePhotobookImageCrop((element as { crop?: unknown }).crop),
    }));
}

export default function PhotobookPageMedia({
  bookId,
  pageId,
  pageVersion,
  elements,
  canEdit,
  slot,
  onAdded,
  onRemove,
  onPlaced,
}: {
  bookId: string;
  pageId: string;
  pageVersion: number;
  elements: unknown[];
  canEdit: boolean;
  slot?: {
    label: string;
    onChoose: (mediaId: string, variantId: string) => Promise<void>;
  };
  onAdded?: (elementId: string, createdVersion: number) => void;
  onRemove?: (elementId: string) => Promise<void>;
  onPlaced: () => Promise<void>;
}) {
  const [media, setMedia] = useState<Media[]>([]);
  const [albums, setAlbums] = useState<Album[]>([]);
  const [albumCursor, setAlbumCursor] = useState<string | null>(null);
  const [albumsLoaded, setAlbumsLoaded] = useState(false);
  const [albumsLoading, setAlbumsLoading] = useState(false);
  const [albumId, setAlbumId] = useState("");
  const [query, setQuery] = useState("");
  const [tag, setTag] = useState("");
  const [selectedIds, setSelectedIds] = useState<string[]>([]);
  const [confirmBatch, setConfirmBatch] = useState(false);
  const [batchAdding, setBatchAdding] = useState(false);
  const [batchReport, setBatchReport] = useState<{
    added: string[];
    failed: string[];
    needsChoice: string | null;
  } | null>(null);
  const [pendingPlacement, setPendingPlacement] = useState<
    Record<string, PlacementCommand>
  >({});
  const [cursor, setCursor] = useState<string | null>(null);
  const [loaded, setLoaded] = useState(false);
  const [loading, setLoading] = useState(false);
  const [placing, setPlacing] = useState<string | null>(null);
  const [removing, setRemoving] = useState<string | null>(null);
  const [shareChoice, setShareChoice] = useState<{
    item: Media;
    variant: Variant;
  } | null>(null);
  const [pendingShare, setPendingShare] = useState<{
    itemId: string;
    mode: "share_existing" | "shared_copy";
    body: {
      commandId: string;
      expectedVersion: number;
      elementId: string;
      mediaId: string;
      variantId: string;
      shareMode: "share_existing" | "shared_copy";
      confirmed: true;
    };
  } | null>(null);
  const [feedback, setFeedback] = useState("");
  const [unavailable, setUnavailable] = useState<string[]>([]);
  const pickerControlsLocked =
    loading || placing !== null || batchAdding || pendingShare !== null || shareChoice !== null;

  const load = async (next = false) => {
    if (loading || placing || batchAdding || pendingShare || shareChoice) return;
    setLoading(true);
    setFeedback("");
    try {
      const params = new URLSearchParams();
      if (query.trim()) params.set("q", query.trim());
      if (tag.trim()) params.set("tag", tag.trim());
      if (albumId) params.set("album", albumId);
      if (next && cursor) params.set("after", cursor);
      const response = await fetch(`/api/media/picker?${params}`, {
        cache: "no-store",
        credentials: "same-origin",
      });
      if (!response.ok) {
        setFeedback(
          response.status === 401 || response.status === 403
            ? "Phiên đăng nhập hoặc quyền truy cập thư viện đã thay đổi."
            : "Chưa thể tải thư viện ảnh. Hãy thử lại.",
        );
        return;
      }
      const data = (await response.json()) as {
        media?: Media[];
        nextCursor?: string | null;
      };
      setMedia((current) =>
        next ? [...current, ...(data.media ?? [])] : (data.media ?? []),
      );
      setCursor(data.nextCursor ?? null);
      setLoaded(true);
    } catch {
      setFeedback("Kết nối bị gián đoạn khi tải thư viện ảnh.");
    } finally {
      setLoading(false);
    }
  };

  const loadAlbums = async (next = false) => {
    if (albumsLoading || placing || batchAdding || pendingShare || shareChoice) return;
    setAlbumsLoading(true);
    try {
      const params = new URLSearchParams();
      if (next && albumCursor) params.set("after", albumCursor);
      const response = await fetch(`/api/media/album?${params}`, {
        cache: "no-store",
        credentials: "same-origin",
      });
      if (!response.ok) {
        setFeedback(
          response.status === 401 || response.status === 403
            ? "Phiên đăng nhập hoặc quyền xem album đã thay đổi."
            : "Chưa thể tải danh sách album. Hãy thử lại.",
        );
        return;
      }
      const data = (await response.json()) as {
        albums?: Album[];
        nextCursor?: string | null;
      };
      setAlbums((current) =>
        next ? [...current, ...(data.albums ?? [])] : (data.albums ?? []),
      );
      setAlbumCursor(data.nextCursor ?? null);
      setAlbumsLoaded(true);
    } catch {
      setFeedback("Kết nối bị gián đoạn khi tải danh sách album.");
    } finally {
      setAlbumsLoading(false);
    }
  };

  const place = async (
    item: Media,
    variant: Variant,
    retry = false,
  ): Promise<"placed" | "private" | "failed"> => {
    if (placing || loading || pendingShare || shareChoice) return "failed";
    setPlacing(item.id);
    setFeedback("");
    setShareChoice(null);
    let command: PlacementCommand =
      retry && pendingPlacement[item.id]
        ? pendingPlacement[item.id]
        : {
            commandId: crypto.randomUUID(),
            expectedVersion: pageVersion,
            elementId: crypto.randomUUID(),
            mediaId: item.id,
            variantId: variant.id,
            confirmed: true,
          };
    try {
      const url =
        "/api/photobooks/" +
        encodeURIComponent(bookId) +
        "/pages/" +
        encodeURIComponent(pageId) +
        "/media";
      const send = () =>
        fetch(url, {
          method: "POST",
          credentials: "same-origin",
          headers: { "Content-Type": "application/json" },
          body: JSON.stringify(command),
        });
      let response = await send();
      // An append can rebase after an explicit conflict without replacing peer elements.
      // Never repeat an ambiguous request: only a definitive 409 enters this bounded loop.
      for (let rebase = 0; response.status === 409 && rebase < 2; rebase += 1) {
        const current = await fetch(
          "/api/photobooks/" + encodeURIComponent(bookId),
          {
            cache: "no-store",
            credentials: "same-origin",
          },
        );
        if (!current.ok) break;
        const result = (await current.json()) as {
          book?: { pages?: Array<{ id?: unknown; version?: unknown }> };
        };
        const page = result.book?.pages?.find(
          (candidate) => candidate.id === pageId,
        );
        const version =
          typeof page?.version === "string" &&
          /^[1-9][0-9]*$/.test(page.version)
            ? Number(page.version)
            : page?.version;
        if (
          typeof version !== "number" ||
          !Number.isSafeInteger(version) ||
          version <= command.expectedVersion
        )
          break;
        command = {
          ...command,
          commandId: crypto.randomUUID(),
          expectedVersion: version,
        };
        response = await send();
      }
      if (!response.ok) {
        if (response.status === 403) {
          setPendingPlacement((current) => {
            const next = { ...current };
            delete next[item.id];
            return next;
          });
          setShareChoice({ item, variant });
          setFeedback("");
          await onPlaced().catch(() => undefined);
          return "private";
        }
        if (response.status === 409) {
          setPendingPlacement((current) => {
            const next = { ...current };
            delete next[item.id];
            return next;
          });
          setFeedback(
            "Trang vừa thay đổi ở nơi khác. Tải lại trang trước khi thử lại.",
          );
        } else {
          setPendingPlacement((current) => ({ ...current, [item.id]: command }));
          setFeedback(
            "Chưa thể xác nhận lần thêm ảnh. Thử lại sẽ gửi đúng thao tác cũ.",
          );
          await onPlaced().catch(() => undefined);
        }
        return "failed";
      }
      setPendingPlacement((current) => {
            const next = { ...current };
            delete next[item.id];
            return next;
          });
      setSelectedIds((current) => current.filter((id) => id !== item.id));
      setPendingShare(null);
      setFeedback("Đã thêm ảnh vào trang photobook.");
      onAdded?.(command.elementId, command.expectedVersion + 1);
      await onPlaced().catch(() => undefined);
      return "placed";
    } catch {
      setPendingPlacement((current) => ({ ...current, [item.id]: command }));
      setFeedback(
        "Kết nối bị gián đoạn. Thử lại sẽ gửi đúng thao tác cũ để tránh thêm trùng.",
      );
      await onPlaced().catch(() => undefined);
      return "failed";
    } finally {
      setPlacing(null);
    }
  };

  const addSelected = async () => {
    if (batchAdding || placing || loading || pendingShare || shareChoice || selectedIds.length === 0) return;
    setBatchAdding(true);
    setConfirmBatch(false);
    setBatchReport(null);
    const added: string[] = [];
    const failed: string[] = [];
    let needsChoice: string | null = null;
    try {
      for (const id of selectedIds) {
        const item = media.find((candidate) => candidate.id === id);
        const variant = item?.variants.find((candidate) =>
          candidate.mimeType.startsWith("image/"),
        );
        if (!item || !variant) {
          failed.push(id);
          continue;
        }
        const outcome = await place(
          item,
          variant,
          pendingPlacement[item.id] !== undefined,
        );
        if (outcome === "placed") added.push(id);
        else if (outcome === "private") {
          needsChoice = id;
          break;
        } else failed.push(id);
      }
      setBatchReport({ added, failed, needsChoice });
    } finally {
      setBatchAdding(false);
    }
  };

  const shareAndPlace = async (
    item: Media,
    variant: Variant,
    mode: "share_existing" | "shared_copy",
    retry = false,
  ) => {
    if (placing || loading) return;
    let attempt = pendingShare;
    if (
      !retry ||
      !attempt ||
      attempt.itemId !== item.id ||
      attempt.mode !== mode
    ) {
      if (pendingShare) return;
      attempt = {
        itemId: item.id,
        mode,
        body: {
          commandId: crypto.randomUUID(),
          expectedVersion: pageVersion,
          elementId: crypto.randomUUID(),
          mediaId: item.id,
          variantId: variant.id,
          shareMode: mode,
          confirmed: true,
        },
      };
      setPendingShare(attempt);
    }
    setPlacing(item.id);
    setFeedback("");
    try {
      const response = await fetch(
        "/api/photobooks/" +
          encodeURIComponent(bookId) +
          "/pages/" +
          encodeURIComponent(pageId) +
          "/media/share",
        {
          method: "POST",
          credentials: "same-origin",
          headers: { "Content-Type": "application/json" },
          body: JSON.stringify(attempt.body),
        },
      );
      if (!response.ok) {
        const outcomeMayBeAmbiguous =
          response.status >= 500 || [408, 425, 429].includes(response.status);
        if (outcomeMayBeAmbiguous) setPendingShare(attempt);
        else setPendingShare(null);
        setFeedback(
          response.status === 409
            ? "Trang hoặc ảnh đã thay đổi. Tải lại trạng thái rồi xác nhận lại lựa chọn."
            : response.status === 403
              ? "Tài khoản này không có quyền chia sẻ ảnh vào trang."
              : outcomeMayBeAmbiguous
                ? "Chưa xác nhận kết quả chia sẻ. Thử lại đúng thao tác đã xác nhận để tránh tạo bản sao trùng."
                : "Chưa thể chia sẻ và thêm ảnh. Hãy tải lại trạng thái rồi xác nhận lại lựa chọn.",
        );
        return;
      }
      setPendingShare(null);
      setPendingPlacement((current) => {
        const next = { ...current };
        delete next[item.id];
        return next;
      });
      setShareChoice(null);
      setSelectedIds((current) => current.filter((id) => id !== item.id));
      setBatchReport((current) =>
        current
          ? {
              ...current,
              added: current.added.includes(item.id)
                ? current.added
                : [...current.added, item.id],
              failed: current.failed.filter((id) => id !== item.id),
              needsChoice: null,
            }
          : current,
      );
      setFeedback(
        mode === "shared_copy"
          ? "Đã tạo bản sao chia sẻ và thêm vào trang; ảnh gốc vẫn riêng tư."
          : "Đã chia sẻ ảnh gốc với người đọc trang và thêm vào trang.",
      );
      onAdded?.(attempt.body.elementId, attempt.body.expectedVersion + 1);
      await onPlaced().catch(() => undefined);
    } catch {
      setPendingShare(attempt);
      setFeedback(
        "Kết nối bị gián đoạn. Thử lại đúng thao tác đã xác nhận để tránh tạo bản sao trùng.",
      );
    } finally {
      setPlacing(null);
    }
  };

  const remove = async (image: ImageElement) => {
    if (
      removing ||
      !window.confirm(
        "Gỡ ảnh khỏi trang? Ảnh gốc trong thư viện sẽ được giữ lại.",
      )
    )
      return;
    setRemoving(image.id);
    setFeedback("");
    try {
      await onRemove?.(image.id);
    } finally {
      setRemoving(null);
    }
  };

  const images = pageImageElements(elements);
  return (
    <section className={styles.section} aria-label="Ảnh trên trang">
      {!slot && images.length > 0 && (
        <ul className={styles.pageGrid}>
          {images.map((image, index) => (
            <li key={image.id}>
              {unavailable.includes(image.id) ? (
                <p className={styles.unavailable} role="status">
                  Ảnh không còn khả dụng hoặc quyền truy cập đã thay đổi.
                </p>
              ) : (
                <div data-image-frame style={photobookImageFrameStyle(image)}>
                  <Image
                    src={
                      image.variantId
                        ? `/api/media/variants/${encodeURIComponent(image.variantId)}`
                        : `/api/media/preview/${encodeURIComponent(image.mediaId)}`
                    }
                    alt="Ảnh trong photobook"
                    loading="lazy"
                    fill
                    unoptimized
                    style={photobookImageCropStyle(image.crop)}
                    onError={() =>
                      setUnavailable((current) =>
                        current.includes(image.id)
                          ? current
                          : [...current, image.id],
                      )
                    }
                  />
                </div>
              )}
              {canEdit && (
                <button
                  className={styles.removeButton}
                  type="button"
                  aria-label={`Gỡ ảnh khỏi trang ${index + 1}`}
                  onClick={() => void remove(image)}
                  disabled={removing !== null}
                >
                  {removing === image.id ? "Đang gỡ…" : "Gỡ ảnh"}
                </button>
              )}
            </li>
          ))}
        </ul>
      )}
      {canEdit && (
        <details
          className={styles.picker}
          onToggle={(event) => {
            if (event.currentTarget.open) {
              if (!loaded && !loading) void load();
              if (!albumsLoaded && !albumsLoading) void loadAlbums();
            }
          }}
        >
          <summary>
            {slot ? `Chọn ảnh thư viện cho ô ${slot.label}` : "Thêm ảnh từ thư viện"}
          </summary>
          <p className={styles.help}>
            Chọn ảnh đã có quyền đọc. Việc thêm chỉ lưu ID ảnh và phiên bản;
            không tạo bản sao. Ảnh trên trang kế thừa chỉ dùng được khi mọi
            người đọc trang đã có quyền đọc ảnh.
          </p>
          <div className={styles.filters}>
            <label>
              Album
              <select
                aria-label="Lọc theo album"
                value={albumId}
                disabled={pickerControlsLocked}
                onChange={(event) => {
                  setAlbumId(event.target.value);
                  setCursor(null);
                  setMedia([]);
                  setLoaded(false);
                  setSelectedIds([]);
                  setConfirmBatch(false);
                  setBatchReport(null);
                }}
              >
                <option value="">Tất cả album</option>
                {albums.map((album) => (
                  <option key={album.id} value={album.id}>
                    {album.title}
                  </option>
                ))}
              </select>
            </label>
            <label>
              Thẻ ảnh
              <input
                aria-label="Lọc theo thẻ ảnh"
                value={tag}
                maxLength={120}
                disabled={pickerControlsLocked}
                onChange={(event) => setTag(event.target.value)}
              />
            </label>
            {albumCursor && (
              <button
                type="button"
                onClick={() => void loadAlbums(true)}
                disabled={albumsLoading || pickerControlsLocked}
              >
                {albumsLoading ? "Đang tải…" : "Tải thêm album"}
              </button>
            )}
          </div>
          {albumsLoaded && albums.length === 0 && (
            <p className={styles.help}>Bạn chưa có album nào được phép xem.</p>
          )}
          <form
            className={styles.search}
            onSubmit={(event) => {
              event.preventDefault();
              if (pickerControlsLocked) return;
              setCursor(null);
              setSelectedIds([]);
              setConfirmBatch(false);
              setBatchReport(null);
              void load();
            }}
          >
            <label htmlFor={`media-search-${pageId}`}>
              Tìm trong thư viện ảnh
            </label>
            <input
              id={`media-search-${pageId}`}
              value={query}
              disabled={pickerControlsLocked}
              onChange={(event) => setQuery(event.target.value)}
              maxLength={120}
            />
            <button type="submit" disabled={pickerControlsLocked}>
              {loading ? "Đang tải…" : "Tìm ảnh"}
            </button>
          </form>
          {feedback && (
            <p role="status" className={styles.feedback}>
              {feedback}
            </p>
          )}
          {batchReport && (
            <div
              role="status"
              aria-label="Kết quả thêm nhiều ảnh"
              className={styles.batchReport}
            >
              {batchReport.added.length > 0 && (
                <p>
                  Đã thêm {batchReport.added.length} ảnh:{" "}
                  {batchReport.added
                    .map((id) => media.find((item) => item.id === id)?.title)
                    .filter(Boolean)
                    .join(", ")}
                </p>
              )}
              {batchReport.failed.length > 0 && (
                <p>
                  Chưa thêm được:{" "}
                  {batchReport.failed
                    .map((id) => media.find((item) => item.id === id)?.title ?? id)
                    .join(", ")}. Các ảnh này vẫn được chọn để thử lại.
                </p>
              )}
              {batchReport.needsChoice && (
                <p>
                  Cần chọn quyền riêng tư cho{" "}
                  {media.find((item) => item.id === batchReport.needsChoice)?.title ??
                    "ảnh đã chọn"}{" "}
                  trước khi tiếp tục.
                </p>
              )}
            </div>
          )}
          {confirmBatch && selectedIds.length > 0 && (
            <div className={styles.batchConfirm} role="group" aria-label="Xác nhận ảnh đã chọn">
              <strong>Xem trước {selectedIds.length} ảnh sẽ thêm vào trang</strong>
              <ul>
                {selectedIds.map((id) => (
                  <li key={id}>{media.find((item) => item.id === id)?.title ?? id}</li>
                ))}
              </ul>
              <div>
                <button
                  type="button"
                  onClick={() => setConfirmBatch(false)}
                  disabled={batchAdding}
                >
                  Quay lại chọn
                </button>
                <button
                  type="button"
                  onClick={() => void addSelected()}
                  disabled={pickerControlsLocked}
                >
                  {batchAdding
                    ? "Đang thêm ảnh…"
                    : `Xác nhận thêm ${selectedIds.length} ảnh vào trang`}
                </button>
              </div>
            </div>
          )}
          {loaded && media.length === 0 && (
            <p className={styles.help}>Không có ảnh phù hợp.</p>
          )}
          {selectedIds.length > 0 && !confirmBatch && (
            <button
              type="button"
              onClick={() => setConfirmBatch(true)}
              disabled={pickerControlsLocked}
            >
              Xem lại {selectedIds.length} ảnh đã chọn
            </button>
          )}
          <ul className={styles.mediaGrid}>
            {media.map((item) => {
              const variant = item.variants.find((candidate) =>
                candidate.mimeType.startsWith("image/"),
              );
              return (
                <li key={item.id} className={styles.mediaCard}>
                  {variant ? (
                    <div className={styles.mediaPreview}>
                      <Image
                        src={`/api/media/variants/${encodeURIComponent(variant.id)}`}
                        alt=""
                        loading="lazy"
                        fill
                        unoptimized
                      />
                    </div>
                  ) : (
                    <div className={styles.noPreview}>
                      Không có ảnh xem trước
                    </div>
                  )}
                  <div className={styles.mediaInfo}>
                    <strong>{item.title || "Ảnh chưa đặt tên"}</strong>
                    <span>{item.mime_type}</span>
                    {variant && !slot && (
                      <label className={styles.selectMedia}>
                        <input
                          type="checkbox"
                          aria-label={`Chọn ${item.title || "ảnh chưa đặt tên"}`}
                          checked={selectedIds.includes(item.id)}
                          disabled={pickerControlsLocked}
                          onChange={(event) => {
                            setSelectedIds((current) =>
                              event.target.checked
                                ? [...current, item.id]
                                : current.filter((id) => id !== item.id),
                            );
                            setConfirmBatch(false);
                            setBatchReport(null);
                          }}
                        />
                        Chọn ảnh
                      </label>
                    )}
                    {variant && slot ? (
                      <button
                        type="button"
                        disabled={pickerControlsLocked}
                        onClick={async () => {
                          if (!window.confirm(
                            `Dùng “${item.title || "Ảnh chưa đặt tên"}” cho ô ${slot.label}? Bố cục và quyền riêng tư của ảnh sẽ được giữ nguyên.`,
                          )) return;
                          setPlacing(item.id);
                          try {
                            await slot.onChoose(item.id, variant.id);
                          } finally {
                            setPlacing(null);
                          }
                        }}
                      >
                        Dùng ảnh cho ô này
                      </button>
                    ) : variant ? (
                      <button
                        type="button"
                        onClick={() =>
                          void place(
                            item,
                            variant,
                            pendingPlacement[item.id] !== undefined,
                          )
                        }
                        disabled={pickerControlsLocked}
                      >
                        {placing === item.id
                          ? "Đang thêm…"
                          : pendingPlacement[item.id] !== undefined
                            ? "Thử lại đúng thao tác thêm ảnh"
                            : "Thêm vào trang"}
                      </button>
                    ) : (
                      <Link href="/media">
                        Tạo phiên bản ảnh trong thư viện
                      </Link>
                    )}
                    {shareChoice?.item.id === item.id && variant && (
                      <div
                        className={styles.shareChoice}
                        role="group"
                        aria-label="Quyết định quyền riêng tư cho ảnh"
                      >
                        <strong>
                          Ảnh này chưa được chia sẻ với người đọc trang.
                        </strong>
                        <p>
                          Nếu thêm vào trang shared, mọi người đọc được trang
                          sẽ xem được ảnh tại đó. Chọn giữ riêng tư, chia sẻ ảnh
                          gốc hoặc tạo bản sao chia sẻ; thao tác không tự đổi
                          quyền của ảnh nguồn.
                        </p>
                        {pendingShare?.itemId === item.id ? (
                          <button
                            type="button"
                            onClick={() =>
                              void shareAndPlace(
                                item,
                                variant,
                                pendingShare.mode,
                                true,
                              )
                            }
                            disabled={placing !== null}
                          >
                            Thử lại thao tác đã xác nhận
                          </button>
                        ) : (
                          <>
                            <button
                              type="button"
                              onClick={() =>
                                void shareAndPlace(
                                  item,
                                  variant,
                                  "share_existing",
                                )
                              }
                              disabled={
                                placing !== null || pendingShare !== null
                              }
                            >
                              Chia sẻ ảnh gốc với người đọc trang
                            </button>
                            <p>
                              Người đọc cũng có thể xem ảnh gốc ở những nơi khác
                              được chia sẻ.
                            </p>
                            <button
                              type="button"
                              onClick={() =>
                                void shareAndPlace(item, variant, "shared_copy")
                              }
                              disabled={
                                placing !== null || pendingShare !== null
                              }
                            >
                              Tạo bản sao chia sẻ
                            </button>
                            <p>
                              Bản sao mới dùng ảnh gốc; ảnh gốc của bạn vẫn
                              riêng tư và độc lập.
                            </p>
                            <button
                              type="button"
                              onClick={() => {
                                setShareChoice(null);
                                setSelectedIds((current) =>
                                  current.filter((id) => id !== item.id),
                                );
                                setBatchReport((current) =>
                                  current
                                    ? { ...current, needsChoice: null }
                                    : current,
                                );
                                setFeedback(
                                  "Ảnh vẫn riêng tư; chưa chia sẻ hoặc thêm ảnh này vào trang.",
                                );
                              }}
                              disabled={pendingShare !== null}
                            >
                              Giữ riêng tư
                            </button>
                          </>
                        )}
                      </div>
                    )}
                  </div>
                </li>
              );
            })}
          </ul>
          {cursor && (
            <button
              type="button"
              onClick={() => void load(true)}
              disabled={pickerControlsLocked}
            >
              {loading ? "Đang tải…" : "Tải thêm ảnh"}
            </button>
          )}
        </details>
      )}
    </section>
  );
}
