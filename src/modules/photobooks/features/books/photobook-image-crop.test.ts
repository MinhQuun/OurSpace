import { describe, expect, it } from "vitest";
import {
  DEFAULT_PHOTOBOOK_IMAGE_CROP,
  parsePhotobookImageCrop,
  photobookImageCropStyle,
} from "./typography";

describe("Photobook image crop", () => {
  it("uses a safe uncropped default for absent or malformed saved state", () => {
    expect(parsePhotobookImageCrop(null)).toEqual(DEFAULT_PHOTOBOOK_IMAGE_CROP);
    expect(parsePhotobookImageCrop({ zoom: 8, x: Number.NaN, y: 0 })).toEqual(
      DEFAULT_PHOTOBOOK_IMAGE_CROP,
    );
  });

  it("keeps crop transforms bounded and produces the same normalized style", () => {
    expect(photobookImageCropStyle({ zoom: 1, x: 1, y: -1 })).toEqual({
      objectFit: "cover",
      transform: "translate(0%, 0%) scale(1)",
      transformOrigin: "center",
    });
    expect(photobookImageCropStyle({ zoom: 3, x: -1, y: 1 })).toEqual({
      objectFit: "cover",
      transform: "translate(-100%, 100%) scale(3)",
      transformOrigin: "center",
    });
  });
});
