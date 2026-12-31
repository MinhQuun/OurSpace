import AccountForm from "@/modules/account-platform/features/account/account-form";
import Link from "next/link";
import { localDemoEnabled } from "@/server/account-platform/local-demo.server";
import { Brand } from "@/modules/account-platform/features/home/home-layout";
import styles from "@/modules/account-platform/features/account/account.module.css";

export default async function AccountPage({
  searchParams,
}: {
  searchParams: Promise<{ mode?: string | string[] }>;
}) {
  const { mode } = await searchParams;
  return (
    <main className={styles.page}>
      <Brand />
      <AccountForm
        allowDemo={localDemoEnabled()}
        initialMode={mode === "signup" ? "signup" : "login"}
      >
        <nav className={styles.directory} aria-label="Quản lý tài khoản">
          <section>
            <h2>Hồ sơ và chia sẻ</h2>
            <Link href="/account/pairing">Ghép đôi</Link>
            <Link href="/account/couple">Hồ sơ chung</Link>
            <Link href="/account/partner">Hồ sơ Partner</Link>
            <Link href="/account/profile-sharing">Chia sẻ hồ sơ cá nhân</Link>
            <Link href="/account/spaces">Space và ngừng liên kết</Link>
          </section>
          <section>
            <h2>Cài đặt cá nhân</h2>
            <Link href="/account/settings">Cài đặt hiển thị</Link>
            <Link href="/account/notifications">Thông báo</Link>
            <Link href="/account/privacy">Trung tâm quyền riêng tư</Link>
            <Link href="/account/security">Cài đặt xác thực hai bước</Link>
            <Link href="/account/security-activity">Hoạt động bảo mật</Link>
            <Link href="/account/reset">Quên mật khẩu?</Link>
          </section>
          <section>
            <h2>Dữ liệu</h2>
            <Link href="/account/storage">Tổng quan lưu trữ</Link>
            <Link href="/account/trash">Thùng rác</Link>
            <Link href="/account/export">Xuất dữ liệu</Link>
            <Link href="/account/backup">Sao lưu &amp; phục hồi</Link>
            <Link href="/account/lifecycle">Tạm ngừng &amp; xóa tài khoản</Link>
          </section>
        </nav>
      </AccountForm>
    </main>
  );
}
