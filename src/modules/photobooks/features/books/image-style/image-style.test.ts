import { describe, expect, it } from "vitest";
import {
  DEFAULT_PHOTOBOOK_IMAGE_STYLE,
  parsePhotobookImageStyle,
  photobookImageFrameStyle,
} from "./image-style";

describe("Photobook image appearance", () => {
  it("keeps legacy images opaque and without a frame", () => {
    for (const value of [
      undefined,
      null,
      [],
      {},
      { type: "image", crop: { zoom: 2 } },
    ]) {
      expect(parsePhotobookImageStyle(value)).toEqual(
        DEFAULT_PHOTOBOOK_IMAGE_STYLE,
      );
    }
  });

  it("rejects unsafe colors and out-of-range appearance without affecting content", () => {
    for (const value of [
      {
        opacity: Number.NaN,
        borderWidth: -1,
        borderColor: "url(https://invalid.test)",
      },
      {
        opacity: Number.POSITIVE_INFINITY,
        borderWidth: 1.5,
        borderColor: "red",
      },
      { opacity: -0.1, borderWidth: 25, borderColor: "#000" },
      { opacity: 1.1, borderWidth: "2", borderColor: "#010203;display:none" },
    ]) {
      expect(parsePhotobookImageStyle(value)).toEqual(
        DEFAULT_PHOTOBOOK_IMAGE_STYLE,
      );
    }
  });

  it("supports transparent images and frames independently from crop transforms", () => {
    const image = {
      opacity: 0,
      borderColor: "#aabbcc",
      borderWidth: 24,
      crop: { zoom: 2, x: 0.5, y: -0.5 },
    };
    expect(parsePhotobookImageStyle(image)).toEqual({
      opacity: 0,
      borderColor: "#AABBCC",
      borderWidth: 24,
    });
    expect(photobookImageFrameStyle(image)).toMatchObject({
      opacity: 0,
      border: "24px solid #AABBCC",
      overflow: "hidden",
      boxSizing: "border-box",
    });
    expect(photobookImageFrameStyle(image)).not.toHaveProperty("transform");
    expect(image.crop).toEqual({ zoom: 2, x: 0.5, y: -0.5 });
  });
});
