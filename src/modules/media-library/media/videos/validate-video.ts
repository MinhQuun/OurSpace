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
