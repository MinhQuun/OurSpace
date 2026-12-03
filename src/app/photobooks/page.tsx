import Link from "next/link";
import PhotobookLibrary from "./photobook-library";
import styles from "./photobook-library.module.css";

export default function PhotobooksPage() {
  return (
    <main className={styles.page}>
      <Link className={styles.backLink} href="/">← Trang chủ</Link>
      <PhotobookLibrary />
    </main>
  );
}
