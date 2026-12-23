import Link from "next/link";
import CalendarPreferencesForm from "@/modules/couple-calendar/features/display/calendar-preferences-form";

export default function CalendarSettingsPage() {
  return <main style={{maxWidth: 720, margin: "auto", padding: "1rem"}}>
    <Link href="/calendar">← Quay lại lịch</Link>
    <CalendarPreferencesForm />
  </main>;
}
