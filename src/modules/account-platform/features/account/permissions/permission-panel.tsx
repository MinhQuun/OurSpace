"use client";
import { useCallback, useEffect, useRef, useState } from "react";
import Link from "next/link";
import SharingPanel from "./sharing-panel";
import type { EffectivePermissionInspection } from "@/modules/account-platform/permissions/service.server";

const roles = {
  owner: "Chủ sở hữu",
  editor: "Người chỉnh sửa",
  commenter: "Người bình luận",
  viewer: "Người xem",
};

const spaceStateLabels: Record<string, string> = {
  active: "Đang liên kết",
  disconnecting: "Đang ngừng liên kết",
  frozen: "Đã ngừng liên kết (chỉ đọc theo quyền)",
  closed: "Đã đóng",
  archived: "Đã lưu trữ",
};

type Grantee = {
  grant_id: string;
  resource_version: string;
  grantee_id: string;
  recipient_id: string;
  recipient_name: string | null;
  space_id: string;
  space_state: string;
  role: string;
  granted_at: string;
};

function CapabilityBadge({
  label,
  allowed,
}: {
  label: string;
  allowed: boolean;
}) {
  return (
    <li>
      <strong>{label}:</strong> {allowed ? "Được phép" : "Không được phép"}
    </li>
  );
}

