import Link from "next/link";
import DiaryTimeline from "@/modules/photobooks/features/diary/diary-timeline";
import styles from "@/modules/photobooks/features/diary/diary-timeline.module.css";

export default function DiaryPage() {
  return (
    <main className={styles.page}>
      <Link className={styles.backLink} href="/">
        ← Trang chủ
      </Link>
      <DiaryTimeline />
    </main>
  );
}
