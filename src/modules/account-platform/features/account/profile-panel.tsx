"use client";

import { useCallback, useEffect, useRef, useState, type FormEvent } from "react";

type Profile = {
  user_id: string;
  display_name: string;
  nickname: string | null;
  birthday: string | null;
  bio: string | null;
  avatar_ref: string | null;
  version: string;
};

type AvatarStatus = {
  has_avatar_ref: boolean;
  avatar_ref: string | null;
  avatar_accessible: boolean;
};

export default function ProfilePanel({ onExpired }: { onExpired: () => void }) {
  const [profile, setProfile] = useState<Profile | null>(null);
  const [loading, setLoading] = useState(true);
  const [busy, setBusy] = useState(false);
  const [message, setMessage] = useState("");
  const [error, setError] = useState(false);
  const [version, setVersion] = useState(1);
  const [formKey, setFormKey] = useState(0);
  const [avatarStatus, setAvatarStatus] = useState<AvatarStatus | null>(null);
  const [avatarInput, setAvatarInput] = useState("");
  const [avatarMessage, setAvatarMessage] = useState("");
  const [avatarError, setAvatarError] = useState(false);
  const seqRef = useRef(0);
  const profileRetryRef = useRef<{ payload: string; commandId: string }>({
    payload: "",
    commandId: "",
  });
  const avatarRetryRef = useRef<{ payload: string; commandId: string }>({
    payload: "",
    commandId: "",
  });

  const fetchProfile = useCallback(
    async (signal?: AbortSignal, bumpFormKey = false): Promise<boolean> => {
      const seq = ++seqRef.current;
      const [response, avatarRes] = await Promise.all([
        fetch("/api/profile", {
          cache: "no-store",
          signal,
        }),
        fetch("/api/profile/avatar", {
          cache: "no-store",
          signal,
        }),
      ]);
      if (seq !== seqRef.current) return false;
      if (response.status === 401 || avatarRes.status === 401) {
        onExpired();
        return false;
      }
      if (!response.ok) return false;
      const data = await response.json();
      if (seq !== seqRef.current) return false;
      setProfile(data.profile);
      setVersion(Number(data.profile.version));
      if (bumpFormKey) setFormKey((k) => k + 1);
      if (avatarRes.ok) {
        const avData = (await avatarRes.json()) as { avatar: AvatarStatus };
        if (seq !== seqRef.current) return false;
        setAvatarStatus(avData.avatar);
        setAvatarInput(avData.avatar.avatar_ref ?? "");
      } else {
        setAvatarError(true);
        setAvatarMessage(
          avatarRes.status === 429
            ? "Quá nhiều yêu cầu. Vui lòng chờ rồi thử lại."
            : "Không thể tải trạng thái ảnh đại diện.",
        );
      }
      return true;
    },
    [onExpired],
  );

  useEffect(() => {
    const controller = new AbortController();
    (async () => {
      try {
        const ok = await fetchProfile(controller.signal, true);
        if (!ok && !controller.signal.aborted) {
          setError(true);
          setMessage("Không thể tải hồ sơ. Hãy thử lại.");
        }
      } catch {
        if (!controller.signal.aborted) {
          setError(true);
          setMessage("Không thể tải hồ sơ. Hãy thử lại.");
        }
      } finally {
        if (!controller.signal.aborted) {
          setLoading(false);
        }
      }
    })();
    return () => {
      controller.abort();
    };
  }, [fetchProfile]);

  async function saveAvatar(nextAvatarRef: string | null) {
    if (busy || !profile) return;
    const payloadObj = { version, avatarRef: nextAvatarRef };
    const serialized = JSON.stringify(payloadObj);
    if (avatarRetryRef.current.payload !== serialized) {
      avatarRetryRef.current = {
        payload: serialized,
        commandId: crypto.randomUUID(),
      };
    }
    setBusy(true);
    setAvatarMessage("");
    setAvatarError(false);
    let committed = false;
    try {
      const response = await fetch("/api/profile/avatar", {
        method: "POST",
        headers: {
          "Content-Type": "application/json",
          Origin: window.location.origin,
        },
        body: JSON.stringify({
          commandId: avatarRetryRef.current.commandId,
          ...payloadObj,
        }),
      });
      if (response.status === 401) {
        onExpired();
        return;
      }
      if (response.status === 409) {
        setAvatarError(true);
        setAvatarMessage("Hồ sơ đã thay đổi. Đã tải bản mới nhất.");
        await fetchProfile(undefined, false);
        return;
      }
      if (response.status === 429) {
        setAvatarError(true);
        setAvatarMessage("Quá nhiều yêu cầu. Vui lòng chờ rồi thử lại.");
        return;
      }
      if (!response.ok) {
        setAvatarError(true);
        setAvatarMessage(
          response.status === 403
            ? "Ảnh đại diện không hợp lệ hoặc bạn không có quyền truy cập."
            : "Không thể cập nhật ảnh đại diện.",
        );
        return;
      }
      committed = true;
      avatarRetryRef.current = { payload: "", commandId: "" };
      const refreshed = await fetchProfile(undefined, false);
      setAvatarError(!refreshed);
      setAvatarMessage(
        refreshed
          ? nextAvatarRef
            ? "Đã lưu ảnh đại diện."
            : "Đã gỡ ảnh đại diện."
          : "Đã lưu ảnh đại diện nhưng không thể tải lại trạng thái mới nhất.",
      );
    } catch {
      setAvatarError(true);
      setAvatarMessage(
        committed
          ? "Đã lưu ảnh đại diện nhưng mất kết nối khi tải lại."
          : "Không thể kết nối. Vui lòng thử lại.",
      );
    } finally {
      setBusy(false);
    }
  }

  async function submit(event: FormEvent<HTMLFormElement>) {
    event.preventDefault();
    if (busy || !profile) return;
    const form = event.currentTarget;
    const data = new FormData(form);
    const payloadObj = {
      version,
      displayName: data.get("displayName"),
      nickname: data.get("nickname") || null,
      birthday: data.get("birthday") || null,
      bio: data.get("bio") || null,
    };
    const serialized = JSON.stringify(payloadObj);
    if (profileRetryRef.current.payload !== serialized) {
      profileRetryRef.current = {
        payload: serialized,
        commandId: crypto.randomUUID(),
      };
    }
    setBusy(true);
    setMessage("");
    setError(false);
    let committed = false;
    try {
      const response = await fetch("/api/profile", {
        method: "POST",
        headers: {
          "Content-Type": "application/json",
          Origin: window.location.origin,
        },
        body: JSON.stringify({
          commandId: profileRetryRef.current.commandId,
          ...payloadObj,
        }),
      });
      await response.json().catch(() => ({}));
      if (response.status === 401) {
        onExpired();
        return;
      }
      if (response.status === 409) {
        setError(true);
        setMessage(
          "Hồ sơ đã thay đổi. Đã tải bản mới; hãy kiểm tra trước khi lưu lại.",
        );
        await fetchProfile(undefined, true);
        return;
      }
      if (response.status === 429) {
        setError(true);
        setMessage("Quá nhiều yêu cầu. Vui lòng chờ rồi thử lại.");
        return;
      }
      if (response.status === 403) {
        setError(true);
        setMessage("Không có quyền cập nhật hồ sơ.");
        return;
      }
      if (!response.ok) {
        setError(true);
        setMessage("Không thể cập nhật hồ sơ. Vui lòng kiểm tra thông tin.");
        return;
      }
      committed = true;
      profileRetryRef.current = { payload: "", commandId: "" };
      const refreshed = await fetchProfile(undefined, true);
      setError(!refreshed);
      setMessage(
        refreshed
          ? "Đã lưu hồ sơ."
          : "Đã lưu hồ sơ nhưng không thể tải lại dữ liệu mới nhất.",
      );
    } catch {
      setError(true);
      setMessage(
        committed
          ? "Đã lưu hồ sơ nhưng mất kết nối khi tải lại."
          : "Không thể kết nối. Vui lòng thử lại.",
      );
    } finally {
      setBusy(false);
    }
  }

  if (loading)
    return (
      <section className="account-card">
        <p>Đang tải hồ sơ...</p>
      </section>
    );
  if (error && !profile)
    return (
      <section className="account-card">
        <p className="form-message form-error">{message}</p>
      </section>
    );
  if (!profile) return null;

  return (
    <section className="account-card" aria-busy={busy}>
      <h2>Hồ sơ cá nhân</h2>
      <p className="intro">Chỉ bạn có thể xem và chỉnh sửa hồ sơ riêng này.</p>
      {message && (
        <p
          className={error ? "form-message form-error" : "form-message"}
          role={error ? "alert" : "status"}
        >
          {message}
        </p>
      )}
      <form key={formKey} className="account-form" onSubmit={submit}>
        <label className="field">
          <span>Tên hiển thị *</span>
          <input
            name="displayName"
            defaultValue={profile.display_name}
            required
            maxLength={120}
            autoComplete="name"
          />
        </label>
        <label className="field">
          <span>Biệt danh</span>
          <input
            name="nickname"
            defaultValue={profile.nickname ?? ""}
            maxLength={120}
          />
        </label>
        <label className="field">
          <span>Ngày sinh</span>
          <input
            type="date"
            name="birthday"
            defaultValue={profile.birthday ?? ""}
          />
        </label>
        <label className="field">
          <span>Giới thiệu</span>
          <textarea
            name="bio"
            defaultValue={profile.bio ?? ""}
            maxLength={4000}
            rows={4}
          />
        </label>
        <button className="button primary" type="submit" disabled={busy}>
          {busy ? "Đang lưu..." : "Lưu hồ sơ"}
        </button>
      </form>
      <div className="profile-avatar-section">
        <h3>Ảnh đại diện (M02)</h3>
        {avatarStatus?.has_avatar_ref && !avatarStatus.avatar_accessible ? (
          <p className="form-message form-error" role="status">
            Ảnh đại diện hiện tại không còn khả dụng hoặc đã bị thu hồi quyền.
          </p>
        ) : avatarStatus?.avatar_ref ? (
          <p>
            Mã ảnh hiện tại: <code>{avatarStatus.avatar_ref}</code>
          </p>
        ) : (
          <p>Chưa liên kết ảnh đại diện.</p>
        )}
        {avatarMessage && (
          <p
            className={
              avatarError ? "form-message form-error" : "form-message"
            }
            role={avatarError ? "alert" : "status"}
          >
            {avatarMessage}
          </p>
        )}
        <label className="field">
          <span>Mã ảnh M02 (UUID)</span>
          <input
            value={avatarInput}
            onChange={(e) => setAvatarInput(e.target.value)}
            placeholder="Ví dụ: 00000000-0000-4000-8000-000000000000"
            disabled={busy}
          />
        </label>
        <div className="session-actions">
          <button
            className="button"
            type="button"
            disabled={busy || !avatarInput.trim()}
            onClick={() => void saveAvatar(avatarInput.trim())}
          >
            Lưu ảnh đại diện
          </button>
          <button
            className="button"
            type="button"
            disabled={busy || !avatarStatus?.has_avatar_ref}
            onClick={() => void saveAvatar(null)}
          >
            Gỡ ảnh đại diện
          </button>
        </div>
      </div>
    </section>
  );
}
