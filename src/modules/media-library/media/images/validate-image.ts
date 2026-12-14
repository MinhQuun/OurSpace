import { createHash } from "node:crypto";
import sharp from "sharp";
import { decodeHeicToPng } from "./decode-heic.server";

export class InvalidMediaError extends Error {
  constructor() {
    super("Invalid or unsupported media");
  }
}
export type ImageLimits = {
  maxBytes: number;
  maxPixels: number;
  timeoutSeconds: number;
};

function isHeic(bytes: Buffer) {
  if (bytes.toString("ascii", 4, 8) !== "ftyp") return false;
  const size32 = bytes.readUInt32BE(0);
  const headerSize = size32 === 1 ? 16 : 8;
  const boxSize =
    size32 === 1
      ? Number(bytes.readBigUInt64BE(8))
      : size32 === 0
        ? bytes.length
        : size32;
  if (
    boxSize < headerSize + 8 ||
    boxSize > bytes.length ||
    (boxSize - headerSize - 8) % 4 !== 0
  )
    return false;
  const brands = [bytes.toString("ascii", headerSize, headerSize + 4)];
  for (let offset = headerSize + 8; offset + 4 <= boxSize; offset += 4)
    brands.push(bytes.toString("ascii", offset, offset + 4));
  return brands.some((brand) => brand === "heic" || brand === "heix");
}

/** Server-side validation only; never trust a filename or declared MIME alone.
 * Limits are mandatory deployment configuration, not approved business quotas.
 */
export async function validateImage(
  input: Uint8Array,
  declaredMime: string,
  limits: ImageLimits,
) {
  try {
    if (
      ![limits.maxBytes, limits.maxPixels, limits.timeoutSeconds].every(
        (n) => Number.isSafeInteger(n) && n > 0,
      ) ||
      input.byteLength === 0 ||
      input.byteLength > limits.maxBytes
    )
      throw new Error();
    const bytes = Buffer.from(input);
    const format = bytes
      .subarray(0, 8)
      .equals(Buffer.from([137, 80, 78, 71, 13, 10, 26, 10]))
      ? "png"
      : bytes[0] === 255 && bytes[1] === 216 && bytes[2] === 255
        ? "jpeg"
        : bytes.toString("ascii", 0, 4) === "RIFF" &&
            bytes.toString("ascii", 8, 12) === "WEBP"
          ? "webp"
          : isHeic(bytes)
            ? "heic"
            : null;
    if (!format || declaredMime !== `image/${format}`) throw new Error();
    if (format === "heic") {
      const decoded = await decodeHeicToPng(bytes, limits);
      return {
        bytes,
        processingBytes: decoded.bytes,
        mimeType: "image/heic",
        byteSize: bytes.length,
        sha256: createHash("sha256").update(bytes).digest("hex"),
        width: decoded.width,
        height: decoded.height,
        frames: 1,
        exif: undefined,
      };
    }
    const decoder = sharp(bytes, {
      failOn: "warning",
      limitInputPixels: limits.maxPixels,
      animated: true,
    }).timeout({ seconds: limits.timeoutSeconds });
    const metadata = await decoder.metadata();
    if (
      metadata.format !== format ||
      !metadata.width ||
      !metadata.height ||
      metadata.width * metadata.height > limits.maxPixels
    )
      throw new Error();
    // Force full decoding, including all animation frames. Metadata alone can
    // accept a file whose image data is truncated or corrupt.
    await decoder.stats();
    return {
      bytes,
      processingBytes: bytes,
      mimeType: `image/${format}`,
      byteSize: bytes.length,
      sha256: createHash("sha256").update(bytes).digest("hex"),
      width: metadata.width,
      height: metadata.pageHeight ?? metadata.height,
      frames: metadata.pages ?? 1,
      exif: metadata.exif,
    };
  } catch {
    throw new InvalidMediaError();
  }
}
