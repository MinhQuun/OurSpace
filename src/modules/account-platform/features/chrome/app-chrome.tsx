"use client";

import { useEffect, useState, type ReactNode } from "react";
import Link from "next/link";
import { usePathname } from "next/navigation";
import { OsIcon, type OsIconName } from "./icons";
import { PageTransition, ScrollProgressBar } from "./motion-primitives";
import {
  applyDynamicTheme,
  fetchCoupleAccentHex,
  loadDynamicTheme,
} from "./theme-runtime";
import { DYNAMIC_THEME_STORAGE_KEY } from "./theme-engine";
import { ThemePopoverButton } from "./theme-studio";
import styles from "./app-chrome.module.css";

const MODULE_GROUPS: Array<{
  title: string;
  links: Array<{ icon: OsIconName; label: string; href: string }>;
}> = [
  {
    title: "Kỷ niệm",
    links: [
      { icon: "photo", label: "Thư viện ảnh", href: "/media" },
      { icon: "book", label: "Photobook", href: "/photobooks" },
      { icon: "pen", label: "Nhật ký", href: "/diary" },
      { icon: "letter", label: "Khoảnh khắc", href: "/special-moments" },
    ],
  },
  {
    title: "Kế hoạch",
    links: [
      { icon: "calendar", label: "Lịch chung", href: "/calendar" },
      { icon: "map", label: "Địa điểm và hẹn hò", href: "/places" },
      { icon: "trip", label: "Chuyến đi", href: "/trips" },
      { icon: "goal", label: "Ước muốn và mục tiêu", href: "/bucket-list" },
      { icon: "money", label: "Ngân sách và tiết kiệm", href: "/budget-savings" },
    ],
  },
  {
    title: "Hai chúng mình",
    links: [
      { icon: "home", label: "Trang chủ", href: "/" },
      { icon: "heart", label: "Hồ sơ chung", href: "/account/couple" },
      { icon: "chat", label: "Tương tác", href: "/interactions" },
      { icon: "link", label: "Quản lý liên kết", href: "/account/spaces" },
      { icon: "bell", label: "Thông báo", href: "/account/notifications" },
      { icon: "user", label: "Tài khoản", href: "/account" },
    ],
  },
];

const SECTION_LABELS: Array<[string, string]> = [
  ["/media", "Thư viện ảnh"],
  ["/photobooks", "Photobook"],
  ["/diary", "Nhật ký"],
  ["/special-moments", "Khoảnh khắc"],
  ["/calendar", "Lịch chung"],
  ["/places", "Địa điểm & hẹn hò"],
  ["/trips", "Chuyến đi"],
  ["/bucket-list", "Ước muốn & mục tiêu"],
  ["/budget-savings", "Ngân sách & tiết kiệm"],
  ["/interactions", "Tương tác"],
  ["/account", "Tài khoản"],
];

function getSectionLabel(pathname: string): string {
  const found = SECTION_LABELS.find(
    ([prefix]) => pathname === prefix || pathname.startsWith(`${prefix}/`),
  );
  return found ? found[1] : "Our Space";
}

function togglePreviewTheme() {
  const root = document.documentElement;
  const current = root.dataset.theme === "dark" ? "dark" : "light";
  root.dataset.theme = current === "dark" ? "light" : "dark";
}

