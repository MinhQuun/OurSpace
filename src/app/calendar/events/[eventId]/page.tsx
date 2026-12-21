import Link from "next/link";
import styles from "@/modules/couple-calendar/features/month-view/month-view.module.css";
import EventDetail from "@/modules/couple-calendar/features/event-detail/event-detail";

export default async function CalendarEventDetailPage({
  params,
  searchParams,
}: {
  params: Promise<{ eventId: string }>;
  searchParams: Promise<{ occurrence?: string }>;
}) {
  const [{ eventId }, query] = await Promise.all([params, searchParams]);
  return (
    <div className={styles.page}>
      <Link className={styles.backLink} href="/">
        ← Trang chủ
      </Link>
      <EventDetail eventId={eventId} occurrenceDate={query.occurrence} />
    </div>
  );
}
