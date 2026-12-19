import type { LayoutElement, PhotobookBackground } from "../page-layout";
import type { PhotobookTypography } from "../typography";

type Change<T, K extends string> = {
  kind: K;
  before: T;
  after: T;
};

export type ShapeStyle = Required<
  Pick<LayoutElement, "fillColor" | "borderColor" | "borderWidth" | "opacity">
>;

export type AppearanceEntry = {
  kind: "appearance";
  elementId: string;
  change:
    | Change<PhotobookTypography, "typography">
    | Change<ShapeStyle, "style">
    | Change<string, "sticker">
    | Change<PhotobookBackground | null, "background">;
};

export function sameBackground(a: unknown, b: PhotobookBackground | null) {
  if (b === null) return a == null;
  if (!a || typeof a !== "object" || !("type" in a) || a.type !== b.type)
    return false;
  if (b.type === "image") return "mediaId" in a && a.mediaId === b.mediaId;
  if (
    !("color" in a) ||
    typeof a.color !== "string" ||
    a.color.toUpperCase() !== b.color.toUpperCase()
  )
    return false;
  return (
    b.type === "background" ||
    ("pattern" in a &&
      a.pattern === b.pattern &&
      "backgroundColor" in a &&
      typeof a.backgroundColor === "string" &&
      a.backgroundColor.toUpperCase() === b.backgroundColor.toUpperCase())
  );
}

// Compare only the fields that this command will write. Server-side Page
// version checks protect the interval between this comparison and the PATCH.
export function appearancePatch(
  { elementId, change }: AppearanceEntry,
  direction: "undo" | "redo",
  elements: LayoutElement[],
  background: unknown,
) {
  const expected = direction === "undo" ? "after" : "before";
  const target = direction === "undo" ? "before" : "after";
  if (change.kind === "background") {
    if (!sameBackground(background, change[expected])) return null;
    return {
      path: "background",
      values: { background: change[target] },
      lease: false,
    };
  }
  const element = elements.find((item) => item.id === elementId);
  if (!element || element.locked) return null;
  if (change.kind === "sticker") {
    if (element.type !== "sticker" || element.emoji !== change[expected])
      return null;
    return {
      path: "stickers",
      values: { elementId, emoji: change[target] },
      lease: false,
    };
  }
  if (change.kind === "typography") {
    const baseline = change[expected];
    const actual = element.typography;
    if (
      element.type !== "text" ||
      actual.fontFamily !== baseline.fontFamily ||
      actual.fontSize !== baseline.fontSize ||
      actual.textAlign !== baseline.textAlign ||
      actual.color.toUpperCase() !== baseline.color.toUpperCase()
    )
      return null;
  } else {
    const baseline = change[expected];
    if (
      element.type !== "shape" ||
      (element.fillColor ?? "#F4C7D9").toUpperCase() !==
        baseline.fillColor.toUpperCase() ||
      (element.borderColor ?? "#7C3F5C").toUpperCase() !==
        baseline.borderColor.toUpperCase() ||
      (element.borderWidth ?? 0) !== baseline.borderWidth ||
      (element.opacity ?? 1) !== baseline.opacity
    )
      return null;
  }
  return {
    path: `elements/${encodeURIComponent(elementId)}/${change.kind}`,
    values: change[target],
    lease: true,
  };
}
