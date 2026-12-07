import Link from "next/link";
import PhotobookLibrary from "@/modules/photobooks/features/books/library/library";
import styles from "@/modules/photobooks/features/books/photobook-shared.module.css";

export default function PhotobooksPage() {
  return (
    <main className={styles.page}>
      <Link className={styles.backLink} href="/">
        ← Trang chủ
      </Link>
      <PhotobookLibrary />
    </main>
  );
}
