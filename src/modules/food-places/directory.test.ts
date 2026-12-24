import { describe, it, expect } from "vitest";
import {
  categories,
  coordinates,
  directions,
  safeUrl,
  suggestion,
  placeProblem,
} from "./directory";
describe("M03 directory", () => {
  it.each(Object.keys(categories))(
    "allows %s without menu or GPS",
    (category) => {
      expect(
        placeProblem({
          name: "Thử",
          categories: [category],
          tags: [],
          details: {},
        }),
      ).toBeUndefined();
    },
  );
  it.each([
    "javascript:alert(1)",
    "https://127.0.0.1/",
    "https://x.org@localhost/",
    "file:///bad",
    "https://host.internal/",
    "https://foo.org:8080",
  ])("rejects %s", (url) => expect(safeUrl(url)).toBeUndefined());
  it("suggests only supported metadata and preserves manual fallback", () => {
    expect(suggestion("https://www.google.com/maps/place/Caf%C3%A9+X")).toBe(
      "Café X",
    );
    expect(suggestion("https://example.org/maps/place/X")).toBeUndefined();
    expect(suggestion("https://www.google.com/maps/place/%E0")).toBeUndefined();
    expect(directions({})).toBeUndefined();
    expect(coordinates("91,42")).toBeUndefined();
    expect(directions({ coordinates: "-1, 12" })).toContain("-1%2C12");
  });
});
