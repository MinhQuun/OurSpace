import Link from "next/link";
import { SpecialMomentsWorkspace } from "@/modules/special-moments/features/workspace/special-moments-workspace";

export default function SpecialMomentsPage() {
  return (
    <main className="min-h-screen bg-neutral-50 text-neutral-900">
      <div className="mx-auto max-w-6xl px-4 pt-4 sm:px-6">
        <Link className="text-sm underline" href="/">
          ← Trang chủ
        </Link>
      </div>
      <SpecialMomentsWorkspace />
    </main>
  );
}
