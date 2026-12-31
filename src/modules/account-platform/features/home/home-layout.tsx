"use client";

import { useState, type ReactNode } from "react";
import Link from "next/link";
import { OsIcon } from "../chrome/icons";
import { TiltCard } from "../chrome/motion-primitives";
import { ThemePopoverButton } from "../chrome/theme-studio";
import styles from "./home.module.css";

export function Brand() {
  return (
    <Link className={styles.brand} href="/">
      <svg
        width="40"
        height="30"
        viewBox="0 0 44 34"
        fill="currentColor"
        aria-hidden="true"
      >
        <path d="M1 13q11-1 18 8 4-10 18-11-13 6-17 20Q13 18 1 13ZM20 4q7-1 12 4 4-6 12-6-8 3-12 11Q28 7 20 4Z" />
      </svg>
      <span>Our Space</span>
    </Link>
  );
}

export function Welcome() {
  return (
    <main className={styles.welcome}>
      <div className={styles.heroGlow} aria-hidden="true" />
      <header className={styles.bar}>
        <Brand />
        <Link href="/account" className={styles.navAction}>
          Đăng nhập <OsIcon name="arrow" size={17} />
        </Link>
      </header>
      <div className={styles.hero}>
        <div className={styles.heroCopy}>
          <span className={styles.kickerBadge}>Không gian riêng tư</span>
          <h1>
            Một nơi dành cho <em>hai chúng mình.</em>
          </h1>
          <p>
            Cùng viết nhật ký, lưu những tấm ảnh yêu thích và hẹn nhau cho
            chuyến đi tiếp theo.
          </p>
          <div className={styles.ctaRow}>
            <Link href="/account?mode=signup" className={styles.start}>
              Tạo tài khoản <OsIcon name="arrow" size={18} />
            </Link>
          </div>
          <small>
            <OsIcon name="lock" size={15} />
            Bạn chọn những gì muốn chia sẻ.
          </small>
        </div>
        <TiltCard className={styles.polaroidStage} maxTilt={5}>
          <div
            className={styles.print}
            role="img"
            aria-label="Hai người trên thuyền ngắm hoàng hôn giữa hồ và rừng thông"
          >
            <span className={styles.printCaption} aria-hidden="true">
              Hoàng hôn trên hồ · Kỷ niệm đầu tiên
            </span>
          </div>
        </TiltCard>
      </div>
      <footer className={styles.footer}>
        <span>
          <OsIcon name="book" size={18} />
          Nhật ký
        </span>
        <span>
          <OsIcon name="photo" size={18} />
          Album ảnh
        </span>
        <span>
          <OsIcon name="calendar" size={18} />
          Lịch chung
        </span>
        <small role="status">Bản thử nghiệm</small>
      </footer>
    </main>
  );
}

const groups = [
  [
    "Kỷ niệm",
    [
      ["photo", "Thư viện ảnh", "/media"],
      ["book", "Photobook", "/photobooks"],
      ["pen", "Nhật ký", "/diary"],
      ["letter", "Khoảnh khắc", "/special-moments"],
    ],
  ],
  [
    "Kế hoạch",
    [
      ["calendar", "Lịch chung", "/calendar"],
      ["map", "Địa điểm và hẹn hò", "/places"],
      ["trip", "Chuyến đi", "/trips"],
      ["goal", "Ước muốn và mục tiêu", "/bucket-list"],
      ["money", "Ngân sách và tiết kiệm", "/budget-savings"],
    ],
  ],
  [
    "Hai chúng mình",
    [
      ["heart", "Hồ sơ chung", "/account/couple"],
      ["chat", "Tương tác", "/interactions"],
      ["link", "Quản lý liên kết", "/account/spaces"],
    ],
  ],
] as const;

export function Workspace({ children }: { children: ReactNode }) {
  const [open, setOpen] = useState(false);
  return (
    <main className={styles.workspace}>
      <header className={styles.bar}>
        <Brand />
        <ThemePopoverButton pill />
        <Link href="/account/notifications" className={styles.barPill}>
          <OsIcon name="bell" size={16} />
          Thông báo
        </Link>
        <Link href="/account" className={styles.barPill}>
          <OsIcon name="user" size={16} />
          Tài khoản
        </Link>
      </header>
      <div className={styles.columns}>
        <nav aria-label="Lối tắt nhanh" className={styles.navigation}>
          <button
            type="button"
            aria-controls="shortcuts"
            aria-expanded={open}
            onClick={() => setOpen((value) => !value)}
          >
            Lối tắt <span aria-hidden="true">{open ? "−" : "+"}</span>
          </button>
          <div id="shortcuts">
            {groups.map(([name, links]) => (
              <section key={name}>
                <h2>{name}</h2>
                {links.map(([icon, label, href]) => (
                  <Link key={href} href={href}>
                    <OsIcon name={icon} size={18} />
                    <span>{label}</span>
                  </Link>
                ))}
              </section>
            ))}
          </div>
        </nav>
        <div className={styles.overview}>
          <h1>Chuyện của chúng mình</h1>
          {children}
        </div>
      </div>
    </main>
  );
}
