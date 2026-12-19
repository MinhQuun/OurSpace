import { describe, expect, it } from "vitest";

import { getPhotobookTemplate, getPhotobookTemplates } from "./catalog";
import { getTemplateSlots } from "./template-slots";

describe("Simple template slots", () => {
  it("identifies each photo and text slot across the ten layouts after layer reordering", () => {
    for (const template of getPhotobookTemplates()) {
      const elements = template.elements.map((source, index) => ({
        ...source,
        id: String(index + 1),
      }));
      const ids = elements.map((item) => item.id);
      const slots = getTemplateSlots(template.id, ids, [...elements].reverse());
      expect(slots.map((slot) => slot.id)).toEqual(ids);
      expect(slots.filter((slot) => slot.kind === "photo")).toHaveLength(
        template.slots,
      );
    }
  });

  it("keeps IDs and numbering after deletion, replacement, locking and hiding", () => {
    const id = "two-polaroids";
    const template = getPhotobookTemplate(id)!;
    const ids = [null, "b", null, "d"];
    const slots = getTemplateSlots(id, ids, [
      { ...template.elements[0], id: "advanced-copy" },
      { ...template.elements[3], id: "d", hidden: true },
      { id: "b", role: "canvas", type: "image", mediaId: "m", locked: true },
    ]);
    expect(slots).toMatchObject([
      { id: "b", label: "Ảnh 2", locked: true, filled: true },
      { id: "d", label: "Chữ 2", hidden: true },
    ]);
  });

  it("never infers ownership from a similar shape or ambiguous ID", () => {
    const id = "one-hero-photo";
    const photo = { ...getPhotobookTemplate(id)!.elements[0], id: "a" };
    const ids = ["a", "b", "c"];
    expect(getTemplateSlots(id, undefined, [photo])).toEqual([]);
    expect(getTemplateSlots(id, ["a", "a", "c"], [photo])).toEqual([]);
    expect(getTemplateSlots(id, ids, [photo, photo])).toEqual([]);
    expect(getTemplateSlots(id, ids, [{ ...photo, id: "other" }])).toEqual([]);
    expect(getTemplateSlots(id, ids, [{ ...photo, type: "text" }])).toEqual([]);
    expect(getTemplateSlots("other", ids, [photo])).toEqual([]);
  });
});
