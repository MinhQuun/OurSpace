import Link from "next/link";
import PartnerPanel from "@/modules/account-platform/features/account/partner/partner-panel";
export default function PartnerPage() {
  return (
    <main className="account-page">
      <Link href="/account">Tài khoản</Link>
      <PartnerPanel />
    </main>
  );
}
