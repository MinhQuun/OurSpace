import Link from "next/link";
import type { Item, Save } from "../model";

export type CalendarLink = {
  state: "synced" | "pending" | "conflict" | "locked" | "unavailable";
  date?: string;
  id?: string;
  version?: number;
};
const labels = {
  synced: "Đã đồng bộ với lịch",
  pending: "Đã lưu hạn mục tiêu. Chưa đồng bộ với lịch.",
  conflict: "Ngày trên lịch đã thay đổi. Kiểm tra trước khi đồng bộ.",
  locked: "Sự kiện đã kết thúc hoặc thay đổi kiểu lịch. Không thể ghi đè.",
  unavailable: "Sự kiện không còn khả dụng.",
};

export function CalendarControl({
  item,
  save,
  owner,
  due,
  milestone,
}: {
  item: Item;
  save: Save;
  owner: boolean;
  due: string | null;
  milestone?: string;
}) {
  const link = item.calendar?.[milestone ?? item.id];
  const name = milestone ? "mốc" : "hạn mục tiêu";
  if (!link)
    return owner && due ? (
      <button
        type="button"
        onClick={() => void save({ op: "calendar.add", milestone })}
      >
        Thêm {name} vào lịch riêng
      </button>
    ) : null;
  return (
    <div>
      <p>
        {labels[link.state]}{" "}
        {link.id && (
          <Link href={"/calendar/events/" + link.id}>
            Xem lịch ngày {link.date}
          </Link>
        )}
      </p>
      {owner && (
        <>
          {due && (link.state === "pending" || link.state === "conflict") && (
            <button
              type="button"
              onClick={() => {
                if (
                  confirm(
                    "Dùng ngày " +
                      due +
                      " thay cho " +
                      link.date +
                      " trên lịch?",
                  )
                )
                  void save({
                    op: "calendar.retry",
                    milestone,
                    eventVersion: link.version,
                  });
              }}
            >
              Đồng bộ lại {name}
            </button>
          )}
          <button
            type="button"
            onClick={() => {
              if (confirm("Gỡ liên kết và giữ nguyên sự kiện trên lịch?"))
                void save({ op: "calendar.unlink", milestone });
            }}
          >
            Gỡ lịch {name}
          </button>
        </>
      )}
    </div>
  );
}
