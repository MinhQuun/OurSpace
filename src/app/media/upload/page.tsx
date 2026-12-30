import Link from "next/link";
import UploadQueue from "@/modules/media-library/features/media/upload/upload-queue";
export const dynamic = "force-dynamic";
export default function UploadPage() {
  const configured = process.env.MEDIA_MAX_UPLOAD_BYTES?.trim();
  const parsed = configured ? Number(configured) : NaN;
  const maxBytes = Number.isSafeInteger(parsed) && parsed > 0 ? parsed : null;
  return (
    <main className="account-page">
      <h1>Tải ảnh lên</h1>
      <Link href="/media">Về thư viện</Link>
      <UploadQueue maxBytes={maxBytes} />
    </main>
  );
}
