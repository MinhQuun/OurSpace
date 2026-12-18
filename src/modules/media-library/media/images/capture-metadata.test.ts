import { expect, test } from "vitest";
import { readExifCaptureMetadata } from "./capture-metadata";

function exif(date: string, offset?: string) {
  const encoder = new TextEncoder();
  const dateBytes = encoder.encode(`${date}\0`);
  const offsetBytes = offset ? encoder.encode(`${offset}\0`) : null;
  const entries = offsetBytes ? 2 : 1;
  const ifd0Start = 8;
  const ifd0Bytes = 2 + 12 + 4;
  const exifStart = ifd0Start + ifd0Bytes;
  const entryBytes = entries * 12;
  const dateStart = exifStart + 2 + entryBytes + 4;
  const offsetStart = dateStart + dateBytes.length;
  const bytes = new Uint8Array(
    offset ? offsetStart + offsetBytes!.length : dateStart + dateBytes.length,
  );
  const view = new DataView(bytes.buffer);
  bytes.set([0x49, 0x49]);
  view.setUint16(2, 42, true);
  view.setUint32(4, ifd0Start, true);
  view.setUint16(ifd0Start, 1, true);
  view.setUint16(ifd0Start + 2, 0x8769, true);
  view.setUint16(ifd0Start + 4, 4, true);
  view.setUint32(ifd0Start + 6, 1, true);
  view.setUint32(ifd0Start + 10, exifStart, true);
  view.setUint16(exifStart, entries, true);
  let position = exifStart + 2;
  for (const [tag, payload, dataOffset] of [
    [0x9003, dateBytes, dateStart],
    ...(offsetBytes ? [[0x9011, offsetBytes, offsetStart]] : []),
  ] as [number, Uint8Array, number][]) {
    view.setUint16(position, tag, true);
    view.setUint16(position + 2, 2, true);
    view.setUint32(position + 4, payload.length, true);
    view.setUint32(position + 8, dataOffset, true);
    bytes.set(payload, dataOffset);
    position += 12;
  }
  return bytes;
}

test("reads original capture time with an explicit offset", () => {
  expect(
    readExifCaptureMetadata(exif("2020:02:29 23:58:57", "+07:00")),
  ).toEqual({
    localDateTime: "2020-02-29T23:58:57",
    offsetMinutes: 420,
  });
});

test("preserves EXIF wall time when no timezone was recorded", () => {
  expect(readExifCaptureMetadata(exif("2021:03:04 05:06:07"))).toEqual({
    localDateTime: "2021-03-04T05:06:07",
    offsetMinutes: null,
  });
});

test.each(["2021:02:29 05:06:07", "2021:03:04 05:06:07junk"])(
  "rejects invalid or ambiguous date payload %s",
  (date) => expect(readExifCaptureMetadata(exif(date))).toBeNull(),
);

test("rejects malformed metadata and offsets", () => {
  expect(readExifCaptureMetadata(new Uint8Array([1, 2, 3]))).toBeNull();
  expect(
    readExifCaptureMetadata(exif("2021:03:04 05:06:07", "+15:00")),
  ).toBeNull();
});
