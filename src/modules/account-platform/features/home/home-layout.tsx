"use client";

import { useState, type ReactNode } from "react";
import Link from "next/link";
import styles from "./home.module.css";

const paths = {
  book: "M12 6Q7 3 2 5v15q5-2 10 1 5-3 10-1V5q-5-2-10 1v15",
  photo: "M3 3h18v18H3z M3 16l6-6 6 6 3-3 3 3 M16 8h.1",
  pen: "M14 5H4v16h16V10 M10 15l1-4 9-9 3 3-9 9z",
  letter: "M2 5h20v15H2z M2 6l10 8 10-8",
  map: "M20 10c0 5-8 12-8 12S4 15 4 10a8 8 0 1 1 16 0 M15 10a3 3 0 1 1-6 0 3 3 0 1 1 6 0",
  trip: "M2 6l7-3 6 3 7-3v15l-7 3-6-3-7 3z M9 3v15 M15 6v15",
  money:
    "M20 9V5H5a2 2 0 0 0-2 2v11a2 2 0 0 0 2 2h15v-5 M3 8h17 M22 10h-6a2 2 0 0 0 0 5h6z",
  goal: "M4 22V3q4-2 8 0t8 0v11q-4 2-8 0t-8 0",
  calendar: "M3 5h18v16H3z M7 2v6 M17 2v6 M3 11h18 M8 16h.1 M12 16h.1",
  chat: "M21 11a9 8 0 0 1-13 7l-5 2 1-5a9 8 0 1 1 17-4Z",
  heart: "M12 21 3 12C-2 5 7-1 12 6c5-7 14-1 9 6Z",
  link: "M10 14a4 4 0 0 1 0-6l4-4a4 4 0 1 1 6 6l-2 2 M14 10a4 4 0 0 1 0 6l-4 4a4 4 0 1 1-6-6l2-2",
  arrow: "M3 12h17m-6-6 6 6-6 6",
  lock: "M5 10h14v11H5z M8 10V7a4 4 0 0 1 8 0v3 M12 14v3",
};

function Icon({ name }: { name: keyof typeof paths }) {
  return (
    <svg
      aria-hidden="true"
      width="21"
      height="21"
      viewBox="0 0 24 24"
      fill="none"
      stroke="currentColor"
      strokeWidth="1.7"
      strokeLinecap="round"
      strokeLinejoin="round"
    >
      <path d={paths[name]} />
    </svg>
  );
}

export function Brand() {
  return (
    <Link className={styles.brand} href="/">
      <svg
        width="44"
        height="34"
        viewBox="0 0 44 34"
        fill="currentColor"
        aria-hidden="true"
      >
        <path d="M1 13q11-1 18 8 4-10 18-11-13 6-17 20Q13 18 1 13ZM20 4q7-1 12 4 4-6 12-6-8 3-12 11Q28 7 20 4Z" />
      </svg>
      Our Space
    </Link>
  );
}

export function Welcome() {
  return (
    <main className={styles.welcome}>
      <header className={styles.bar}>
        <Brand />
        <Link href="/account">
          Đăng nhập <Icon name="arrow" />
        </Link>
      </header>
      <div className={styles.hero}>
        <div>
          <h1>
            Một nơi dành cho <em>hai chúng mình.</em>
          </h1>
          <p>
            Cùng viết nhật ký, lưu những tấm ảnh yêu thích và hẹn nhau cho
            chuyến đi tiếp theo.
          </p>
          <Link href="/account?mode=signup" className={styles.start}>
            Tạo tài khoản <Icon name="arrow" />
          </Link>
          <small>
            <Icon name="lock" />
            Bạn chọn những gì muốn chia sẻ.
          </small>
        </div>
        <div
          className={styles.print}
          role="img"
          aria-label="Hai người trên thuyền ngắm hoàng hôn giữa hồ và rừng thông"
        />
      </div>
      <footer className={styles.footer}>
        <span>
          <Icon name="book" />
          Nhật ký
        </span>
        <span>
          <Icon name="photo" />
          Album ảnh
        </span>
        <span>
          <Icon name="calendar" />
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
        <Link href="/account/notifications">Thông báo</Link>
        <Link href="/account">Tài khoản</Link>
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
                    <Icon name={icon} />
                    {label}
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
