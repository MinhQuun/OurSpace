"use client";

import { useEffect, useRef, useState } from "react";
import { HocuspocusProvider, HocuspocusProviderWebsocket } from "@hocuspocus/provider";
import * as Y from "yjs";

import styles from "./photobook-library.module.css";

type TicketResponse = { token: string; expiresAt: string; websocketUrl: string };
type EditorStatus = "connecting" | "offline" | "saving" | "saved" | "error";

function collaborationPath(bookId: string, pageId: string) {
  return `/api/photobooks/${encodeURIComponent(bookId)}/pages/${encodeURIComponent(pageId)}/collaboration`;
}

function replaceText(sharedText: Y.Text, value: string) {
  const current = sharedText.toString();
  if (current === value) return;
  let prefix = 0;
  while (prefix < current.length && prefix < value.length && current[prefix] === value[prefix]) prefix++;
  let suffix = 0;
  while (
    suffix < current.length - prefix && suffix < value.length - prefix &&
    current[current.length - 1 - suffix] === value[value.length - 1 - suffix]
  ) suffix++;
  const removed = current.length - prefix - suffix;
  const inserted = value.slice(prefix, value.length - suffix);
  sharedText.doc?.transact(() => {
    if (removed > 0) sharedText.delete(prefix, removed);
    if (inserted) sharedText.insert(prefix, inserted);
  });
}

export default function PhotobookCollaborationEditor({
  bookId,
  pageId,
  title,
  text,
  role,
  onSaved,
}: {
  bookId: string;
  pageId: string;
  title: string;
  text: string;
  role: "Owner" | "Editor";
  onSaved: () => Promise<void>;
}) {
  const [pageTitle, setPageTitle] = useState(title);
  const [pageText, setPageText] = useState(text);
  const [status, setStatus] = useState<EditorStatus>("connecting");
  const [synced, setSynced] = useState(false);
  const [collaborators, setCollaborators] = useState<string[]>([]);
  const [message, setMessage] = useState("");
  const onSavedRef = useRef(onSaved);
  const documentRef = useRef<Y.Doc | null>(null);

  useEffect(() => {
    onSavedRef.current = onSaved;
  }, [onSaved]);

  useEffect(() => {
    let active = true;
    let document: Y.Doc | undefined;
    let provider: HocuspocusProvider | undefined;
    let websocket: HocuspocusProviderWebsocket | undefined;
    let saveRefresh: ReturnType<typeof setTimeout> | undefined;
    const endpoint = collaborationPath(bookId, pageId);

    const getTicket = async (): Promise<TicketResponse> => {
      const response = await fetch(endpoint, {
        method: "POST",
        cache: "no-store",
        credentials: "same-origin",
        headers: { "Content-Type": "application/json" },
        body: "{}",
      });
      if (!response.ok) throw new Error(response.status === 403 ? "forbidden" : "unavailable");
      return response.json() as Promise<TicketResponse>;
    };

    const start = async () => {
      try {
        const ticket = await getTicket();
        if (!active) return;
        document = new Y.Doc();
        documentRef.current = document;
        websocket = new HocuspocusProviderWebsocket({ url: ticket.websocketUrl });
        let nextTicket: string | null = ticket.token;
        provider = new HocuspocusProvider({
          name: `photobook:${bookId}:page:${pageId}`,
          document,
          websocketProvider: websocket,
          token: async () => {
            const current = nextTicket;
            nextTicket = null;
            return current ?? (await getTicket()).token;
          },
        });

        const sharedTitle = document.getText("page-title");
        const sharedText = document.getText("page-text");
        const syncFields = () => {
          setPageTitle(sharedTitle.toString());
          setPageText(sharedText.toString());
        };
        sharedTitle.observe(syncFields);
        sharedText.observe(syncFields);
        document.on("update", (_update, origin) => {
          if (origin !== provider && active) setStatus("saving");
        });

        provider.on("status", ({ status: socketStatus }: { status: string }) => {
          if (!active) return;
          if (socketStatus === "connected") setStatus((current) => current === "saving" ? current : "connecting");
          else if (socketStatus === "disconnected") {
            setSynced(false);
            setStatus("offline");
          } else setStatus("connecting");
        });
        provider.on("synced", ({ state }: { state: boolean }) => {
          if (active && state) {
            setSynced(true);
            setStatus((current) => current === "saving" ? current : "saved");
          }
        });
        provider.on("close", () => {
          if (active) {
            setSynced(false);
            setStatus("offline");
          }
        });
        provider.on("authenticationFailed", () => {
          if (active) {
            setMessage("Quyền chỉnh sửa đã thay đổi hoặc phiên đăng nhập đã hết hạn.");
            setStatus("error");
          }
        });
        provider.on("stateless", ({ payload }: { payload: string }) => {
          if (!active) return;
          try {
            const acknowledgement = JSON.parse(payload) as { type?: string };
            if (acknowledgement.type !== "durable-update") return;
            setStatus("saved");
            if (saveRefresh) clearTimeout(saveRefresh);
            saveRefresh = setTimeout(() => void onSavedRef.current(), 250);
          } catch {
            // Other stateless messages are not part of the editor state.
          }
        });

        provider.setAwarenessField("user", { role, pageId });
        const awareness = provider.awareness;
        const syncCollaborators = () => {
          if (!active || !awareness) return;
          const others = [...awareness.getStates().entries()]
            .filter(([clientId, state]) => clientId !== document?.clientID && !!state.user)
            .map(([, state]) => `${String(state.user.role)} · ${String(state.user.pageId)}`);
          setCollaborators(others);
        };
        awareness?.on("change", syncCollaborators);
        syncCollaborators();
        provider.attach();
      } catch (error) {
        if (active) {
          setMessage(error instanceof Error && error.message === "forbidden"
            ? "Tài khoản này không có quyền chỉnh sửa trang."
            : "Không thể kết nối trình chỉnh sửa realtime.");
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
      document?.destroy();
      documentRef.current = null;
    };
  }, [bookId, pageId, role]);

  const statusLabel = status === "connecting" ? "Đang kết nối"
    : status === "offline" ? "Ngoại tuyến · Đang kết nối lại"
      : status === "saving" ? "Đang lưu"
        : status === "saved" ? "Đã lưu"
          : "Lỗi đồng bộ";

  return (
    <section className={styles.form} aria-label="Simple Editor">
      <p className={styles.help}>Simple Editor · Nội dung được đồng bộ và lưu realtime.</p>
      <p role="status" aria-live="polite" data-collaboration-status={status}>{statusLabel}</p>
      {message && <p role="alert" className={styles.error}>{message}</p>}
      <div aria-label="Người đang chỉnh sửa" role="list">
        <p>{role} · Trang {pageId.slice(0, 8)}</p>
        {collaborators.map((collaborator, index) => <p role="listitem" key={`${collaborator}-${index}`}>{collaborator}</p>)}
      </div>
      <label className={styles.field}>
        Tên trang
        <input
          value={pageTitle}
          disabled={!synced || status === "error"}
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
          disabled={!synced || status === "error"}
          onChange={(event) => {
            const sharedText = documentRef.current?.getText("page-text");
            if (sharedText) replaceText(sharedText, event.target.value);
          }}
        />
      </label>
    </section>
  );
}
