import Link from "next/link";
import SharingPanel from "@/modules/account-platform/features/account/profile-sharing/sharing-panel";
export default function ProfileSharingPage() {
  return (
    <main className="account-page">
      <Link href="/account">Tài khoản</Link>
      <SharingPanel />
    </main>
  );
}
