import Link from "next/link";
import WeekView from "@/modules/couple-calendar/features/week-view/week-view";
import styles from "@/modules/couple-calendar/features/month-view/month-view.module.css";

export default function CalendarWeekPage() {
  return (
    <main className={styles.page}>
      <Link className={styles.backLink} href="/">
        ← Trang chủ
      </Link>
      <WeekView />
    </main>
  );
}
