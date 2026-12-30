"use client";
/* eslint-disable @next/next/no-img-element */

import {
  useCallback,
  useEffect,
  useMemo,
  useRef,
  useState,
  type FormEvent,
} from "react";
import styles from "./gallery.module.css";
import Viewer from "../viewer/viewer";
import { usePreferences } from "@/modules/account-platform/features/preference-runtime";
import {
  timezones,
  defaultPreferences,
} from "@/modules/account-platform/profile/preferences";
import { describeUsage } from "../viewer/usage";
import UploaderFilter from "./uploader-filter";
import AlbumFilter from "../albums/filter";
import AlbumCreate from "../albums/create";
import AlbumEditor from "../albums/editor";
import AlbumLibrary from "../albums/library";
import MediaExportJobs from "../exports/jobs";

type Media = {
  id: string;
  title: string;
  mimeType: string;
  byteSize: number;
  createdAt: string;
  capturedAt?: string | null;
  accessRole?: string;
  canDownload?: boolean;
  timelineDate?: string | null;
  timelineMissing?: boolean;
};
type TimelineGrouping = "day" | "month" | "year";
type TimelineSortBasis = "memory" | "captured" | "uploaded" | "name" | "updated";
type TimelineGroup = { key: string; label: string; items: Media[] };

function groupByUploadDate(
  items: Media[],
  grouping: TimelineGrouping,
  sortBy: TimelineSortBasis,
): TimelineGroup[] {
  const labelOptions: Intl.DateTimeFormatOptions =
    grouping === "day"
      ? { weekday: "long", day: "numeric", month: "long", year: "numeric" }
      : grouping === "month"
        ? { month: "long", year: "numeric" }
        : { year: "numeric" };
  const labelFormatter = new Intl.DateTimeFormat("vi-VN", {
    timeZone: "UTC",
    ...labelOptions,
  });
  const groups = new Map<string, TimelineGroup>();

  for (const item of items) {
    if (item.timelineMissing || !item.timelineDate) {
      const key = "unknown";
      const group = groups.get(key);
      if (group) group.items.push(item);
      else
        groups.set(key, {
          key,
          label:
            sortBy === "memory"
              ? "Chưa gắn ngày kỷ niệm"
              : sortBy === "captured"
                ? "Chưa rõ ngày chụp"
                : "Chưa xác định ngày tải lên",
          items: [item],
        });
      continue;
    }

    const [year, month, day] = item.timelineDate.split("-");
    const key =
      grouping === "day"
        ? `${year}-${month}-${day}`
        : grouping === "month"
          ? `${year}-${month}`
          : year;
    const date = new Date(`${item.timelineDate}T12:00:00Z`);
    const group = groups.get(key);
    if (group) group.items.push(item);
    else
      groups.set(key, {
        key,
        label: labelFormatter.format(date),
        items: [item],
      });
  }
  return [...groups.values()];
}
type AlbumOrderCommand = {
  commandId: string;
  albumId: string;
  version: string;
  mediaIds: string[];
};
type FavoriteCommand = {
  commandId: string;
  favoriteVersion: string;
  favorited: boolean;
};
type TrashCommand = {
  commandId: string;
  version: string;
};
type AlbumChoice = { id: string; title: string; is_shared: boolean };
type AlbumDecision = "private" | "share_existing" | "shared_copy";
type AlbumAddCommand = {
  commandId: string;
  albumId: string;
  mode: AlbumDecision;
  sourceVersion: string | null;
};
type AlbumRemoveCommand = {
  commandId: string;
  albumId: string;
};
type TagBatchCommand = {
  commandId: string;
  spaceId: string | null;
  version: string;
  tags: string[];
};
type PendingTagBatch = {
  operation: "add" | "remove";
  tag: string;
  command: TagBatchCommand;
};

function Preview({ item }: { item: Media }) {
  const [failed, setFailed] = useState(false);
  if (
    failed ||
    !["image/jpeg", "image/png", "image/webp", "image/heic"].includes(
      item.mimeType,
    )
  ) {
    return <div className={styles.fallback}>Chưa có bản xem trước</div>;
  }
  // Native same-origin requests carry the session cookie; never send private images through an optimizer.
  return (
    <img
      className={styles.preview}
      src={`/api/media/preview/${item.id}`}
      alt={item.title}
      loading="lazy"
      decoding="async"
      referrerPolicy="no-referrer"
      onError={() => setFailed(true)}
    />
  );
}

