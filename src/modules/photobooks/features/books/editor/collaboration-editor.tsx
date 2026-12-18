"use client";

import { useEffect, useRef, useState } from "react";
import {
  HocuspocusProvider,
  HocuspocusProviderWebsocket,
} from "@hocuspocus/provider";
import * as Y from "yjs";

import styles from "../photobook-shared.module.css";
import { createPageUndoManager, PAGE_EDIT_ORIGIN } from "./collaboration-undo";

type TicketResponse = {
  token: string;
  expiresAt: string;
  websocketUrl: string;
  generation: string;
};
type PresenceTicketResponse = {
  token: string;
  expiresAt: string;
  websocketUrl: string;
};
type PresenceParticipant = {
  displayName: string | null;
  pageOrder: number | null;
  pageTitle: string | null;
  sessionNumber: number;
  isSelf: boolean;
  pendingChanges: boolean;
  connectionLost: boolean;
  selectedElementType: "image" | "text" | "shape" | "sticker" | null;
  selectedElementPosition: number | null;
};
type EditorStatus = "connecting" | "offline" | "saving" | "saved" | "error";

function collaborationPath(bookId: string, pageId: string) {
  return `/api/photobooks/${encodeURIComponent(bookId)}/pages/${encodeURIComponent(pageId)}/collaboration`;
}

function presencePath(bookId: string) {
  return `/api/photobooks/${encodeURIComponent(bookId)}/presence`;
}

async function claimPresenceClientInstanceId(bookId: string) {
  const key = `photobook-presence-client:${bookId}`;
  let clientInstanceId: string | null = null;
  try {
    const existing = window.sessionStorage.getItem(key);
    if (existing && /^[0-9a-f-]{36}$/i.test(existing))
      clientInstanceId = existing;
  } catch {
    // Use a page-scoped ID when storage is unavailable.
  }

  const locks = window.navigator.locks;
  const claim = async (candidate: string) => {
    let resolveClaim!: (release: (() => void) | null) => void;
    let releaseLock!: () => void;
    const claimed = new Promise<(() => void) | null>((resolve) => {
      resolveClaim = resolve;
    });
    void locks
      .request(
        `photobook-presence:${bookId}:${candidate}`,
        { ifAvailable: true },
        async (lock) => {
          if (!lock) {
            resolveClaim(null);
            return;
          }
          resolveClaim(() => releaseLock());
          await new Promise<void>((resolve) => {
            releaseLock = resolve;
          });
        },
      )
      .catch(() => resolveClaim(null));
    return claimed;
  };

  if (locks && clientInstanceId) {
    const release = await claim(clientInstanceId);
    if (release) return { clientInstanceId, release };
  }

  clientInstanceId = crypto.randomUUID();
  try {
    window.sessionStorage.setItem(key, clientInstanceId);
  } catch {
    // The page-scoped ID still keeps this connection distinct.
  }
  if (!locks) return { clientInstanceId, release: () => {} };
  const release = await claim(clientInstanceId);
  return { clientInstanceId, release: release ?? (() => {}) };
}

export function replaceText(sharedText: Y.Text, value: string) {
  const current = sharedText.toString();
  if (current === value) return;
  let prefix = 0;
  while (
    prefix < current.length &&
    prefix < value.length &&
    current[prefix] === value[prefix]
  )
    prefix++;
  let suffix = 0;
  while (
    suffix < current.length - prefix &&
    suffix < value.length - prefix &&
    current[current.length - 1 - suffix] === value[value.length - 1 - suffix]
  )
    suffix++;
  const removed = current.length - prefix - suffix;
  const inserted = value.slice(prefix, value.length - suffix);
  sharedText.doc?.transact(() => {
    if (removed > 0) sharedText.delete(prefix, removed);
    if (inserted) sharedText.insert(prefix, inserted);
  }, PAGE_EDIT_ORIGIN);
}

