import Link from "next/link";
import StorageDashboard from "@/modules/media-library/features/media/storage/storage-dashboard";

export default function MediaStoragePage() {
  return (
    <main className="account-page">
      <h1>Dung lượng lưu trữ</h1>
      <p>
        Số liệu chỉ tính media do bạn sở hữu. Media được chia sẻ từ tài khoản
        khác không nằm trong các con số này.
      </p>
      <Link href="/media">Về thư viện</Link>
      <StorageDashboard />
    </main>
  );
}
