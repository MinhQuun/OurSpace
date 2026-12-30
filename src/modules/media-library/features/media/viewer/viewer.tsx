"use client";

import { useCallback, useEffect, useRef, useState } from "react";
import styles from "./viewer.module.css";
import FavoriteControl from "./favorite-control";
import AlbumMembership from "../albums/membership";
import { describeUsage } from "./usage";
import MetadataEditor, { type MediaDetail } from "./metadata-editor";
import ImageEditor from "./image-editor";
import InteractionPanel from "@/modules/couple-interaction/features/panel/interaction-panel";

export type ViewerItem = {
  id: string;
  title: string;
  mimeType: string;
  byteSize: number;
  createdAt: string;
  capturedAt?: string | null;
};

function ImageView({
  item,
  move,
  denied,
  updated,
  dirtyChanged,
}: {
  item: ViewerItem;
  move: (step: number) => void;
  denied: () => void;
  updated: (item: ViewerItem, favorited?: boolean) => void;
  dirtyChanged: (dirty: boolean) => void;
}) {
  const [related, setRelated] = useState("");
  const drafts = useRef({
    metadata: false,
    favorite: false,
    album: false,
    editor: false,
  });
  const metadataDirty = useCallback(
    (dirty: boolean) => {
      drafts.current.metadata = dirty;
      dirtyChanged(
        dirty ||
          drafts.current.favorite ||
          drafts.current.album ||
          drafts.current.editor,
      );
    },
    [dirtyChanged],
  );
  const favoriteDirty = useCallback(
    (dirty: boolean) => {
      drafts.current.favorite = dirty;
      dirtyChanged(
        dirty ||
          drafts.current.metadata ||
          drafts.current.album ||
          drafts.current.editor,
      );
    },
    [dirtyChanged],
  );
  const albumDirty = useCallback(
    (dirty: boolean) => {
      drafts.current.album = dirty;
      dirtyChanged(
        dirty ||
          drafts.current.metadata ||
          drafts.current.favorite ||
          drafts.current.editor,
      );
    },
    [dirtyChanged],
  );
  const [source, setSource] = useState("");
  const [variantSource, setVariantSource] = useState<string | null>(null);
  const [detail, setDetail] = useState<MediaDetail | null>(null);
  const [error, setError] = useState("");
  const [zoom, setZoom] = useState(1);
  const isVideo = item.mimeType.startsWith("video/");
  const videoElement = useRef<HTMLVideoElement>(null);
  const gesture = useRef<{ x: number; distance: number; zoom: number } | null>(
    null,
  );
  useEffect(() => {
    const controller = new AbortController();
    let objectUrl = "";
    void (async () => {
      try {
        const metadata = await fetch(`/api/media/detail/${item.id}`, {
          cache: "no-store",
          credentials: "same-origin",
          signal: controller.signal,
        });
        if (controller.signal.aborted) return;
        if ([401, 403, 404].includes(metadata.status)) {
          denied();
          return;
        }
        if (!metadata.ok) throw new Error();
        const current = await metadata.json();
        setRelated(describeUsage(current.usageTypes ?? []));
        if (isVideo) setDetail(current.media);
        const canPlay = ["video/mp4", "video/webm"].includes(item.mimeType);
        if (isVideo && !canPlay) {
          setDetail(current.media);
          setError(
            `Trình duyệt không thể phát định dạng ${item.mimeType}. Hãy tải file gốc nếu bạn có quyền.`,
          );
          return;
        }
        const response = await fetch(
          isVideo
            ? `/api/media/video/${item.id}`
            : `/api/media/view/${item.id}`,
          {
            cache: "no-store",
            credentials: "same-origin",
            signal: controller.signal,
          },
        );
        if (controller.signal.aborted) return;
        if (isVideo && response.status === 415) {
          setDetail(current.media);
          setError(
            "Trình duyệt hoặc lớp bảo vệ phát trực tiếp chưa hỗ trợ phát video này. Hãy tải file gốc nếu bạn có quyền.",
          );
          return;
        }
        if ([401, 403, 404].includes(response.status)) {
          denied();
          return;
        }
        if (!response.ok) throw new Error();
        const blob = await response.blob();
        if (controller.signal.aborted) return;
        objectUrl = URL.createObjectURL(blob);
        setDetail(current.media);
        setSource(objectUrl);
        setVariantSource(null);
      } catch {
        if (!controller.signal.aborted)
          setError(
            isVideo
              ? "Không tải được video. Hãy thử lại hoặc tải file gốc nếu bạn có quyền."
              : "Không tải được bản xem trước. Đóng và mở lại để thử lại.",
          );
      }
    })();
    return () => {
      controller.abort();
      if (objectUrl) URL.revokeObjectURL(objectUrl);
    };
  }, [item.id, item.mimeType, isVideo, denied]);
  useEffect(() => {
    if (!isVideo) return;
    const pauseHiddenVideo = () => {
      if (document.visibilityState === "hidden") videoElement.current?.pause();
    };
    document.addEventListener("visibilitychange", pauseHiddenVideo);
    return () =>
      document.removeEventListener("visibilitychange", pauseHiddenVideo);
  }, [isVideo]);

  return (
    <>
      {error && <p role="alert">{error}</p>}
      {!source && !error && (
        <p role="status">{isVideo ? "Đang tải video…" : "Đang tải ảnh…"}</p>
      )}
      {detail && (
        <>
          <h2>{detail.title}</h2>
          <FavoriteControl
            mediaId={detail.id}
            initial={detail.favorite}
            denied={denied}
            dirtyChanged={favoriteDirty}
            saved={(favorited) => updated(item, favorited)}
          />
          {detail.canDownloadOriginal && (
            <a
              href={`/api/media/download/${detail.id}`}
              onClick={(event) => {
                if (
                  !window.confirm(
                    "File gốc có thể chứa metadata riêng tư như EXIF/GPS. Bạn có muốn tiếp tục tải xuống không?",
                  )
                )
                  event.preventDefault();
              }}
            >
              Tải file gốc
            </a>
          )}
          {!isVideo && (
            <div className={styles.controls}>
              <button
                type="button"
                disabled={zoom <= 1}
                onClick={() => setZoom((value) => Math.max(1, value - 0.5))}
              >
                Thu nhỏ
              </button>
              <output aria-label="Mức thu phóng">
                {Math.round(zoom * 100)}%
              </output>
              <button
                type="button"
                disabled={zoom >= 4}
                onClick={() => setZoom((value) => Math.min(4, value + 0.5))}
              >
                Phóng to
              </button>
            </div>
          )}
          {isVideo ? (
            source ? (
              <video
                ref={videoElement}
                className={styles.video}
                src={source}
                controls
                playsInline
                preload="metadata"
                aria-label={`Phát video ${detail.title}`}
                onError={() =>
                  setError(
                    `Trình duyệt không giải mã được video ${detail.mimeType}. Hãy tải file gốc nếu bạn có quyền.`,
                  )
                }
              />
            ) : null
          ) : source ? (
            <div
              className={styles.viewport}
              onTouchStart={(event) => {
                const touches = event.touches;
                gesture.current = {
                  x: touches[0].clientX,
                  zoom,
                  distance:
                    touches.length === 2
                      ? Math.hypot(
                          touches[0].clientX - touches[1].clientX,
                          touches[0].clientY - touches[1].clientY,
                        )
                      : 0,
                };
              }}
              onTouchMove={(event) => {
                const start = gesture.current;
                if (start?.distance && event.touches.length === 2) {
                  const [a, b] = [event.touches[0], event.touches[1]];
                  setZoom(
                    Math.min(
                      4,
                      Math.max(
                        1,
                        (start.zoom *
                          Math.hypot(
                            a.clientX - b.clientX,
                            a.clientY - b.clientY,
                          )) /
                          start.distance,
                      ),
                    ),
                  );
                }
              }}
              onTouchEnd={(event) => {
                const start = gesture.current;
                if (
                  start &&
                  !start.distance &&
                  zoom === 1 &&
                  event.changedTouches.length === 1
                ) {
                  const delta = event.changedTouches[0].clientX - start.x;
                  if (Math.abs(delta) > 60) move(delta < 0 ? 1 : -1);
                }
                gesture.current = null;
              }}
            >
              {/* Private decoded bytes stay in a short-lived object URL, never in an image optimizer. */}
              {/* eslint-disable-next-line @next/next/no-img-element */}
              <img
                src={variantSource ?? source}
                alt={detail.title}
                className={styles.image}
                style={{ width: `${zoom * 100}%` }}
                onError={() => {
                  setSource("");
                  setError("Không thể hiển thị bản xem trước.");
                }}
              />
            </div>
          ) : null}
          <AlbumMembership
            mediaId={detail.id}
            initialSharingVersion={detail.sharingVersion}
            dirtyChanged={albumDirty}
            denied={denied}
          />
          <InteractionPanel
            key={`m09-media-${detail.id}`}
            sourceModule="M02"
            targetType="media"
            targetId={detail.id}
            defaultExpanded={false}
          />
          <details>
            <summary>{isVideo ? "Thông tin video" : "Thông tin ảnh"}</summary>
            <p>Tên file gốc: {detail.originalName ?? "Chưa có metadata"}</p>
            <p>{detail.description || "Chưa có mô tả."}</p>
            {detail.tags.length ? (
              <ul aria-label="Nhãn của ảnh">
                {detail.tags.map((tag) => (
                  <li key={tag.id}>{tag.value}</li>
                ))}
              </ul>
            ) : (
              <p>Chưa có nhãn.</p>
            )}
            <p>
              Ngày kỷ niệm:{" "}
              {detail.memoryDate ? (
                <time dateTime={detail.memoryDate}>
                  {detail.memoryDate.split("-").reverse().join("/")}
                </time>
              ) : (
                "Chưa đặt"
              )}
            </p>
            {related && <p>Kỷ niệm liên quan · {related}</p>}
            {item.capturedAt && <p>Ngày chụp · {item.capturedAt}</p>}
            <p>
              {isVideo ? "Video" : "Bản xem trước"} · File gốc: {detail.mimeType} ·{" "}
              {detail.byteSize.toLocaleString("vi-VN")} byte.
            </p>
            <p>
              Ngày tải lên:{" "}
              <time dateTime={detail.createdAt}>
                {new Date(detail.createdAt).toLocaleString("vi-VN")}
              </time>
            </p>
            <p>
              Cập nhật:{" "}
              <time dateTime={detail.updatedAt}>
                {new Date(detail.updatedAt).toLocaleString("vi-VN")}
              </time>
            </p>
            <MetadataEditor
              key={detail.version}
              detail={detail}
              denied={denied}
              dirtyChanged={metadataDirty}
              saved={(current) => {
                setDetail(current);
                updated(current);
              }}
            />
            {!isVideo && (
              <ImageEditor
                detail={detail}
                source={source}
                denied={denied}
                selectedVariant={setVariantSource}
                dirtyChanged={(isDirty) => {
                  drafts.current.editor = isDirty;
                  dirtyChanged(
                    isDirty ||
                      drafts.current.metadata ||
                      drafts.current.favorite ||
                      drafts.current.album,
                  );
                }}
              />
            )}
          </details>
        </>
      )}
    </>
  );
}

