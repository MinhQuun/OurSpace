"use client";

import Image from "next/image";
import { useState } from "react";
import styles from "./presentation.module.css";

const themes = { classic: "Cổ điển", warm: "Ấm áp", minimal: "Tối giản" };
const roles = { viewer: "Xem", commenter: "Bình luận", editor: "Chỉnh sửa" };
const activities = {
  "photobook.register": "Tạo sách",
  "photobook.duplicate": "Sao chép sách",
  "photobook.publish": "Xuất bản",
  "photobook.orientation": "Đổi khổ trang",
  "photobook.orientation_restore": "Khôi phục khổ trang",
};

export type Presentation = {
  coverMediaId: string | null;
  theme: keyof typeof themes;
  owner: string;
  collaborator: { name: string; role: keyof typeof roles } | null;
  publicationVersion: string | null;
  activity: { action: keyof typeof activities; at: string }[];
};

export function BookCover({ mediaId, title }: { mediaId?: string | null; title: string }) {
  const [failed, setFailed] = useState<string>();
  if (!mediaId || failed === mediaId)
    return <div className={styles.defaultCover} aria-label="Bìa mặc định" role="img">
      <span>OUR SPACE</span><i aria-hidden="true">✳</i>
    </div>;
  return <Image
    src={`/api/media/preview/${encodeURIComponent(mediaId)}`}
    alt={`Bìa sách ${title}`}
    unoptimized
    width={180}
    height={240}
    className={styles.cover}
    onError={() => setFailed(mediaId)}
  />;
}

export function BookPresentation({ data, created, updated, count }: {
  data: Presentation;
  created: string;
  updated: string;
  count: number;
}) {
  const date = (value: string) => new Date(value).toLocaleDateString("vi-VN");
  return <div className={styles.metadata}>
    <p>{themes[data.theme]} · Chủ sách {data.owner} · {count} trang có thể xem</p>
    {data.collaborator && <p>{data.collaborator.name} · {roles[data.collaborator.role]}</p>}
    <p>
      Tạo <time dateTime={created}>{date(created)}</time> · Cập nhật{" "}
      <time dateTime={updated}>{date(updated)}</time>
    </p>
    {data.publicationVersion && <p>Phiên bản xuất bản {data.publicationVersion}</p>}
    {data.activity.length > 0 && <details>
      <summary>Hoạt động gần đây</summary>
      <ul>{data.activity.map(({ action, at }) =>
        <li key={action + at}>{activities[action]} · <time dateTime={at}>{new Date(at).toLocaleString("vi-VN")}</time></li>
      )}</ul>
    </details>}
  </div>;
}
