import type { Access } from "./directory";
import type { Write } from "./client";
export function Permissions({
  item,
  save,
  readOnly = false,
}: {
  item: Access;
  save: Write;
  readOnly?: boolean;
}) {
  if (item.role !== "owner")
    return (
      <p>{item.role === "editor" ? "Bạn được chỉnh sửa" : "Bạn có thể xem"}</p>
    );
  const apply = (op: string, role?: string) => {
    if (
      confirm(
        op === "grant"
          ? "Chỉ chia sẻ mục này với " +
              item.partner?.name +
              "? Các nội dung liên kết có quyền riêng."
          : "Thu hồi quyền truy cập vào mục này?",
      )
    )
      void save({
        op,
        role,
        id: item.id,
        grant: item.grant?.id,
        space: item.partner?.space,
        recipient: item.partner?.recipient,
        version: item.version,
        confirmed: true,
      }).catch(() => {});
  };
  return (
    <section>
      <h3>Quyền truy cập</h3>
      {item.grant ? (
        <>
          <p>
            Đã chia sẻ ·{" "}
            {item.grant.role === "viewer" ? "Chỉ xem" : "Chỉnh sửa"}
          </p>
          <button onClick={() => apply("revoke")}>Thu hồi quyền</button>
        </>
      ) : (
        <>
          <p>Riêng tư</p>
          {item.partner && (
            <>
              <p>Chia sẻ với {item.partner.name}</p>
              <button onClick={() => apply("grant", "viewer")}>
                Cho phép xem
              </button>
              {!readOnly && (
                <button onClick={() => apply("grant", "editor")}>
                  Cho phép chỉnh sửa
                </button>
              )}
            </>
          )}
        </>
      )}
    </section>
  );
}
