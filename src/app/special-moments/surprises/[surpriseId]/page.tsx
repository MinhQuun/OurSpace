import { SurpriseDetailView } from "@/modules/special-moments/features/surprise-detail/surprise-detail";

export const dynamic = "force-dynamic";

export default async function SurprisePage({ params }: { params: Promise<{ surpriseId: string }> }) {
  const { surpriseId } = await params;
  return <SurpriseDetailView surpriseId={surpriseId} />;
}
