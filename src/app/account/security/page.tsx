import Link from "next/link";
import MfaSettings from "@/modules/account-platform/features/account/security/settings";

export default function SecurityPage() {
  return (
    <main className="account-page">
      <Link className="eyebrow" href="/account">
        Tài khoản
      </Link>
      <MfaSettings />
    </main>
  );
}
