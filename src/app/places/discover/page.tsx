import { Suspense } from "react";
import { Discover } from "@/modules/food-places/discover/discover";

export default function DiscoverPage() {
  return (
    <Suspense fallback={<p>Đang mở tìm kiếm địa điểm.</p>}>
      <Discover />
    </Suspense>
  );
}