export default function Gallery() {
  const { preferences, formatDateTime } = usePreferences();
  const [items, setItems] = useState<Media[]>([]);
  const [selected, setSelected] = useState<string | null>(null);
  const [selectionMode, setSelectionMode] = useState(false);
  const [selectedIds, setSelectedIds] = useState<string[]>([]);
  const [favoriteCommands, setFavoriteCommands] = useState<
    Record<string, FavoriteCommand>
  >({});
  const [trashCommands, setTrashCommands] = useState<
    Record<string, TrashCommand>
  >({});
  const [trashConfirmed, setTrashConfirmed] = useState(false);
  const [batchBusy, setBatchBusy] = useState(false);
  const [batchReport, setBatchReport] = useState("");
  const [albumChoices, setAlbumChoices] = useState<AlbumChoice[]>([]);
  const [albumChoiceCursor, setAlbumChoiceCursor] = useState<string | null>(
    null,
  );
  const [albumChoicesLoaded, setAlbumChoicesLoaded] = useState(false);
  const [albumChoicesBusy, setAlbumChoicesBusy] = useState(false);
  const [albumChoicesError, setAlbumChoicesError] = useState("");
  const [batchAlbumId, setBatchAlbumId] = useState("");
  const [batchAlbumMode, setBatchAlbumMode] =
    useState<AlbumDecision>("private");
  const [batchShareConfirmed, setBatchShareConfirmed] = useState(false);
  const [albumCommands, setAlbumCommands] = useState<
    Record<string, AlbumAddCommand>
  >({});
  const [batchRemoveAlbumId, setBatchRemoveAlbumId] = useState("");
  const [albumRemoveCommands, setAlbumRemoveCommands] = useState<
    Record<string, AlbumRemoveCommand>
  >({});
  const [batchTag, setBatchTag] = useState("");
  const [tagCommands, setTagCommands] = useState<
    Record<string, PendingTagBatch>
  >({});
  const [grouping, setGrouping] = useState<TimelineGrouping>("day");
  const [shared, setShared] = useState(false);
  const [sortBy, setSortBy] = useState<TimelineSortBasis>("uploaded");
  const [favorites, setFavorites] = useState(false);
  const [type, setType] = useState("");
  const [uploader, setUploader] = useState("");
  const [album, setAlbum] = useState("");
  const [libraryOpen, setLibraryOpen] = useState(false);
  const [albumRefresh, setAlbumRefresh] = useState(0);
  const [albumLocked, setAlbumLocked] = useState(false);
  const [albumOrderAccess, setAlbumOrderAccess] = useState<{
    canEdit: boolean;
    version: string;
  } | null>(null);
  const [orderPending, setOrderPending] = useState<AlbumOrderCommand | null>(
    null,
  );
  const [orderBusy, setOrderBusy] = useState(false);
  const [orderError, setOrderError] = useState("");
  const [orderMessage, setOrderMessage] = useState("");
  const [albumTrashed, setAlbumTrashed] = useState(false);
  const [smartYear, setSmartYear] = useState("");
  const [smartYearError, setSmartYearError] = useState("");
  const [textDraft, setTextDraft] = useState("");
  const [tagDraft, setTagDraft] = useState("");
  const [fromDraft, setFromDraft] = useState("");
  const [toDraft, setToDraft] = useState("");
  const [uploadFromDraft, setUploadFromDraft] = useState("");
  const [uploadToDraft, setUploadToDraft] = useState("");
  const [capturedFromDraft, setCapturedFromDraft] = useState("");
  const [capturedToDraft, setCapturedToDraft] = useState("");
  const [zoneOverride, setZoneOverride] = useState<string | null>(null);
  const zoneDraft = zoneOverride ?? preferences.timezone;
  const [filterError, setFilterError] = useState("");
  const [filters, setFilters] = useState({
    text: "",
    tag: "",
    from: "",
    to: "",
    uploadFrom: "",
    uploadTo: "",
    capturedFrom: "",
    capturedTo: "",
    zone: defaultPreferences.timezone,
  });
  const pendingFavoriteRemovals = useRef(new Set<string>());
  const updateItem = useCallback(
    (item: Media, favorited?: boolean) => {
      if (favorites && favorited !== undefined) {
        if (favorited) pendingFavoriteRemovals.current.delete(item.id);
        else pendingFavoriteRemovals.current.add(item.id);
      }
      setItems((previous) =>
        previous.map((old) => (old.id === item.id ? { ...old, ...item } : old)),
      );
    },
    [favorites],
  );
  const [cursor, setCursor] = useState<string | null>(null);
  const [busy, setBusy] = useState(true);
  const [error, setError] = useState("");
  const [ended, setEnded] = useState(false);
  const timelineSortBy: TimelineSortBasis = album ? "uploaded" : sortBy;
  const timelineGroups = useMemo(
    () =>
      album
        ? [{ key: "album-order", label: "Thứ tự riêng của album", items }]
        : timelineSortBy === "name"
          ? [{ key: "name", label: "Theo tên", items }]
          : groupByUploadDate(items, grouping, timelineSortBy),
    [album, items, grouping, timelineSortBy],
  );
  const request = useRef<AbortController | null>(null);
  const viewerDenied = useCallback(() => {
    setSelected(null);
    setItems([]);
    setCursor(null);
    setError(
      "Media không còn khả dụng hoặc phiên đăng nhập đã kết thúc. Hãy làm mới thư viện.",
    );
  }, []);

  const load = useCallback(
    async (after: string | null = null) => {
      request.current?.abort();
      const controller = new AbortController();
      request.current = controller;
      setBusy(true);
      setError("");
      setEnded(false);
      if (!after) {
        setSelected(null);
        setSelectionMode(false);
        setSelectedIds([]);
        setItems([]);
        setCursor(null);
      }
      try {
        const query = new URLSearchParams();
        query.set("sortBy", album ? "album" : sortBy);
        if (shared) query.set("shared", "true");
        if (after) query.set("after", after);
        if (favorites) query.set("favorites", "true");
        if (filters.text) query.set("q", filters.text);
        if (filters.tag) query.set("tag", filters.tag);
        if (filters.from) query.set("memoryFrom", filters.from);
        if (filters.to) query.set("memoryTo", filters.to);
        if (filters.uploadFrom) query.set("uploadedFrom", filters.uploadFrom);
        if (filters.uploadTo) query.set("uploadedTo", filters.uploadTo);
        query.set(
          "timezone",
          filters.uploadFrom || filters.uploadTo
            ? filters.zone
            : preferences.timezone,
        );
        if (filters.capturedFrom)
          query.set("capturedFrom", filters.capturedFrom);
        if (filters.capturedTo) query.set("capturedTo", filters.capturedTo);
        if (type) query.set("type", type);
        if (uploader) query.set("uploader", uploader);
        if (album) query.set("album", album);
        const response = await fetch(
          `/api/media/list${query.size ? `?${query}` : ""}`,
          {
            cache: "no-store",
            credentials: "same-origin",
            signal: controller.signal,
          },
        );
        if (controller.signal.aborted) return;
        if (response.status === 401 || response.status === 403) {
          setItems([]);
          setCursor(null);
          setEnded(true);
          setError("Phiên đăng nhập đã kết thúc. Vui lòng đăng nhập lại.");
          return;
        }
        if (!response.ok) throw new Error("list failed");
        const data = (await response.json()) as {
          media: Media[];
          nextCursor: string | null;
        };
        if (controller.signal.aborted) return;
        setItems((previous) =>
          after
            ? [
                ...previous,
                ...data.media.filter(
                  (item) => !previous.some((old) => old.id === item.id),
                ),
              ]
            : data.media,
        );
        setCursor(data.nextCursor);
      } catch {
        if (!controller.signal.aborted)
          setError("Không tải được thư viện. Vui lòng thử lại.");
      } finally {
        if (!controller.signal.aborted) setBusy(false);
      }
    },
    [favorites, shared, filters, type, uploader, album, sortBy, preferences.timezone],
  );
  const albumOrderEnabled =
    !!album &&
    albumOrderAccess?.canEdit === true &&
    !favorites &&
    !shared &&
    !type &&
    !uploader &&
    !filters.text &&
    !filters.tag &&
    !filters.from &&
    !filters.to &&
    !filters.uploadFrom &&
    !filters.uploadTo &&
    !filters.capturedFrom &&
    !filters.capturedTo &&
    !albumTrashed &&
    !albumLocked;
  const orderLocked = orderBusy || !!orderPending;
  const albumActionLocked = albumLocked || orderLocked;
  const orderFilteredMessage =
    !!album &&
    albumOrderAccess?.canEdit === true &&
    (favorites ||
      shared ||
      !!type ||
      !!uploader ||
      !!filters.text ||
      !!filters.tag ||
      !!filters.from ||
      !!filters.to ||
      !!filters.uploadFrom ||
      !!filters.uploadTo ||
      !!filters.capturedFrom ||
      !!filters.capturedTo);

  const readAlbumOrder = useCallback(async (albumId: string) => {
    const media: Media[] = [];
    const seen = new Set<string>();
    let after: string | null = null;
    const cursors = new Set<string>();
    for (;;) {
      const query = new URLSearchParams({ album: albumId, sortBy: "album" });
      if (after) query.set("after", after);
      const response = await fetch(`/api/media/list?${query}`, {
        cache: "no-store",
        credentials: "same-origin",
      });
      if (!response.ok) {
        if (response.status === 401 || response.status === 403)
          throw new Error("Phiên đăng nhập hoặc quyền album đã hết hạn.");
        throw new Error("Không tải đủ media đọc được trong album.");
      }
      const data = (await response.json()) as {
        media: Media[];
        nextCursor: string | null;
      };
      for (const item of data.media) {
        if (seen.has(item.id))
          throw new Error("Danh sách album vừa thay đổi. Hãy tải lại album.");
        seen.add(item.id);
        media.push(item);
      }
      if (media.length > 20_000)
        throw new Error(
          "Album có quá nhiều media để sắp xếp trong một thao tác an toàn.",
        );
      if (!data.nextCursor) break;
      if (cursors.has(data.nextCursor))
        throw new Error("Không thể tiếp tục tải thứ tự album.");
      cursors.add(data.nextCursor);
      after = data.nextCursor;
    }
    return media;
  }, []);

  const submitAlbumOrder = useCallback(
    async (command: AlbumOrderCommand) => {
      setOrderBusy(true);
      setOrderError("");
      setOrderMessage("");
      try {
        if (
          new TextEncoder().encode(JSON.stringify(command)).byteLength > 900_000
        ) {
          setOrderPending(null);
          setOrderError(
            "Thứ tự album quá lớn cho một yêu cầu an toàn. Album cần được chia nhỏ trước khi sắp xếp.",
          );
          return;
        }
        const response = await fetch("/api/media/album/media", {
          method: "PATCH",
          credentials: "same-origin",
          cache: "no-store",
          headers: { "Content-Type": "application/json" },
          body: JSON.stringify(command),
        });
        if (response.status === 409) {
          setOrderPending(null);
          setOrderError(
            "Album đã thay đổi trong lúc sắp xếp. Đã tải lại thứ tự; hãy thử thao tác lại.",
          );
          setAlbumRefresh((value) => value + 1);
          void load();
          return;
        }
        if ([400, 401, 403, 404].includes(response.status)) {
          setOrderPending(null);
          setOrderError(
            response.status === 400
              ? "Yêu cầu sắp xếp không còn hợp lệ. Hãy tải lại album."
              : "Không còn quyền sắp xếp album. Hãy tải lại album.",
          );
          setAlbumRefresh((value) => value + 1);
          return;
        }
        if (!response.ok) throw new Error("uncertain");
        const result = (await response.json()) as { id: string };
        if (result.id !== command.albumId) throw new Error("uncertain");
        setOrderPending(null);
        setOrderMessage("Đã cập nhật thứ tự media trong album.");
        setAlbumRefresh((value) => value + 1);
        await load();
      } catch {
        setOrderError(
          "Chưa xác nhận được kết quả. Thử lại sẽ gửi đúng yêu cầu cũ.",
        );
      } finally {
        setOrderBusy(false);
      }
    },
    [load],
  );

  const moveAlbumMedia = useCallback(
    async (mediaId: string, direction: -1 | 1) => {
      if (orderBusy || orderPending || !album || !albumOrderAccess?.canEdit)
        return;
      setOrderError("");
      setOrderMessage("");
      setOrderBusy(true);
      try {
        const allMedia = await readAlbumOrder(album);
        const from = allMedia.findIndex((item) => item.id === mediaId);
        const to = from + direction;
        if (from < 0 || to < 0 || to >= allMedia.length)
          throw new Error("Media không còn trong album hoặc đã ở vị trí cuối.");
        const mediaIds = allMedia.map((item) => item.id);
        [mediaIds[from], mediaIds[to]] = [mediaIds[to], mediaIds[from]];
        const command = {
          commandId: crypto.randomUUID(),
          albumId: album,
          version: albumOrderAccess.version,
          mediaIds,
        };
        setOrderPending(command);
        await submitAlbumOrder(command);
      } catch (error) {
        setOrderError(
          error instanceof Error
            ? error.message
            : "Không thể tải thứ tự album. Vui lòng thử lại.",
        );
      } finally {
        setOrderBusy(false);
      }
    },
    [
      album,
      albumOrderAccess,
      orderBusy,
      orderPending,
      readAlbumOrder,
      submitAlbumOrder,
    ],
  );

  const toggleSelected = useCallback((mediaId: string) => {
    setSelectionMode(true);
    setSelectedIds((current) =>
      current.includes(mediaId)
        ? current.filter((id) => id !== mediaId)
        : [...current, mediaId],
    );
    setBatchReport("");
  }, []);

  const selectAllResults = useCallback(async () => {
    if (batchBusy || items.length === 0) return;
    setBatchBusy(true);
    setBatchReport("");
    const ids: string[] = [];
    const seenIds = new Set<string>();
    const seenCursors = new Set<string>();
    let after: string | null = null;
    try {
      for (;;) {
        const query = new URLSearchParams();
        query.set("sortBy", album ? "album" : sortBy);
        if (shared) query.set("shared", "true");
        if (after) query.set("after", after);
        if (favorites) query.set("favorites", "true");
        if (filters.text) query.set("q", filters.text);
        if (filters.tag) query.set("tag", filters.tag);
        if (filters.from) query.set("memoryFrom", filters.from);
        if (filters.to) query.set("memoryTo", filters.to);
        if (filters.uploadFrom) query.set("uploadedFrom", filters.uploadFrom);
        if (filters.uploadTo) query.set("uploadedTo", filters.uploadTo);
        query.set(
          "timezone",
          filters.uploadFrom || filters.uploadTo
            ? filters.zone
            : preferences.timezone,
        );
        if (filters.capturedFrom)
          query.set("capturedFrom", filters.capturedFrom);
        if (filters.capturedTo) query.set("capturedTo", filters.capturedTo);
        if (type) query.set("type", type);
        if (uploader) query.set("uploader", uploader);
        if (album) query.set("album", album);
        const response = await fetch("/api/media/list?" + query.toString(), {
          cache: "no-store",
          credentials: "same-origin",
          signal: AbortSignal.timeout(15_000),
        });
        if (!response.ok) throw new Error("gallery page unavailable");
        const data = (await response.json()) as {
          media: Media[];
          nextCursor: string | null;
        };
        for (const item of data.media) {
          if (seenIds.has(item.id))
            throw new Error("gallery changed while loading pages");
          seenIds.add(item.id);
          ids.push(item.id);
        }
        if (!data.nextCursor) break;
        if (seenCursors.has(data.nextCursor))
          throw new Error("gallery pagination cursor repeated");
        seenCursors.add(data.nextCursor);
        after = data.nextCursor;
      }
      setSelectedIds((current) => [...new Set([...current, ...ids])]);
      setBatchReport(
        "Đã chọn " + ids.length + " media trong toàn bộ kết quả hiện tại.",
      );
    } catch {
      setBatchReport(
        "Không tải được toàn bộ các trang trong kết quả. Lựa chọn hiện tại được giữ nguyên; hãy thử lại.",
      );
    } finally {
      setBatchBusy(false);
    }
  }, [
    album,
    batchBusy,
    favorites,
    filters,
    items.length,
    preferences.timezone,
    shared,
    sortBy,
    type,
    uploader,
  ]);

  const runFavoriteBatch = useCallback(
    async (favorited: boolean) => {
      if (batchBusy || selectedIds.length === 0) return;
      setBatchBusy(true);
      setBatchReport("");
      const failures: string[] = [];
      const successes: string[] = [];
      const nextCommands = { ...favoriteCommands };
      for (const id of selectedIds) {
        try {
          let command = nextCommands[id];
          if (!command || command.favorited !== favorited) {
            const detail = await fetch(`/api/media/detail/${id}`, {
              cache: "no-store",
              credentials: "same-origin",
            });
            if (!detail.ok) throw new Error("unavailable");
            const data = (await detail.json()) as {
              media: { favorite: { favorited: boolean; version: string } };
            };
            command = {
              commandId: crypto.randomUUID(),
              favoriteVersion: data.media.favorite.version,
              favorited,
            };
            nextCommands[id] = command;
            setFavoriteCommands({ ...nextCommands });
            if (data.media.favorite.favorited === favorited) {
              delete nextCommands[id];
              successes.push(id);
              continue;
            }
          }
          const response = await fetch(`/api/media/detail/${id}`, {
            method: "PATCH",
            credentials: "same-origin",
            headers: { "Content-Type": "application/json" },
            body: JSON.stringify(command),
          });
          if (response.status === 409) {
            delete nextCommands[id];
            throw new Error("conflict");
          }
          if (!response.ok) throw new Error("update failed");
          delete nextCommands[id];
          successes.push(id);
        } catch {
          failures.push(id);
        }
      }
      setFavoriteCommands(nextCommands);
      if (favorites && !favorited && successes.length) {
        const removed = new Set(successes);
        setItems((current) => current.filter((item) => !removed.has(item.id)));
      }
      setSelectedIds(failures);
      setSelectionMode(failures.length > 0);
      const failedNames = failures
        .map((id) => items.find((item) => item.id === id)?.title ?? id)
        .join(", ");
      setBatchReport(
        failures.length
          ? `Đã cập nhật ${successes.length} media; ${failures.length} media chưa cập nhật: ${failedNames}. Chọn thao tác lại để thử các mục còn lỗi.`
          : `Đã cập nhật yêu thích cho ${successes.length} media.`,
      );
      setBatchBusy(false);
    },
    [batchBusy, favoriteCommands, favorites, items, selectedIds],
  );
  const runTrashBatch = useCallback(async () => {
    if (batchBusy || selectedIds.length === 0 || !trashConfirmed) return;
    setBatchBusy(true);
    setBatchReport("");
    const nextCommands = { ...trashCommands };
    const successes = new Set<string>();
    const failures = new Set<string>();

    for (let offset = 0; offset < selectedIds.length; offset += 50) {
      const pending: Array<{ mediaId: string; command: TrashCommand }> = [];
      const chunk = selectedIds.slice(offset, offset + 50);
      for (const mediaId of chunk) {
        try {
          let command = nextCommands[mediaId];
          if (!command) {
            const response = await fetch(`/api/media/detail/${mediaId}`, {
              cache: "no-store",
              credentials: "same-origin",
            });
            if (!response.ok) throw new Error("media unavailable");
            const data = (await response.json()) as {
              media: { version: string; title: string };
              usageTypes: string[];
            };
            if (data.usageTypes.length && !window.confirm(
              `“${data.media.title}” đang dùng trong ${describeUsage(data.usageTypes)}. Chuyển vào Thùng rác sẽ làm mất quyền xem ảnh ở đó. Nội dung liên kết vẫn được giữ. Tiếp tục?`,
            )) {
              failures.add(mediaId);
              continue;
            }
            command = {
              commandId: crypto.randomUUID(),
              version: data.media.version,
            };
            nextCommands[mediaId] = command;
            setTrashCommands({ ...nextCommands });
          }
          pending.push({ mediaId, command });
        } catch {
          failures.add(mediaId);
        }
      }
      if (pending.length === 0) continue;

      try {
        const response = await fetch("/api/media/trash", {
          method: "POST",
          credentials: "same-origin",
          headers: { "Content-Type": "application/json" },
          body: JSON.stringify({
            items: pending.map(({ mediaId, command }) => ({
              commandId: command.commandId,
              mediaId,
              version: command.version,
              confirmed: true,
            })),
          }),
        });
        if (!response.ok) throw new Error("trash batch failed");
        const result = (await response.json()) as {
          items: Array<{ mediaId: string; id?: string; error?: string }>;
        };
        const received = new Set<string>();
        for (const item of result.items) {
          received.add(item.mediaId);
          if (item.id) {
            successes.add(item.mediaId);
            delete nextCommands[item.mediaId];
          } else {
            failures.add(item.mediaId);
            if (item.error === "conflict") delete nextCommands[item.mediaId];
          }
        }
        for (const item of pending) {
          if (!received.has(item.mediaId)) failures.add(item.mediaId);
        }
      } catch {
        for (const item of pending) failures.add(item.mediaId);
      }
    }

    const failedIds = [...failures].filter((id) => !successes.has(id));
    setTrashCommands(nextCommands);
    setItems((current) => current.filter((item) => !successes.has(item.id)));
    setSelectedIds(failedIds);
    setSelectionMode(failedIds.length > 0);
    setTrashConfirmed(false);
    const failedNames = failedIds
      .map((id) => items.find((item) => item.id === id)?.title ?? id)
      .join(", ");
    setBatchReport(
      failedIds.length
        ? `Đã chuyển ${successes.size} media vào Thùng rác; ${failedIds.length} media chưa chuyển: ${failedNames}. Xác nhận lại để thử các mục còn lỗi.`
        : `Đã chuyển ${successes.size} media vào Thùng rác. Bạn có thể khôi phục trong 30 ngày.`,
    );
    setBatchBusy(false);
  }, [batchBusy, items, selectedIds, trashCommands, trashConfirmed]);
  const loadAlbumChoices = useCallback(async (after: string | null = null) => {
    setAlbumChoicesBusy(true);
    setAlbumChoicesError("");
    try {
      const response = await fetch(
        `/api/media/album?editable=true${after ? `&after=${encodeURIComponent(after)}` : ""}`,
        { cache: "no-store", credentials: "same-origin" },
      );
      if (!response.ok) throw new Error("album list unavailable");
      const data = (await response.json()) as {
        albums: AlbumChoice[];
        nextCursor: string | null;
      };
      setAlbumChoices((previous) =>
        after
          ? [
              ...previous,
              ...data.albums.filter(
                (candidate) =>
                  !previous.some((item) => item.id === candidate.id),
              ),
            ]
          : data.albums,
      );
      setAlbumChoiceCursor(data.nextCursor);
      setAlbumChoicesLoaded(true);
    } catch {
      setAlbumChoicesError("Không tải được album có quyền chỉnh sửa.");
    } finally {
      setAlbumChoicesBusy(false);
    }
  }, []);

  const runAlbumBatch = useCallback(async () => {
    const target = albumChoices.find((item) => item.id === batchAlbumId);
    if (
      batchBusy ||
      !target ||
      selectedIds.length === 0 ||
      (target.is_shared && batchAlbumMode !== "private" && !batchShareConfirmed)
    )
      return;
    setBatchBusy(true);
    setBatchReport("");
    const failures: string[] = [];
    const successes: string[] = [];
    const nextCommands = { ...albumCommands };
    for (const id of selectedIds) {
      try {
        let command = nextCommands[id];
        if (
          !command ||
          command.albumId !== target.id ||
          command.mode !== batchAlbumMode
        ) {
          let sourceVersion: string | null = null;
          if (batchAlbumMode !== "private") {
            const detail = await fetch(`/api/media/detail/${id}`, {
              cache: "no-store",
              credentials: "same-origin",
            });
            if (!detail.ok) throw new Error("media unavailable");
            const data = (await detail.json()) as {
              media: { sharingVersion: string | null };
            };
            if (!data.media.sharingVersion)
              throw new Error("sharing requires an editable source");
            sourceVersion = data.media.sharingVersion;
          }
          command = {
            commandId: crypto.randomUUID(),
            albumId: target.id,
            mode: batchAlbumMode,
            sourceVersion,
          };
          nextCommands[id] = command;
          setAlbumCommands({ ...nextCommands });
        }
        const response = await fetch("/api/media/album/media", {
          method: "POST",
          credentials: "same-origin",
          headers: { "Content-Type": "application/json" },
          body: JSON.stringify({
            commandId: command.commandId,
            albumId: command.albumId,
            mediaId: id,
            mode: command.mode,
            sourceVersion: command.sourceVersion,
            confirmed: true,
          }),
        });
        if (response.status === 409) {
          delete nextCommands[id];
          throw new Error("album or source changed");
        }
        if (!response.ok) throw new Error("album membership failed");
        delete nextCommands[id];
        successes.push(id);
      } catch {
        failures.push(id);
      }
    }
    setAlbumCommands(nextCommands);
    setSelectedIds(failures);
    setSelectionMode(failures.length > 0);
    const failedNames = failures
      .map((id) => items.find((item) => item.id === id)?.title ?? id)
      .join(", ");
    setBatchReport(
      failures.length
        ? `Đã thêm ${successes.length} media; ${failures.length} media chưa thêm vào album: ${failedNames}. Thử lại để xử lý các mục còn lỗi.`
        : `Đã thêm ${successes.length} media vào album “${target.title}”.`,
    );
    setBatchBusy(false);
  }, [
    albumChoices,
    albumCommands,
    batchAlbumId,
    batchAlbumMode,
    batchBusy,
    batchShareConfirmed,
    items,
    selectedIds,
  ]);

  const runAlbumRemoveBatch = useCallback(async () => {
    const target = albumChoices.find((item) => item.id === batchRemoveAlbumId);
    if (batchBusy || !target || selectedIds.length === 0) return;
    setBatchBusy(true);
    setBatchReport("");
    const failures: string[] = [];
    const successes: string[] = [];
    const nextCommands = { ...albumRemoveCommands };
    for (const id of selectedIds) {
      try {
        let command = nextCommands[id];
        if (!command || command.albumId !== target.id) {
          command = { commandId: crypto.randomUUID(), albumId: target.id };
          nextCommands[id] = command;
          setAlbumRemoveCommands({ ...nextCommands });
        }
        const response = await fetch("/api/media/album/media", {
          method: "DELETE",
          credentials: "same-origin",
          cache: "no-store",
          headers: { "Content-Type": "application/json" },
          body: JSON.stringify({
            commandId: command.commandId,
            albumId: command.albumId,
            mediaId: id,
          }),
        });
        if (response.status === 409) {
          delete nextCommands[id];
          throw new Error("album or media changed");
        }
        if (!response.ok) throw new Error("album membership removal failed");
        delete nextCommands[id];
        successes.push(id);
      } catch {
        failures.push(id);
      }
    }
    setAlbumRemoveCommands(nextCommands);
    setSelectedIds(failures);
    setSelectionMode(failures.length > 0);
    const failedNames = failures
      .map((id) => items.find((item) => item.id === id)?.title ?? id)
      .join(", ");
    setBatchReport(
      failures.length
        ? "Đã gỡ " +
            successes.length +
            " media; " +
            failures.length +
            " media chưa gỡ khỏi album: " +
            failedNames +
            ". Thử lại để xử lý các mục còn lỗi."
        : "Đã gỡ " +
            successes.length +
            " media khỏi album “" +
            target.title +
            "”. Media gốc và các album khác được giữ nguyên.",
    );
    setBatchBusy(false);
  }, [
    albumChoices,
    albumRemoveCommands,
    batchBusy,
    batchRemoveAlbumId,
    items,
    selectedIds,
  ]);

  const runTagBatch = useCallback(
    async (operation: "add" | "remove") => {
      const tag = batchTag.trim();
      if (batchBusy || !tag || selectedIds.length === 0) return;
      setBatchBusy(true);
      setBatchReport("");
      const failures: string[] = [];
      const successes: string[] = [];
      const nextCommands = { ...tagCommands };
      for (const id of selectedIds) {
        try {
          let pending = nextCommands[id];
          if (
            !pending ||
            pending.operation !== operation ||
            pending.tag !== tag
          ) {
            const detail = await fetch(`/api/media/detail/${id}`, {
              cache: "no-store",
              credentials: "same-origin",
            });
            if (!detail.ok) throw new Error("media unavailable");
            const data = (await detail.json()) as {
              media: {
                version: string;
                edit: { spaceId: string | null } | null;
                tags: { id: string; value: string }[];
              };
            };
            if (!data.media.edit) throw new Error("media is not editable");
            const currentTags = data.media.tags.map((value) => value.value);
            const tagSet = new Set(currentTags);
            if (operation === "add") tagSet.add(tag);
            else tagSet.delete(tag);
            const nextTags = [...tagSet];
            if (
              nextTags.length === currentTags.length &&
              nextTags.every((value) => currentTags.includes(value))
            ) {
              delete nextCommands[id];
              successes.push(id);
              continue;
            }
            pending = {
              operation,
              tag,
              command: {
                commandId: crypto.randomUUID(),
                spaceId: data.media.edit.spaceId,
                version: data.media.version,
                tags: nextTags,
              },
            };
            nextCommands[id] = pending;
            setTagCommands({ ...nextCommands });
          }
          const response = await fetch(`/api/media/detail/${id}`, {
            method: "PATCH",
            credentials: "same-origin",
            headers: { "Content-Type": "application/json" },
            body: JSON.stringify(pending.command),
          });
          if (response.status === 409) {
            delete nextCommands[id];
            throw new Error("media changed");
          }
          if (!response.ok) throw new Error("tag update failed");
          delete nextCommands[id];
          successes.push(id);
        } catch {
          failures.push(id);
        }
      }
      setTagCommands(nextCommands);
      setSelectedIds(failures);
      setSelectionMode(failures.length > 0);
      const failedNames = failures
        .map((id) => items.find((item) => item.id === id)?.title ?? id)
        .join(", ");
      setBatchReport(
        failures.length
          ? `Đã ${operation === "add" ? "gắn" : "bỏ"} nhãn “${tag}” cho ${successes.length} media; ${failures.length} media chưa cập nhật: ${failedNames}. Thử lại để xử lý các mục còn lỗi.`
          : `Đã ${operation === "add" ? "gắn" : "bỏ"} nhãn “${tag}” cho ${successes.length} media.`,
      );
      setBatchBusy(false);
    },
    [batchBusy, batchTag, items, selectedIds, tagCommands],
  );

  useEffect(() => {
    if (!orderPending) return;
    const unload = (event: BeforeUnloadEvent) => {
      event.preventDefault();
      event.returnValue = "";
    };
    const click = (event: MouseEvent) => {
      if (
        event.target instanceof Element &&
        event.target.closest("a[href]") &&
        !window.confirm(
          "Sắp xếp album chưa được xác nhận. Rời trang sẽ bỏ khả năng thử lại đúng yêu cầu cũ.",
        )
      ) {
        event.preventDefault();
        event.stopPropagation();
      }
    };
    window.addEventListener("beforeunload", unload);
    document.addEventListener("click", click, true);
    return () => {
      window.removeEventListener("beforeunload", unload);
      document.removeEventListener("click", click, true);
    };
  }, [orderPending]);
  const closeViewer = useCallback(() => {
    setSelected(null);
    const removedFavorites = pendingFavoriteRemovals.current;
    if (favorites && removedFavorites.size) {
      const removedIds = new Set(removedFavorites);
      removedFavorites.clear();
      setItems((previous) =>
        previous.filter((item) => !removedIds.has(item.id)),
      );
      return;
    }
    if (
      favorites ||
      filters.text ||
      filters.tag ||
      filters.from ||
      filters.to ||
      filters.uploadFrom ||
      filters.uploadTo ||
      filters.capturedFrom ||
      filters.capturedTo ||
      type ||
      uploader ||
      album
    )
      void load();
  }, [favorites, filters, type, uploader, album, load]);

  useEffect(() => {
    const initialLoad = window.setTimeout(() => void load(), 0);
    return () => {
      window.clearTimeout(initialLoad);
      request.current?.abort();
    };
  }, [load]);
  useEffect(() => {
    const visibility = () => {
      if (selected) return; // Viewer masks and revalidates itself without losing the draft.
      if (document.visibilityState === "hidden") {
        request.current?.abort();
        setSelected(null);
        setItems([]);
        setCursor(null);
        setBusy(true);
      } else void load();
    };
    window.addEventListener("pageshow", visibility);
    document.addEventListener("visibilitychange", visibility);
    return () => {
      window.removeEventListener("pageshow", visibility);
      document.removeEventListener("visibilitychange", visibility);
    };
  }, [load, selected]);

  function clearGalleryFiltersForSmartCollection() {
    setSelected(null);
    setTextDraft("");
    setTagDraft("");
    setFromDraft("");
    setToDraft("");
    setUploadFromDraft("");
    setUploadToDraft("");
    setCapturedFromDraft("");
    setCapturedToDraft("");
    setZoneOverride(null);
    setFilterError("");
    setSmartYearError("");
    setFilters({
      text: "",
      tag: "",
      from: "",
      to: "",
      uploadFrom: "",
      uploadTo: "",
      capturedFrom: "",
      capturedTo: "",
      zone: preferences.timezone,
    });
    setShared(false);
    setFavorites(false);
    setType("");
    setUploader("");
    setAlbum("");
  }

  function openSmartYear(event: FormEvent<HTMLFormElement>) {
    event.preventDefault();
    if (!/^[0-9]{1,4}$/.test(smartYear)) {
      setSmartYearError("Nhập năm từ 1 đến 9999.");
      return;
    }
    const yearNumber = Number(smartYear);
    if (!Number.isInteger(yearNumber) || yearNumber < 1 || yearNumber > 9999) {
      setSmartYearError("Nhập năm từ 1 đến 9999.");
      return;
    }
    const year = String(yearNumber).padStart(4, "0");
    clearGalleryFiltersForSmartCollection();
    setSmartYearError("");
    setFilters({
      text: "",
      tag: "",
      from: "",
      to: "",
      uploadFrom: `${year}-01-01`,
      uploadTo: `${year}-12-31`,
      capturedFrom: "",
      capturedTo: "",
      zone: preferences.timezone,
    });
  }

  return (
    <section aria-label="Thư viện media" aria-busy={busy}>
      {!album && <MediaExportJobs library />}
      <section
        aria-labelledby="smart-collections-heading"
        className={styles.smartCollections}
      >
        <h2 id="smart-collections-heading">Bộ sưu tập thông minh</h2>
        <p>
          Kết quả được tính lại theo media bạn có quyền xem. Các bộ sưu tập
          không tạo bản sao và không thay đổi quyền ảnh gốc.
        </p>
        <div className={styles.smartCollectionActions}>
          <button
            type="button"
            aria-pressed={favorites && !type && !album && !uploader}
            disabled={!!selected || orderLocked || batchBusy}
            onClick={() => {
              clearGalleryFiltersForSmartCollection();
              setSmartYear("");
              setFavorites(true);
            }}
          >
            Yêu thích
          </button>
          <button
            type="button"
            aria-pressed={type === "photo" && !favorites && !album && !uploader}
            disabled={!!selected || orderLocked || batchBusy}
            onClick={() => {
              clearGalleryFiltersForSmartCollection();
              setSmartYear("");
              setType("photo");
            }}
          >
            Ảnh
          </button>
          <button
            type="button"
            aria-pressed={type === "video" && !favorites && !album && !uploader}
            disabled={!!selected || orderLocked || batchBusy}
            onClick={() => {
              clearGalleryFiltersForSmartCollection();
              setSmartYear("");
              setType("video");
            }}
          >
            Video
          </button>
        </div>
        <form onSubmit={openSmartYear}>
          <label>
            Năm tải lên
            <input
              type="number"
              min="1"
              max="9999"
              step="1"
              inputMode="numeric"
              value={smartYear}
              disabled={!!selected || orderLocked || batchBusy}
              onChange={(event) => {
                setSmartYear(event.target.value);
                setSmartYearError("");
              }}
            />
          </label>
          <button
            type="submit"
            disabled={!!selected || orderLocked || batchBusy}
          >
            Mở bộ sưu tập năm tải lên
          </button>
        </form>
        <p>
          Năm được tính theo ngày tải lên và múi giờ tài khoản; không suy đoán
          ngày chụp của ảnh.
        </p>
        {smartYearError && <p role="alert">{smartYearError}</p>}
      </section>
      <form
        onSubmit={(event) => {
          event.preventDefault();
          if (fromDraft && toDraft && fromDraft > toDraft) {
            setFilterError("Ngày bắt đầu không được sau ngày kết thúc.");
            return;
          }
          if (
            uploadFromDraft &&
            uploadToDraft &&
            uploadFromDraft > uploadToDraft
          ) {
            setFilterError(
              "Ngày tải lên bắt đầu không được sau ngày kết thúc.",
            );
            return;
          }
          if (
            capturedFromDraft &&
            capturedToDraft &&
            capturedFromDraft > capturedToDraft
          ) {
            setFilterError("Ngày chụp bắt đầu không được sau ngày kết thúc.");
            return;
          }
          setFilterError("");
          setFilters({
            text: textDraft.trim(),
            tag: tagDraft.trim(),
            from: fromDraft,
            to: toDraft,
            uploadFrom: uploadFromDraft,
            uploadTo: uploadToDraft,
            capturedFrom: capturedFromDraft,
            capturedTo: capturedToDraft,
            zone: zoneDraft,
          });
        }}
      >
        <fieldset disabled={!!selected || batchBusy}>
          <legend>Tìm kiếm media</legend>
          <p>
            Tìm trong tiêu đề, mô tả và nhãn. Các điều kiện được kết hợp với
            nhau.
          </p>
          <label>
            Từ khóa
            <input
              value={textDraft}
              onChange={(event) => setTextDraft(event.target.value)}
            />
          </label>
          <label>
            Nhãn chính xác
            <input
              value={tagDraft}
              onChange={(event) => setTagDraft(event.target.value)}
            />
          </label>
          <p>
            Khoảng ngày kỷ niệm bao gồm cả hai mốc. Media chưa đặt ngày kỷ niệm
            sẽ không khớp.
          </p>
          <label>
            Ngày kỷ niệm từ
            <input
              type="date"
              min="0001-01-01"
              max="9999-12-31"
              value={fromDraft}
              onChange={(event) => setFromDraft(event.target.value)}
            />
          </label>
          <label>
            Ngày kỷ niệm đến
            <input
              type="date"
              min="0001-01-01"
              max="9999-12-31"
              value={toDraft}
              onChange={(event) => setToDraft(event.target.value)}
            />
          </label>
          <p>
            Ngày chụp lấy từ DateTimeOriginal trong ảnh. Ảnh thiếu metadata sẽ
            không khớp; bộ lọc dùng ngày được ghi trong EXIF và không tự đoán
            múi giờ nếu file không lưu offset.
          </p>
          <label>
            Ngày chụp từ
            <input
              type="date"
              min="0001-01-01"
              max="9999-12-31"
              value={capturedFromDraft}
              onChange={(event) => setCapturedFromDraft(event.target.value)}
            />
          </label>
          <label>
            Ngày chụp đến
            <input
              type="date"
              min="0001-01-01"
              max="9999-12-31"
              value={capturedToDraft}
              onChange={(event) => setCapturedToDraft(event.target.value)}
            />
          </label>
          <p>
            Ngày tải lên được tính theo múi giờ đã chọn, độc lập với ngày kỷ
            niệm.
          </p>
          <label>
            Ngày tải lên từ
            <input
              type="date"
              min="0001-01-01"
              max="9999-12-31"
              value={uploadFromDraft}
              onChange={(event) => setUploadFromDraft(event.target.value)}
            />
          </label>
          <label>
            Ngày tải lên đến
            <input
              type="date"
              min="0001-01-01"
              max="9999-12-31"
              value={uploadToDraft}
              onChange={(event) => setUploadToDraft(event.target.value)}
            />
          </label>
          <label>
            Múi giờ ngày tải lên
            <select
              aria-label="Múi giờ ngày tải lên"
              value={zoneDraft}
              onChange={(event) => setZoneOverride(event.target.value)}
            >
              {[...new Set([...timezones, preferences.timezone])].map(
                (zone) => (
                  <option key={zone} value={zone}>
                    {zone}
                  </option>
                ),
              )}
            </select>
          </label>
          {filters.uploadFrom && (
            <button
              type="button"
              onClick={() => {
                setUploadFromDraft("");
                setFilterError("");
                setFilters((previous) => ({ ...previous, uploadFrom: "" }));
              }}
            >
              Xóa ngày tải lên bắt đầu
            </button>
          )}
          {filters.uploadTo && (
            <button
              type="button"
              onClick={() => {
                setUploadToDraft("");
                setFilterError("");
                setFilters((previous) => ({ ...previous, uploadTo: "" }));
              }}
            >
              Xóa ngày tải lên kết thúc
            </button>
          )}
          {filters.capturedFrom && (
            <button
              type="button"
              onClick={() => {
                setCapturedFromDraft("");
                setFilterError("");
                setFilters((previous) => ({ ...previous, capturedFrom: "" }));
              }}
            >
              Xóa ngày chụp bắt đầu
            </button>
          )}
          {filters.capturedTo && (
            <button
              type="button"
              onClick={() => {
                setCapturedToDraft("");
                setFilterError("");
                setFilters((previous) => ({ ...previous, capturedTo: "" }));
              }}
            >
              Xóa ngày chụp kết thúc
            </button>
          )}
          {filterError && <p role="alert">{filterError}</p>}
          <button type="submit">Áp dụng tìm kiếm</button>
          {filters.from && (
            <button
              type="button"
              onClick={() => {
                setFromDraft("");
                setFilterError("");
                setFilters((previous) => ({ ...previous, from: "" }));
              }}
            >
              Xóa ngày bắt đầu
            </button>
          )}
          {filters.to && (
            <button
              type="button"
              onClick={() => {
                setToDraft("");
                setFilterError("");
                setFilters((previous) => ({ ...previous, to: "" }));
              }}
            >
              Xóa ngày kết thúc
            </button>
          )}
          {filters.text && (
            <button
              type="button"
              onClick={() => {
                setTextDraft("");
                setFilters((previous) => ({ ...previous, text: "" }));
              }}
            >
              Xóa từ khóa
            </button>
          )}
          {filters.tag && (
            <button
              type="button"
              onClick={() => {
                setTagDraft("");
                setFilters((previous) => ({ ...previous, tag: "" }));
              }}
            >
              Xóa lọc nhãn
            </button>
          )}
          <button
            type="button"
            disabled={albumActionLocked}
            onClick={() => {
              setTextDraft("");
              setTagDraft("");
              setFromDraft("");
              setToDraft("");
              setFilterError("");
              setUploadFromDraft("");
              setUploadToDraft("");
              setCapturedFromDraft("");
              setCapturedToDraft("");
              setZoneOverride(null);
              setFilters({
                text: "",
                tag: "",
                from: "",
                to: "",
                uploadFrom: "",
                uploadTo: "",
                capturedFrom: "",
                capturedTo: "",
                zone: preferences.timezone,
              });
              setShared(false);
              setFavorites(false);
              setType("");
              setUploader("");
              setAlbum("");
            }}
          >
            Xóa tất cả bộ lọc
          </button>
        </fieldset>
      </form>
      <AlbumCreate
        disabled={!!selected || albumActionLocked || batchBusy}
        created={(id) => {
          setAlbum(id);
          setAlbumRefresh((value) => value + 1);
        }}
      />
      <button
        type="button"
        aria-expanded={libraryOpen}
        onClick={() => setLibraryOpen((value) => !value)}
      >
        {libraryOpen ? "Đóng thư viện album" : "Mở thư viện album"}
      </button>
      {libraryOpen && (
        <AlbumLibrary
          key={`library-${albumRefresh}`}
          disabled={!!selected || albumActionLocked || batchBusy}
          open={(id) => {
            setAlbum(id);
            setLibraryOpen(false);
          }}
        />
      )}
      <AlbumFilter
        key={`filter-${albumRefresh}`}
        value={album}
        change={setAlbum}
        disabled={!!selected || albumActionLocked || batchBusy}
      />
      {album && (
        <AlbumEditor
          key={`editor-${album}`}
          id={album}
          choices={items}
          trashed={() => {
            setAlbum("");
            setAlbumRefresh((value) => value + 1);
            setAlbumTrashed(true);
          }}
          disabled={!!selected || orderLocked || batchBusy}
          locked={setAlbumLocked}
          updated={() => setAlbumRefresh((value) => value + 1)}
          orderAccess={setAlbumOrderAccess}
        />
      )}
      {albumTrashed && (
        <p role="status">
          Đã đưa album vào thùng rác; ảnh/video gốc được giữ nguyên.{" "}
          <a href="/account/trash">Mở thùng rác để khôi phục</a>
        </p>
      )}
      <UploaderFilter
        value={uploader}
        change={setUploader}
        disabled={!!selected || batchBusy}
      />
      <label>
        Loại media
        <select
          aria-label="Loại media"
          value={type}
          disabled={!!selected || batchBusy}
          onChange={(event) => setType(event.target.value)}
        >
          <option value="">Tất cả loại</option>
          <option value="photo">Ảnh</option>
          <option value="video">Video</option>
        </select>
      </label>
      <label>
        Sắp xếp theo ngày
        <select
          aria-label="Sắp xếp theo ngày"
          value={album ? "album" : sortBy}
          disabled={!!selected || !!album || batchBusy}
          onChange={(event) =>
            setSortBy(event.target.value as TimelineSortBasis)
          }
        >
          {album && <option value="album">Thứ tự riêng của album</option>}
          <option value="memory">Ngày kỷ niệm</option>
          <option value="name">Tên A–Z</option>
          <option value="updated">Ngày cập nhật</option>
          <option value="captured">Ngày chụp</option>
          <option value="uploaded">Ngày tải lên</option>
        </select>
      </label>
      <label>
        Nhóm theo
        <select
          aria-label="Nhóm media theo ngày"
          value={grouping}
          disabled={!!selected || !!album || batchBusy}
          onChange={(event) =>
            setGrouping(event.target.value as TimelineGrouping)
          }
        >
          <option value="day">Ngày</option>
          <option value="month">Tháng</option>
          <option value="year">Năm</option>
        </select>
      </label>
      <label>
        <input type="checkbox" checked={shared} disabled={!!selected || batchBusy || albumActionLocked}
          onChange={(event) => setShared(event.target.checked)} />
        Được chia sẻ với tôi
      </label>
      <label>
        Hiển thị
        <select
          aria-label="Hiển thị media"
          value={favorites ? "favorites" : "all"}
          disabled={!!selected || batchBusy}
          onChange={(event) => setFavorites(event.target.value === "favorites")}
        >
          <option value="all">Tất cả media</option>
          <option value="favorites">Yêu thích của tôi</option>
        </select>
      </label>
      <p>
        <button type="button" disabled={busy} onClick={() => void load()}>
          Làm mới thư viện
        </button>
      </p>
      <section
        aria-label="Chọn nhiều media"
        className={styles.selectionToolbar}
      >
        {!selectionMode ? (
          <button
            type="button"
            disabled={busy || items.length === 0 || !!selected || !!album}
            onClick={() => {
              setSelectionMode(true);
              setSelectedIds([]);
              setBatchReport("");
              setAlbumChoices([]);
              setAlbumChoiceCursor(null);
              setAlbumChoicesLoaded(false);
              void loadAlbumChoices();
            }}
          >
            Chọn nhiều
          </button>
        ) : (
          <>
            <p role="status" aria-live="polite">
              Đã chọn {selectedIds.length} ảnh/video
            </p>
            <label>
              <input
                type="checkbox"
                aria-label="Xác nhận chuyển media vào Thùng rác"
                checked={trashConfirmed}
                disabled={batchBusy || selectedIds.length === 0}
                onChange={(event) => setTrashConfirmed(event.target.checked)}
              />
              Tôi xác nhận chuyển các media đã chọn vào Thùng rác. Có thể khôi
              phục trong 30 ngày.
            </label>
            <div className={styles.selectionActions}>
              <button
                type="button"
                disabled={batchBusy || items.length === 0}
                onClick={() => void selectAllResults()}
              >
                {batchBusy
                  ? "Đang tải toàn bộ kết quả…"
                  : "Chọn toàn bộ kết quả"}
              </button>
              <button
                type="button"
                disabled={batchBusy || selectedIds.length === 0}
                onClick={() => {
                  setSelectedIds([]);
                  setBatchReport("");
                }}
              >
                Bỏ chọn tất cả
              </button>
              <button
                type="button"
                disabled={batchBusy || selectedIds.length === 0}
                onClick={() => void runFavoriteBatch(true)}
              >
                Yêu thích đã chọn
              </button>
              <button
                type="button"
                disabled={batchBusy || selectedIds.length === 0}
                onClick={() => void runFavoriteBatch(false)}
              >
                Bỏ yêu thích đã chọn
              </button>
              <label>
                Nhãn áp dụng
                <input
                  aria-label="Nhãn áp dụng"
                  value={batchTag}
                  disabled={
                    batchBusy || selectedIds.some((id) => !!tagCommands[id])
                  }
                  onChange={(event) => setBatchTag(event.target.value)}
                />
              </label>
              <button
                type="button"
                disabled={
                  batchBusy ||
                  !batchTag.trim() ||
                  selectedIds.length === 0 ||
                  selectedIds.some(
                    (id) => tagCommands[id]?.operation === "remove",
                  )
                }
                onClick={() => void runTagBatch("add")}
              >
                {selectedIds.some((id) => tagCommands[id]?.operation === "add")
                  ? "Thử lại gắn nhãn đã chọn"
                  : "Gắn nhãn đã chọn"}
              </button>
              <button
                type="button"
                disabled={
                  batchBusy ||
                  !batchTag.trim() ||
                  selectedIds.length === 0 ||
                  selectedIds.some((id) => tagCommands[id]?.operation === "add")
                }
                onClick={() => void runTagBatch("remove")}
              >
                {selectedIds.some(
                  (id) => tagCommands[id]?.operation === "remove",
                )
                  ? "Thử lại bỏ nhãn đã chọn"
                  : "Bỏ nhãn đã chọn"}
              </button>
              <label>
                Album nhận media
                <select
                  aria-label="Album nhận media"
                  value={batchAlbumId}
                  disabled={
                    batchBusy || selectedIds.some((id) => !!albumCommands[id])
                  }
                  onChange={(event) => {
                    setBatchAlbumId(event.target.value);
                    setBatchAlbumMode("private");
                    setBatchShareConfirmed(false);
                    setBatchReport("");
                  }}
                >
                  <option value="">Chọn album có quyền chỉnh sửa</option>
                  {albumChoices.map((choice) => (
                    <option key={choice.id} value={choice.id}>
                      {choice.title} —{" "}
                      {choice.is_shared ? "Chia sẻ" : "Riêng tư"}
                    </option>
                  ))}
                </select>
              </label>
              {albumChoiceCursor && (
                <button
                  type="button"
                  disabled={albumChoicesBusy || batchBusy}
                  onClick={() => void loadAlbumChoices(albumChoiceCursor)}
                >
                  Tải thêm album đích
                </button>
              )}
              {(albumChoicesBusy || !albumChoicesLoaded) && (
                <p role="status">Đang tải album có quyền chỉnh sửa…</p>
              )}
              {albumChoicesError && (
                <>
                  <p role="alert">{albumChoicesError}</p>
                  <button
                    type="button"
                    disabled={albumChoicesBusy || batchBusy}
                    onClick={() => void loadAlbumChoices()}
                  >
                    Thử tải lại album
                  </button>
                </>
              )}
              {albumChoices.find((choice) => choice.id === batchAlbumId)
                ?.is_shared && (
                <>
                  <label>
                    Cách thêm media vào album chia sẻ
                    <select
                      aria-label="Cách thêm media vào album chia sẻ"
                      value={batchAlbumMode}
                      disabled={
                        batchBusy ||
                        selectedIds.some((id) => !!albumCommands[id])
                      }
                      onChange={(event) => {
                        setBatchAlbumMode(event.target.value as AlbumDecision);
                        setBatchShareConfirmed(false);
                      }}
                    >
                      <option value="private">Giữ nguyên quyền media</option>
                      <option value="share_existing">Chia sẻ media gốc</option>
                      <option value="shared_copy">Tạo bản sao chia sẻ</option>
                    </select>
                  </label>
                  {batchAlbumMode !== "private" && (
                    <label>
                      <input
                        type="checkbox"
                        checked={batchShareConfirmed}
                        disabled={batchBusy}
                        onChange={(event) =>
                          setBatchShareConfirmed(event.target.checked)
                        }
                      />
                      Tôi xác nhận thay đổi quyền truy cập cho từng media đã
                      chọn.
                    </label>
                  )}
                </>
              )}
              <button
                type="button"
                disabled={
                  batchBusy ||
                  !selectedIds.length ||
                  !albumChoices.some((choice) => choice.id === batchAlbumId) ||
                  (albumChoices.find((choice) => choice.id === batchAlbumId)
                    ?.is_shared &&
                    batchAlbumMode !== "private" &&
                    !batchShareConfirmed)
                }
                onClick={() => void runAlbumBatch()}
              >
                {selectedIds.some((id) => !!albumCommands[id])
                  ? "Thử lại thêm vào album"
                  : "Thêm media đã chọn vào album"}
              </button>
              <label>
                Album gỡ media
                <select
                  aria-label="Album gỡ media"
                  value={batchRemoveAlbumId}
                  disabled={
                    batchBusy ||
                    selectedIds.some((id) => !!albumRemoveCommands[id])
                  }
                  onChange={(event) => {
                    setBatchRemoveAlbumId(event.target.value);
                    setBatchReport("");
                  }}
                >
                  <option value="">Chọn album có quyền chỉnh sửa</option>
                  {albumChoices.map((choice) => (
                    <option key={choice.id} value={choice.id}>
                      {choice.title} —{" "}
                      {choice.is_shared ? "Chia sẻ" : "Riêng tư"}
                    </option>
                  ))}
                </select>
              </label>
              <p>
                Gỡ chỉ xóa membership của album. Media gốc và quan hệ với album
                khác vẫn được giữ nguyên.
              </p>
              <button
                type="button"
                disabled={
                  batchBusy ||
                  selectedIds.length === 0 ||
                  !albumChoices.some(
                    (choice) => choice.id === batchRemoveAlbumId,
                  ) ||
                  selectedIds.some((id) => !!albumCommands[id])
                }
                onClick={() => void runAlbumRemoveBatch()}
              >
                {selectedIds.some((id) => !!albumRemoveCommands[id])
                  ? "Thử lại gỡ khỏi album"
                  : "Gỡ media đã chọn khỏi album"}
              </button>
              <button
                type="button"
                disabled={
                  batchBusy || selectedIds.length === 0 || !trashConfirmed
                }
                onClick={() => void runTrashBatch()}
              >
                {selectedIds.some((id) => !!trashCommands[id])
                  ? "Thử lại chuyển media vào Thùng rác"
                  : "Chuyển media đã chọn vào Thùng rác"}
              </button>
              <button
                type="button"
                disabled={batchBusy}
                onClick={() => {
                  setSelectionMode(false);
                  setSelectedIds([]);
                  setBatchReport("");
                  setTrashConfirmed(false);
                }}
              >
                Thoát chọn nhiều
              </button>
            </div>
            {batchBusy && <p role="status">Đang xử lý lựa chọn hàng loạt…</p>}
          </>
        )}
        {batchReport && <p role="status">{batchReport}</p>}
        {selectionMode && <MediaExportJobs mediaIds={selectedIds} />}
      </section>
      {error && <p role="alert">{error}</p>}
      {orderFilteredMessage && (
        <p role="status">
          Xóa bộ lọc tìm kiếm, loại media, người tải lên và yêu thích để sắp xếp
          toàn bộ media đọc được trong album.
        </p>
      )}
      {orderError && <p role="alert">{orderError}</p>}
      {orderMessage && <p role="status">{orderMessage}</p>}
      {orderPending && (
        <button
          type="button"
          disabled={orderBusy}
          onClick={() => void submitAlbumOrder(orderPending)}
        >
          {orderBusy ? "Đang xác minh thứ tự album…" : "Thử lại sắp xếp album"}
        </button>
      )}
      {orderBusy && <p role="status">Đang tải thứ tự album…</p>}
      {error && !ended && (
        <button type="button" disabled={busy} onClick={() => void load(cursor)}>
          Thử lại
        </button>
      )}
      {!busy && !error && items.length === 0 && (
        <p>
          {filters.text ||
          filters.tag ||
          filters.from ||
          filters.to ||
          filters.uploadFrom ||
          filters.uploadTo ||
          filters.capturedFrom ||
          filters.capturedTo ||
          type ||
          uploader ||
          album
            ? "Không có media phù hợp với bộ lọc."
            : favorites
              ? "Chưa có media yêu thích còn khả dụng."
              : "Chưa có media. Tải ảnh đầu tiên để lưu kỷ niệm."}
        </p>
      )}
      <div className={styles.timeline}>
        {timelineGroups.map((group) => (
          <section
            className={styles.timelineGroup}
            aria-label={`Nhóm media: ${group.label}`}
            data-testid="media-date-group"
            data-timeline-key={group.key}
            key={group.key}
          >
            <h2>{group.label}</h2>
            <ul className={styles.grid}>
              {group.items.map((item) => (
                <li
                  key={item.id}
                  className={`${styles.card} ${selectedIds.includes(item.id) ? styles.selectedCard : ""}`}
                >
                  {selectionMode && (
                    <label className={styles.cardSelection}>
                      <input
                        type="checkbox"
                        checked={selectedIds.includes(item.id)}
                        disabled={batchBusy}
                        aria-label={`Chọn ${item.title}`}
                        onChange={() => toggleSelected(item.id)}
                      />
                      Chọn ảnh/video
                    </label>
                  )}
                  <button
                    type="button"
                    onClick={() =>
                      selectionMode
                        ? toggleSelected(item.id)
                        : setSelected(item.id)
                    }
                    aria-label={`Xem ${item.title}`}
                    aria-pressed={
                      selectionMode ? selectedIds.includes(item.id) : undefined
                    }
                    disabled={batchBusy}
                    style={{ width: "100%" }}
                  >
                    <Preview item={item} />
                  </button>
                  <h2>{item.title}</h2>
                  {item.accessRole && item.accessRole !== "owner" && (
                    <p>
                      {item.accessRole === "editor" ? "Được sửa" : item.accessRole === "commenter" ? "Được bình luận" : "Được xem"}
                      {item.canDownload ? " · Được tải bản gốc" : " · Không được tải bản gốc"}
                    </p>
                  )}
                  <p>
                    {item.mimeType} · {item.byteSize.toLocaleString("vi-VN")}{" "}
                    byte
                  </p>
                  <p>
                    Ngày tải lên:{" "}
                    <time dateTime={item.createdAt}>
                      {formatDateTime(item.createdAt)}
                    </time>
                  </p>
                  {albumOrderEnabled && !orderFilteredMessage && (
                    <div
                      role="group"
                      aria-label={`Sắp xếp ${item.title} trong album`}
                      className={styles.orderActions}
                    >
                      <button
                        type="button"
                        aria-label={`Di chuyển ${item.title} lên trong album`}
                        disabled={orderLocked || item.id === items[0]?.id}
                        onClick={() => void moveAlbumMedia(item.id, -1)}
                      >
                        ↑ Lên
                      </button>
                      <button
                        type="button"
                        aria-label={`Di chuyển ${item.title} xuống trong album`}
                        disabled={
                          orderLocked ||
                          (!cursor && item.id === items.at(-1)?.id)
                        }
                        onClick={() => void moveAlbumMedia(item.id, 1)}
                      >
                        ↓ Xuống
                      </button>
                    </div>
                  )}
                </li>
              ))}
            </ul>
          </section>
        ))}
      </div>
      {selected && items.some((item) => item.id === selected) && (
        <Viewer
          items={items}
          selected={selected}
          select={setSelected}
          close={closeViewer}
          denied={viewerDenied}
          updated={updateItem}
        />
      )}
      {busy && <p role="status">Đang tải thư viện…</p>}
      {cursor && !error && (
        <button type="button" disabled={busy} onClick={() => void load(cursor)}>
          Xem thêm media
        </button>
      )}
    </section>
  );
}
