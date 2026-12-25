import { Suspense } from "react";
import { Plans } from "@/modules/food-places/plans/plans";

export default function PlansPage() {
  return (
    <Suspense fallback={<p>Đang mở kế hoạch hẹn.</p>}>
      <Plans />
    </Suspense>
  );
}
