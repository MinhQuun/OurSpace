import { describe, expect, test, vi } from "vitest";
import { readFileSync } from "node:fs";
import sharp from "sharp";
vi.mock("server-only", () => ({}));
import { InvalidMediaError, validateImage } from "./validate-image";
import {
  parseImageEditRecipe,
  renderImageVariant,
  type ImageEditRecipe,
} from "./image-variant";

const limits = { maxBytes: 100_000, maxPixels: 10_000, timeoutSeconds: 5 };
const recipe = (overrides: Partial<ImageEditRecipe> = {}): ImageEditRecipe => ({
  version: 1,
  rotate: 0,
  flipHorizontal: false,
  flipVertical: false,
  brightness: 1,
  contrast: 1,
  saturation: 1,
  ...overrides,
});

async function image() {
  const pixels = Buffer.alloc(12 * 8 * 3);
  for (let y = 0; y < 8; y++) {
    for (let x = 0; x < 12; x++) {
      const offset = (y * 12 + x) * 3;
      pixels[offset] = x < 6 ? 220 : 30;
      pixels[offset + 1] = y < 4 ? 40 : 210;
      pixels[offset + 2] = (x + y) * 12;
    }
  }
  return sharp(pixels, { raw: { width: 12, height: 8, channels: 3 } })
    .png()
    .toBuffer();
}

describe("M02 image variant transform kernel", () => {
  test("creates an editable WebP variant from a real HEIC original", async () => {
    const original = readFileSync(
      "e2e/media-library/fixtures/heic-cc0-chart.heic",
    );
    const rendered = await renderImageVariant(
      original,
      "image/heic",
      recipe({ crop: { left: 100, top: 100, width: 400, height: 300 } }),
      { maxBytes: 300_000, maxPixels: 2_000_000, timeoutSeconds: 5 },
    );
    expect(rendered).toMatchObject({
      mimeType: "image/webp",
      width: 400,
      height: 300,
    });
    expect(original).toEqual(
      readFileSync("e2e/media-library/fixtures/heic-cc0-chart.heic"),
    );
    expect(await sharp(rendered.bytes).metadata()).not.toHaveProperty("exif");
  });

  test("crops and rotates a real image without changing source bytes", async () => {
    const original = await image();
    const before = Buffer.from(original);
    const rendered = await renderImageVariant(
      original,
      "image/png",
      recipe({ crop: { left: 2, top: 1, width: 7, height: 5 }, rotate: 90 }),
      limits,
    );
    expect(rendered).toMatchObject({
      mimeType: "image/png",
      width: 5,
      height: 7,
    });
    expect(original).toEqual(before);
    expect(rendered.bytes).not.toEqual(original);
  });

  test("applies flips and color adjustments to actual pixels", async () => {
    const original = await image();
    const unchanged = await renderImageVariant(
      original,
      "image/png",
      recipe(),
      limits,
    );
    const adjusted = await renderImageVariant(
      original,
      "image/png",
      recipe({
        flipHorizontal: true,
        flipVertical: true,
        brightness: 1.25,
        contrast: 1.2,
        saturation: 0.4,
      }),
      limits,
    );
    const first = await sharp(unchanged.bytes).raw().toBuffer();
    const second = await sharp(adjusted.bytes).raw().toBuffer();
    expect(second).not.toEqual(first);
    expect(await sharp(adjusted.bytes).metadata()).not.toHaveProperty("exif");
  });

  test("auto-orients camera metadata and does not copy EXIF into the variant", async () => {
    const source = await sharp(await image())
      .withMetadata({ orientation: 6 })
      .jpeg()
      .toBuffer();
    expect((await sharp(source).metadata()).orientation).toBe(6);
    const rendered = await renderImageVariant(
      source,
      "image/jpeg",
      recipe(),
      limits,
    );
    expect(rendered).toMatchObject({ width: 8, height: 12 });
    expect(await sharp(rendered.bytes).metadata()).not.toHaveProperty("exif");
    expect((await sharp(source).metadata()).orientation).toBe(6);
  });

  test("rejects invalid recipe shapes and crops outside oriented bounds", async () => {
    for (const invalid of [
      null,
      { ...recipe(), extra: true },
      recipe({ rotate: 45 as ImageEditRecipe["rotate"] }),
      recipe({ brightness: 4 }),
      recipe({ saturation: -1 }),
      recipe({ crop: { left: 0, top: 0, width: 0, height: 3 } }),
    ])
      expect(() => parseImageEditRecipe(invalid)).toThrow(InvalidMediaError);

    await expect(
      renderImageVariant(
        await image(),
        "image/png",
        recipe({ crop: { left: 11, top: 0, width: 2, height: 1 } }),
        limits,
      ),
    ).rejects.toThrow(InvalidMediaError);
  });

  test("rejects video, corrupt data and output exceeding configured byte limit", async () => {
    await expect(
      renderImageVariant(Buffer.from("video"), "video/mp4", recipe(), limits),
    ).rejects.toThrow(InvalidMediaError);
    await expect(
      renderImageVariant(
        Buffer.from("not an image"),
        "image/png",
        recipe(),
        limits,
      ),
    ).rejects.toThrow(InvalidMediaError);
    const valid = await image();
    await expect(
      renderImageVariant(valid, "image/png", recipe(), {
        ...limits,
        maxBytes: valid.length - 1,
      }),
    ).rejects.toThrow(InvalidMediaError);
    await expect(
      validateImage(valid, "image/png", limits),
    ).resolves.toMatchObject({
      width: 12,
      height: 8,
      frames: 1,
    });
  });
});
