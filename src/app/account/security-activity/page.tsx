import Link from "next/link";
import SecurityActivityPanel from "@/modules/account-platform/features/account/security-activity/security-activity-panel";

export default function SecurityActivityPage() {
  return (
    <main className="account-page">
      <Link className="eyebrow" href="/account">
        Tài khoản
      </Link>
      <SecurityActivityPanel />
    </main>
  );
}