export default function PermissionPanel({
  resourceId,
}: {
  resourceId: string;
}) {
  const [result, setResult] = useState<EffectivePermissionInspection | null>(
    null,
  );
  const [grantees, setGrantees] = useState<Grantee[]>([]);
  const [message, setMessage] = useState("");
  const [busy, setBusy] = useState(true);
  const [login, setLogin] = useState(false);
  const seqRef = useRef(0);
  const controllerRef = useRef<AbortController | null>(null);

  const load = useCallback(() => {
    controllerRef.current?.abort();
    const controller = new AbortController();
    controllerRef.current = controller;
    const seq = ++seqRef.current;

    async function run() {
      setBusy(true);
      setResult(null);
      setGrantees([]);
      setMessage("");
      setLogin(false);
      let isOwner = false;
      try {
        const inspectResponse = await fetch(
          `/api/permissions/effective?resourceId=${encodeURIComponent(resourceId)}`,
          { cache: "no-store", signal: controller.signal },
        );
        const inspectValue = await inspectResponse.json();
        if (seq !== seqRef.current || controller.signal.aborted) return;
        if (inspectResponse.ok) {
          if (!inspectValue?.inspection) {
            setMessage("Không thể xem quyền của nội dung này.");
          } else {
            setResult(inspectValue.inspection);
            isOwner = inspectValue.inspection.role === "owner";
          }
        } else if (inspectResponse.status === 401) {
          setLogin(true);
          setMessage("Vui lòng đăng nhập để kiểm tra quyền của bạn.");
        } else if (
          inspectResponse.status === 404 ||
          inspectResponse.status === 400
        ) {
          setMessage("Không thể xem quyền của nội dung này.");
        } else if (inspectResponse.status === 429) {
          setMessage("Bạn đã kiểm tra nhiều lần. Vui lòng thử lại sau.");
        } else {
          setMessage("Chưa thể kiểm tra quyền. Vui lòng thử lại.");
        }
      } catch (err) {
        if (
          controller.signal.aborted ||
          (err instanceof DOMException && err.name === "AbortError")
        )
          return;
        if (seq === seqRef.current)
          setMessage("Không thể kết nối. Vui lòng thử lại.");
      }
      if (isOwner && seq === seqRef.current && !controller.signal.aborted) {
        try {
          const grantsResponse = await fetch(
            `/api/permissions/grants?resourceId=${encodeURIComponent(resourceId)}`,
            { cache: "no-store", signal: controller.signal },
          );
          const grantsValue = await grantsResponse.json();
          if (seq !== seqRef.current || controller.signal.aborted) return;
          if (grantsResponse.ok && grantsValue?.grants)
            setGrantees(grantsValue.grants);
        } catch {
          // Danh sách người được chia sẻ là thông tin bổ trợ; không chặn hiển thị vai trò.
        }
      }
      if (seq === seqRef.current && !controller.signal.aborted) setBusy(false);
    }
    void run();
  }, [resourceId]);

  useEffect(() => {
    load();
    return () => {
      seqRef.current += 1;
      controllerRef.current?.abort();
    };
  }, [load]);

  return (
    <section
      className="account-card"
      aria-labelledby="permission-title"
      aria-busy={busy}
    >
      <h1 id="permission-title">Quyền của bạn</h1>
      <p>Kiểm tra vai trò và quyền hiệu lực hiện tại đối với nội dung này.</p>
      <div role="status">{busy ? "Đang kiểm tra quyền…" : message}</div>
      {result && (
        <div>
          <h2>{roles[result.role as keyof typeof roles] ?? result.role}</h2>
          <p>
            {result.read_reason === "source_deleted"
              ? "Nội dung đã bị xóa."
              : result.read_reason === "domain_conditions_required"
                ? "Nội dung có điều kiện truy cập riêng; vai trò này không cho phép mở trước điều kiện."
                : result.base_read_allowed
                  ? "Quyền cơ bản cho phép xem."
                  : "Hiện chưa được phép xem."}
          </p>
          <p>
            Phân hệ: <strong>{result.module}</strong> · Loại:{" "}
            <strong>{result.kind}</strong> · Trạng thái Space:{" "}
            <strong>
              {result.space_state
                ? (spaceStateLabels[result.space_state] ?? result.space_state)
                : "Cá nhân (Private)"}
            </strong>
          </p>
          <ul aria-label="Quyền hiệu lực theo hành động">
            <CapabilityBadge label="Xem" allowed={result.can_view} />
            <CapabilityBadge label="Chỉnh sửa" allowed={result.can_edit} />
            <CapabilityBadge label="Bình luận" allowed={result.can_comment} />
            <CapabilityBadge label="Cảm xúc" allowed={result.can_react} />
            <CapabilityBadge label="Tải xuống" allowed={result.can_download} />
            <CapabilityBadge label="Chia sẻ" allowed={result.can_share} />
            <CapabilityBadge label="Xuất dữ liệu" allowed={result.can_export} />
            <CapabilityBadge label="Khôi phục" allowed={result.can_restore} />
          </ul>
          <p>
            {result.requires_domain_policy
              ? "Quyền nghiệp vụ riêng (Xuất bản, RSVP, Phê duyệt chi tiêu, Hoàn tất chung, Niêm phong, Mở khóa) luôn được kiểm tra riêng tại phân hệ gốc và không tự suy ra từ vai trò Chủ sở hữu/Người chỉnh sửa."
              : "Các điều kiện riêng của nội dung vẫn áp dụng. Vai trò này không tự cho phép phê duyệt, mở thư hẹn giờ hoặc xuất dữ liệu."}
          </p>
          {result.linked_resources_independent && (
            <p className="field-help">
              Quyền của tài nguyên liên kết (ảnh, chi tiêu, nhật ký, lịch) được
              kiểm tra độc lập; chia sẻ mục cha không tự mở quyền mục con
              Private.
            </p>
          )}
        </div>
      )}
      {grantees.length > 0 && (
        <div>
          <h2>Ai đang có quyền trên nội dung này</h2>
          <ul>
            {grantees.map((g) => (
              <li key={g.grant_id}>
                {g.recipient_name ?? "Tài khoản đã được cấp quyền"} —{" "}
                {roles[g.role as keyof typeof roles] ?? g.role} (
                {spaceStateLabels[g.space_state] ?? g.space_state})
              </li>
            ))}
          </ul>
          <p className="field-help">
            Danh sách chỉ bao gồm người bạn đã cho phép và được hệ thống xác
            nhận.
          </p>
        </div>
      )}
      {result?.role === "owner" && (
        <SharingPanel
          key={resourceId}
          resourceId={resourceId}
          onChanged={() => load()}
        />
      )}
      {login && <Link href="/account">Đăng nhập</Link>}
      <button type="button" disabled={busy} onClick={() => load()}>
        Kiểm tra lại
      </button>
    </section>
  );
}
