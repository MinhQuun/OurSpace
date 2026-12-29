import Link from "next/link";
import StoragePanel from "@/modules/account-platform/features/account/storage/storage-panel";

export default function StorageOverviewPage() {
  return (
    <main className="account-page">
      <Link href="/account">Tài khoản</Link>
      <StoragePanel />
    </main>
  );
}
