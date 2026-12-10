import Link from "next/link";
import MonthViewStyles from "@/modules/couple-calendar/features/month-view/month-view.module.css";
import AgendaView from "@/modules/couple-calendar/features/agenda-view/agenda-view";

export default function CalendarAgendaPage() {
  return (
    <main className={MonthViewStyles.page}>
      <Link className={MonthViewStyles.backLink} href="/">
        ← Trang chủ
      </Link>
      <AgendaView />
    </main>
  );
}
