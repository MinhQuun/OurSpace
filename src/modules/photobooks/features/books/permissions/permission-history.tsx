"use client";

import { useEffect, useState } from "react";
import type { PhotobookPermissionHistory } from "@/modules/photobooks/service.server";

const PAGE_SIZE = 20;

function describeAction(
  entry: PhotobookPermissionHistory["entries"][number],
): string {
  switch (entry.action) {
    case "permission.grant":
      return `Đã cấp ${entry.granteeRole ?? "quyền truy cập"} cho ${entry.granteeName ?? entry.granteeId ?? "người cộng tác"}`;
    case "permission.revoke":
      return `Đã thu hồi ${entry.granteeRole ?? "quyền truy cập"} của ${entry.granteeName ?? entry.granteeId ?? "người cộng tác"}`;
    case "photobook.publish_grant":
      return "Đã cấp quyền xuất bản cho Book";
    case "photobook.publish_revoke":
      return "Đã thu hồi quyền xuất bản của Book";
    case "photobook.page.access":
      return `Đã đổi quyền truy cập Trang ${entry.pageOrder ?? ""}`;
    default:
      return "Đã thay đổi quyền của Book";
  }
}

export default function PhotobookPermissionHistory({
  bookId,
}: {
  bookId: string;
}) {
  const [offset, setOffset] = useState(0);
  const [attempt, setAttempt] = useState(0);
  const [requestState, setRequestState] = useState<{
    key: string;
    data?: PhotobookPermissionHistory;
    error?: boolean;
  }>({ key: "" });
  const requestKey = `${bookId}:${offset}:${attempt}`;
  const loading = requestState.key !== requestKey;
  const state = requestState.key === requestKey ? requestState.data : null;
  const error = requestState.key === requestKey && requestState.error === true;

  useEffect(() => {
    let active = true;
    void fetch(
      `/api/photobooks/${encodeURIComponent(bookId)}/permission-history?limit=${PAGE_SIZE}&offset=${offset}`,
      { credentials: "same-origin", cache: "no-store" },
    )
      .then(async (response) => {
        if (!response.ok) throw new Error("Permission history unavailable");
        return (await response.json()) as PhotobookPermissionHistory;
      })
      .then((value) => {
        if (active) setRequestState({ key: requestKey, data: value });
      })
      .catch(() => {
        if (active) setRequestState({ key: requestKey, error: true });
      });
    return () => {
      active = false;
    };
  }, [bookId, offset, requestKey]);

  return (
    <section aria-labelledby="photobook-permission-history-title">
      <h2 id="photobook-permission-history-title">Lịch sử quyền truy cập</h2>
      {loading && <p role="status">Đang tải lịch sử quyền…</p>}
      {error && (
        <div>
          <p role="alert">Không thể tải lịch sử quyền.</p>
          <button type="button" onClick={() => setAttempt((value) => value + 1)}>
            Tải lại lịch sử quyền
          </button>
        </div>
      )}
      {!loading && !error && state?.entries.length === 0 && (
        <p>Book chưa có thay đổi quyền nào.</p>
      )}
      {!loading && !error && state && state.entries.length > 0 && (
        <ol aria-label="Các thay đổi quyền truy cập">
          {state.entries.map((entry) => (
            <li key={entry.eventId}>
              <span>{describeAction(entry)}</span>{" "}
              {entry.pageId && <span>(Trang {entry.pageOrder ?? ""})</span>}{" "}
              <time dateTime={entry.recordedAt}>
                {new Date(entry.recordedAt).toLocaleString()}
              </time>
            </li>
          ))}
        </ol>
      )}
      {!loading && !error && state && state.totalCount > PAGE_SIZE && (
        <nav aria-label="Phân trang lịch sử quyền">
          <button
            type="button"
            onClick={() => setOffset((current) => Math.max(0, current - PAGE_SIZE))}
            disabled={offset === 0}
          >
            Trang trước
          </button>{" "}
          <span>
            {offset + 1}–{Math.min(offset + PAGE_SIZE, state.totalCount)} / {state.totalCount}
          </span>{" "}
          <button
            type="button"
            onClick={() => setOffset((current) => current + PAGE_SIZE)}
            disabled={offset + PAGE_SIZE >= state.totalCount}
          >
            Trang sau
          </button>
        </nav>
      )}
    </section>
  );
}
