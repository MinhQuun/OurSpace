import Link from "next/link";
import DiaryTimeline from "./diary-timeline";
import styles from "./diary-timeline.module.css";

export default function DiaryPage() {
  return (
    <main className={styles.page}>
      <Link className={styles.backLink} href="/">← Trang chủ</Link>
      <DiaryTimeline />
    </main>
  );
}
