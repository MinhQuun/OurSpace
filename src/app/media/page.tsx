import Link from "next/link";
import styles from "./media.module.css";
import Gallery from "@/modules/media-library/features/media/gallery/gallery";

export default function MediaPage() {
  return (
    <main className={styles.library}>
      <Link href="/">← Trang chủ</Link>
      <h1>Our Memories</h1>
      <p>Lưu giữ và khám phá những khoảnh khắc của hai bạn.</p>
      <nav aria-label="Thư viện media">
        <Link href="/media/upload">Tải ảnh lên</Link>{" "}
        <Link href="/media/storage">Dung lượng lưu trữ</Link>
      </nav>
      <Gallery />
    </main>
  );
}
