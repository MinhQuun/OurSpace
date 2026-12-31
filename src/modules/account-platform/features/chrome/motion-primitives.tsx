"use client";

import {
  useEffect,
  useRef,
  useState,
  type CSSProperties,
  type PointerEvent,
  type ReactNode,
} from "react";
import { usePathname } from "next/navigation";
import styles from "./motion.module.css";

function prefersReducedMotion(): boolean {
  if (typeof window === "undefined") return false;
  if (document.documentElement.dataset.reducedMotion === "reduce") {
    return true;
  }
  return window.matchMedia("(prefers-reduced-motion: reduce)").matches;
}

export function ScrollProgressBar() {
  const fillRef = useRef<HTMLDivElement | null>(null);

  useEffect(() => {
    const fill = fillRef.current;
    if (!fill) return;
    let rafId = 0;

    const update = () => {
      rafId = 0;
      if (prefersReducedMotion()) {
        fill.style.transform = "scaleX(0)";
        return;
      }
      const doc = document.documentElement;
      const maxScroll = doc.scrollHeight - window.innerHeight;
      const progress =
        maxScroll > 24 ? Math.min(1, Math.max(0, window.scrollY / maxScroll)) : 0;
      fill.style.transform = `scaleX(${progress.toFixed(4)})`;
    };

    const schedule = () => {
      if (!rafId) rafId = window.requestAnimationFrame(update);
    };

    update();
    window.addEventListener("scroll", schedule, { passive: true });
    window.addEventListener("resize", schedule, { passive: true });
    return () => {
      if (rafId) window.cancelAnimationFrame(rafId);
      window.removeEventListener("scroll", schedule);
      window.removeEventListener("resize", schedule);
    };
  }, []);

  return (
    <div className={styles.scrollTrack} aria-hidden="true">
      <div ref={fillRef} className={styles.scrollFill} />
    </div>
  );
}

export function PageTransition({ children }: { children: ReactNode }) {
  const pathname = usePathname();
  return (
    <div key={pathname} className={styles.pageTransition}>
      {children}
    </div>
  );
}

type MotionRevealProps = {
  children: ReactNode;
  variant?: "fade-up" | "scale-in";
  delayMs?: number;
  className?: string;
};

export function MotionReveal({
  children,
  variant = "fade-up",
  delayMs = 0,
  className,
}: MotionRevealProps) {
  const ref = useRef<HTMLDivElement | null>(null);
  const [visible, setVisible] = useState(true);

  useEffect(() => {
    const node = ref.current;
    if (!node || prefersReducedMotion() || !("IntersectionObserver" in window)) {
      return;
    }

    const rect = node.getBoundingClientRect();
    if (rect.top < window.innerHeight * 0.95) {
      return;
    }

    const observer = new IntersectionObserver(
      (entries) => {
        if (entries.some((entry) => entry.isIntersecting)) {
          setVisible(true);
          observer.disconnect();
        }
      },
      { threshold: 0.08, rootMargin: "0px 0px -24px 0px" },
    );

    const frame = window.requestAnimationFrame(() => setVisible(false));
    observer.observe(node);

    return () => {
      window.cancelAnimationFrame(frame);
      observer.disconnect();
    };
  }, []);

  const baseClass =
    variant === "scale-in" ? styles.revealScale : styles.reveal;
  const combined = [baseClass, visible ? styles.revealVisible : "", className ?? ""]
    .filter(Boolean)
    .join(" ");

  const style: CSSProperties | undefined =
    delayMs > 0 ? { transitionDelay: `${delayMs}ms` } : undefined;

  return (
    <div ref={ref} className={combined} style={style}>
      {children}
    </div>
  );
}

export function TiltCard({
  children,
  className,
  maxTilt = 5,
}: {
  children: ReactNode;
  className?: string;
  maxTilt?: number;
}) {
  const innerRef = useRef<HTMLDivElement | null>(null);
  const sheenRef = useRef<HTMLDivElement | null>(null);

  const handleMove = (event: PointerEvent<HTMLDivElement>) => {
    const inner = innerRef.current;
    if (!inner || event.pointerType !== "mouse" || prefersReducedMotion()) {
      return;
    }
    const rect = inner.getBoundingClientRect();
    if (rect.width === 0 || rect.height === 0) return;
    const relX = (event.clientX - rect.left) / rect.width;
    const relY = (event.clientY - rect.top) / rect.height;
    const rotateY = (relX - 0.5) * maxTilt * 2;
    const rotateX = (0.5 - relY) * maxTilt * 2;
    inner.style.transform = `rotateX(${rotateX.toFixed(2)}deg) rotateY(${rotateY.toFixed(2)}deg)`;
    if (sheenRef.current) {
      sheenRef.current.style.setProperty("--sheen-x", `${(relX * 100).toFixed(1)}%`);
      sheenRef.current.style.setProperty("--sheen-y", `${(relY * 100).toFixed(1)}%`);
    }
  };

  const handleLeave = () => {
    if (innerRef.current) {
      innerRef.current.style.transform = "";
    }
  };

  return (
    <div
      className={[styles.tiltWrap, className ?? ""].filter(Boolean).join(" ")}
      onPointerMove={handleMove}
      onPointerLeave={handleLeave}
    >
      <div ref={innerRef} className={styles.tiltInner}>
        {children}
        <div ref={sheenRef} className={styles.tiltSheen} aria-hidden="true" />
      </div>
    </div>
  );
}
