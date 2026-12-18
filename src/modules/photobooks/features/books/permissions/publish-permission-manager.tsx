"use client";

import { useCallback, useEffect, useRef, useState } from "react";
import styles from "../photobook-shared.module.css";

type Grant = {
  grantId: string;
  granteeId: string;
  granteeName: string | null;
  canPublish: boolean;
};
type State = { version: string; grants: Grant[] };

export default function PhotobookPublishPermissionManager({
  bookId,
}: {
  bookId: string;
}) {
  const [state, setState] = useState<State | null>(null);
  const [confirmed, setConfirmed] = useState<Record<string, boolean>>({});
  const [busyGrantId, setBusyGrantId] = useState<string | null>(null);
  const [message, setMessage] = useState("");
  const [error, setError] = useState("");
  const retryCommands = useRef(new Map<string, string>());

  const refresh = useCallback(async () => {
    const response = await fetch(
      `/api/photobooks/${encodeURIComponent(bookId)}/publish-permission`,
      { credentials: "same-origin", cache: "no-store" },
    );
    if (!response.ok)
      throw new Error(response.status === 404 ? "not_found" : "unavailable");
    const value: unknown = await response.json();
    if (
      !value ||
      typeof value !== "object" ||
      !("version" in value) ||
      !Array.isArray((value as State).grants)
    )
      throw new Error("unavailable");
    setState(value as State);
  }, [bookId]);

  useEffect(() => {
    let active = true;
    void fetch(
      `/api/photobooks/${encodeURIComponent(bookId)}/publish-permission`,
      {
        credentials: "same-origin",
        cache: "no-store",
      },
    )
      .then(async (response) => {
        if (!response.ok)
          throw new Error(
            response.status === 404 ? "not_found" : "unavailable",
          );
        return response.json() as Promise<State>;
      })
      .then((value) => {
        if (active) setState(value);
      })
      .catch((reason: unknown) => {
        if (active)
          setError(
            reason instanceof Error && reason.message === "not_found"
              ? "Không tìm thấy photobook hoặc bạn không có quyền quản lý quyền xuất bản."
              : "Chưa thể tải danh sách quyền xuất bản. Hãy thử tải lại.",
          );
      });
    return () => {
      active = false;
    };
  }, [bookId]);

  const changeGrant = async (grant: Grant) => {
    if (!state || busyGrantId || !confirmed[grant.grantId]) return;
    const canPublish = !grant.canPublish;
    const retryKey = `${grant.grantId}:${state.version}:${canPublish}`;
    const commandId =
      retryCommands.current.get(retryKey) ?? crypto.randomUUID();
    retryCommands.current.set(retryKey, commandId);
    setBusyGrantId(grant.grantId);
    setError("");
    setMessage("");
    let mutationCommitted = false;
    try {
      const response = await fetch(
        `/api/photobooks/${encodeURIComponent(bookId)}/publish-permission`,
        {
          method: "POST",
          credentials: "same-origin",
          headers: { "Content-Type": "application/json" },
          body: JSON.stringify({
            commandId,
            granteeId: grant.granteeId,
            canPublish,
            version: Number(state.version),
            confirmed: true,
          }),
        },
      );
      if (response.status === 409) {
        retryCommands.current.delete(retryKey);
        await refresh();
        setConfirmed((current) => ({ ...current, [grant.grantId]: false }));
        setMessage(
          "Photobook vừa thay đổi. Đã tải trạng thái mới; hãy xác nhận lại trước khi thử.",
        );
        return;
      }
      if (!response.ok) {
        retryCommands.current.delete(retryKey);
        setError(
          response.status === 403
            ? "Chỉ chủ sở hữu photobook mới có thể đổi quyền xuất bản."
            : "Chưa thể cập nhật quyền xuất bản. Hãy tải lại trạng thái rồi thử lại.",
        );
        return;
      }
      retryCommands.current.delete(retryKey);
      mutationCommitted = true;
      setConfirmed((current) => ({ ...current, [grant.grantId]: false }));
      await refresh();
      setMessage(
        canPublish
          ? "Đã cấp quyền xuất bản cho Editor."
          : "Đã thu hồi quyền xuất bản của Editor.",
      );
    } catch {
      setError(
        mutationCommitted
          ? "Quyền đã được cập nhật nhưng chưa tải lại được trạng thái. Hãy tải lại photobook trước khi tiếp tục."
          : "Kết nối bị gián đoạn. Bạn có thể thử lại an toàn; yêu cầu sẽ dùng cùng mã lệnh.",
      );
    } finally {
      setBusyGrantId(null);
    }
  };

  return (
    <section
      className={styles.createCard}
      aria-labelledby="publish-permission-title"
    >
      <div className={styles.sectionHeading}>
        <h2 id="publish-permission-title">Quyền xuất bản</h2>
      </div>
      <p className={styles.help}>
        Quyền này áp dụng riêng cho Editor và không thay đổi quyền sửa nội dung
        hoặc chia sẻ photobook.
      </p>
      {error && (
        <p role="alert" className={styles.error}>
          {error}
        </p>
      )}
      {message && (
        <p role="status" className={styles.success}>
          {message}
        </p>
      )}
      {!state && !error && (
        <p role="status" className={styles.help}>
          Đang tải quyền của Editor…
        </p>
      )}
      {state?.grants.length === 0 && (
        <p className={styles.help}>
          Chưa có Editor đang hoạt động để cấp quyền xuất bản.
        </p>
      )}
      {state && state.grants.length > 0 && (
        <ul className={styles.pageAccessList}>
          {state.grants.map((grant) => (
            <li className={styles.pageAccessItem} key={grant.grantId}>
              <div className={styles.pageAccessInfo}>
                <strong>{grant.granteeName || "Thành viên"}</strong>
                <span>
                  {grant.canPublish
                    ? "Được phép xuất bản"
                    : "Chỉ được sửa nội dung"}
                </span>
                <label className={styles.publishConfirm}>
                  <input
                    type="checkbox"
                    checked={confirmed[grant.grantId] === true}
                    onChange={(event) =>
                      setConfirmed((current) => ({
                        ...current,
                        [grant.grantId]: event.target.checked,
                      }))
                    }
                    disabled={busyGrantId !== null}
                  />
                  Tôi xác nhận {grant.canPublish ? "thu hồi" : "cấp"} quyền xuất
                  bản cho người này
                </label>
              </div>
              <button
                className={styles.inlineButton}
                type="button"
                onClick={() => void changeGrant(grant)}
                disabled={!confirmed[grant.grantId] || busyGrantId !== null}
              >
                {busyGrantId === grant.grantId
                  ? "Đang lưu…"
                  : grant.canPublish
                    ? "Thu hồi quyền"
                    : "Cấp quyền xuất bản"}
              </button>
            </li>
          ))}
        </ul>
      )}
    </section>
  );
}