export default function Viewer({
  items,
  selected,
  select,
  close,
  denied,
  updated,
}: {
  items: ViewerItem[];
  selected: string;
  select: (id: string) => void;
  close: () => void;
  denied: () => void;
  updated: (item: ViewerItem, favorited?: boolean) => void;
}) {
  const dialog = useRef<HTMLDialogElement>(null);
  const historyMarker = useRef<string | null>(null);
  const dirty = useRef(false);
  const dirtyChanged = useCallback((value: boolean) => {
    dirty.current = value;
  }, []);
  const mayLeave = useCallback(() => {
    if (
      dirty.current &&
      !window.confirm(
        "Bỏ bản nháp chưa lưu hoặc chưa xác minh? Yêu cầu đã gửi có thể đã được lưu trên server; đóng ảnh không hoàn tác thao tác đó.",
      )
    )
      return false;
    dirty.current = false;
    return true;
  }, []);
  const [fullscreenError, setFullscreenError] = useState("");
  const [suspended, setSuspended] = useState(false);
  const [checkError, setCheckError] = useState("");
  const checkRequest = useRef<AbortController | null>(null);
  const recheck = useCallback(async () => {
    checkRequest.current?.abort();
    const request = new AbortController();
    checkRequest.current = request;
    setSuspended(true);
    setCheckError("");
    try {
      const response = await fetch(`/api/media/detail/${selected}`, {
        cache: "no-store",
        signal: request.signal,
      });
      if (request.signal.aborted) return;
      if ([401, 403, 404].includes(response.status)) {
        denied();
        return;
      }
      if (!response.ok) throw new Error();
      if (document.visibilityState === "visible") setSuspended(false);
    } catch {
      if (!request.signal.aborted)
        setCheckError(
          "Chưa kiểm tra lại được quyền truy cập. Bản nháp vẫn được giữ trong phiên này.",
        );
    }
  }, [selected, denied]);
  useEffect(() => {
    const visibility = () => {
      if (document.visibilityState === "hidden") {
        checkRequest.current?.abort();
        setSuspended(true);
      } else void recheck();
    };
    document.addEventListener("visibilitychange", visibility);
    window.addEventListener("pageshow", visibility);
    return () => {
      checkRequest.current?.abort();
      document.removeEventListener("visibilitychange", visibility);
      window.removeEventListener("pageshow", visibility);
    };
  }, [recheck]);
  const index = items.findIndex((item) => item.id === selected);
  const item = items[index];
  useEffect(() => {
    const node = dialog.current;
    const previous = document.activeElement as HTMLElement | null;
    const marker = crypto.randomUUID();
    historyMarker.current = marker;
    // Keep Next's router state; never put media IDs or private titles into browser history.
    // Defer history mutation so Strict Mode effect setup/cleanup does not enqueue a stray back navigation.
    const push = window.setTimeout(() => {
      window.history.pushState(
        { ...window.history.state, ourspaceViewer: marker },
        "",
        window.location.href,
      );
    }, 0);
    const back = () => {
      if (mayLeave()) close();
      else
        window.history.pushState(
          { ...window.history.state, ourspaceViewer: marker },
          "",
          window.location.href,
        );
    };
    const unload = (event: BeforeUnloadEvent) => {
      if (dirty.current) {
        event.preventDefault();
        event.returnValue = "";
      }
    };
    window.addEventListener("beforeunload", unload);
    window.addEventListener("popstate", back);
    node?.showModal();
    return () => {
      window.clearTimeout(push);
      window.removeEventListener("popstate", back);
      window.removeEventListener("beforeunload", unload);
      if (window.history.state?.ourspaceViewer === marker)
        window.history.back();
      historyMarker.current = null;
      node?.close();
      previous?.focus();
    };
  }, [close, mayLeave]);
  const dismiss = () => {
    if (!mayLeave()) return;
    if (
      historyMarker.current &&
      window.history.state?.ourspaceViewer === historyMarker.current
    )
      window.history.back();
    else close();
  };
  const move = async (step: number) => {
    if (!items[index + step] || !mayLeave()) return;
    checkRequest.current?.abort();
    const controller = new AbortController();
    checkRequest.current = controller;
    try {
      for (let i = index + step; items[i]; i += step) {
        const response = await fetch(`/api/media/detail/${items[i].id}`, {
          cache: "no-store",
          signal: controller.signal,
        });
        if (controller.signal.aborted) return;
        if (response.status === 401) return denied();
        if ([403, 404].includes(response.status)) continue;
        if (!response.ok) throw new Error();
        select(items[i].id);
        return;
      }
      setFullscreenError("Không còn media có thể xem theo hướng này.");
    } catch {
      if (!controller.signal.aborted) setFullscreenError("Chưa thể kiểm tra quyền xem. Hãy thử lại.");
    }
  };
  return (
    <dialog
      ref={dialog}
      className={styles.dialog}
      aria-label={item?.mimeType.startsWith("video/") ? "Xem video" : "Xem ảnh"}
      onCancel={(event) => {
        event.preventDefault();
        dismiss();
      }}
      onKeyDown={(event) => {
        if (suspended) return;
        const target = event.target as HTMLElement;
        if (
          target.closest("input, textarea, select") ||
          target.isContentEditable
        )
          return;
        if (event.key === "ArrowLeft") {
          event.preventDefault();
          move(-1);
        }
        if (event.key === "ArrowRight") {
          event.preventDefault();
          move(1);
        }
      }}
    >
      <button type="button" onClick={dismiss}>
        {item?.mimeType.startsWith("video/") ? "Đóng video" : "Đóng ảnh"}
      </button>
      {suspended && (
        <div>
          <p role="status">
            {checkError || "Đang kiểm tra lại quyền truy cập…"}
          </p>
          {checkError && (
            <button type="button" onClick={() => void recheck()}>
              Kiểm tra lại quyền
            </button>
          )}
        </div>
      )}
      <div hidden={suspended}>
        <div className={styles.controls}>
          <button type="button" disabled={index <= 0} onClick={() => move(-1)}>
            {item?.mimeType.startsWith("video/") ? "Media trước" : "Ảnh trước"}
          </button>
          <button
            type="button"
            disabled={index >= items.length - 1}
            onClick={() => move(1)}
          >
            {item?.mimeType.startsWith("video/") ? "Media tiếp" : "Ảnh tiếp"}
          </button>
          <button
            type="button"
            onClick={async () => {
              try {
                if (document.fullscreenElement) await document.exitFullscreen();
                else if (dialog.current?.requestFullscreen)
                  await dialog.current.requestFullscreen();
                else throw new Error();
              } catch {
                setFullscreenError(
                  "Trình duyệt không hỗ trợ chế độ toàn màn hình.",
                );
              }
            }}
          >
            Toàn màn hình
          </button>
        </div>
        {fullscreenError && <p role="status">{fullscreenError}</p>}
        {item && (
          <ImageView
            key={item.id}
            item={item}
            move={move}
            denied={denied}
            updated={updated}
            dirtyChanged={dirtyChanged}
          />
        )}
      </div>
    </dialog>
  );
}