export default function PhotobookCollaborationEditor({
  bookId,
  pageId,
  title,
  text,
  role,
  onSaved,
  onPageChanged,
  onPendingChange,
  onStatusChange,
  onGenerationChanged,
  onRemotePendingChange,
  pendingCanvasDraft,
  selectedElementId,
  onProvider,
}: {
  bookId: string;
  pageId: string;
  title: string;
  text: string;
  role: "Owner" | "Editor";
  onSaved: () => Promise<void>;
  onPageChanged: () => void;
  onPendingChange: (pending: boolean) => void;
  onStatusChange: (pageId: string, status: EditorStatus) => void;
  onGenerationChanged: () => void;
  onRemotePendingChange: (pageId: string, pending: boolean | null) => void;
  pendingCanvasDraft: boolean;
  selectedElementId: string | null;
  onProvider: (provider: HocuspocusProvider | null) => void;
}) {
  const [pageTitle, setPageTitle] = useState(title);
  const [pageText, setPageText] = useState(text);
  const [status, setStatus] = useState<EditorStatus>("connecting");
  const [synced, setSynced] = useState(false);
  const [presenceRoster, setPresenceRoster] = useState<{
    bookId: string;
    pageId: string;
    participants: PresenceParticipant[];
  } | null>(null);
  const [message, setMessage] = useState("");
  const [historyMessage, setHistoryMessage] = useState("");
  const [history, setHistory] = useState({ canUndo: false, canRedo: false });
  const onSavedRef = useRef(onSaved);
  const onPageChangedRef = useRef(onPageChanged);
  const onPendingChangeRef = useRef(onPendingChange);
  const onStatusChangeRef = useRef(onStatusChange);
  const onGenerationChangedRef = useRef(onGenerationChanged);
  const onRemotePendingChangeRef = useRef(onRemotePendingChange);
  const editorStatusRef = useRef<EditorStatus>("connecting");
  const pendingCanvasDraftRef = useRef(pendingCanvasDraft);
  const selectedElementIdRef = useRef(selectedElementId);
  const presenceProviderRef = useRef<HocuspocusProvider | null>(null);
  const presenceClientInstanceIdRef = useRef<string | null>(null);
  const documentRef = useRef<Y.Doc | null>(null);
  const undoManagerRef = useRef<Y.UndoManager | null>(null);

  useEffect(() => {
    editorStatusRef.current = status;
    pendingCanvasDraftRef.current = pendingCanvasDraft;
    selectedElementIdRef.current = selectedElementId;
    const clientInstanceId = presenceClientInstanceIdRef.current;
    if (!clientInstanceId) return;
    presenceProviderRef.current?.sendStateless(
      JSON.stringify({
        type: "presence-page",
        pageId,
        pendingChanges: status !== "saved" || pendingCanvasDraft,
        clientInstanceId,
        selectedElementId,
      }),
    );
  }, [pageId, status, pendingCanvasDraft, selectedElementId]);

  useEffect(() => {
    let active = true;
    let releaseClientInstance: (() => void) | null = null;
    let clientInstanceId: string | null = null;
    let document: Y.Doc | undefined;
    let provider: HocuspocusProvider | undefined;
    let websocket: HocuspocusProviderWebsocket | undefined;
    const getTicket = async (): Promise<PresenceTicketResponse> => {
      const response = await fetch(presencePath(bookId), {
        method: "POST",
        cache: "no-store",
        credentials: "same-origin",
        headers: { "Content-Type": "application/json" },
        body: "{}",
      });
      if (!response.ok) throw new Error("Presence ticket unavailable");
      return response.json() as Promise<PresenceTicketResponse>;
    };
    const start = async () => {
      try {
        const claimedClientInstance = await claimPresenceClientInstanceId(bookId);
        if (!active) {
          claimedClientInstance.release();
          return;
        }
        clientInstanceId = claimedClientInstance.clientInstanceId;
        releaseClientInstance = claimedClientInstance.release;
        const activeClientInstanceId = claimedClientInstance.clientInstanceId;
        presenceClientInstanceIdRef.current = activeClientInstanceId;
        const ticket = await getTicket();
        if (!active) return;
        document = new Y.Doc();
        websocket = new HocuspocusProviderWebsocket({
          url: ticket.websocketUrl,
        });
        let nextToken: string | null = ticket.token;
        provider = new HocuspocusProvider({
          name: `photobook:${bookId}:presence`,
          document,
          websocketProvider: websocket,
          token: async () => {
            const current = nextToken;
            nextToken = null;
            if (current) return current;
            return (await getTicket()).token;
          },
        });
        presenceProviderRef.current = provider;
        provider.on(
          "status",
          ({ status: socketStatus }: { status: string }) => {
            if (!active) return;
            if (socketStatus === "disconnected") {
              onRemotePendingChangeRef.current(pageId, null);
              return;
            }
            if (socketStatus === "connected")
              provider?.sendStateless(
                JSON.stringify({
                  type: "presence-page",
                  pageId,
                  pendingChanges:
                    editorStatusRef.current !== "saved" ||
                    pendingCanvasDraftRef.current,
                  clientInstanceId: activeClientInstanceId,
                  selectedElementId: selectedElementIdRef.current,
                }),
              );
          },
        );
        provider.on("authenticated", () => {
          if (active)
            provider?.sendStateless(
              JSON.stringify({
                type: "presence-page",
                pageId,
                pendingChanges:
                  editorStatusRef.current !== "saved" ||
                  pendingCanvasDraftRef.current,
                clientInstanceId: activeClientInstanceId,
                selectedElementId: selectedElementIdRef.current,
              }),
            );
        });
        provider.on("stateless", ({ payload }: { payload: string }) => {
          if (!active) return;
          try {
            const message = JSON.parse(payload) as {
              type?: string;
              participants?: PresenceParticipant[];
              hasUnreportedSessions?: boolean;
            };
            if (
              message.type === "book-presence" &&
              Array.isArray(message.participants) &&
              typeof message.hasUnreportedSessions === "boolean"
            ) {
              const participants = message.participants.filter(
                (participant) =>
                  participant &&
                  (typeof participant.displayName === "string" ||
                    participant.displayName === null) &&
                  typeof participant.pendingChanges === "boolean" &&
                  typeof participant.connectionLost === "boolean" &&
                  (participant.selectedElementType === null ||
                    ["image", "text", "shape", "sticker"].includes(
                      participant.selectedElementType,
                    )) &&
                  (participant.selectedElementPosition === null ||
                    (Number.isInteger(participant.selectedElementPosition) &&
                      participant.selectedElementPosition > 0)),
              );
              setPresenceRoster({ bookId, pageId, participants });
              onRemotePendingChangeRef.current(
                pageId,
                message.hasUnreportedSessions
                  ? null
                  : participants.some((participant) =>
                      !participant.isSelf && participant.pendingChanges,
                    ),
              );
            }
          } catch {
            // Ignore messages that do not match the Book-presence protocol.
          }
        });
        provider.on("authenticationFailed", () => {
          if (!active) return;
          setPresenceRoster({ bookId, pageId, participants: [] });
          onRemotePendingChangeRef.current(pageId, null);
        });
        provider.attach();
      } catch {
        if (!active) return;
        setPresenceRoster({ bookId, pageId, participants: [] });
        onRemotePendingChangeRef.current(pageId, null);
      }
    };
    void start();
    return () => {
      active = false;
      if (presenceProviderRef.current === provider)
        presenceProviderRef.current = null;
      if (presenceClientInstanceIdRef.current === clientInstanceId)
        presenceClientInstanceIdRef.current = null;
      onRemotePendingChangeRef.current(pageId, null);
      provider?.destroy();
      websocket?.destroy();
      document?.destroy();
      releaseClientInstance?.();
      releaseClientInstance = null;
    };
  }, [bookId, pageId]);

  useEffect(() => {
    onSavedRef.current = onSaved;
    onPageChangedRef.current = onPageChanged;
    onPendingChangeRef.current = onPendingChange;
    onStatusChangeRef.current = onStatusChange;
    onGenerationChangedRef.current = onGenerationChanged;
    onRemotePendingChangeRef.current = onRemotePendingChange;
  }, [
    onSaved,
    onPageChanged,
    onPendingChange,
    onStatusChange,
    onGenerationChanged,
    onRemotePendingChange,
  ]);

  useEffect(() => {
    onStatusChangeRef.current(pageId, status);
  }, [pageId, status]);

  useEffect(() => {
    let active = true;
    let document: Y.Doc | undefined;
    let provider: HocuspocusProvider | undefined;
    let websocket: HocuspocusProviderWebsocket | undefined;
    let undoManager: Y.UndoManager | undefined;
    let saveRefresh: ReturnType<typeof setTimeout> | undefined;
    let unresolvedLocalUpdates = 0;
    let generationRefreshRequested = false;
    const pendingUpdateHashes = new Map<string, number>();
    const pendingAckHashes = new Map<string, number>();
    const refreshWhenSaved = () => {
      if (unresolvedLocalUpdates > 0 || pendingUpdateHashes.size > 0) return;
      onPendingChangeRef.current(false);
      setStatus("saved");
      if (saveRefresh) clearTimeout(saveRefresh);
      saveRefresh = setTimeout(() => void onSavedRef.current(), 250);
    };
    const endpoint = collaborationPath(bookId, pageId);

    const getTicket = async (): Promise<TicketResponse> => {
      const response = await fetch(endpoint, {
        method: "POST",
        cache: "no-store",
        credentials: "same-origin",
        headers: { "Content-Type": "application/json" },
        body: "{}",
      });
      if (!response.ok)
        throw new Error(response.status === 403 ? "forbidden" : "unavailable");
      return response.json() as Promise<TicketResponse>;
    };

    const start = async () => {
      try {
        const ticket = await getTicket();
        if (!active) return;
        const reconcileGeneration = async () => {
          if (generationRefreshRequested) return;
          generationRefreshRequested = true;
          try {
            const latestTicket = await getTicket();
            if (!active) return;
            if (latestTicket.generation === ticket.generation) {
              generationRefreshRequested = false;
              return;
            }
            if (unresolvedLocalUpdates > 0 || pendingUpdateHashes.size > 0) {
              setMessage(
                "Bản nháp đã được khôi phục trong phiên khác. Hãy sao chép nội dung chưa đồng bộ trước khi tải lại trang.",
              );
              setStatus("error");
              return;
            }
            onGenerationChangedRef.current();
          } catch {
            generationRefreshRequested = false;
          }
        };
        document = new Y.Doc();
        documentRef.current = document;
        websocket = new HocuspocusProviderWebsocket({
          url: ticket.websocketUrl,
        });
        let nextTicket: string | null = ticket.token;
        provider = new HocuspocusProvider({
          name: `photobook:${bookId}:page:${pageId}${ticket.generation === "1" ? "" : `:generation:${ticket.generation}`}`,
          document,
          websocketProvider: websocket,
          token: async () => {
            const current = nextTicket;
            nextTicket = null;
            if (current) return current;
            const renewed = await getTicket();
            if (renewed.generation !== ticket.generation)
              throw new Error("forbidden");
            return renewed.token;
          },
        });

        onProvider(provider);
        const sharedTitle = document.getText("page-title");
        const sharedText = document.getText("page-text");
        undoManager = createPageUndoManager(sharedTitle, sharedText);
        undoManagerRef.current = undoManager;
        const syncHistory = () =>
          setHistory({
            canUndo: undoManager?.canUndo() ?? false,
            canRedo: undoManager?.canRedo() ?? false,
          });
        undoManager.on("stack-item-added", syncHistory);
        undoManager.on("stack-item-popped", syncHistory);
        undoManager.on("stack-cleared", syncHistory);
        setHistory({ canUndo: false, canRedo: false });
        const syncFields = () => {
          setPageTitle(sharedTitle.toString());
          setPageText(sharedText.toString());
        };
        sharedTitle.observe(syncFields);
        sharedText.observe(syncFields);
        document.on("update", (update, origin) => {
          if (origin === provider || !active) return;
          unresolvedLocalUpdates += 1;
          onPendingChangeRef.current(true);
          setStatus("saving");
          if (saveRefresh) clearTimeout(saveRefresh);
          void crypto.subtle
            .digest("SHA-256", new Uint8Array(update).buffer)
            .then((digest) => {
              if (!active) return;
              unresolvedLocalUpdates -= 1;
              const hash = Array.from(new Uint8Array(digest), (byte) =>
                byte.toString(16).padStart(2, "0"),
              ).join("");
              const acknowledged = pendingAckHashes.get(hash) ?? 0;
              if (acknowledged > 0) {
                if (acknowledged === 1) pendingAckHashes.delete(hash);
                else pendingAckHashes.set(hash, acknowledged - 1);
              } else {
                pendingUpdateHashes.set(
                  hash,
                  (pendingUpdateHashes.get(hash) ?? 0) + 1,
                );
              }
              refreshWhenSaved();
            })
            .catch(() => {
              if (active) setStatus("error");
            });
        });

        provider.on(
          "status",
          ({ status: socketStatus }: { status: string }) => {
            if (!active) return;
            if (socketStatus === "connected")
              setStatus((current) =>
                current === "saving" ? current : "connecting",
              );
            else if (socketStatus === "disconnected") {
              onStatusChangeRef.current(pageId, "offline");
              setSynced(false);
              setStatus("offline");
              void reconcileGeneration();
            } else setStatus("connecting");
          },
        );
        provider.on("synced", ({ state }: { state: boolean }) => {
          if (active && state) {
            setSynced(true);
            onPageChangedRef.current();
            if (unresolvedLocalUpdates === 0 && pendingUpdateHashes.size === 0)
              setStatus("saved");
          }
        });
        provider.on("close", () => {
          if (!active) return;
          onStatusChangeRef.current(pageId, "offline");
          onPageChangedRef.current();
          setSynced(false);
          setStatus("offline");
          void reconcileGeneration();
        });
        provider.on("authenticationFailed", () => {
          if (active) {
            onStatusChangeRef.current(pageId, "error");
            setMessage(
              "Quyền chỉnh sửa đã thay đổi hoặc phiên đăng nhập đã hết hạn. Nội dung chưa được xác nhận vẫn ở đây để bạn sao chép.",
            );
            setStatus("error");
            void reconcileGeneration();
          }
        });
        provider.on("stateless", ({ payload }: { payload: string }) => {
          if (!active) return;
          try {
            const acknowledgement = JSON.parse(payload) as {
              type?: string;
              updateHash?: string;
            };
            if (acknowledgement.type === "page-changed") {
              onPageChangedRef.current();
              return;
            }
            if (
              acknowledgement.type !== "durable-update" ||
              !acknowledgement.updateHash
            )
              return;
            const pending =
              pendingUpdateHashes.get(acknowledgement.updateHash) ?? 0;
            if (pending > 0) {
              if (pending === 1)
                pendingUpdateHashes.delete(acknowledgement.updateHash);
              else
                pendingUpdateHashes.set(
                  acknowledgement.updateHash,
                  pending - 1,
                );
            } else {
              pendingAckHashes.set(
                acknowledgement.updateHash,
                (pendingAckHashes.get(acknowledgement.updateHash) ?? 0) + 1,
              );
            }
            refreshWhenSaved();
          } catch {
            // Other stateless messages are not part of the editor state.
          }
        });

        provider.attach();
      } catch (error) {
        if (active) {
          setMessage(
            error instanceof Error && error.message === "forbidden"
              ? "Tài khoản này không có quyền chỉnh sửa trang."
              : "Không thể kết nối trình chỉnh sửa realtime.",
          );
          setStatus("error");
        }
      }
    };

    void start();
    return () => {
      active = false;
      if (saveRefresh) clearTimeout(saveRefresh);
      provider?.destroy();
      websocket?.destroy();
      undoManager?.destroy();
      if (undoManagerRef.current === undoManager) undoManagerRef.current = null;
      setHistory({ canUndo: false, canRedo: false });
      document?.destroy();
      documentRef.current = null;
      onProvider(null);
    };
  }, [bookId, pageId, role, onProvider]);

  const applyHistoryAction = (action: "undo" | "redo") => {
    const manager = undoManagerRef.current;
    const document = documentRef.current;
    if (!manager || !document) return;
    const title = document.getText("page-title");
    const text = document.getText("page-text");
    const beforeTitle = title.toString();
    const beforeText = text.toString();
    manager.stopCapturing();
    const result = action === "undo" ? manager.undo() : manager.redo();
    const changed =
      beforeTitle !== title.toString() || beforeText !== text.toString();
    if (!result || !changed) {
      setHistoryMessage(
        action === "undo"
          ? "Người cộng tác đã thay đổi đoạn này; không thể hoàn tác an toàn."
          : "Không thể làm lại thay đổi này an toàn sau chỉnh sửa cộng tác.",
      );
      if (result && action === "undo") manager.clear(false, true);
      if (result && action === "redo") manager.clear(true, false);
    } else {
      setHistoryMessage("");
    }
    setHistory({ canUndo: manager.canUndo(), canRedo: manager.canRedo() });
  };

  const collaborators =
    presenceRoster?.bookId === bookId && presenceRoster.pageId === pageId
      ? presenceRoster.participants
      : [];
  const statusLabel =
    status === "connecting"
      ? "Đang kết nối"
      : status === "offline"
        ? "Ngoại tuyến · Đang kết nối lại"
        : status === "saving"
          ? "Đang lưu"
          : status === "saved"
            ? "Đã lưu"
            : "Lỗi đồng bộ";

  return (
    <section className={styles.form} aria-label="Simple Editor">
      <p className={styles.help}>
        Simple Editor · Nội dung được đồng bộ và lưu realtime.
      </p>
      <p role="status" aria-live="polite" data-collaboration-status={status}>
        {statusLabel}
      </p>
      {message && (
        <p role="alert" className={styles.error}>
          {message}
        </p>
      )}
      <div aria-label="Người đang chỉnh sửa" role="list">
        {collaborators.map((participant, index) => {
          const name =
            participant.displayName ??
            (participant.isSelf ? role : "Người đang chỉnh sửa");
          const page =
            participant.pageOrder === null
              ? "Trang riêng tư"
              : `Trang ${participant.pageOrder}${participant.pageTitle ? ` · ${participant.pageTitle}` : ""}`;
          return (
            <p role="listitem" key={`${index}-${participant.sessionNumber}`}>
              {name} · {page} · Phiên {participant.sessionNumber}
              {!participant.isSelf && participant.selectedElementType
                ? ` · Đang chọn ${
                    {
                      image: "ảnh",
                      text: "chữ",
                      shape: "hình",
                      sticker: "sticker",
                    }[participant.selectedElementType]
                  } ${participant.selectedElementPosition ?? ""}`
                : ""}
              {participant.connectionLost && !participant.isSelf
                ? participant.pendingChanges
                  ? " · Mất kết nối; có thay đổi chưa lưu"
                  : " · Mất kết nối; lần cuối đã lưu"
                : participant.pendingChanges && !participant.isSelf
                  ? " · Có thay đổi chưa lưu"
                  : ""}
            </p>
          );
        })}
      </div>
      <div
        className={styles.historyActions}
        role="group"
        aria-label="Lịch sử chỉnh sửa"
      >
        <button
          type="button"
          className={styles.inlineButton}
          aria-label="Hoàn tác"
          disabled={!synced || status === "error" || !history.canUndo}
          onClick={() => applyHistoryAction("undo")}
        >
          Hoàn tác
        </button>
        <button
          type="button"
          className={styles.inlineButton}
          aria-label="Làm lại"
          disabled={!synced || status === "error" || !history.canRedo}
          onClick={() => applyHistoryAction("redo")}
        >
          Làm lại
        </button>
      </div>
      {historyMessage && <p role="status">{historyMessage}</p>}
      <label className={styles.field}>
        Tên trang
        <input
          value={pageTitle}
          readOnly={!synced || status === "error"}
          onBlur={() => undoManagerRef.current?.stopCapturing()}
          onChange={(event) => {
            const sharedTitle = documentRef.current?.getText("page-title");
            if (sharedTitle) replaceText(sharedTitle, event.target.value);
          }}
        />
      </label>
      <label className={styles.field}>
        Nội dung chữ
        <textarea
          rows={5}
          value={pageText}
          readOnly={!synced || status === "error"}
          onBlur={() => undoManagerRef.current?.stopCapturing()}
          onChange={(event) => {
            const sharedText = documentRef.current?.getText("page-text");
            if (sharedText) replaceText(sharedText, event.target.value);
          }}
        />
      </label>
    </section>
  );
}
