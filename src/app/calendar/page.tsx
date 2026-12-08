import Link from "next/link";
import MonthView from "@/modules/couple-calendar/features/month-view/month-view";
import styles from "@/modules/couple-calendar/features/month-view/month-view.module.css";

export default function CalendarPage() {
  return (
    <main className={styles.page}>
      <Link className={styles.backLink} href="/">
        ← Trang chủ
      </Link>
      <MonthView />
    </main>
  );
}
