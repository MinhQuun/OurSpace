import { Suspense } from "react";
import InteractionsHub from "@/modules/couple-interaction/features/hub/interactions-hub";

export default function InteractionsPage() {
  return (
    <Suspense fallback={<main>Đang tải tương tác…</main>}>
      <InteractionsHub />
    </Suspense>
  );
}
