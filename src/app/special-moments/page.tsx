import styles from "@/modules/special-moments/features/workspace/workspace.module.css";
import Link from "next/link";
import { SpecialMomentsWorkspace } from "@/modules/special-moments/features/workspace/special-moments-workspace";

export default function SpecialMomentsPage() {
  return (
    <main className={styles.page}>
      <Link href="/">← Trang chủ</Link>
      <SpecialMomentsWorkspace />
    </main>
  );
}
