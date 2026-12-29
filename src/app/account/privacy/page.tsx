import Link from "next/link";
import PrivacyCenterPanel from "@/modules/account-platform/features/account/privacy/privacy-center-panel";

export default function PrivacyCenterPage() {
  return (
    <main className="account-page">
      <Link className="eyebrow" href="/account">
        Tài khoản
      </Link>
      <PrivacyCenterPanel />
    </main>
  );
}
