import { describe, expect, it } from "vitest";

import { getPhotobookCanvasElements } from "../page-layout";
import { DEFAULT_PHOTOBOOK_TYPOGRAPHY } from "../typography";
import {
  appearancePatch,
  sameBackground,
  type AppearanceEntry,
} from "./appearance-history";

const entry = (change: AppearanceEntry["change"]): AppearanceEntry => ({
  kind: "appearance",
  elementId: "target",
  change,
});

describe("Canvas appearance history", () => {
  it("changes typography without writing a peer's text or geometry", () => {
    const before = DEFAULT_PHOTOBOOK_TYPOGRAPHY;
    const after = { ...before, fontSize: 33 };
    const item = entry({ kind: "typography", before, after });
    const elements = getPhotobookCanvasElements([
      {
        id: "target",
        type: "text",
        text: "peer",
        rotation: 90,
        typography: after,
      },
    ]);
    expect(appearancePatch(item, "undo", elements, null)).toEqual({
      path: "elements/target/typography",
      values: before,
      lease: true,
    });
    expect(appearancePatch(item, "redo", elements, null)).toBeNull();
    expect(appearancePatch(item, "undo", [], null)).toBeNull();
    elements[0].typography = { ...after, fontSize: 34 };
    expect(appearancePatch(item, "undo", elements, null)).toBeNull();
  });

  it("preserves peer rotation and refuses changed colors and locked layers", () => {
    const before = {
      fillColor: "#aaccff",
      borderColor: "#223344",
      borderWidth: 4,
      opacity: 1,
    };
    const after = { ...before, opacity: 0.5 };
    const item = entry({ kind: "style", before, after });
    const elements = getPhotobookCanvasElements([
      {
        id: "target",
        type: "shape",
        shape: "ellipse",
        rotation: 180,
        ...before,
        fillColor: "#AACCFF",
      },
    ]);
    expect(appearancePatch(item, "redo", elements, null)?.values).toEqual(
      after,
    );
    elements[0].locked = true;
    expect(appearancePatch(item, "redo", elements, null)).toBeNull();
    elements[0].locked = false;
    elements[0].borderColor = "#CCFF11";
    expect(appearancePatch(item, "redo", elements, null)).toBeNull();
  });

  it("checks the current sticker and targets the original element", () => {
    const item = entry({ kind: "sticker", before: "🌙", after: "🌿" });
    const elements = getPhotobookCanvasElements([
      { id: "target", type: "sticker", emoji: "🌿" },
    ]);
    expect(appearancePatch(item, "undo", elements, null)?.values).toEqual({
      elementId: "target",
      emoji: "🌙",
    });
    elements[0].emoji = "⭐";
    expect(appearancePatch(item, "undo", elements, null)).toBeNull();
  });

  it("compares pattern values independent of object order and protects changed media", () => {
    const pattern = {
      type: "pattern",
      pattern: "dots",
      color: "#000000",
      backgroundColor: "#FFFFFF",
    } as const;
    const image = { type: "image", mediaId: "asset" } as const;
    const item = entry({ kind: "background", before: pattern, after: image });
    expect(
      sameBackground(
        {
          color: "#000000",
          backgroundColor: "#FFFFFF",
          pattern: "dots",
          type: "pattern",
        },
        pattern,
      ),
    ).toBe(true);
    expect(sameBackground({ ...pattern, pattern: "grid" }, pattern)).toBe(
      false,
    );
    expect(
      sameBackground({ ...pattern, backgroundColor: "#ffffff" }, pattern),
    ).toBe(true);
    expect(
      sameBackground(
        { type: "background", color: "#FFFDF8" },
        { type: "background", color: "#fffdf8" },
      ),
    ).toBe(true);
    expect(appearancePatch(item, "undo", [], image)?.values).toEqual({
      background: pattern,
    });
    expect(
      appearancePatch(item, "undo", [], { ...image, mediaId: "peer" }),
    ).toBeNull();
    expect(
      appearancePatch(
        entry({ kind: "background", before: null, after: pattern }),
        "redo",
        [],
        undefined,
      )?.values,
    ).toEqual({ background: pattern });
  });
});
