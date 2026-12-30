import { createHash } from "node:crypto";
import { InvalidMediaError, type ImageLimits } from "../images/validate-image";

type Box = { type: string; start: number; payload: number; end: number };

function boxes(bytes: Buffer, start: number, end: number): Box[] {
  const result: Box[] = [];
  let offset = start;
  while (offset < end) {
    if (end - offset < 8) throw new Error("truncated box header");
    const size32 = bytes.readUInt32BE(offset);
    const type = bytes.toString("latin1", offset + 4, offset + 8);
    let header = 8;
    let size = BigInt(size32);
    if (size32 === 1) {
      if (end - offset < 16) throw new Error("truncated extended box header");
      size = bytes.readBigUInt64BE(offset + 8);
      header = 16;
    } else if (size32 === 0) {
      size = BigInt(end - offset);
    }
    if (size < BigInt(header) || size > BigInt(end - offset))
      throw new Error("invalid box size");
    const next = offset + Number(size);
    result.push({ type, start: offset, payload: offset + header, end: next });
    offset = next;
  }
  if (offset !== end) throw new Error("invalid box boundary");
  return result;
}

export class UnsupportedVideoPlaybackError extends Error {
  constructor() {
    super("Unsupported video playback");
  }
}

/** Preserve offsets into mdat while removing optional location and user data.
 * Reject auxiliary timed metadata tracks: their samples share mdat with video. */
export function mp4Preview(input: Buffer) {
  const bytes = Buffer.from(input);
  function visit(start: number, end: number, depth: number) {
    if (depth > 6) throw new UnsupportedVideoPlaybackError();
    for (const box of boxes(bytes, start, end)) {
      if (["moov", "trak", "mdia", "moof", "traf"].includes(box.type)) {
        visit(box.payload, box.end, depth + 1);
      } else if (box.type === "hdlr") {
        const handler = bytes.toString("ascii", box.payload + 8, box.payload + 12);
        if (box.end - box.payload < 12 || !["vide", "soun"].includes(handler))
          throw new UnsupportedVideoPlaybackError();
      } else if (["udta", "meta", "meco", "uuid", "loci", "©xyz", "XMP_", "free", "skip"].includes(box.type)) {
        bytes.write("free", box.start + 4, "ascii");
        bytes.fill(0, box.payload, box.end);
      }
    }
  }
  try {
    visit(0, bytes.length, 0);
  } catch (error) {
    if (error instanceof UnsupportedVideoPlaybackError) throw error;
    throw new UnsupportedVideoPlaybackError();
  }
  return bytes;
}

function hasVideoTrack(bytes: Buffer, moov: Box) {
  for (const trak of boxes(bytes, moov.payload, moov.end).filter(
    (b) => b.type === "trak",
  )) {
    const mdia = boxes(bytes, trak.payload, trak.end).find(
      (b) => b.type === "mdia",
    );
    if (!mdia) continue;
    const hdlr = boxes(bytes, mdia.payload, mdia.end).find(
      (b) => b.type === "hdlr",
    );
    if (
      hdlr &&
      hdlr.end - hdlr.payload >= 12 &&
      bytes.toString("ascii", hdlr.payload + 8, hdlr.payload + 12) === "vide"
    )
      return true;
  }
  return false;
}

/** Checks bounded ISO-BMFF structure and the declared video container. This does
 * not transcode or impose a product duration/codec quota. */
export function validateVideo(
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
      input.byteLength > limits.maxBytes ||
      !["video/mp4", "video/quicktime"].includes(declaredMime)
    )
      throw new Error("invalid limits or MIME");
    const bytes = Buffer.from(input);
    const top = boxes(bytes, 0, bytes.length);
    const ftyp = top.find((box) => box.type === "ftyp");
    if (
      !ftyp ||
      ftyp.end - ftyp.payload < 8 ||
      (ftyp.end - ftyp.payload - 8) % 4 !== 0
    )
      throw new Error("missing or malformed ftyp");
    const compatible: string[] = [];
    const brandsEnd = ftyp.end;
    for (let offset = ftyp.payload; offset + 4 <= brandsEnd; offset += 4)
      compatible.push(bytes.toString("ascii", offset, offset + 4));
    const isQuickTime = compatible.includes("qt  ");
    if (declaredMime === "video/quicktime" ? !isQuickTime : isQuickTime)
      throw new Error("container does not match MIME");
    const moov = top.find((box) => box.type === "moov");
    const mdat = top.find(
      (box) => box.type === "mdat" && box.end > box.payload,
    );
    if (!moov || !mdat || !hasVideoTrack(bytes, moov))
      throw new Error("missing video data or track");
    return {
      bytes,
      mimeType: declaredMime,
      byteSize: bytes.length,
      sha256: createHash("sha256").update(bytes).digest("hex"),
    };
  } catch {
    throw new InvalidMediaError();
  }
}
