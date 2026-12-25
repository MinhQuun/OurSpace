import { Suspense } from "react";
import { Collections } from "@/modules/food-places/collections/collections";

export default function CollectionPage() {
  return (
    <Suspense fallback={<p>Đang mở danh sách…</p>}>
      <Collections />
    </Suspense>
  );
}
