import "server-only";
import sharp from "sharp";
import {
  InvalidMediaError,
  validateImage,
  type ImageLimits,
} from "./validate-image";

export type ImageEditRecipe = Readonly<{
  version: 1;
  crop?: Readonly<{ left: number; top: number; width: number; height: number }>;
  rotate: 0 | 90 | 180 | 270;
  flipHorizontal: boolean;
  flipVertical: boolean;
  brightness: number;
  contrast: number;
  saturation: number;
}>;

export type RenderedImageVariant = Readonly<{
  bytes: Buffer;
  mimeType: "image/jpeg" | "image/png" | "image/webp";
  width: number;
  height: number;
}>;

const supportedTypes = [
  "image/jpeg",
  "image/png",
  "image/webp",
  "image/heic",
] as const;
const uuidSafeInteger = (value: number) =>
  Number.isSafeInteger(value) && value > 0;

/** Parse only the documented edit recipe shape; never pass client values to Sharp unchecked. */
export function parseImageEditRecipe(input: unknown): ImageEditRecipe {
  if (!input || typeof input !== "object" || Array.isArray(input))
    throw new InvalidMediaError();
  const value = input as Record<string, unknown>;
  const allowed = [
    "version",
    "crop",
    "rotate",
    "flipHorizontal",
    "flipVertical",
    "brightness",
    "contrast",
    "saturation",
  ];
  if (
    Object.keys(value).some((key) => !allowed.includes(key)) ||
    value.version !== 1 ||
    ![0, 90, 180, 270].includes(value.rotate as number) ||
    typeof value.flipHorizontal !== "boolean" ||
    typeof value.flipVertical !== "boolean" ||
    typeof value.brightness !== "number" ||
    !Number.isFinite(value.brightness) ||
    value.brightness < 0.5 ||
    value.brightness > 1.5 ||
    typeof value.contrast !== "number" ||
    !Number.isFinite(value.contrast) ||
    value.contrast < 0.5 ||
    value.contrast > 1.5 ||
    typeof value.saturation !== "number" ||
    !Number.isFinite(value.saturation) ||
    value.saturation < 0 ||
    value.saturation > 2
  )
    throw new InvalidMediaError();

  let crop: ImageEditRecipe["crop"];
  if (value.crop !== undefined) {
    if (
      !value.crop ||
      typeof value.crop !== "object" ||
      Array.isArray(value.crop)
    )
      throw new InvalidMediaError();
    const candidate = value.crop as Record<string, unknown>;
    if (
      Object.keys(candidate).some(
        (key) => !["left", "top", "width", "height"].includes(key),
      ) ||
      ![candidate.left, candidate.top, candidate.width, candidate.height].every(
        (part) => typeof part === "number" && Number.isSafeInteger(part),
      ) ||
      (candidate.left as number) < 0 ||
      (candidate.top as number) < 0 ||
      !uuidSafeInteger(candidate.width as number) ||
      !uuidSafeInteger(candidate.height as number)
    )
      throw new InvalidMediaError();
    crop = {
      left: candidate.left as number,
      top: candidate.top as number,
      width: candidate.width as number,
      height: candidate.height as number,
    };
  }

  return Object.freeze({
    version: 1,
    ...(crop ? { crop: Object.freeze(crop) } : {}),
    rotate: value.rotate as ImageEditRecipe["rotate"],
    flipHorizontal: value.flipHorizontal,
    flipVertical: value.flipVertical,
    brightness: value.brightness,
    contrast: value.contrast,
    saturation: value.saturation,
  });
}

/**
 * Render a new still-image byte sequence from an immutable source. Coordinates
 * are measured against the EXIF-oriented source. Sharp strips source metadata
 * unless explicitly asked to retain it, which this function never does.
 */
export async function renderImageVariant(
  input: Uint8Array,
  mimeType: string,
  recipeInput: unknown,
  limits: ImageLimits,
): Promise<RenderedImageVariant> {
  if (!supportedTypes.includes(mimeType as (typeof supportedTypes)[number]))
    throw new InvalidMediaError();
  const recipe = parseImageEditRecipe(recipeInput);
  const source = await validateImage(input, mimeType, limits);
  if (source.frames !== 1) throw new InvalidMediaError();

  try {
    const oriented = await sharp(source.processingBytes, {
      failOn: "warning",
      limitInputPixels: limits.maxPixels,
      animated: false,
    })
      .timeout({ seconds: limits.timeoutSeconds })
      .rotate()
      .toBuffer();
    const metadata = await sharp(oriented, {
      failOn: "warning",
      limitInputPixels: limits.maxPixels,
      animated: false,
    }).metadata();
    if (!metadata.width || !metadata.height) throw new Error();
    const crop = recipe.crop;
    if (
      crop &&
      (crop.left + crop.width > metadata.width ||
        crop.top + crop.height > metadata.height)
    )
      throw new Error();

    let pipeline = sharp(oriented, {
      failOn: "warning",
      limitInputPixels: limits.maxPixels,
      animated: false,
    }).timeout({ seconds: limits.timeoutSeconds });
    if (crop) pipeline = pipeline.extract(crop);
    if (recipe.rotate !== 0) pipeline = pipeline.rotate(recipe.rotate);
    if (recipe.flipVertical) pipeline = pipeline.flip();
    if (recipe.flipHorizontal) pipeline = pipeline.flop();
    pipeline = pipeline
      .modulate({
        brightness: recipe.brightness,
        saturation: recipe.saturation,
      })
      .linear(recipe.contrast, 128 * (1 - recipe.contrast));

    const outputMimeType =
      mimeType === "image/jpeg"
        ? "image/jpeg"
        : mimeType === "image/png"
          ? "image/png"
          : "image/webp";
    if (outputMimeType === "image/jpeg")
      pipeline = pipeline.jpeg({ quality: 90 });
    else if (outputMimeType === "image/png")
      pipeline = pipeline.png({ compressionLevel: 9 });
    else pipeline = pipeline.webp({ quality: 90 });

    const bytes = await pipeline.toBuffer();
    const rendered = await validateImage(bytes, outputMimeType, limits);
    if (rendered.frames !== 1) throw new Error();
    return Object.freeze({
      bytes: rendered.bytes,
      mimeType: rendered.mimeType as RenderedImageVariant["mimeType"],
      width: rendered.width,
      height: rendered.height,
    });
  } catch (error) {
    if (error instanceof InvalidMediaError) throw error;
    throw new InvalidMediaError();
  }
}
