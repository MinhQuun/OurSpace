import { describe, expect, it } from "vitest";
import {
  getPhotobookTemplate,
  getPhotobookTemplates,
  templateFitsOrientation,
} from "./catalog";

describe("Photobook template catalog", () => {
  it("provides the ten approved distinct built-in templates", () => {
    const templates = getPhotobookTemplates();

    expect(templates).toHaveLength(10);
    expect(new Set(templates.map((template) => template.id)).size).toBe(10);
    expect(templates.map((template) => template.name)).toEqual([
      "Blank Canvas",
      "One Hero Photo",
      "Two Polaroids",
      "Memory Collage",
      "Diary & Photo",
      "Minimal Magazine",
      "Travel Memory",
      "Letter to You",
      "Four-Photo Grid",
      "Celebration",
    ]);
    expect(
      templates.slice(1).every((template) => template.elements.length > 0),
    ).toBe(true);
  });

  it("uses only in-bounds persistent text and shape elements without private media IDs", () => {
    for (const template of getPhotobookTemplates()) {
      for (const element of template.elements) {
        const { x, y, width, height } = element.layout;
        expect(x).toBeGreaterThanOrEqual(0);
        expect(y).toBeGreaterThanOrEqual(0);
        expect(x + width).toBeLessThanOrEqual(1);
        expect(y + height).toBeLessThanOrEqual(1);
        expect(["text", "shape"]).toContain(element.type);
        expect(element).not.toHaveProperty("mediaId");
        expect(element).not.toHaveProperty("variantId");
      }
    }
  });

  it("guides orientation restrictions and keeps Blank available in either orientation", () => {
    const portrait = getPhotobookTemplate("one-hero-photo");
    const landscape = getPhotobookTemplate("four-photo-grid");
    const blank = getPhotobookTemplate("blank-canvas");

    expect(portrait && templateFitsOrientation(portrait, "portrait")).toBe(
      true,
    );
    expect(portrait && templateFitsOrientation(portrait, "landscape")).toBe(
      false,
    );
    expect(landscape && templateFitsOrientation(landscape, "landscape")).toBe(
      true,
    );
    expect(landscape && templateFitsOrientation(landscape, "portrait")).toBe(
      false,
    );
    expect(blank && templateFitsOrientation(blank, "portrait")).toBe(true);
    expect(blank && templateFitsOrientation(blank, "landscape")).toBe(true);
  });
});
