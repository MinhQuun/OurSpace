"use client";

import { useRef, useState } from "react";
import { getPhotobookCanvasElements, type LayoutElement } from "../page-layout";

export type CanvasClipboard = {
  bookId: string;
  pageId: string;
  elementId: string;
  fingerprint: string;
};

type CopyCommand = {
  commandId: string;
  elementId: string;
  sourceBookId: string;
  sourcePageId: string;
  sourceElementId: string;
  expectedVersion: number;
  expectedSourceVersion: number;
  confirmed: true;
};

type CurrentBook = {
  can_edit: boolean;
  pages: { id: string; version: number; content: { elements: unknown[] } }[];
};

function reference(
  bookId: string,
  pageId: string,
  elements: unknown[],
  elementId: string | null,
): CanvasClipboard | null {
  const matches = getPhotobookCanvasElements(elements).filter(
    (element) => element.id === elementId,
  );
  if (matches.length !== 1) return null;
  return {
    bookId,
    pageId,
    elementId: matches[0].id,
    fingerprint: JSON.stringify(matches[0]),
  };
}

async function readBook(bookId: string): Promise<CurrentBook> {
  const response = await fetch(
    `/api/photobooks/${encodeURIComponent(bookId)}`,
    {
      cache: "no-store",
      credentials: "same-origin",
    },
  );
  if (!response.ok)
    throw new Error(
      response.status === 429
        ? "Đang chờ đồng bộ. Hãy thử lại sau một lát."
        : response.status === 401 ||
            response.status === 403 ||
            response.status === 404
          ? "Quyền truy cập nguồn hoặc trang đích đã thay đổi."
          : "Chưa thể kiểm tra trang mới nhất. Hãy thử lại.",
    );
  const { book } = (await response.json()) as { book?: CurrentBook };
  if (!book?.can_edit || !Array.isArray(book.pages))
    throw new Error("Không có quyền sửa trang nguồn hoặc trang đích.");
  return book;
}

