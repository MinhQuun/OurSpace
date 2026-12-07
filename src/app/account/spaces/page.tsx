import Link from "next/link";
import SpacePanel from "@/modules/account-platform/features/account/spaces/space-panel";
export default function SpacesPage() {
  return (
    <main className="account-page">
      <Link href="/account">Tài khoản</Link>
      <SpacePanel />
    </main>
  );
}
