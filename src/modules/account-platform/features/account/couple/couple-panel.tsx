"use client";
import Link from "next/link";
import { useCallback, useEffect, useRef, useState } from "react";
import { usePreferences } from "../../preference-runtime";
type Space = { id: string; state: string };
type Profile = { title: string | null; accent: string | null; version: string };
type ExtendedLinks = {
  has_cover_media: boolean;
  cover_media_ref: string | null;
  cover_media_accessible: boolean;
  has_anniversary_link: boolean;
  anniversary_id: string | null;
  anniversary_accessible: boolean;
  anniversary_name: string | null;
  anniversary_date: string | null;
  anniversary_timezone: string | null;
  anniversary_feb_29_policy: string | null;
};
type Revision = {
  title: string | null;
  accent: string | null;
  version: string;
  actor_id: string;
  recorded_at: string;
};
export default function CouplePanel() {
  const { formatDateTime } = usePreferences();
  const [spaces, setSpaces] = useState<Space[]>([]);
  const [selected, setSelected] = useState("");
  const [profile, setProfile] = useState<Profile | null>(null);
  const [links, setLinks] = useState<ExtendedLinks | null>(null);
  const [coverInput, setCoverInput] = useState("");
  const [annivInput, setAnnivInput] = useState("");
  const [linkMessage, setLinkMessage] = useState("");
  const [linkError, setLinkError] = useState(false);
  const [revisions, setRevisions] = useState<Revision[]>([]);
  const [more, setMore] = useState(false);
  const [title, setTitle] = useState("");
  const [accent, setAccent] = useState("#643c50");
  const [useAccent, setUseAccent] = useState(false);
  const [busy, setBusy] = useState(true);
  const [expired, setExpired] = useState(false);
  const [message, setMessage] = useState("");
  const [conflict, setConflict] = useState(false);
  const retry = useRef({ payload: "", commandId: "" });
  const linksRetry = useRef({ payload: "", commandId: "" });
  const generation = useRef(0);
  const abortRef = useRef<AbortController | null>(null);
  const fail = useCallback((status: number) => {
    if (status === 401) {
      setExpired(true);
      setProfile(null);
      setRevisions([]);
      setTitle("");
      setUseAccent(false);
    }
    if (status === 409) setConflict(true);
    setMessage(
      status === 409
        ? "Hồ sơ đã thay đổi. Tải lại và xem xét tên mới trước khi lưu."
        : status === 429
          ? "Quá nhiều yêu cầu. Hãy chờ rồi thử lại."
          : status === 403
            ? "Không còn quyền chỉnh sửa liên kết này. Hãy tải lại."
            : "Không thể hoàn tất. Hãy thử lại.",
    );
  }, []);
  const refresh = useCallback(
    async (id: string, preserveDraft = false): Promise<boolean> => {
      abortRef.current?.abort();
      const controller = new AbortController();
      abortRef.current = controller;
      const current = ++generation.current;
      setBusy(true);
      if (!preserveDraft) {
        setProfile(null);
        setRevisions([]);
      }
      setMessage("");
      setConflict(false);
      try {
        const list = await fetch("/api/spaces/list", {
          cache: "no-store",
          signal: controller.signal,
        });
        if (current !== generation.current) return false;
        if (!list.ok) {
          fail(list.status);
          return false;
        }
        const available: Space[] = (await list.json()).spaces;
        const chosen =
          available.find((s) => s.id === id) ??
          available.find((s) => s.state === "active") ??
          available[0];
        if (current !== generation.current) return false;
        setSpaces(available);
        setSelected(chosen?.id ?? "");
        if (!chosen) return true;
        const [read, history, ext] = await Promise.all([
          fetch(`/api/profile/couple?spaceId=${chosen.id}`, {
            cache: "no-store",
            signal: controller.signal,
          }),
          fetch(`/api/profile/couple_history?spaceId=${chosen.id}`, {
            cache: "no-store",
            signal: controller.signal,
          }),
          fetch(`/api/profile/couple_links?spaceId=${chosen.id}`, {
            cache: "no-store",
            signal: controller.signal,
          }),
        ]);
        if (current !== generation.current) return false;
        if (!read.ok || !history.ok) {
          fail(!read.ok ? read.status : history.status);
          return false;
        }
        const data = await read.json(),
          past = await history.json();
        if (current !== generation.current) return false;
        setProfile(data.profile);
        if (!preserveDraft) {
          setTitle(data.profile?.title ?? "");
          setAccent(data.profile?.accent ?? "#643c50");
          setUseAccent(Boolean(data.profile?.accent));
        }
        setRevisions(past.revisions);
        setMore(past.revisions.length === 50);
        if (ext.status === 401) {
          fail(401);
          return false;
        }
        if (ext.ok) {
          const extData = await ext.json();
          if (current !== generation.current) return false;
          setLinks(extData?.profile ?? null);
          setCoverInput(extData?.profile?.cover_media_ref ?? "");
          setAnnivInput(extData?.profile?.anniversary_id ?? "");
          setLinkMessage("");
          setLinkError(false);
        } else {
          setLinks(null);
          setLinkError(true);
          setLinkMessage(
            ext.status === 429
              ? "Quá nhiều yêu cầu khi tải liên kết. Hãy chờ rồi thử lại."
              : "Không thể tải trạng thái ảnh bìa và ngày kỷ niệm.",
          );
          return false;
        }
        retry.current = { payload: "", commandId: "" };
        linksRetry.current = { payload: "", commandId: "" };
        return true;
      } catch {
        if (!controller.signal.aborted && current === generation.current) {
          fail(503);
        }
        return false;
      } finally {
        if (current === generation.current) setBusy(false);
      }
    },
    [fail],
  );
  const invalidate = useCallback(() => {
    generation.current++;
    abortRef.current?.abort();
  }, []);
  useEffect(() => {
    void Promise.resolve().then(() => refresh(""));
    return invalidate;
  }, [refresh, invalidate]);
  async function save(event: React.FormEvent) {
    event.preventDefault();
    if (!profile || busy || conflict) return;
    const data = {
      spaceId: selected,
      version: Number(profile.version),
      title: title.trim() || null,
      accent: useAccent ? accent : null,
    };
    const payload = JSON.stringify(data);
    if (retry.current.payload !== payload)
      retry.current = { payload, commandId: crypto.randomUUID() };
    setBusy(true);
    setMessage("");
    try {
      const response = await fetch("/api/profile/couple_update", {
        method: "POST",
        headers: { "Content-Type": "application/json" },
        body: JSON.stringify({ ...data, commandId: retry.current.commandId }),
      });
      if (!response.ok) {
        fail(response.status);
        return;
      }
      await refresh(selected);
      setMessage("Đã lưu hồ sơ chung.");
    } catch {
      fail(503);
    } finally {
      setBusy(false);
    }
  }
  async function saveLinks() {
    if (!profile || busy || conflict) return;
    const payloadObj = {
      spaceId: selected,
      version: Number(profile.version),
      coverMediaRef: coverInput.trim() || null,
      anniversaryId: annivInput.trim() || null,
    };
    const serialized = JSON.stringify(payloadObj);
    if (linksRetry.current.payload !== serialized) {
      linksRetry.current = {
        payload: serialized,
        commandId: crypto.randomUUID(),
      };
    }
    setBusy(true);
    setLinkMessage("");
    setLinkError(false);
    let committed = false;
    try {
      const response = await fetch("/api/profile/couple_links", {
        method: "POST",
        headers: {
          "Content-Type": "application/json",
          Origin: window.location.origin,
        },
        body: JSON.stringify({
          commandId: linksRetry.current.commandId,
          ...payloadObj,
        }),
      });
      if (response.status === 401) {
        fail(401);
        return;
      }
      if (response.status === 409) {
        setLinkError(true);
        setLinkMessage("Hồ sơ chung đã thay đổi. Hãy tải lại trước khi lưu.");
        setConflict(true);
        return;
      }
      if (response.status === 429) {
        setLinkError(true);
        setLinkMessage("Quá nhiều yêu cầu. Hãy chờ rồi thử lại.");
        return;
      }
      if (!response.ok) {
        setLinkError(true);
        setLinkMessage(
          response.status === 403
            ? "Ảnh bìa hoặc kỷ niệm không thuộc quyền truy cập hợp lệ."
            : "Không thể cập nhật liên kết hồ sơ chung.",
        );
        return;
      }
      committed = true;
      linksRetry.current = { payload: "", commandId: "" };
      const ok = await refresh(selected, true);
      setLinkError(!ok);
      setLinkMessage(
        ok
          ? "Đã cập nhật liên kết ảnh bìa và kỷ niệm."
          : "Đã cập nhật liên kết nhưng không thể tải lại trạng thái mới nhất.",
      );
    } catch {
      setLinkError(true);
      setLinkMessage(
        committed
          ? "Đã cập nhật liên kết nhưng mất kết nối khi tải lại."
          : "Không thể kết nối. Hãy thử lại.",
      );
    } finally {
      setBusy(false);
    }
  }
  async function older() {
    const current = generation.current;
    const last = revisions.at(-1);
    if (!last) return;
    setBusy(true);
    setMessage("");
    try {
      const response = await fetch(
        `/api/profile/couple_history?spaceId=${selected}&before=${last.version}`,
        { cache: "no-store" },
      );
      if (current !== generation.current) return;
      if (!response.ok) {
        fail(response.status);
        return;
      }
      const data = await response.json();
      if (current !== generation.current) return;
      setRevisions((previous) => [...previous, ...data.revisions]);
      setMore(data.revisions.length === 50);
    } catch {
      if (current === generation.current) fail(503);
    } finally {
      if (current === generation.current) setBusy(false);
    }
  }
  return (
    <section className="account-card" aria-busy={busy}>
      <h1>Hồ sơ chung</h1>
      {expired ? (
        <Link href="/account">Đăng nhập lại</Link>
      ) : (
        <>
          {spaces.length > 0 && (
            <label className="field">
              Liên kết
              <select
                disabled={busy}
                value={selected}
                onChange={(event) => void refresh(event.target.value)}
              >
                {spaces.map((space, index) => (
                  <option key={space.id} value={space.id}>
                    {space.state === "active"
                      ? "Liên kết đang hoạt động"
                      : `Liên kết trước ${index + 1}`}
                  </option>
                ))}
              </select>
            </label>
          )}
          <button
            className="button"
            disabled={busy}
            onClick={() => void refresh(selected)}
          >
            Tải lại hồ sơ chung
          </button>
          {message && <p role="status">{message}</p>}
          {!busy && !profile && <p>Không có hồ sơ chung được phép xem.</p>}
          {profile && (
            <>
              {spaces.find((s) => s.id === selected)?.state === "active" ? (
                <form onSubmit={save}>
                  <div
                    className="couple-theme-band"
                    style={{
                      background: useAccent ? accent : "var(--line-strong)",
                    }}
                    aria-hidden="true"
                  />
                  <label className="field">
                    Tên không gian chung
                    <input
                      value={title}
                      onChange={(event) => setTitle(event.target.value)}
                      disabled={busy || conflict}
                    />
                  </label>
                  <label className="field">
                    <span>
                      <input
                        type="checkbox"
                        checked={useAccent}
                        disabled={busy || conflict}
                        onChange={(event) => setUseAccent(event.target.checked)}
                      />{" "}
                      Dùng màu nhấn chung
                    </span>
                    <input
                      type="color"
                      aria-label="Màu nhấn chung"
                      value={accent}
                      disabled={busy || conflict || !useAccent}
                      onChange={(event) => setAccent(event.target.value)}
                    />
                  </label>
                  <p>
                    Để trống để bỏ tên đã đặt. Cả hai thành viên đều thấy thay
                    đổi này. Màu nhấn chỉ đổi giao diện chung, không ghi đè cài
                    đặt cá nhân của từng người.
                  </p>
                  <button
                    className="button button-primary"
                    disabled={
                      busy || conflict || Array.from(title.trim()).length > 120
                    }
                  >
                    Lưu hồ sơ chung
                  </button>
                </form>
              ) : (
                <p>
                  Liên kết đã đóng băng. Tên chung:{" "}
                  {profile.title ?? "Chưa đặt tên"}
                </p>
              )}
              <section aria-label="Ảnh bìa và ngày kỷ niệm liên kết">
                <h2>Ảnh bìa và ngày kỷ niệm</h2>
                {links?.has_cover_media && !links.cover_media_accessible ? (
                  <p role="status">
                    Ảnh bìa hiện không khả dụng hoặc bạn không có quyền xem.
                  </p>
                ) : links?.cover_media_ref ? (
                  <p>
                    Ảnh bìa (M02): <code>{links.cover_media_ref}</code>
                  </p>
                ) : (
                  <p>Chưa liên kết ảnh bìa.</p>
                )}
                {links?.has_anniversary_link &&
                !links.anniversary_accessible ? (
                  <p role="status">
                    Ngày kỷ niệm liên kết hiện không khả dụng hoặc bạn không có
                    quyền xem.
                  </p>
                ) : links?.anniversary_name && links?.anniversary_date ? (
                  <p>
                    Ngày kỷ niệm (M05): <strong>{links.anniversary_name}</strong>{" "}
                    · {links.anniversary_date} ({links.anniversary_timezone})
                    {links.anniversary_date.endsWith("-02-29") &&
                      links.anniversary_feb_29_policy && (
                        <>
                          {" "}
                          · Năm thường:{" "}
                          {links.anniversary_feb_29_policy === "mar_1"
                            ? "01/03"
                            : "28/02"}
                        </>
                      )}
                  </p>
                ) : (
                  <p>Chưa liên kết ngày kỷ niệm.</p>
                )}
                {linkMessage && (
                  <p
                    className={
                      linkError ? "form-message form-error" : "form-message"
                    }
                    role={linkError ? "alert" : "status"}
                  >
                    {linkMessage}
                  </p>
                )}
                {spaces.find((s) => s.id === selected)?.state === "active" && (
                  <div>
                    <label className="field">
                      Mã ảnh bìa M02 (UUID)
                      <input
                        value={coverInput}
                        onChange={(e) => setCoverInput(e.target.value)}
                        disabled={busy || conflict}
                      />
                    </label>
                    <label className="field">
                      Mã ngày kỷ niệm M05 (UUID)
                      <input
                        value={annivInput}
                        onChange={(e) => setAnnivInput(e.target.value)}
                        disabled={busy || conflict}
                      />
                    </label>
                    <button
                      type="button"
                      className="button"
                      disabled={busy || conflict}
                      onClick={() => void saveLinks()}
                    >
                      Lưu liên kết hồ sơ chung
                    </button>
                  </div>
                )}
              </section>
              <h2>Lịch sử chỉnh sửa</h2>
              {revisions.length === 0 && <p>Chưa có chỉnh sửa.</p>}
              <ol>
                {revisions.map((row) => (
                  <li key={row.version} style={{ overflowWrap: "anywhere" }}>
                    <strong>{row.title ?? "Chưa đặt tên"}</strong>
                    {row.accent && (
                      <span
                        className="couple-revision-accent"
                        style={{ background: row.accent }}
                        title={`Màu nhấn ${row.accent}`}
                      />
                    )}{" "}
                    <p>
                      Phiên bản {row.version} ·{" "}
                      {formatDateTime(row.recorded_at)}
                    </p>
                    <p>Thành viên: {row.actor_id}</p>
                  </li>
                ))}
              </ol>
              {more && (
                <button
                  className="button"
                  disabled={busy}
                  onClick={() => void older()}
                >
                  Xem lịch sử cũ hơn
                </button>
              )}
            </>
          )}
        </>
      )}
    </section>
  );
}
