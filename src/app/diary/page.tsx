import Link from "next/link";
import DiaryTimeline from "@/modules/photobooks/features/diary/diary-timeline";
import styles from "@/modules/photobooks/features/diary/diary-timeline.module.css";

export default async function DiaryPage({
  searchParams,
}: {
  searchParams: Promise<{
    edit?: string | string[];
    snapshot?: string | string[];
  }>;
}) {
  const params = await searchParams;
  const entryId = typeof params.edit === "string" ? params.edit : undefined;
  return (
    <main className={styles.page}>
      <Link className={styles.backLink} href="/">
        ← Trang chủ
      </Link>
      <DiaryTimeline
        key={entryId ?? "timeline"}
        initialEntryId={entryId}
        openSnapshot={params.snapshot === "1"}
      />
    </main>
  );
}
