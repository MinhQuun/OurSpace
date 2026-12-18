import { createHash } from "node:crypto";
import { expect, test, vi } from "vitest";
vi.mock("server-only", () => ({}));
import { InvalidMediaError } from "../images/validate-image";
import { validateVideo } from "./validate-video";

const limits = { maxBytes: 10_000, maxPixels: 100, timeoutSeconds: 2 };
function box(type: string, payload: Buffer) {
  const header = Buffer.alloc(8);
  header.writeUInt32BE(payload.length + 8);
  header.write(type, 4, "ascii");
  return Buffer.concat([header, payload]);
}
function fixture(brand = "mp42", handler = "vide") {
  const ftyp = box(
    "ftyp",
    Buffer.concat([
      Buffer.from(brand, "ascii"),
      Buffer.alloc(4),
      Buffer.from(brand, "ascii"),
    ]),
  );
  const hdlr = box(
    "hdlr",
    Buffer.concat([
      Buffer.alloc(8),
      Buffer.from(handler, "ascii"),
      Buffer.alloc(4),
    ]),
  );
  const mdia = box("mdia", hdlr);
  const trak = box("trak", mdia);
  const moov = box("moov", trak);
  const mdat = box("mdat", Buffer.from([0, 0, 0, 0]));
  return Buffer.concat([ftyp, moov, mdat]);
}

test("accepts structurally valid MP4 and verifies exact size and digest", () => {
  const bytes = fixture();
  expect(validateVideo(bytes, "video/mp4", limits)).toMatchObject({
    mimeType: "video/mp4",
    byteSize: bytes.length,
    sha256: createHash("sha256").update(bytes).digest("hex"),
  });
});

test("accepts QuickTime only with a QuickTime ftyp brand", () => {
  expect(
    validateVideo(fixture("qt  "), "video/quicktime", limits).mimeType,
  ).toBe("video/quicktime");
  expect(() =>
    validateVideo(fixture("mp42"), "video/quicktime", limits),
  ).toThrow(InvalidMediaError);
  expect(() => validateVideo(fixture("qt  "), "video/mp4", limits)).toThrow(
    InvalidMediaError,
  );
});

test.each([
  ["truncated atom", Buffer.from([0, 0, 0, 20, 102, 116, 121, 112])],
  ["no video track", fixture("mp42", "soun")],
  ["oversized content", fixture()],
] as const)("rejects %s", (label, bytes) => {
  const configuredLimits =
    label === "oversized content" ? { ...limits, maxBytes: 8 } : limits;
  expect(() => validateVideo(bytes, "video/mp4", configuredLimits)).toThrow(
    InvalidMediaError,
  );
});
