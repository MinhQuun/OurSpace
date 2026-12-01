import Link from "next/link";
import PartnerPanel from "./partner-panel";
export default function PartnerPage() {
  return (
    <main className="account-page">
      <Link href="/account">Tài khoản</Link>
      <PartnerPanel />
    </main>
  );
}
