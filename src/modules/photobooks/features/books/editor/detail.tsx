"use client";

import Link from "next/link";
import { useEffect, useRef, useState } from "react";
import { BookCover, BookPresentation, type Presentation } from "../presentation/book-presentation";
import presentationStyles from "../presentation/presentation.module.css";
import styles from "../photobook-shared.module.css";
import PhotobookCollaborationEditor from "./collaboration-editor";
import PhotobookPublishedDraftEditor from "./published-draft-editor";
import PhotobookPageMedia from "../page-media/page-media";
import PhotobookPdfExport from "../pdf-export/pdf-export";
import PhotobookAdvancedLayoutEditor, { type CanvasMediaHistory } from "./advanced-layout-editor";
import type { CanvasClipboard } from "./canvas-copy-controls";
import PhotobookTemplateLibrary from "../templates/template-library";
import PublicationHistory from "../history/publication-history";
import PhotobookReaderCanvas from "../reader/page-canvas";
import PhotobookPublishPermissionManager from "../permissions/publish-permission-manager";
import PhotobookPermissionHistory from "../permissions/permission-history";
import PhotobookOrientationManager from "./orientation-manager";
import { photobookBackgroundStyle } from "../page-layout";
import InteractionPanel from "@/modules/couple-interaction/features/panel/interaction-panel";

type TextElement = {
  id: string;
  type: "text";
  text: string;
  role?: "body" | "canvas";
  typography?: unknown;
};
type BookDetail = {
  presentation: Presentation | null;
  created_at: string;
  updated_at: string;
  id: string;
  title: string;
  description: string | null;
  orientation: "portrait" | "landscape";
  status: string;
  version: string;
  can_edit: boolean;
  can_manage_pages: boolean;
  can_manage_page_access: boolean;
  source: "draft" | "published";
  publicationId: string | null;
  sourceOptions: { draft: boolean; published: boolean };

  pages: {
    id: string;
    pageOrder: number;
    title: string;
    version: number;
    accessMode?: "inherited" | "private";
    canManage?: boolean;
    content: {
      templateId?: string;
      templateSlotIds?: (string | null)[];
      elements: unknown[];
      background?: unknown;
    };
  }[];
  deletedPages: {
    id: string;
    pageOrder: number;
    title: string;
    version: number;
    accessMode: "inherited" | "private";
  }[];
};

type EditablePage = BookDetail["pages"][number];
type RecoveryPage = Pick<
  EditablePage,
  "id" | "pageOrder" | "title" | "version" | "accessMode"
>;

function pageTextElement(
  page: EditablePage | undefined,
): TextElement | undefined {
  const textElements = (page?.content.elements ?? []).filter(
    (element): element is TextElement =>
      !!element &&
      typeof element === "object" &&
      (!("hidden" in element) || element.hidden !== true) &&
      "type" in element &&
      element.type === "text" &&
      "id" in element &&
      typeof element.id === "string" &&
      "text" in element &&
      typeof element.text === "string",
  );
  return (
    textElements.find((element) => element.role === "body") ??
    textElements.find((element) => element.role !== "canvas")
  );
}

