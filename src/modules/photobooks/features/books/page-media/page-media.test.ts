import { describe, expect, it } from "vitest";

import { pageImageElements } from "./page-media";
import { photobookImageCropStyle } from "../typography";

describe("Photobook page image projection", () => {
  it("preserves authorized image identity and applies normalized crop framing", () => {
    const [image] = pageImageElements([
      {
        id: "50000000-0000-4000-8000-000000000001",
        type: "image",
        mediaId: "60000000-0000-4000-8000-000000000001",
        variantId: "70000000-0000-4000-8000-000000000001",
        crop: { zoom: 1.8, x: -0.25, y: 0.4 },
      },
      {
        id: "50000000-0000-4000-8000-000000000002",
        type: "image",
        mediaId: "60000000-0000-4000-8000-000000000002",
        variantId: null,
        hidden: true,
      },
    ]);

    expect(image).toMatchObject({
      id: "50000000-0000-4000-8000-000000000001",
      mediaId: "60000000-0000-4000-8000-000000000001",
      variantId: "70000000-0000-4000-8000-000000000001",
      crop: { zoom: 1.8, x: -0.25, y: 0.4 },
    });
    expect(
      pageImageElements([
        {
          id: "50000000-0000-4000-8000-000000000002",
          type: "image",
          mediaId: "60000000-0000-4000-8000-000000000002",
          variantId: null,
          hidden: true,
        },
      ]),
    ).toEqual([]);
    expect(photobookImageCropStyle(image.crop)).toEqual({
      objectFit: "cover",
      transform: "translate(-10%, 16%) scale(1.8)",
      transformOrigin: "center",
    });
  });
});
