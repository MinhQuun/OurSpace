import DiaryReader from "@/modules/photobooks/features/diary/diary-reader";

export default async function ReadDiaryPage({
  searchParams,
}: {
  searchParams: Promise<{ entry?: string | string[]; trash?: string }>;
}) {
  const { entry, trash } = await searchParams;
  const entryId = typeof entry === "string" ? entry : undefined;
  return (
    <DiaryReader
      key={entryId ?? "timeline"}
      entryId={entryId}
      trash={trash === "1"}
    />
  );
}
