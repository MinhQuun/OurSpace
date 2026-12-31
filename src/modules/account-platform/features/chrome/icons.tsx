import type { SVGProps } from "react";

const iconPaths = {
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
  grid: "M4 4h7v7H4z M13 4h7v7h-7z M4 13h7v7H4z M13 13h7v7h-7z",
  close: "M6 6l12 12 M18 6L6 18",
  sun: "M12 3v2 M12 19v2 M4.22 4.22l1.42 1.42 M18.36 18.36l1.42 1.42 M3 12h2 M19 12h2 M4.22 19.78l1.42-1.42 M18.36 5.64l1.42-1.42 M12 8a4 4 0 1 0 0 8 4 4 0 0 0 0-8z",
  moon: "M21 12.79A9 9 0 1 1 11.21 3 7 7 0 0 0 21 12.79z",
  bell: "M18 8A6 6 0 0 0 6 8c0 7-3 9-3 9h18s-3-2-3-9 M13.73 21a2 2 0 0 1-3.46 0",
  user: "M20 21v-2a4 4 0 0 0-4-4H8a4 4 0 0 0-4 4v2 M12 3a4 4 0 1 0 0 8 4 4 0 0 0 0-8z",
  home: "M3 10.5L12 3l9 7.5V20a1 1 0 0 1-1 1h-5.5v-6.5h-5V21H4a1 1 0 0 1-1-1z",
  menu: "M4 7h16 M4 12h16 M4 17h10",
  chevronRight: "M9 6l6 6-6 6",
  palette:
    "M12 22a10 10 0 1 1 10-10c0 2.5-1.8 4-4 4h-1.8a1.7 1.7 0 0 0-1.5 2.5c.3.6.3 1.4-.1 2A2.5 2.5 0 0 1 12 22z M7.5 11.5h.01 M9.5 7.5h.01 M14.5 7.5h.01 M17 11h.01",
  check: "M5 12l5 5L20 7",
  reset: "M3 12a9 9 0 1 0 3-6.7L3 8 M3 3v5h5",
} as const;

export type OsIconName = keyof typeof iconPaths;

type OsIconProps = {
  name: OsIconName;
  size?: number;
} & Omit<SVGProps<SVGSVGElement>, "width" | "height" | "viewBox">;

export function OsIcon({ name, size = 19, ...rest }: OsIconProps) {
  return (
    <svg
      aria-hidden="true"
      width={size}
      height={size}
      viewBox="0 0 24 24"
      fill="none"
      stroke="currentColor"
      strokeWidth="1.65"
      strokeLinecap="round"
      strokeLinejoin="round"
      {...rest}
    >
      <path d={iconPaths[name]} />
    </svg>
  );
}
