import Link from "next/link";
import MonthViewStyles from "@/modules/couple-calendar/features/month-view/month-view.module.css";
import DayView from "@/modules/couple-calendar/features/day-view/day-view";

export default function CalendarDayPage() {
  return (
    <main className={MonthViewStyles.page}>
      <Link className={MonthViewStyles.backLink} href="/">
        ← Trang chủ
      </Link>
      <DayView />
    </main>
  );
}
