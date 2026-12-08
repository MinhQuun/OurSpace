import "server-only";
import sharp from "sharp";
import type { ImageLimits } from "./validate-image";

type Displayed = { data: Uint8ClampedArray; width: number; height: number };
type HeifImage = {
  get_width(): number;
  get_height(): number;
  is_primary(): boolean;
  display(target: Displayed, callback: (image: Displayed | null) => void): void;
  free(): void;
};
type HeifDecoder = { decoder: number | null; decode(input: Uint8Array): HeifImage[] };
type LibHeif = {
  HeifDecoder: new () => HeifDecoder;
  _heif_context_free(pointer: number): void;
};

let libHeifPromise: Promise<LibHeif> | undefined;
let decodeQueue: Promise<void> = Promise.resolve();

async function libHeif() {
  libHeifPromise ??= import("libheif-js/wasm-bundle.js").then(
    (module) => module.default as LibHeif,
  );
  return libHeifPromise;
}

/** Serialize HEVC work through the shared WebAssembly instance to bound peak
 * decoder memory when an upload batch contains several large images. */
async function acquireDecoder() {
  const previous = decodeQueue;
  let release!: () => void;
  decodeQueue = new Promise<void>((resolve) => {
    release = resolve;
  });
  await previous;
  return release;
}

export async function decodeHeicToPng(input: Uint8Array, limits: ImageLimits) {
  const release = await acquireDecoder();
  let api: LibHeif | undefined;
  let decoder: HeifDecoder | undefined;
  let images: HeifImage[] = [];
  try {
    if (
      input.byteLength < 16 ||
      input.byteLength > limits.maxBytes ||
      ![limits.maxBytes, limits.maxPixels, limits.timeoutSeconds].every(
        (value) => Number.isSafeInteger(value) && value > 0,
      )
    )
      throw new Error("Invalid HEIC input");
    api = await libHeif();
    decoder = new api.HeifDecoder();
    images = decoder.decode(Buffer.from(input));
    const image = images.find((candidate) => candidate.is_primary()) ?? images[0];
    if (!image) throw new Error("HEIC contains no primary image");
    const width = image.get_width();
    const height = image.get_height();
    const pixels = width * height;
    if (
      !Number.isSafeInteger(width) ||
      !Number.isSafeInteger(height) ||
      width < 1 ||
      height < 1 ||
      !Number.isSafeInteger(pixels) ||
      pixels > limits.maxPixels
    )
      throw new Error("HEIC dimensions exceed configured limits");
    const target: Displayed = {
      data: new Uint8ClampedArray(pixels * 4),
      width,
      height,
    };
    const displayed = await new Promise<Displayed>((resolve, reject) => {
      image.display(target, (result) =>
        result ? resolve(result) : reject(new Error("HEIC pixel decode failed")),
      );
    });
    if (displayed.data.byteLength !== pixels * 4)
      throw new Error("HEIC decoder returned incomplete pixel data");
    const png = await sharp(Buffer.from(displayed.data), {
      raw: { width, height, channels: 4 },
      failOn: "warning",
      limitInputPixels: limits.maxPixels,
      animated: false,
    })
      .timeout({ seconds: limits.timeoutSeconds })
      .png({ compressionLevel: 6 })
      .toBuffer();
    return { bytes: png, width, height };
  } finally {
    for (const image of images) image.free();
    if (api && decoder?.decoder) {
      api._heif_context_free(decoder.decoder);
      decoder.decoder = null;
    }
    release();
  }
}
