import Link from "next/link";
import Gallery from "./gallery";

export default function MediaPage() {
  return (
    <main className="account-page">
      <h1>Our Memories</h1>
      <p>Lưu giữ và khám phá những khoảnh khắc của hai bạn.</p>
      <Link href="/media/upload">Tải ảnh lên</Link>
      <Gallery />
    </main>
  );
}