function PagePrivacyManager({
  bookId,
  pages,
  onChanged,
  onBusyChange,
}: {
  bookId: string;
  pages: EditablePage[];
  onChanged: () => Promise<void>;
  onBusyChange: (busy: boolean) => void;
}) {
  const [busyPageId, setBusyPageId] = useState<string | null>(null);
  const [feedback, setFeedback] = useState("");

  const changeAccess = async (page: EditablePage) => {
    const nextMode = page.accessMode === "private" ? "inherited" : "private";
    const pageName = page.title || `trang ${page.pageOrder}`;
    const confirmation =
      nextMode === "private"
        ? `Đặt riêng tư cho “${pageName}”? Người được chia sẻ photobook sẽ không đọc được trang này.`
        : `Khôi phục quyền kế thừa cho “${pageName}” từ photobook?`;
    if (busyPageId || !window.confirm(confirmation)) return;

    setBusyPageId(page.id);
    onBusyChange(true);
    setFeedback("");
    try {
      const response = await fetch(
        `/api/photobooks/${encodeURIComponent(bookId)}/pages/${encodeURIComponent(page.id)}/access`,
        {
          method: "PATCH",
          credentials: "same-origin",
          headers: { "Content-Type": "application/json" },
          body: JSON.stringify({
            commandId: crypto.randomUUID(),
            expectedVersion: page.version,
            accessMode: nextMode,
            confirmed: true,
          }),
        },
      );
      if (!response.ok) {
        setFeedback(
          response.status === 409
            ? "Trang đã thay đổi ở nơi khác. Tải lại để cập nhật trạng thái."
            : response.status === 403
              ? "Tài khoản này không có quyền thay đổi quyền của trang."
              : "Chưa thể cập nhật quyền trang. Hãy tải lại và thử lại.",
        );
        return;
      }
      await onChanged();
      setFeedback(
        nextMode === "private"
          ? "Đã đặt trang ở chế độ riêng tư."
          : "Trang đã khôi phục quyền kế thừa.",
      );
    } catch {
      setFeedback(
        "Kết nối bị gián đoạn. Tải lại trạng thái trước khi thử lại.",
      );
    } finally {
      setBusyPageId(null);
      onBusyChange(false);
    }
  };

  return (
    <section className={styles.createCard} aria-labelledby="page-access-title">
      <div className={styles.sectionHeading}>
        <h2 id="page-access-title">Quyền riêng tư từng trang</h2>
      </div>
      <p className={styles.help}>
        Trang kế thừa quyền của photobook trừ khi bạn đặt riêng tư.
      </p>
      <ol className={styles.pageAccessList}>
        {pages.map((page) => {
          const isPrivate = page.accessMode === "private";
          return (
            <li className={styles.pageAccessItem} key={page.id}>
              <div className={styles.pageAccessInfo}>
                <strong>
                  Trang {page.pageOrder}: {page.title}
                </strong>
                <span>
                  {isPrivate ? "Riêng tư" : "Kế thừa quyền photobook"}
                </span>
              </div>
              <button
                className={styles.inlineButton}
                type="button"
                aria-label={
                  isPrivate
                    ? `Khôi phục quyền photobook cho trang ${page.pageOrder}`
                    : `Đặt riêng tư cho trang ${page.pageOrder}`
                }
                onClick={() => void changeAccess(page)}
                disabled={busyPageId !== null}
              >
                {busyPageId === page.id
                  ? "Đang lưu…"
                  : isPrivate
                    ? "Khôi phục quyền"
                    : "Đặt riêng tư"}
              </button>
            </li>
          );
        })}
      </ol>
      {feedback && (
        <p role="status" className={styles.help}>
          {feedback}
        </p>
      )}
    </section>
  );
}
function PageStructureManager({
  bookId,
  bookVersion,
  orientation,
  pages,
  deletedPages,
  selectedPageId,
  onSelectPage,
  onChanged,
}: {
  bookId: string;
  bookVersion: string;
  orientation: "portrait" | "landscape";
  pages: EditablePage[];
  deletedPages: BookDetail["deletedPages"];
  selectedPageId: string | null;
  onSelectPage: (pageId: string) => void;
  onChanged: () => Promise<void>;
}) {
  const [busy, setBusy] = useState(false);
  const [feedback, setFeedback] = useState("");
  const [templateLibraryOpen, setTemplateLibraryOpen] = useState(false);
  const [selectedTemplateId, setSelectedTemplateId] = useState("blank-canvas");
  const pendingCommands = useRef(new Map<string, string>());
  const pendingRecoveryCommands = useRef(new Map<string, string>());
  const [currentTemplateRecovery, setCurrentTemplateRecovery] = useState<{
    recoveryId: string;
    pageId: string;
    pageVersion: number;
  } | null>(null);

  const manageablePages = pages.filter((page) => page.canManage);

  const createPage = async (source?: EditablePage, templateId?: string) => {
    if (busy) return;
    const key = `${templateId ? `template:${templateId}` : source ? `duplicate:${source.id}:${source.version}` : "blank"}:${bookVersion}`;
    const commandId = pendingCommands.current.get(key) ?? crypto.randomUUID();
    pendingCommands.current.set(key, commandId);
    setBusy(true);
    setFeedback("");
    try {
      const response = await fetch(
        `/api/photobooks/${encodeURIComponent(bookId)}/pages`,
        {
          method: "POST",
          credentials: "same-origin",
          headers: { "Content-Type": "application/json" },
          body: JSON.stringify({
            commandId,
            expectedBookVersion: bookVersion,
            ...(templateId
              ? { templateId }
              : source
                ? {
                    sourcePageId: source.id,
                    expectedPageVersion: source.version,
                  }
                : {}),
          }),
        },
      );
      if (!response.ok) {
        if (response.status < 500) pendingCommands.current.delete(key);
        setFeedback(
          response.status === 409
            ? "Photobook hoặc trang đã thay đổi. Tải lại trước khi tiếp tục."
            : response.status === 403
              ? "Tài khoản này không có quyền quản lý trang đã chọn."
              : "Chưa thể lưu thay đổi trang. Hãy tải lại và thử lại.",
        );
        return;
      }
      const result = (await response.json()) as { pageId?: unknown };
      pendingCommands.current.delete(key);
      await onChanged();
      if (templateId) {
        if (typeof result.pageId === "string") onSelectPage(result.pageId);
        setTemplateLibraryOpen(false);
      }
      setFeedback(
        templateId
          ? "Đã thêm trang từ mẫu."
          : source
            ? "Đã sao chép trang."
            : "Đã thêm trang trống.",
      );
    } catch {
      setFeedback(
        "Kết nối bị gián đoạn. Thử lại để xác nhận thao tác đã lưu hay chưa.",
      );
    } finally {
      setBusy(false);
    }
  };

  const replaceCurrentPageTemplate = async (
    templateId: string,
    expectedPageVersion: number,
  ) => {
    const currentPage = pages.find((page) => page.id === selectedPageId);
    if (busy || !currentPage || currentPage.version !== expectedPageVersion)
      return;
    const key = `template-replace:${currentPage.id}:${currentPage.version}:${templateId}:${bookVersion}`;
    const commandId = pendingCommands.current.get(key) ?? crypto.randomUUID();
    pendingCommands.current.set(key, commandId);
    setBusy(true);
    setFeedback("");
    try {
      const response = await fetch(
        `/api/photobooks/${encodeURIComponent(bookId)}/pages/${encodeURIComponent(currentPage.id)}/template`,
        {
          method: "POST",
          credentials: "same-origin",
          headers: { "Content-Type": "application/json" },
          body: JSON.stringify({
            commandId,
            expectedBookVersion: bookVersion,
            expectedPageVersion,
            templateId,
            confirmed: true,
          }),
        },
      );
      if (!response.ok) {
        if (response.status < 500) pendingCommands.current.delete(key);
        setFeedback(
          response.status === 409
            ? "Trang đã thay đổi ở nơi khác. Tải lại trước khi áp dụng template."
            : response.status === 403
              ? "Chưa thể thay template: quyền chỉnh sửa hoặc quyền ảnh đã thay đổi."
              : "Chưa thể thay template. Nội dung hiện tại vẫn còn nguyên.",
        );
        return;
      }
      const result = (await response.json()) as {
        recoveryId?: unknown;
        pageVersion?: unknown;
      };
      pendingCommands.current.delete(key);
      if (
        typeof result.recoveryId !== "string" ||
        typeof result.pageVersion !== "number"
      )
        throw new Error("Missing template recovery receipt");
      setCurrentTemplateRecovery({
        recoveryId: result.recoveryId,
        pageId: currentPage.id,
        pageVersion: result.pageVersion,
      });
      await onChanged();
      setTemplateLibraryOpen(false);
      setFeedback(
        "Đã thay template. Nội dung cũ có thể khôi phục trong 30 ngày.",
      );
    } catch {
      setFeedback(
        "Kết nối bị gián đoạn. Tải lại trang để kiểm tra template và trạng thái khôi phục.",
      );
    } finally {
      setBusy(false);
    }
  };

  const restoreCurrentPageTemplate = async () => {
    const recovery = currentTemplateRecovery;
    const currentPage = recovery
      ? pages.find((page) => page.id === recovery.pageId)
      : undefined;
    if (busy || !recovery || !currentPage) return;
    if (currentPage.version !== recovery.pageVersion) {
      setFeedback(
        "Trang đã được chỉnh sửa sau khi thay template. Tải lại và không thể khôi phục tự động để tránh ghi đè thay đổi mới.",
      );
      return;
    }
    const key = `template-restore:${recovery.recoveryId}:${currentPage.version}:${bookVersion}`;
    const commandId =
      pendingRecoveryCommands.current.get(key) ?? crypto.randomUUID();
    pendingRecoveryCommands.current.set(key, commandId);
    setBusy(true);
    setFeedback("");
    try {
      const response = await fetch(
        `/api/photobooks/${encodeURIComponent(bookId)}/pages/${encodeURIComponent(currentPage.id)}/template/restore`,
        {
          method: "POST",
          credentials: "same-origin",
          headers: { "Content-Type": "application/json" },
          body: JSON.stringify({
            commandId,
            expectedBookVersion: bookVersion,
            expectedPageVersion: currentPage.version,
            recoveryId: recovery.recoveryId,
            confirmed: true,
          }),
        },
      );
      if (!response.ok) {
        if (response.status < 500) pendingRecoveryCommands.current.delete(key);
        setFeedback(
          response.status === 409
            ? "Trang đã thay đổi sau khi áp dụng template. Tải lại rồi thử khôi phục."
            : response.status === 403
              ? "Không thể khôi phục vì quyền trang hoặc quyền đọc ảnh cũ đã thay đổi."
              : "Chưa thể khôi phục nội dung trang.",
        );
        return;
      }
      pendingRecoveryCommands.current.delete(key);
      await onChanged();
      setCurrentTemplateRecovery(null);
      setFeedback("Đã khôi phục nội dung trang trước khi thay template.");
    } catch {
      setFeedback(
        "Kết nối bị gián đoạn khi khôi phục. Tải lại trang để kiểm tra trạng thái.",
      );
    } finally {
      setBusy(false);
    }
  };

  const reorderPage = async (pageId: string, direction: -1 | 1) => {
    if (busy) return;
    const currentIndex = manageablePages.findIndex(
      (page) => page.id === pageId,
    );
    const nextIndex = currentIndex + direction;
    if (
      currentIndex < 0 ||
      nextIndex < 0 ||
      nextIndex >= manageablePages.length
    )
      return;
    const orderedPages = [...manageablePages];
    const [selected] = orderedPages.splice(currentIndex, 1);
    orderedPages.splice(nextIndex, 0, selected);
    const orderedIds = orderedPages.map((page) => page.id);
    const key = `reorder:${orderedIds.join(":")}:${bookVersion}`;
    const commandId = pendingCommands.current.get(key) ?? crypto.randomUUID();
    pendingCommands.current.set(key, commandId);
    setBusy(true);
    setFeedback("");
    try {
      const response = await fetch(
        `/api/photobooks/${encodeURIComponent(bookId)}/pages/reorder`,
        {
          method: "POST",
          credentials: "same-origin",
          headers: { "Content-Type": "application/json" },
          body: JSON.stringify({
            commandId,
            expectedBookVersion: bookVersion,
            pages: orderedPages.map(({ id, version }) => ({ id, version })),
          }),
        },
      );
      if (!response.ok) {
        if (response.status < 500) pendingCommands.current.delete(key);
        setFeedback(
          response.status === 409
            ? "Thứ tự trang đã thay đổi ở nơi khác. Hãy tải lại trước khi di chuyển."
            : response.status === 403
              ? "Tài khoản này không có quyền sắp xếp tất cả các trang trong photobook."
              : "Chưa thể lưu thứ tự trang. Hãy tải lại và thử lại.",
        );
        return;
      }
      pendingCommands.current.delete(key);
      await onChanged();
      setFeedback("Đã cập nhật thứ tự trang.");
    } catch {
      setFeedback(
        "Kết nối bị gián đoạn. Thử lại để xác nhận thứ tự đã được lưu hay chưa.",
      );
    } finally {
      setBusy(false);
    }
  };

  const changePageLifecycle = async (
    page: RecoveryPage,
    action: "delete" | "restore",
  ) => {
    if (busy) return;
    const label = page.title || `trang ${page.pageOrder}`;
    const message =
      action === "delete"
        ? `Đưa “${label}” vào khu vực khôi phục? Nếu có người đang sửa trang, thay đổi phiên bản sẽ được giữ lại và có thể khôi phục. Ảnh gốc trong Thư viện M02 vẫn còn nguyên.`
        : `Khôi phục “${label}” về photobook? Trang sẽ trở lại với cùng nội dung, ID và quyền riêng tư.`;
    if (!window.confirm(message)) return;
    const key = `${action}:${page.id}:${page.version}:${bookVersion}`;
    const commandId =
      pendingRecoveryCommands.current.get(key) ?? crypto.randomUUID();
    pendingRecoveryCommands.current.set(key, commandId);
    setBusy(true);
    setFeedback("");
    try {
      const response = await fetch(
        action === "delete"
          ? `/api/photobooks/${encodeURIComponent(bookId)}/pages/${encodeURIComponent(page.id)}`
          : `/api/photobooks/${encodeURIComponent(bookId)}/pages/${encodeURIComponent(page.id)}/restore`,
        {
          method: action === "delete" ? "DELETE" : "POST",
          credentials: "same-origin",
          headers: { "Content-Type": "application/json" },
          body: JSON.stringify({
            commandId,
            expectedBookVersion: bookVersion,
            expectedPageVersion: page.version,
            confirmed: true,
          }),
        },
      );
      if (!response.ok) {
        if (response.status < 500) pendingRecoveryCommands.current.delete(key);
        setFeedback(
          response.status === 409
            ? "Photobook hoặc trang đã thay đổi ở nơi khác. Hãy tải lại để bảo toàn bản mới nhất rồi thử lại."
            : response.status === 403
              ? "Tài khoản này không có quyền thực hiện thao tác với trang."
              : response.status === 400
                ? "Photobook phải còn ít nhất một trang đang hoạt động."
                : "Chưa thể cập nhật trang. Hãy tải lại để kiểm tra trạng thái.",
        );
        return;
      }
      pendingRecoveryCommands.current.delete(key);
      await onChanged();
      setFeedback(
        action === "delete"
          ? "Đã đưa trang vào khu vực khôi phục. Ảnh gốc M02 vẫn được giữ nguyên."
          : "Đã khôi phục trang cùng nội dung và quyền riêng tư.",
      );
    } catch {
      setFeedback(
        "Kết nối bị gián đoạn. Thử lại để xác nhận trạng thái đã lưu hay chưa.",
      );
    } finally {
      setBusy(false);
    }
  };

  return (
    <section
      className={styles.createCard}
      aria-labelledby="page-structure-title"
    >
      <div className={styles.sectionHeading}>
        <h2 id="page-structure-title">Quản lý trang</h2>
        <button
          className={styles.inlineButton}
          type="button"
          onClick={() => setTemplateLibraryOpen(true)}
          disabled={busy}
        >
          Thư viện mẫu
        </button>
        <button
          className={styles.inlineButton}
          type="button"
          onClick={() => void createPage()}
          disabled={busy}
        >
          {busy ? "Đang lưu…" : "Thêm trang trống"}
        </button>
      </div>
      <ol className={styles.pageAccessList}>
        {pages.map((page) => (
          <li className={styles.pageAccessItem} key={page.id}>
            <div className={styles.pageAccessInfo}>
              <strong>
                Trang {page.pageOrder}: {page.title}
              </strong>
              <span>
                {page.accessMode === "private"
                  ? "Riêng tư"
                  : "Kế thừa quyền photobook"}
              </span>
            </div>
            <button
              className={styles.inlineButton}
              type="button"
              aria-label={`Mở trang ${page.pageOrder} trong trình sửa`}
              aria-pressed={selectedPageId === page.id}
              onClick={() => onSelectPage(page.id)}
            >
              {selectedPageId === page.id ? "Đang mở" : "Mở trang"}
            </button>
            {page.canManage && (
              <>
                <button
                  className={styles.inlineButton}
                  type="button"
                  aria-label={`Sao chép trang ${page.pageOrder}`}
                  onClick={() => void createPage(page)}
                  disabled={busy}
                >
                  Sao chép
                </button>
                <button
                  className={styles.inlineButton}
                  type="button"
                  aria-label={`Di chuyển trang ${page.pageOrder} lên`}
                  onClick={() => void reorderPage(page.id, -1)}
                  disabled={
                    busy ||
                    manageablePages.findIndex((item) => item.id === page.id) <=
                      0
                  }
                >
                  Di chuyển lên
                </button>
                <button
                  className={styles.inlineButton}
                  type="button"
                  aria-label={`Di chuyển trang ${page.pageOrder} xuống`}
                  onClick={() => void reorderPage(page.id, 1)}
                  disabled={
                    busy ||
                    manageablePages.findIndex((item) => item.id === page.id) >=
                      manageablePages.length - 1
                  }
                >
                  Di chuyển xuống
                </button>
                <button
                  className={styles.inlineButton}
                  type="button"
                  aria-label={`Đưa trang ${page.pageOrder} vào khu vực khôi phục`}
                  onClick={() => void changePageLifecycle(page, "delete")}
                  disabled={busy || pages.length <= 1}
                >
                  Xóa trang
                </button>
              </>
            )}
          </li>
        ))}
      </ol>
      {bookVersion && (
        <section aria-labelledby="page-recovery-title">
          <h3 id="page-recovery-title">Trang có thể khôi phục</h3>
          {deletedPages.length === 0 ? (
            <p className={styles.help}>
              Chưa có trang nào trong khu vực khôi phục.
            </p>
          ) : (
            <ol className={styles.pageAccessList}>
              {deletedPages.map((page) => (
                <li className={styles.pageAccessItem} key={page.id}>
                  <div className={styles.pageAccessInfo}>
                    <strong>{page.title || `Trang ${page.pageOrder}`}</strong>
                    <span>
                      {page.accessMode === "private"
                        ? "Riêng tư"
                        : "Kế thừa quyền photobook"}
                    </span>
                  </div>
                  <button
                    className={styles.inlineButton}
                    type="button"
                    aria-label={`Khôi phục ${page.title || `trang ${page.pageOrder}`}`}
                    onClick={() => void changePageLifecycle(page, "restore")}
                    disabled={busy}
                  >
                    Khôi phục
                  </button>
                </li>
              ))}
            </ol>
          )}
        </section>
      )}
      {templateLibraryOpen && (
        <PhotobookTemplateLibrary
          currentPage={pages.find((page) => page.id === selectedPageId) ?? null}
          orientation={orientation}
          selectedTemplateId={selectedTemplateId}
          busy={busy}
          feedback={feedback}
          onSelect={setSelectedTemplateId}
          onApply={(templateId) => void createPage(undefined, templateId)}
          onReplaceCurrent={(templateId, expectedPageVersion) =>
            void replaceCurrentPageTemplate(templateId, expectedPageVersion)
          }
          onClose={() => setTemplateLibraryOpen(false)}
        />
      )}
      {currentTemplateRecovery && (
        <div
          className={styles.createCard}
          role="region"
          aria-label="Khôi phục template trang"
        >
          <p className={styles.help}>
            Nội dung trang trước đó được lưu để khôi phục đến 30 ngày.
          </p>
          <button
            className={styles.inlineButton}
            type="button"
            onClick={() => void restoreCurrentPageTemplate()}
            disabled={busy}
          >
            Khôi phục nội dung trước khi thay template
          </button>
        </div>
      )}
      {feedback && (
        <p role="status" className={styles.help}>
          {feedback}
        </p>
      )}
    </section>
  );
}