export default function CanvasCopyControls({
  bookId,
  pageId,
  elements,
  selectedId,
  clipboard,
  onClipboardChange,
  disabled,
  onBusyChange,
  onSaved,
  onInserted,
}: {
  bookId: string;
  pageId: string;
  elements: unknown[];
  selectedId: string | null;
  clipboard: CanvasClipboard | null;
  onClipboardChange: (value: CanvasClipboard | null) => void;
  disabled: boolean;
  onBusyChange: (busy: boolean) => void;
  onSaved: () => Promise<void>;
  onInserted: (
    elementId: string,
    commandId: string,
    snapshot: LayoutElement,
  ) => void;
}) {
  const request = useRef<CopyCommand | null>(null);
  const requestSnapshot = useRef<LayoutElement | null>(null);
  const inFlight = useRef(false);
  const [saving, setSaving] = useState(false);
  const [pending, setPending] = useState(false);
  const [feedback, setFeedback] = useState("");
  const selected = reference(bookId, pageId, elements, selectedId);

  const copy = () => {
    if (disabled || inFlight.current || request.current || !selected) return;
    onClipboardChange(selected);
    setFeedback("Đã sao chép phần tử. Chọn trang đích rồi bấm Dán phần tử.");
  };

  const paste = async (source: CanvasClipboard | null, retry = false) => {
    if (
      inFlight.current ||
      (retry ? !request.current : disabled || !!request.current || !source)
    )
      return;
    inFlight.current = true;
    setSaving(true);
    onBusyChange(true);
    setFeedback("");
    try {
      if (!retry && source) {
        const sourceBook = await readBook(source.bookId);
        const targetBook =
          source.bookId === bookId ? sourceBook : await readBook(bookId);
        const sourcePage = sourceBook.pages.find(
          (page) => page.id === source.pageId,
        );
        const targetPage = targetBook.pages.find((page) => page.id === pageId);
        if (
          !sourcePage ||
          !targetPage ||
          !Array.isArray(sourcePage.content?.elements) ||
          !Number.isSafeInteger(sourcePage.version) ||
          sourcePage.version < 1 ||
          !Number.isSafeInteger(targetPage.version) ||
          targetPage.version < 1
        ) {
          throw new Error("Trang nguồn hoặc trang đích không còn khả dụng.");
        }
        const current = reference(
          source.bookId,
          source.pageId,
          sourcePage.content.elements,
          source.elementId,
        );
        if (!current || current.fingerprint !== source.fingerprint) {
          throw new Error(
            "Phần tử nguồn đã thay đổi. Hãy chọn và sao chép lại trước khi dán.",
          );
        }
        requestSnapshot.current = {
          ...(JSON.parse(current.fingerprint) as LayoutElement),
          layerOrder: targetPage.content.elements.length,
        };
        request.current = {
          commandId: crypto.randomUUID(),
          elementId: crypto.randomUUID(),
          sourceBookId: source.bookId,
          sourcePageId: source.pageId,
          sourceElementId: source.elementId,
          expectedVersion: targetPage.version,
          expectedSourceVersion: sourcePage.version,
          confirmed: true,
        };
      }
      const command = request.current;
      if (!command) return;
      const response = await fetch(
        `/api/photobooks/${encodeURIComponent(bookId)}/pages/${encodeURIComponent(pageId)}/elements/copy`,
        {
          method: "POST",
          credentials: "same-origin",
          headers: { "Content-Type": "application/json" },
          body: JSON.stringify(command),
        },
      );
      if (!response.ok) {
        if (
          [400, 409].includes(response.status) ||
          (!retry && [401, 403, 404].includes(response.status))
        ) {
          request.current = null;
          setPending(false);
          setFeedback(
            response.status === 409
              ? "Trang vừa thay đổi. Hãy kiểm tra trang rồi dán lại."
              : "Không thể sao chép phần tử với quyền hoặc nội dung hiện tại. Hãy kiểm tra lại nguồn và ảnh liên kết.",
          );
          await onSaved();
          return;
        }
        throw new Error(
          response.status === 429
            ? "Đang chờ đồng bộ. Có thể thử lại đúng lệnh sao chép sau một lát."
            : "Chưa nhận được xác nhận lưu. Hãy thử lại đúng lệnh sao chép.",
        );
      }
      const result = (await response.json()) as {
        pageId?: unknown;
        elementId?: unknown;
        commandId?: unknown;
      };
      if (
        result.pageId !== pageId ||
        result.elementId !== command.elementId ||
        result.commandId !== command.commandId
      ) {
        throw new Error(
          "Chưa xác minh được kết quả. Hãy thử lại đúng lệnh sao chép.",
        );
      }
      request.current = null;
      setPending(false);
      if (requestSnapshot.current)
        onInserted(command.elementId, command.commandId, {
          ...requestSnapshot.current,
          id: command.elementId,
        });
      requestSnapshot.current = null;
      setFeedback("Đã dán phần tử thành một bản sao độc lập.");
      await onSaved();
    } catch (error) {
      setPending(!!request.current);
      setFeedback(
        error instanceof Error && error.message !== "Failed to fetch"
          ? error.message
          : "Kết nối bị gián đoạn. Hãy thử lại đúng lệnh sao chép.",
      );
    } finally {
      inFlight.current = false;
      setSaving(false);
      onBusyChange(!!request.current);
    }
  };

  return (
    <div role="group" aria-label="Sao chép phần tử Canvas" aria-busy={saving}>
      <button
        type="button"
        disabled={disabled || saving || pending || !selected}
        onClick={copy}
      >
        Sao chép phần tử
      </button>
      <button
        type="button"
        disabled={disabled || saving || pending || !clipboard}
        onClick={() => void paste(clipboard)}
      >
        Dán phần tử
      </button>
      <button
        type="button"
        disabled={disabled || saving || pending || !selected}
        onClick={() => void paste(selected)}
      >
        Nhân đôi phần tử
      </button>
      {clipboard && !pending && (
        <button
          type="button"
          disabled={saving || disabled}
          onClick={() => {
            onClipboardChange(null);
            setFeedback("Đã bỏ phần tử đã sao chép.");
          }}
        >
          Bỏ phần tử đã sao chép
        </button>
      )}
      {pending && (
        <button
          type="button"
          disabled={saving}
          onClick={() => void paste(null, true)}
        >
          Thử lại đúng lệnh sao chép
        </button>
      )}
      {pending && (
        <button
          type="button"
          disabled={saving}
          onClick={() => {
            if (
              !window.confirm(
                "Bản sao có thể đã được lưu. Bỏ yêu cầu đang chờ và đồng bộ trang?",
              )
            )
              return;
            request.current = null;
            requestSnapshot.current = null;
            setPending(false);
            onBusyChange(false);
            setFeedback(
              "Đã bỏ yêu cầu đang chờ. Đang đồng bộ kết quả hiện tại.",
            );
            void onSaved();
          }}
        >
          Bỏ yêu cầu sao chép đang chờ và đồng bộ
        </button>
      )}
      {saving && <p role="status">Đang kiểm tra và lưu bản sao…</p>}
      {feedback && <p role="status">{feedback}</p>}
    </div>
  );
}
