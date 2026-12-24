import { CapsuleDetailView } from "@/modules/special-moments/features/capsule-detail/capsule-detail";

export const dynamic = "force-dynamic";

export default async function CapsulePage({
  params,
}: {
  params: Promise<{ capsuleId: string }>;
}) {
  const { capsuleId } = await params;
  return <CapsuleDetailView key={capsuleId} capsuleId={capsuleId} />;
}
