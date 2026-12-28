import { LetterReader } from "@/modules/special-moments/features/workspace/letter-reader";

export const dynamic = "force-dynamic";

export default async function LetterPage({
  params,
}: {
  params: Promise<{ letterId: string }>;
}) {
  const { letterId } = await params;
  return <LetterReader key={letterId} letterId={letterId} />;
}