export default function AppChrome({ children }: { children: ReactNode }) {
  const pathname = usePathname() ?? "/";
  const [openForPath, setOpenForPath] = useState<string | null>(null);
  const drawerOpen = openForPath === pathname;

  const showTopBar = pathname !== "/" && pathname !== "/account";
  const sectionLabel = getSectionLabel(pathname);

  useEffect(() => {
    let active = true;
    const sync = () => {
      const config = loadDynamicTheme();
      if (config.source === "couple") {
        void fetchCoupleAccentHex().then((accent) => {
          if (active) applyDynamicTheme(config, accent);
        });
      } else {
        applyDynamicTheme(config);
      }
    };
    sync();
    const onStorage = (event: StorageEvent) => {
      if (!event.key || event.key === DYNAMIC_THEME_STORAGE_KEY) sync();
    };
    window.addEventListener("storage", onStorage);
    return () => {
      active = false;
      window.removeEventListener("storage", onStorage);
    };
  }, []);

  useEffect(() => {
    if (!drawerOpen) return;
    const onKeyDown = (event: KeyboardEvent) => {
      if (event.key === "Escape") {
        setOpenForPath(null);
      }
    };
    window.addEventListener("keydown", onKeyDown);
    return () => window.removeEventListener("keydown", onKeyDown);
  }, [drawerOpen]);

  return (
    <>
      <ScrollProgressBar />
      {showTopBar && (
        <header className={styles.topBar} role="banner">
          <div className={styles.topBarInner}>
            <div className={styles.left}>
              <Link
                href="/"
                className={styles.homeIconLink}
                aria-label="Về trang chủ"
              >
                <OsIcon name="home" size={20} />
              </Link>
              <span className={styles.brandText}>Our Space</span>
              <span className={styles.sep} aria-hidden="true">
                /
              </span>
              <span className={styles.sectionLabel}>{sectionLabel}</span>
            </div>
            <div className={styles.actions}>
              <ThemePopoverButton />
              <button
                type="button"
                className={styles.iconBtn}
                onClick={togglePreviewTheme}
                aria-label="Chuyển giao diện sáng tối"
                title="Chuyển giao diện sáng tối"
              >
                <span className={styles.themeLightIcon}>
                  <OsIcon name="moon" size={18} />
                </span>
                <span className={styles.themeDarkIcon}>
                  <OsIcon name="sun" size={18} />
                </span>
              </button>
              <button
                type="button"
                className={styles.menuBtn}
                aria-expanded={drawerOpen}
                aria-controls="os-command-drawer"
                aria-label="Điều hướng"
                onClick={() =>
                  setOpenForPath((current) =>
                    current === pathname ? null : pathname,
                  )
                }
              >
                <OsIcon name={drawerOpen ? "close" : "menu"} size={18} />
                <span className={styles.menuBtnText}>Điều hướng</span>
              </button>
            </div>
          </div>
        </header>
      )}

      {showTopBar && drawerOpen && (
        <div
          className={styles.drawerRoot}
          role="dialog"
          aria-modal="true"
          aria-label="Điều hướng nhanh"
          id="os-command-drawer"
        >
          <div
            className={styles.backdrop}
            onClick={() => setOpenForPath(null)}
            aria-hidden="true"
          />
          <nav className={styles.drawer} aria-label="Tất cả phân hệ">
            <div className={styles.drawerHeader}>
              <h2 className={styles.drawerTitle}>Our Space</h2>
              <button
                type="button"
                className={styles.iconBtn}
                aria-label="Đóng điều hướng"
                onClick={() => setOpenForPath(null)}
              >
                <OsIcon name="close" size={18} />
              </button>
            </div>
            <div className={styles.drawerBody}>
              {MODULE_GROUPS.map((group) => (
                <section key={group.title} className={styles.group}>
                  <h3 className={styles.groupTitle}>{group.title}</h3>
                  {group.links.map((item) => {
                    const isActive =
                      item.href === "/"
                        ? pathname === "/"
                        : pathname === item.href ||
                          pathname.startsWith(`${item.href}/`);
                    return (
                      <Link
                        key={item.href}
                        href={item.href}
                        className={[
                          styles.drawerLink,
                          isActive ? styles.drawerLinkActive : "",
                        ]
                          .filter(Boolean)
                          .join(" ")}
                        aria-current={isActive ? "page" : undefined}
                        onClick={() => setOpenForPath(null)}
                      >
                        <OsIcon name={item.icon} size={18} />
                        <span>{item.label}</span>
                        <OsIcon
                          name="chevronRight"
                          size={15}
                          className={styles.drawerLinkChevron}
                        />
                      </Link>
                    );
                  })}
                </section>
              ))}
            </div>
          </nav>
        </div>
      )}

      <PageTransition>{children}</PageTransition>
    </>
  );
}