export default function PhotobookDetail({ bookId }: { bookId: string }) {
  const [book, setBook] = useState<BookDetail | null>(null);
  const mediaHistory = useRef<CanvasMediaHistory>(null);
  const [simplePageId, setSimplePageId] = useState<string | null>(null);
  const [canvasClipboard, setCanvasClipboard] =
    useState<CanvasClipboard | null>(null);
  const [selectedPageId, setSelectedPageId] = useState<string | null>(null);
  const [state, setState] = useState<"loading" | "ready" | "missing" | "error">(
    "loading",
  );
  const [collaborationEpoch, setCollaborationEpoch] = useState(0);
  const [pageProvider, setPageProvider] = useState<
    import("@hocuspocus/provider").HocuspocusProvider | null
  >(null);
  const readerTouch = useRef<{ x: number; y: number } | null>(null);
  const [readerMotion, setReaderMotion] = useState<"auto" | "flip" | "simple">(
    "auto",
  );
  const [readerLayout, setReaderLayout] = useState<
    "auto" | "single" | "spread"
  >("auto");
  const [readerDirection, setReaderDirection] = useState<-1 | 1>(1);
  const [readerPreview, setReaderPreview] = useState(false);
  const [compactReader, setCompactReader] = useState(false);
  const [wideReader, setWideReader] = useState(false);
  const [reducedMotion, setReducedMotion] = useState(false);
  const [supportsFlip, setSupportsFlip] = useState(true);
  const [publishing, setPublishing] = useState(false);
  const [bookRefreshing, setBookRefreshing] = useState(false);
  const [changingPageAccess, setChangingPageAccess] = useState(false);
  const [message, setMessage] = useState("");
  const [error, setError] = useState("");
  const [refreshFailed, setRefreshFailed] = useState(false);
  const advancedEditorDirty = useRef(false);
  const collaborationPending = useRef(false);
  const [collaborationState, setCollaborationState] = useState<{
    pageId: string;
    status: string;
  } | null>(null);
  const [remotePendingChanges, setRemotePendingChanges] = useState<{
    pageId: string;
    pending: boolean | null;
  } | null>(null);
  const [selectedCanvasElementId, setSelectedCanvasElementId] =
    useState<string | null>(null);
  const collaborationStateRef = useRef<{
    pageId: string;
    status: string;
  } | null>(null);
  const [hasPendingText, setHasPendingText] = useState(false);
  const [hasCanvasDraft, setHasCanvasDraft] = useState(false);
  const remotePageChangePending = useRef(false);
  const bookRefreshSequence = useRef(0);
  const remoteRefreshTimer = useRef<ReturnType<typeof setTimeout> | null>(null);
  const readThrottled = useRef(false);

  const loadBook = async (
    requestedSource: "current" | "draft" | "published" = book?.source ??
      "current",
  ) => {
    if (advancedEditorDirty.current) {
      remotePageChangePending.current = true;
      setMessage((current) =>
        advancedEditorDirty.current &&
        current ===
          "Có chỉnh sửa Canvas chưa lưu. Hãy lưu hoặc hoàn tác trước khi chuyển trang."
          ? current
          : "Có chỉnh sửa Canvas chưa lưu. Hãy lưu hoặc hoàn tác trước khi đồng bộ trang.",
      );
      return;
    }
    if (readThrottled.current) {
      remotePageChangePending.current = true;
      return;
    }
    if (remoteRefreshTimer.current) clearTimeout(remoteRefreshTimer.current);
    remoteRefreshTimer.current = null;
    const sequence = ++bookRefreshSequence.current;
    let retryScheduled = false;
    setBookRefreshing(true);
    try {
      const query =
        requestedSource === "current" ? "" : `?source=${requestedSource}`;
      const response = await fetch(
        `/api/photobooks/${encodeURIComponent(bookId)}${query}`,
        {
          cache: "no-store",
          credentials: "same-origin",
        },
      );
      if (sequence !== bookRefreshSequence.current) return;
      if (collaborationPending.current) {
        remotePageChangePending.current = true;
        setMessage((current) =>
          advancedEditorDirty.current &&
          current ===
            "Có chỉnh sửa Canvas chưa lưu. Hãy lưu hoặc hoàn tác trước khi chuyển trang."
            ? current
            : "Trang hoặc kết nối đã thay đổi. Nội dung chưa được xác nhận vẫn được giữ để bạn sao chép.",
        );
        return;
      }
      if (
        response.status === 404 ||
        response.status === 401 ||
        response.status === 403
      ) {
        setState("missing");
        return;
      }
      if (response.status === 429) {
        const seconds = Number(response.headers.get("Retry-After"));
        const delay =
          Number.isFinite(seconds) && seconds > 0
            ? Math.min(seconds, 60) * 1_000
            : 1_000;
        setMessage(
          "Đang chờ để đồng bộ lại trang. Các nội dung hiện tại vẫn được giữ.",
        );
        readThrottled.current = true;
        retryScheduled = true;
        remoteRefreshTimer.current = setTimeout(() => {
          remoteRefreshTimer.current = null;
          readThrottled.current = false;
          void loadBook(requestedSource);
        }, delay);
        return;
      }
      if (!response.ok) {
        throw new Error("Book refresh failed");
      }
      const data: { book?: BookDetail } = await response.json();
      if (sequence !== bookRefreshSequence.current) return;
      if (collaborationPending.current || advancedEditorDirty.current) {
        remotePageChangePending.current = true;
        setMessage((current) =>
          advancedEditorDirty.current &&
          current ===
            "Có chỉnh sửa Canvas chưa lưu. Hãy lưu hoặc hoàn tác trước khi chuyển trang."
            ? current
            : "Người cộng tác đã lưu thay đổi trang. Các chỉnh sửa đang nhập của bạn được giữ; trang sẽ đồng bộ khi hoàn tất.",
        );
        return;
      }
      if (data.book) {
        remotePageChangePending.current = false;
        setRefreshFailed(false);
        setBook(data.book);
        setState("ready");
        setMessage((current) =>
          current ===
          "Đang chờ để đồng bộ lại trang. Các nội dung hiện tại vẫn được giữ."
            ? ""
            : current,
        );
      } else {
        setState("missing");
      }
    } catch {
      if (sequence !== bookRefreshSequence.current) return;
      remotePageChangePending.current = true;
      setRefreshFailed(true);
    } finally {
      if (sequence === bookRefreshSequence.current && !retryScheduled)
        setBookRefreshing(false);
    }
  };

  const onAdvancedEditorDirtyChange = (dirty: boolean) => {
    advancedEditorDirty.current = dirty;
    setHasCanvasDraft(dirty);
    if (
      !dirty &&
      !collaborationPending.current &&
      remotePageChangePending.current
    ) {
      remotePageChangePending.current = false;
      setMessage("");
      void loadBook();
    }
  };

  const onCollaborationGenerationChanged = () => {
    if (collaborationPending.current) return;
    setCollaborationEpoch((current) => current + 1);
    void loadBook();
  };

  const onCollaborationPendingChange = (pending: boolean) => {
    collaborationPending.current = pending;
    setHasPendingText(pending);
    if (
      !pending &&
      !advancedEditorDirty.current &&
      remotePageChangePending.current
    ) {
      remotePageChangePending.current = false;
      setMessage("");
      void loadBook();
    }
  };

  useEffect(() => {
    const warnBeforeUnload = (event: BeforeUnloadEvent) => {
      if (!collaborationPending.current && !advancedEditorDirty.current) return;
      event.preventDefault();
      event.returnValue = "";
    };
    window.addEventListener("beforeunload", warnBeforeUnload);
    return () => window.removeEventListener("beforeunload", warnBeforeUnload);
  }, []);

  const onRemotePageChanged = () => {
    if (readThrottled.current) {
      remotePageChangePending.current = true;
      return;
    }
    if (remoteRefreshTimer.current) clearTimeout(remoteRefreshTimer.current);
    remoteRefreshTimer.current = null;
    if (advancedEditorDirty.current || collaborationPending.current) {
      remotePageChangePending.current = true;
      setMessage((current) =>
        advancedEditorDirty.current &&
        current ===
          "Có chỉnh sửa Canvas chưa lưu. Hãy lưu hoặc hoàn tác trước khi chuyển trang."
          ? current
          : "Người cộng tác đã lưu thay đổi trang. Các chỉnh sửa đang nhập của bạn được giữ; trang sẽ đồng bộ khi hoàn tất.",
      );
      return;
    }
    setMessage("");
    remoteRefreshTimer.current = setTimeout(() => {
      remoteRefreshTimer.current = null;
      void loadBook();
    }, 1_000);
  };

  useEffect(
    () => () => {
      if (remoteRefreshTimer.current) clearTimeout(remoteRefreshTimer.current);
    },
    [],
  );

  useEffect(() => {
    let active = true;
    let retryTimer: ReturnType<typeof setTimeout> | null = null;
    const load = async () => {
      try {
        const response = await fetch(
          `/api/photobooks/${encodeURIComponent(bookId)}`,
          {
            cache: "no-store",
            credentials: "same-origin",
          },
        );
        if (!active) return;
        if (
          response.status === 404 ||
          response.status === 401 ||
          response.status === 403
        ) {
          setState("missing");
          return;
        }
        if (response.status === 429) {
          const seconds = Number(response.headers.get("Retry-After"));
          const delay =
            Number.isFinite(seconds) && seconds > 0
              ? Math.min(seconds, 60) * 1_000
              : 1_000;
          setMessage(
            "Đang chờ để đồng bộ lại trang. Các nội dung hiện tại vẫn được giữ.",
          );
          retryTimer = setTimeout(() => void load(), delay);
          return;
        }
        if (!response.ok) {
          setState("error");
          return;
        }
        const data: { book?: BookDetail } = await response.json();
        if (!active) return;
        if (data.book) {
          const target = new URLSearchParams(window.location.hash.slice(1)).get("page");
          const authorized = data.book.pages.find((page) => page.id === target);
          setSelectedPageId(authorized?.id ?? null);
          setBook(data.book);
          setState("ready");
          setMessage((current) =>
            current ===
            "Đang chờ để đồng bộ lại trang. Các nội dung hiện tại vẫn được giữ."
              ? ""
              : current,
          );
        } else {
          setState("missing");
        }
      } catch {
        if (active) setState("error");
      }
    };
    void load();
    return () => {
      active = false;
      if (retryTimer) clearTimeout(retryTimer);
    };
  }, [bookId]);

  useEffect(() => {
    const compact = window.matchMedia("(max-width: 700px)");
    const wide = window.matchMedia("(min-width: 900px)");
    const reduced = window.matchMedia("(prefers-reduced-motion: reduce)");
    const update = () => {
      setCompactReader(compact.matches);
      setWideReader(wide.matches);
      setReducedMotion(reduced.matches);
      setSupportsFlip(CSS.supports("transform-style", "preserve-3d"));
    };
    update();
    compact.addEventListener("change", update);
    wide.addEventListener("change", update);
    reduced.addEventListener("change", update);
    return () => {
      compact.removeEventListener("change", update);
      wide.removeEventListener("change", update);
      reduced.removeEventListener("change", update);
    };
  }, []);

  const publish = async () => {
    if (
      !book ||
      publishing ||
      refreshFailed ||
      remotePageChangePending.current ||
      readThrottled.current ||
      !canPublish ||
      collaborationPending.current ||
      advancedEditorDirty.current ||
      collaborationStateRef.current?.pageId !== displayPage?.id ||
      collaborationStateRef.current?.status !== "saved" ||
      remotePendingForCurrentPage !== false
    )
      return;
    if (
      !window.confirm(
        "Xuất bản bản hiện tại? Bản này sẽ được lưu thành một ấn bản cố định.",
      )
    )
      return;
    setPublishing(true);
    setMessage("");
    setError("");
    try {
      const response = await fetch(
        `/api/photobooks/${encodeURIComponent(bookId)}/publish`,
        {
          method: "POST",
          credentials: "same-origin",
          headers: { "Content-Type": "application/json" },
          body: JSON.stringify({
            commandId: crypto.randomUUID(),
            version: Number(book.version),
            confirmed: true,
          }),
        },
      );
      if (!response.ok) {
        setError(
          response.status === 403
            ? "Tài khoản này không có quyền xuất bản."
            : "Chưa thể xuất bản photobook. Hãy tải lại và thử lại.",
        );
        return;
      }
      setMessage(
        "Đã xuất bản. Người được chia sẻ có quyền Viewer hoặc Commenter có thể đọc bản này.",
      );
      await loadBook();
    } catch {
      setError(
        "Kết nối bị gián đoạn. Hãy tải lại trạng thái trước khi thử lại.",
      );
    } finally {
      setPublishing(false);
    }
  };

  if (state === "loading")
    return (
      <p className={styles.empty} role="status">
        Đang mở photobook…
      </p>
    );
  if (state === "missing")
    return (
      <section className={styles.empty} role="status">
        <h1>Không tìm thấy photobook</h1>
        <p>Photobook không tồn tại hoặc tài khoản này không có quyền xem.</p>
        <Link href="/photobooks">Quay lại thư viện</Link>
      </section>
    );
  if (state === "error" || !book)
    return (
      <section className={styles.empty} role="alert">
        <h1>Chưa thể mở photobook</h1>
        <p>Hãy kiểm tra kết nối rồi thử lại.</p>
        <Link href="/photobooks">Quay lại thư viện</Link>
      </section>
    );

  const displayPage =
    book.pages.find((page) => page.id === selectedPageId) ?? book.pages[0];
  const remotePendingForCurrentPage =
    remotePendingChanges?.pageId === displayPage?.id
      ? remotePendingChanges.pending
      : null;
  const canPublish =
    !hasPendingText &&
    !hasCanvasDraft &&
    collaborationState?.pageId === displayPage?.id &&
    collaborationState?.status === "saved" &&
    remotePendingForCurrentPage === false;
  const isReader =
    readerPreview ||
    book.source === "published" ||
    (!book.can_edit && book.status === "published");
  const readerIndex = book.pages.findIndex(
    (page) => page.id === displayPage?.id,
  );
  const effectiveSpread =
    isReader &&
    wideReader &&
    readerLayout !== "single" &&
    book.pages.length > 1;
  const companionIndex = effectiveSpread
    ? readerIndex + 1 < book.pages.length
      ? readerIndex + 1
      : readerIndex - 1
    : -1;
  const companionPage = book.pages[companionIndex];
  const companionBefore = companionIndex < readerIndex;
  const effectiveReaderMotion =
    reducedMotion ||
    !supportsFlip ||
    readerMotion === "simple" ||
    (readerMotion === "auto" && compactReader)
      ? "simple"
      : "flip";
  const selectReaderPage = (pageId: string) => {
    const nextIndex = book.pages.findIndex((page) => page.id === pageId);
    if (!isReader || nextIndex < 0 || nextIndex === readerIndex) return;
    setReaderDirection(nextIndex < readerIndex ? -1 : 1);
    setSelectedPageId(pageId);
  };
  const turnReaderPage = (direction: -1 | 1) => {
    const nextPage = book.pages[readerIndex + direction];
    if (nextPage) selectReaderPage(nextPage.id);
  };

  return (
    <div className={styles.shell}>
      {refreshFailed && (
        <div role="status" className={styles.help}>
          <p>
            Chưa tải được trạng thái photobook mới nhất. Nội dung đang hiển thị
            có thể chưa cập nhật.
          </p>
          <button
            type="button"
            onClick={() => void loadBook()}
            disabled={hasCanvasDraft || hasPendingText}
          >
            Thử đồng bộ lại photobook
          </button>
        </div>
      )}
      <header className={styles.hero}>
        <p className={styles.eyebrow}>
          OUR SPACE ·{" "}
          {book.status === "published" ? "PUBLISHED READER" : "BẢN NHÁP"}
        </p>
        <h1>{book.title}</h1>
        {book.description && <p className={styles.lede}>{book.description}</p>}
        {book.presentation && (
          <section aria-label="Tổng quan photobook" className={presentationStyles.overview}>
            <BookCover mediaId={book.presentation.coverMediaId} title={book.title} />
            <BookPresentation data={book.presentation} created={book.created_at}
              updated={book.updated_at} count={book.pages.length} />
          </section>
        )}
        <p className={styles.privacy}>
          🔒{" "}
          {book.source === "published"
            ? "Ấn bản đã xuất bản"
            : "Bản nháp hiện tại"}{" "}
          · {book.orientation === "portrait" ? "Khổ dọc" : "Khổ ngang"}
        </p>
        {!isReader && book.can_manage_page_access && (
          <Link
            className={styles.openLink}
            href={`/account/permissions/${encodeURIComponent(book.id)}`}
          >
            Quản lý chia sẻ photobook <span aria-hidden="true">→</span>
          </Link>
        )}
        {!isReader && book.can_manage_page_access && (
          <PublicationHistory
            key={`history:${book.id}`}
            bookId={book.id}
            hasUnconfirmedChanges={hasPendingText || hasCanvasDraft}
            onRestored={loadBook}
          />
        )}
        {!isReader && book.source === "draft" && book.can_edit && (
          <PhotobookOrientationManager
            key={`orientation:${book.id}`}
            bookId={book.id}
            orientation={book.orientation}
            version={book.version}
            pages={book.pages}
            onRefresh={loadBook}
          />
        )}
        {book.sourceOptions.draft && book.sourceOptions.published && (
          <label>
            Ấn bản đang xem
            <select
              aria-label="Chọn ấn bản để đọc"
              value={book.source}
              onChange={(event) => {
                setReaderPreview(true);
                void loadBook(
                  event.currentTarget.value as "draft" | "published",
                );
              }}
              disabled={hasCanvasDraft || hasPendingText || publishing}
            >
              <option value="draft">Bản nháp hiện tại</option>
              <option value="published">Ấn bản đã xuất bản</option>
            </select>
          </label>
        )}
        {readerPreview && book.source === "draft" && book.can_edit && (
          <button type="button" onClick={() => setReaderPreview(false)}>
            Mở bản nháp để chỉnh sửa
          </button>
        )}
        <p role="note">Chỉ các trang và ảnh được phép truy cập mới xuất hiện ở đây.</p>
        {!isReader && book.can_manage_page_access && (
          <>
            <PhotobookPublishPermissionManager
              key={`publish-permission:${book.id}`}
              bookId={book.id}
            />
            <PhotobookPermissionHistory bookId={book.id} />
          </>
        )}
        {!isReader && book.status === "draft" && (
          <>
            <button
              type="button"
              onClick={publish}
              disabled={
                publishing ||
                bookRefreshing ||
                refreshFailed ||
                changingPageAccess ||
                remotePendingForCurrentPage !== false ||
                !canPublish
              }
            >
              {publishing ? "Đang xuất bản…" : "Xuất bản"}
            </button>
            {!canPublish && (
              <p role="status">
                {remotePendingForCurrentPage === true
                  ? "Người cộng tác còn thay đổi chưa lưu. Chờ trạng thái lưu của họ trước khi xuất bản."
                  : remotePendingForCurrentPage === false
                    ? "Chờ đồng bộ và lưu mọi thay đổi trước khi xuất bản."
                    : "Đang xác minh hoặc kết nối lại trạng thái lưu của người cộng tác."}
              </p>
            )}
          </>
        )}
        {message && <p role="status">{message}</p>}
        {error && <p role="alert">{error}</p>}
      </header>
      {isReader && book.pages.length > 1 && (
        <nav
          className={styles.readerNav}
          aria-label="Điều hướng trang đã xuất bản"
        >
          <p aria-live="polite">
            Trang {displayPage?.pageOrder ?? 1} / {book.pages.length}
          </p>
          <div className={styles.historyActions}>
            <button
              type="button"
              onClick={() => turnReaderPage(-1)}
              disabled={readerIndex <= 0}
            >
              Trang trước
            </button>
            <button
              type="button"
              onClick={() => turnReaderPage(1)}
              disabled={readerIndex >= book.pages.length - 1}
            >
              Trang tiếp
            </button>
          </div>
          <div className={styles.readerMotion}>
            <label htmlFor="reader-motion">Hiệu ứng chuyển trang</label>
            <select
              id="reader-motion"
              value={readerMotion}
              onChange={(event) =>
                setReaderMotion(
                  event.target.value as "auto" | "flip" | "simple",
                )
              }
            >
              <option value="auto">Tự động</option>
              <option value="flip">Lật trang</option>
              <option value="simple">Chuyển đơn giản</option>
            </select>
            <span role="status">
              Đang dùng{" "}
              {effectiveReaderMotion === "flip"
                ? "lật trang"
                : "chuyển đơn giản"}
            </span>
          </div>
          <div className={styles.readerMotion}>
            <label htmlFor="reader-layout">Hiển thị trang</label>
            <select
              id="reader-layout"
              value={readerLayout}
              onChange={(event) =>
                setReaderLayout(
                  event.target.value as "auto" | "single" | "spread",
                )
              }
            >
              <option value="auto">Tự động</option>
              <option value="single">Một trang</option>
              <option value="spread" disabled={!wideReader}>
                Hai trang
              </option>
            </select>
            <span aria-live="polite">
              Đang xem {effectiveSpread ? "hai trang" : "một trang"}
            </span>
          </div>
          <ol>
            {book.pages.map((page) => (
              <li key={page.id}>
                <button
                  type="button"
                  aria-label={`Trang ${page.pageOrder}: ${page.title}`}
                  aria-current={
                    displayPage?.id === page.id ? "page" : undefined
                  }
                  onClick={() => selectReaderPage(page.id)}
                >
                  <PhotobookReaderCanvas
                    elements={page.content.elements}
                    orientation={book.orientation}
                    background={page.content.background}
                    transition="simple"
                    thumbnail
                  />
                  <span>Trang {page.pageOrder}</span>
                  <strong>{page.title}</strong>
                </button>
              </li>
            ))}
          </ol>
        </nav>
      )}
      <div
        className={companionPage ? styles.readerSpread : undefined}
        data-reader-layout={companionPage ? "spread" : "single"}
      >
        <section
          className={styles.createCard}
          style={{
            ...photobookBackgroundStyle(displayPage?.content.background),
            touchAction: isReader ? "pan-y pinch-zoom" : undefined,
          }}
          aria-labelledby="opening-page-title"
          tabIndex={isReader ? 0 : undefined}
          onKeyDown={(event) => {
            if (
              !isReader ||
              event.target !== event.currentTarget ||
              event.altKey ||
              event.ctrlKey ||
              event.metaKey ||
              event.shiftKey
            )
              return;
            if (event.key === "ArrowLeft" || event.key === "ArrowRight") {
              event.preventDefault();
              turnReaderPage(event.key === "ArrowLeft" ? -1 : 1);
            }
          }}
          onTouchStart={(event) => {
            readerTouch.current = null;
            if (
              !isReader ||
              event.touches.length !== 1 ||
              (event.target instanceof Element &&
                event.target.closest(
                  "button, a, input, textarea, select, [contenteditable]",
                ))
            )
              return;
            const touch = event.touches[0];
            readerTouch.current = { x: touch.clientX, y: touch.clientY };
          }}
          onTouchMove={(event) => {
            if (event.touches.length !== 1) readerTouch.current = null;
          }}
          onTouchCancel={() => {
            readerTouch.current = null;
          }}
          onTouchEnd={(event) => {
            const start = readerTouch.current;
            readerTouch.current = null;
            if (
              !start ||
              event.touches.length !== 0 ||
              event.changedTouches.length !== 1
            )
              return;
            const touch = event.changedTouches[0];
            const dx = touch.clientX - start.x;
            const dy = touch.clientY - start.y;
            if (Math.abs(dx) >= 50 && Math.abs(dx) > Math.abs(dy) * 2)
              turnReaderPage(dx < 0 ? 1 : -1);
          }}
        >
          <p className={styles.kicker}>TRANG {displayPage?.pageOrder ?? 1}</p>
          <h2 id="opening-page-title">
            {displayPage?.title ?? "Trang mở đầu"}
          </h2>
          {!isReader && pageTextElement(displayPage)?.text && (
            <p className={styles.lede}>{pageTextElement(displayPage)?.text}</p>
          )}
          {book.can_edit && !isReader && displayPage ? (
            book.status === "draft" ? (
              <>
                <PhotobookCollaborationEditor
                  key={`${displayPage.id}:collaboration:${collaborationEpoch}`}
                  bookId={bookId}
                  pageId={displayPage.id}
                  title={displayPage.title}
                  text={pageTextElement(displayPage)?.text ?? ""}
                  role={book.can_manage_page_access ? "Owner" : "Editor"}
                  onSaved={async () => onRemotePageChanged()}
                  onPageChanged={onRemotePageChanged}
                  onPendingChange={onCollaborationPendingChange}
                  onStatusChange={(pageId, status) => {
                    collaborationStateRef.current = { pageId, status };
                    setCollaborationState({ pageId, status });
                  }}
                  onGenerationChanged={onCollaborationGenerationChanged}
                  onRemotePendingChange={(pageId, pending) =>
                    setRemotePendingChanges({ pageId, pending })
                  }
                  pendingCanvasDraft={hasCanvasDraft}
                  selectedElementId={selectedCanvasElementId}
                  onProvider={setPageProvider}
                />
                <PhotobookAdvancedLayoutEditor
                  key={`${displayPage.id}:layout`}
                  provider={pageProvider}
                  mediaHistory={mediaHistory}
                  templateId={displayPage.content.templateId}
                  templateSlotIds={displayPage.content.templateSlotIds}
                  simple={simplePageId === displayPage.id}
                  onModeChange={(simple) => setSimplePageId(simple ? displayPage.id : null)}
                  clipboard={canvasClipboard}
                  onClipboardChange={setCanvasClipboard}
                  bookId={bookId}
                  pageId={displayPage.id}
                  pageVersion={displayPage.version}
                  background={displayPage.content.background ?? null}
                  orientation={book.orientation}
                  elements={displayPage.content.elements}
                  bodyTextElementId={pageTextElement(displayPage)?.id ?? null}
                  onSaved={loadBook}
                  onDirtyChange={onAdvancedEditorDirtyChange}
                  onSelectionChange={setSelectedCanvasElementId}
                />
              </>
            ) : (
              <PhotobookPublishedDraftEditor
                bookId={bookId}
                pageId={displayPage.id}
                version={displayPage.version}
                title={displayPage.title}
                text={pageTextElement(displayPage)?.text ?? ""}
                elementId={pageTextElement(displayPage)?.id}
                onSaved={loadBook}
              />
            )
          ) : (
            <>
              <p className={styles.help}>
                Nội dung này được đọc từ ấn bản đã lưu tại thời điểm xuất bản.
              </p>
              <p className={styles.meta}>
                {displayPage?.content.elements.length ?? 0} thành phần
              </p>
              {displayPage && (
                <PhotobookReaderCanvas
                  key={displayPage.id + ":" + displayPage.version}
                  elements={displayPage.content.elements}
                  orientation={book.orientation}
                  background={displayPage.content.background}
                  transition={
                    effectiveReaderMotion === "simple"
                      ? "simple"
                      : readerDirection === 1
                        ? "flip-forward"
                        : "flip-backward"
                  }
                />
              )}
            </>
          )}
          {!isReader && displayPage && (simplePageId !== displayPage.id || book.status !== "draft") && (
            <PhotobookPageMedia
              key={displayPage.id}
              onAdded={(elementId, version) => {
                if (mediaHistory.current?.pageId === displayPage.id)
                  mediaHistory.current.added(elementId, version);
              }}
              onRemove={async (elementId) => {
                if (mediaHistory.current?.pageId === displayPage.id)
                  await mediaHistory.current.remove(elementId);
              }}
              bookId={bookId}
              pageId={displayPage.id}
              pageVersion={displayPage.version}
              elements={displayPage.content.elements}
              canEdit={book.can_edit && book.status === "draft"}
              onPlaced={loadBook}
            />
          )}
          <p className={styles.meta}>
            ID trang {displayPage?.id ?? "đang cập nhật"}
          </p>
          {displayPage && (
            <InteractionPanel
              key={`m09-page-${displayPage.id}`}
              sourceModule="M01"
              targetType="page"
              targetId={displayPage.id}
              defaultExpanded={false}
            />
          )}
        </section>
        {companionPage && (
          <section
            className={`${styles.createCard} ${styles.readerCompanion} ${
              companionBefore ? styles.readerCompanionBefore : ""
            }`}
            aria-label={`Trang kề: ${companionPage.title}`}
            style={photobookBackgroundStyle(companionPage.content.background)}
          >
            <p className={styles.kicker}>TRANG {companionPage.pageOrder}</p>
            <h2>{companionPage.title}</h2>
            <button
              type="button"
              className={styles.inlineButton}
              onClick={() => selectReaderPage(companionPage.id)}
            >
              Đọc trang này
            </button>
            <PhotobookReaderCanvas
              key={companionPage.id + ":" + companionPage.version}
              elements={companionPage.content.elements}
              orientation={book.orientation}
              background={companionPage.content.background}
              transition="simple"
              companion
            />
          </section>
        )}
      </div>
      {!isReader && book.can_manage_page_access && (
        <PagePrivacyManager
          bookId={bookId}
          pages={book.pages}
          onChanged={loadBook}
          onBusyChange={setChangingPageAccess}
        />
      )}
      {book.can_edit && !isReader && (
        <PageStructureManager
          bookId={bookId}
          bookVersion={book.version}
          orientation={book.orientation}
          pages={book.pages}
          deletedPages={book.deletedPages}
          selectedPageId={displayPage?.id ?? null}
          onSelectPage={(pageId) => {
            if (pageId !== displayPage?.id && advancedEditorDirty.current) {
              setMessage(
                "Có chỉnh sửa Canvas chưa lưu. Hãy lưu hoặc hoàn tác trước khi chuyển trang.",
              );
              return;
            }
            if (collaborationPending.current) {
              setMessage(
                "Nội dung chưa được xác nhận. Hãy sao chép hoặc chờ đồng bộ trước khi chuyển trang.",
              );
              return;
            }
            setSelectedPageId(pageId);
          }}
          onChanged={loadBook}
        />
      )}
      <InteractionPanel
        key={`m09-book-${book.id}`}
        sourceModule="M01"
        targetType="photobook"
        targetId={book.id}
        defaultExpanded={false}
      />
      <PhotobookPdfExport
        key={`${book.id}:${book.source}:${book.publicationId}:${book.version}:${JSON.stringify(book.pages)}`}
        book={book}
      />
    </div>
  );
}
