import Link from "next/link";
import PhotobookDetail from "@/modules/photobooks/features/books/photobook-detail";
import styles from "@/modules/photobooks/features/books/photobook-library.module.css";

export default async function PhotobookPage({ params }: { params: Promise<{ bookId: string }> }) {
  const { bookId } = await params;
  return <main className={styles.page}><Link className={styles.backLink} href="/photobooks">← Thư viện</Link><PhotobookDetail bookId={bookId} /></main>;
}
