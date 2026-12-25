import { Suspense } from "react";
import { Visits } from "@/modules/food-places/visits/visits";

export default function VisitsPage() {
  return (
    <Suspense fallback={<p>Đang mở lần ghé.</p>}>
      <Visits />
    </Suspense>
  );
}
