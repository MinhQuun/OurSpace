import Link from "next/link";
import CouplePanel from "@/modules/account-platform/features/account/couple/couple-panel";
export default function CouplePage() {
  return (
    <main className="account-page">
      <Link href="/account">Tài khoản</Link>
      <CouplePanel />
    </main>
  );
}
