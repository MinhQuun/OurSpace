import Link from "next/link";
import AccountLifecyclePanel from "@/modules/account-platform/features/account/lifecycle/account-lifecycle-panel";

export default function AccountLifecyclePage() {
  return (
    <main className="account-page">
      <Link href="/account">Tài khoản</Link>
      <AccountLifecyclePanel />
    </main>
  );
}
