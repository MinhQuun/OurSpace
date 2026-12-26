import { expect, it } from "vitest";
import { matches, initialFilter, canEdit, type Item } from "./model";
const wish = {
  title: "Cực quang",
  tags: ["đêm"],
  category: "Trải nghiệm",
  kind: "wish",
  status: "wishlisted",
  role: "owner",
  isShared: false,
} as Item;
it("matches terms across tags and category within the selected scope", () => {
  expect(
    matches(wish, {
      ...initialFilter,
      scope: "private",
      query: "ĐÊM  NGHIỆM",
      state: "wishlisted",
    }),
  ).toBe(true);
  for (const filter of [
    { state: "planned" },
    { kind: "collection" },
    { section: "archive" },
    { scope: "shared" },
  ])
    expect(matches(wish, { ...initialFilter, ...filter })).toBe(false);
});
it("separates archive and trash and disables edits when frozen", () => {
  const deleted = { ...wish, archived: true, deleted: "2026-01-04" };
  expect(matches(deleted, { ...initialFilter, section: "archive" })).toBe(
    false,
  );
  expect(matches(deleted, { ...initialFilter, section: "trash" })).toBe(true);
  expect(canEdit(wish)).toBe(true);
  expect(canEdit({ ...wish, frozen: true })).toBe(false);
  expect(canEdit({ ...wish, role: "viewer" })).toBe(false);
});
it("initializes extended server search filters with neutral defaults", () => {
  expect(initialFilter).toMatchObject({
    section: "active",
    owner: "",
    category: "",
    year: "",
    linkedModule: "",
    progress: "",
    sort: "updated",
  });
});
