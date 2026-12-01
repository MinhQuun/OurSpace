import Link from "next/link";
import CouplePanel from "./couple-panel";
export default function CouplePage() {
  return (
    <main className="account-page">
      <Link href="/account">Tài khoản</Link>
      <CouplePanel />
    </main>
  );
}
